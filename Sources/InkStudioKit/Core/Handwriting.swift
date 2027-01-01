import Foundation

public struct PageIdentity: Codable, Hashable, Comparable, Sendable {
    public let section: UInt8
    public let owner: UInt32
    public let note: UInt32
    public let page: UInt32

    public init(section: UInt8, owner: UInt32, note: UInt32, page: UInt32) {
        self.section = section
        self.owner = owner
        self.note = note
        self.page = page
    }

    public var key: String { "\(section)-\(owner)-\(note)-\(page)" }
    public var notebook: NotebookIdentity { NotebookIdentity(section: section, owner: owner, note: note) }
    public var sectionOwner: UInt32 { UInt32(section) << 24 | owner }
    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.section, lhs.owner, lhs.note, lhs.page) < (rhs.section, rhs.owner, rhs.note, rhs.page)
    }

    public static func usbPath(_ path: String) throws -> Self {
        let parts = path.replacingOccurrences(of: "\\", with: "/").split(separator: "/")
        guard let index = parts.lastIndex(of: "Data"), parts.count == index + 5,
              let combined = UInt32(parts[index + 1]), let note = UInt32(parts[index + 2]),
              let page = UInt32(parts[index + 3]),
              parts[index + 4].hasSuffix(".pen") || parts[index + 4].hasSuffix(".zip") else {
            throw LegacyError.invalidData("Unrecognized N2 page path: \(path)")
        }
        return Self(section: UInt8(combined >> 24), owner: combined & 0xFFFFFF, note: note, page: page)
    }
}

public struct NotebookIdentity: Hashable, Comparable, Sendable {
    public let section: UInt8
    public let owner: UInt32
    public let note: UInt32
    public init(section: UInt8, owner: UInt32, note: UInt32) {
        self.section = section
        self.owner = owner
        self.note = note
    }
    public var key: String { "\(section)-\(owner)-\(note)" }
    /// The user's name for the notebook, or its original one.
    public var title: String { title(in: .standard) }

    public func title(in defaults: UserDefaults) -> String {
        defaults.string(forKey: nameKey) ?? originalTitle
    }

    /// A blank name, or the original one, removes the user's name.
    public func rename(_ name: String, in defaults: UserDefaults = .standard) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == originalTitle { defaults.removeObject(forKey: nameKey) }
        else { defaults.set(name, forKey: nameKey) }
    }

    private var nameKey: String { "inkStudioNotebookName.\(key)" }

    private var originalTitle: String {
        switch (section, owner, note) {
        case (3, 27, 601): return "Pocket Note"
        case (3, 27, 617): return "College Note 1"
        default: return "Notebook \(note)"
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.section, lhs.owner, lhs.note) < (rhs.section, rhs.owner, rhs.note)
    }
}

public struct InkPoint: Codable, Hashable, Sendable {
    public let x: UInt16
    public let y: UInt16
    public let fractionX: UInt8
    public let fractionY: UInt8
    public let pressure: UInt8
    public let deltaMilliseconds: UInt8
    public let timestampMilliseconds: UInt64
    public let cumulativeTimestampMilliseconds: UInt64
    public var coordinateX: Double { Double(x) + Double(fractionX) / 100 }
    public var coordinateY: Double { Double(y) + Double(fractionY) / 100 }

    public init(x: UInt16, y: UInt16, fractionX: UInt8, fractionY: UInt8, pressure: UInt8, deltaMilliseconds: UInt8,
                timestampMilliseconds: UInt64, cumulativeTimestampMilliseconds: UInt64) {
        self.x = x
        self.y = y
        self.fractionX = fractionX
        self.fractionY = fractionY
        self.pressure = pressure
        self.deltaMilliseconds = deltaMilliseconds
        self.timestampMilliseconds = timestampMilliseconds
        self.cumulativeTimestampMilliseconds = cumulativeTimestampMilliseconds
    }
}

public struct InkStroke: Codable, Hashable, Sendable {
    public let startMilliseconds: UInt64
    public let endMilliseconds: UInt64
    public let color: UInt32
    public let points: [InkPoint]

    public init(startMilliseconds: UInt64, endMilliseconds: UInt64, color: UInt32, points: [InkPoint]) {
        self.startMilliseconds = startMilliseconds
        self.endMilliseconds = endMilliseconds
        self.color = color
        self.points = points
    }
}

public struct InkPage: Codable, Equatable, Sendable {
    public let identity: PageIdentity
    public var strokes: [InkStroke]

    public init(identity: PageIdentity, strokes: [InkStroke]) {
        self.identity = identity
        self.strokes = strokes
    }
}

public struct InkPlaybackStroke: Sendable {
    public let stroke: InkStroke
    public let startSeconds: Double
    public let endSeconds: Double

    public func timeSeconds(for point: InkPoint) -> Double {
        let offset = point.timestampMilliseconds >= stroke.startMilliseconds
            ? Double(point.timestampMilliseconds - stroke.startMilliseconds)
            : -Double(stroke.startMilliseconds - point.timestampMilliseconds)
        return startSeconds + offset / 1000
    }
}

/// Caps pen-up gaps without altering pen-down timing or the original records.
public struct InkPlaybackTimeline: Sendable {
    public let strokes: [InkPlaybackStroke]
    public let durationSeconds: Double
    public let originalDurationSeconds: Double
    private static let omittedGapMilliseconds: UInt64 = 500

    private init(strokes: [InkPlaybackStroke], durationSeconds: Double, originalDurationSeconds: Double) {
        self.strokes = strokes
        self.durationSeconds = durationSeconds
        self.originalDurationSeconds = originalDurationSeconds
    }

    /// The same timing with only the strokes that pass.
    public func keeping(_ include: (InkStroke) -> Bool) -> Self {
        Self(strokes: strokes.filter { include($0.stroke) }, durationSeconds: durationSeconds,
             originalDurationSeconds: originalDurationSeconds)
    }
    public init(page: InkPage, maximumGapMilliseconds: UInt64? = nil, omitted: [InkStroke] = []) {
        let ordered = page.strokes.enumerated().sorted {
            if $0.element.startMilliseconds != $1.element.startMilliseconds {
                return $0.element.startMilliseconds < $1.element.startMilliseconds
            }
            return $0.offset < $1.offset
        }.map(\.element)
        guard let first = ordered.first else {
            strokes = []
            durationSeconds = 0
            originalDurationSeconds = 0
            return
        }
        let origin = first.startMilliseconds
        var previousEnd = origin
        var removed: UInt64 = 0
        var entries: [InkPlaybackStroke] = []
        let skipped = omitted.map(\.startMilliseconds).sorted()
        var nextSkipped = skipped.firstIndex { $0 >= origin } ?? skipped.count
        for stroke in ordered {
            // A pause holding writing that was left out is kept short, whatever the pause setting.
            var left = false
            while nextSkipped < skipped.count, skipped[nextSkipped] < stroke.startMilliseconds {
                left = true
                nextSkipped += 1
            }
            let limit = left ? min(maximumGapMilliseconds ?? Self.omittedGapMilliseconds,
                                   Self.omittedGapMilliseconds) : maximumGapMilliseconds
            if let limit, stroke.startMilliseconds > previousEnd {
                let gap = stroke.startMilliseconds - previousEnd
                if gap > limit { removed += gap - limit }
            }
            let start = Double(stroke.startMilliseconds - origin - removed) / 1000
            let length = stroke.endMilliseconds >= stroke.startMilliseconds
                ? Double(stroke.endMilliseconds - stroke.startMilliseconds) / 1000
                : -Double(stroke.startMilliseconds - stroke.endMilliseconds) / 1000
            entries.append(InkPlaybackStroke(stroke: stroke, startSeconds: start, endSeconds: start + length))
            previousEnd = max(previousEnd, stroke.endMilliseconds)
        }
        strokes = entries
        durationSeconds = entries.map(\.endSeconds).max() ?? 0
        originalDurationSeconds = Double(previousEnd - origin) / 1000
    }
}

struct BinaryReader {
    let bytes: [UInt8]
    init(_ data: Data) { bytes = Array(data) }
    func number(_ offset: Int, _ count: Int) throws -> UInt64 {
        guard offset >= 0, count > 0, count <= 8, offset <= bytes.count - count else {
            throw LegacyError.invalidData("Truncated binary data at byte \(offset)")
        }
        return (0..<count).reduce(0) { $0 | UInt64(bytes[offset + $1]) << (8 * $1) }
    }
}

public enum PenFileDecoder {
    public static func decode(_ data: Data, expected: PageIdentity? = nil) throws -> InkPage {
        guard data.count >= 64 else { throw LegacyError.invalidData("Missing 64-byte V1 page trailer") }
        let reader = BinaryReader(data)
        let footer = data.count - 64
        guard Array(reader.bytes[footer..<(footer + 4)]) == Array("1.01".utf8) else {
            throw LegacyError.invalidData("Unsupported pen file version")
        }
        let combined = UInt32(try reader.number(footer + 6, 4))
        let identity = PageIdentity(section: UInt8(combined >> 24), owner: combined & 0xFFFFFF,
                                    note: UInt32(try reader.number(footer + 10, 4)),
                                    page: UInt32(try reader.number(footer + 14, 4)))
        guard expected == nil || expected == identity else {
            throw LegacyError.invalidData("Page trailer does not match the source path")
        }
        guard try reader.number(footer + 26, 4) == footer else {
            throw LegacyError.invalidData("Page body size does not match trailer")
        }
        let count = Int(try reader.number(footer + 22, 4))
        var offset = 0
        var strokes: [InkStroke] = []
        while offset < footer {
            guard footer - offset >= 28, reader.bytes[offset] == 0x4C, reader.bytes[offset + 1] == 0x4E else {
                throw LegacyError.invalidData("Missing LN stroke header at byte \(offset)")
            }
            let start = try reader.number(offset + 2, 8)
            let penUp = try reader.number(offset + 10, 8)
            let dots = Int(try reader.number(offset + 18, 4))
            let color = UInt32(try reader.number(offset + 23, 4))
            let checksum = reader.bytes[offset + 27]
            offset += 28
            guard dots > 0, dots <= (footer - offset) / 8 else {
                throw LegacyError.invalidData("Incomplete point data")
            }
            let pointBytes = reader.bytes[offset..<(offset + dots * 8)]
            guard pointBytes.reduce(UInt8(0), &+) == checksum else {
                throw LegacyError.invalidData("Stroke checksum mismatch at byte \(offset)")
            }
            // A clock sync during a stroke can put pen-up before pen-down; the point deltas stay valid.
            let elapsed = (0..<dots).reduce(UInt64(0)) { $0 + UInt64(reader.bytes[offset + $1 * 8]) }
            let end = penUp >= start ? penUp : start + elapsed
            var timestamp = start
            var points: [InkPoint] = []
            for index in 0..<dots {
                let at = offset + index * 8
                let delta = reader.bytes[at]
                let sum = timestamp.addingReportingOverflow(UInt64(delta))
                guard !sum.overflow else { throw LegacyError.invalidData("Point timestamp overflow") }
                timestamp = sum.partialValue
                // Retain every delta; the SDK uses the pen-up time for the final point.
                let pointTime = index == dots - 1 && dots > 1 ? end : timestamp
                points.append(InkPoint(x: UInt16(try reader.number(at + 1, 2)),
                                       y: UInt16(try reader.number(at + 3, 2)),
                                       fractionX: reader.bytes[at + 5], fractionY: reader.bytes[at + 6],
                                       pressure: reader.bytes[at + 7], deltaMilliseconds: delta,
                                       timestampMilliseconds: pointTime, cumulativeTimestampMilliseconds: timestamp))
            }
            strokes.append(InkStroke(startMilliseconds: start, endMilliseconds: end, color: color, points: points))
            offset += dots * 8
        }
        guard strokes.count == count else { throw LegacyError.invalidData("Stroke count does not match trailer") }
        return InkPage(identity: identity, strokes: strokes)
    }
}

/// Keeps live packet timing separate from callback arrival time.
public struct LiveInkDecoder {
    private var identity: PageIdentity?
    private var start: UInt64?
    private var timestamp: UInt64 = 0
    private var color: UInt32 = 0
    private var points: [InkPoint] = []
    public init() {}

    /// The stroke still being written, so it can be shown before the pen lifts. It is not yet saved.
    public var current: InkPage? {
        guard let start, let identity, !points.isEmpty else { return nil }
        return InkPage(identity: identity, strokes: [
            InkStroke(startMilliseconds: start, endMilliseconds: timestamp, color: color, points: points)
        ])
    }

    public mutating func receive(command: UInt8, payload: Data) throws -> InkPage? {
        let reader = BinaryReader(payload)
        switch command {
        case 0x15:
            let page = try ClassicPage.decode(payload)
            let next = PageIdentity(section: page.section, owner: page.owner, note: page.note, page: page.page)
            guard points.isEmpty || identity == next else {
                throw LegacyError.invalidData("Live page changed in the middle of a stroke")
            }
            identity = next
        case 0x13, 0x16:
            guard payload.count == 9 || payload.count == 13 else {
                throw LegacyError.invalidData("Invalid live pen-state packet")
            }
            let time = try reader.number(0, 8)
            let state = reader.bytes[8]
            if state == 0 {
                guard start == nil else { throw LegacyError.invalidData("Live pen-down arrived before pen-up") }
                start = time
                timestamp = time
                identity = nil
                points = []
                color = payload.count == 13 ? UInt32(try reader.number(9, 4)) : 0
            } else if state == 1 {
                guard let start else { throw LegacyError.invalidData("Live pen-up has no matching pen-down") }
                self.start = nil
                defer { points = [] }
                guard let identity, !points.isEmpty else { return nil }
                return InkPage(identity: identity, strokes: [
                    // Same clock-step rule as offline files, so both copies of a stroke still match.
                    InkStroke(startMilliseconds: start, endMilliseconds: time >= start ? time : timestamp,
                              color: color, points: points)
                ])
            } else {
                throw LegacyError.invalidData("Unknown live pen state")
            }
        case 0x11:
            guard payload.count == 8, start != nil, identity != nil else {
                throw LegacyError.invalidData("Live point is missing its pen-down or page identification")
            }
            let sum = timestamp.addingReportingOverflow(UInt64(reader.bytes[0]))
            guard !sum.overflow else { throw LegacyError.invalidData("Live timestamp overflow") }
            timestamp = sum.partialValue
            points.append(InkPoint(x: UInt16(try reader.number(1, 2)), y: UInt16(try reader.number(3, 2)),
                                   fractionX: reader.bytes[5], fractionY: reader.bytes[6], pressure: reader.bytes[7],
                                   deltaMilliseconds: reader.bytes[0], timestampMilliseconds: timestamp,
                                   cumulativeTimestampMilliseconds: timestamp))
        default: break
        }
        return nil
    }
}
