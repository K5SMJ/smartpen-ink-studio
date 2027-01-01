import AppKit
import Foundation
import InkStudioKit
import NISDK3

/// Turns SDK dots and stored strokes into the app's strokes, with the same timing rules as `PenFileDecoder`.
enum NeoInk {
    static func identity(_ page: PageInfo) -> PageIdentity? {
        guard let section = UInt8(exactly: page.section), let owner = UInt32(exactly: page.owner),
              let note = UInt32(exactly: page.note), let number = UInt32(exactly: page.page) else { return nil }
        return PageIdentity(section: section, owner: owner, note: note, page: number)
    }

    /// ARGB. Pens report white when no color is set, which is black ink.
    static func color(_ color: NSColor) -> UInt32 {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0xFF00_0000 }
        let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { UInt32(($0 * 255).rounded()) }
        let value = parts[0] << 16 | parts[1] << 8 | parts[2]
        return value == 0x00FF_FFFF ? 0xFF00_0000 : 0xFF00_0000 | value
    }

    static func point(_ dot: Dot, time: UInt64) -> InkPoint {
        func split(_ value: Float) -> (UInt16, UInt8) {
            let hundredths = value.isFinite ? min(max((Double(value) * 100).rounded(), 0), 6_553_599) : 0
            return (UInt16(Int(hundredths) / 100), UInt8(Int(hundredths) % 100))
        }
        let (x, fractionX) = split(dot.x), (y, fractionY) = split(dot.y)
        let force = dot.force.isFinite ? min(max(dot.force, 0), 1) : 0
        return InkPoint(x: x, y: y, fractionX: fractionX, fractionY: fractionY,
                        pressure: UInt8((force * 255).rounded()), deltaMilliseconds: dot.nTimeDelta,
                        timestampMilliseconds: time, cumulativeTimestampMilliseconds: time)
    }

    static func stroke(start: UInt64, end: UInt64, color: UInt32, points: [InkPoint]) -> InkStroke {
        var points = points
        let end = end >= start ? end : points.last?.cumulativeTimestampMilliseconds ?? start
        if points.count > 1, let last = points.last {
            points[points.count - 1] = InkPoint(
                x: last.x, y: last.y, fractionX: last.fractionX, fractionY: last.fractionY, pressure: last.pressure,
                deltaMilliseconds: last.deltaMilliseconds, timestampMilliseconds: end,
                cumulativeTimestampMilliseconds: last.cumulativeTimestampMilliseconds)
        }
        return InkStroke(startMilliseconds: start, endMilliseconds: end, color: color, points: points)
    }

    /// One transfer chunk of stored writing, grouped by page. Eraser strokes are not ink.
    static func pages(_ data: OffLineData) -> [InkPage] {
        var pages: [PageIdentity: [InkStroke]] = [:]
        for stored in data.strokeArray {
            guard stored.penTipType == .Normal, !stored.dotArray.isEmpty, stored.downTime >= 0 else { continue }
            let start = UInt64(stored.downTime)
            var time = start
            let points = stored.dotArray.map { dot -> InkPoint in
                time += UInt64(dot.nTimeDelta)
                return point(dot, time: time)
            }
            let identity = PageIdentity(section: data.sectionId, owner: data.ownerId, note: data.noteId,
                                        page: stored.pageId)
            pages[identity, default: []].append(
                stroke(start: start, end: UInt64(max(stored.upTime, 0)), color: color(stored.penTipColor),
                       points: points))
        }
        return pages.sorted { $0.key < $1.key }.map { InkPage(identity: $0.key, strokes: $0.value) }
    }
}

/// What the SDK reports, reduced to what the app needs. Delivered on the main thread.
enum NeoEvent {
    case drawing(InkPage?)
    case stroke(InkPage, packets: Data)
    case stored([InkPage], packets: Data)
    case message(PenMessage)
}

/// Receives the SDK's callbacks for one connection and keeps the raw bytes behind each result.
final class NeoStream: PenDelegate {
    var onEvent: ((NeoEvent) -> Void)?
    private var raw = Data()
    private var start: UInt64 = 0
    private var identity: PageIdentity?
    private var color: UInt32 = 0
    private var points: [InkPoint] = []

    func attach(_ pen: PenController) {
        pen.setPenDelegate(self)
        pen.onPacket = { [weak self] bytes in
            guard let self else { return }
            // Bytes between strokes only need to reach back to the latest ones.
            if self.points.isEmpty, self.raw.count > 1_000_000 { self.raw = Data() }
            self.raw.append(contentsOf: bytes)
        }
    }

    func penData(_ sender: PenController, _ dot: Dot) {
        guard dot.time >= 0 else { return }
        let time = UInt64(dot.time)
        guard dot.penTipType == .Normal else { return }
        switch dot.dotType {
        case .Down:
            guard let identity = NeoInk.identity(dot.pageInfo) else { return }
            self.identity = identity
            start = time - min(time, UInt64(dot.nTimeDelta))
            color = NeoInk.color(dot.penTipColor)
            points = [NeoInk.point(dot, time: time)]
        case .Move:
            guard !points.isEmpty else { return }
            points.append(NeoInk.point(dot, time: time))
        case .Up:
            // The SDK repeats the last point as pen-up; only its time is new.
            guard let identity, !points.isEmpty else { return }
            let stroke = NeoInk.stroke(start: start, end: time, color: color, points: points)
            points = []
            emit(.stroke(InkPage(identity: identity, strokes: [stroke]), packets: takeRaw()))
            emit(.drawing(nil))
            return
        }
        if let identity, let last = points.last {
            emit(.drawing(InkPage(identity: identity, strokes: [
                InkStroke(startMilliseconds: start, endMilliseconds: last.timestampMilliseconds,
                          color: color, points: points)
            ])))
        }
    }

    func hoverData(_ sender: PenController, _ dot: Dot) {}

    func penMessage(_ sender: PenController, _ msg: PenMessage) {
        if case let .OFFLINE_DATA_SEND_SUCCESS(data) = msg {
            emit(.stored(NeoInk.pages(data), packets: takeRaw()))
        } else {
            emit(.message(msg))
        }
    }

    private func takeRaw() -> Data {
        defer { raw = Data() }
        return raw
    }

    private func emit(_ event: NeoEvent) {
        if Thread.isMainThread { onEvent?(event) }
        else { DispatchQueue.main.async { [weak self] in self?.onEvent?(event) } }
    }
}
