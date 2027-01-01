import Foundation
import InkStudioKit
@testable import InkStudioNeo
import NISDK3

// Simulated pen: synthetic packets in the SDK's wire format, fed through the real parser. No hardware.

struct Failure: Error { let line: UInt }
func expect(_ condition: Bool, line: UInt = #line) throws { if !condition { throw Failure(line: line) } }

func le(_ value: UInt64, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }

func frame(_ body: [UInt8]) -> [UInt8] {
    [0xC0] + body.flatMap { [0xC0, 0xC1, 0x7D].contains($0) ? [0x7D, $0 ^ 0x20] : [$0] } + [0xC1]
}
func event(_ command: UInt8, _ data: [UInt8]) -> [UInt8] { frame([command] + le(UInt64(data.count), 2) + data) }
func response(_ command: UInt8, _ data: [UInt8]) -> [UInt8] {
    frame([command, 0] + le(UInt64(data.count), 2) + data)
}

let sectionOwner: UInt64 = 3 << 24 | 27
let downTime: UInt64 = 1_700_000_000_000
let upTime = downTime + 40
let colorARGB: UInt64 = 0xFF12_80C0

func dotBytes(delta: UInt8, x: UInt16, y: UInt16) -> [UInt8] {
    [delta] + le(512, 2) + le(UInt64(x), 2) + le(UInt64(y), 2) + [25, 50, 90, 90, 0, 0]
}

func settingPacket(locked: Bool, retries: UInt8 = 0) -> [UInt8] {
    var data = [UInt8](repeating: 0, count: 64)
    data[0] = locked ? 1 : 0
    data[1] = 10
    data[2] = retries
    data.replaceSubrange(13..<15, with: le(1023, 2))
    data[20] = 77
    data[21] = 1
    return response(0x84, data)
}

func liveStroke(_ pen: PenController) {
    pen.feed(event(0x69, [1] + le(downTime, 8) + [0] + le(colorARGB, 4)))
    pen.feed(event(0x6B, [2] + le(sectionOwner, 4) + le(617, 4) + le(5, 4)))
    // Includes bytes that must be escaped on the wire.
    pen.feed(event(0x6C, [3] + dotBytes(delta: 10, x: 0xC0, y: 0x7D)))
    pen.feed(event(0x6C, [4] + dotBytes(delta: 12, x: 20, y: 30)))
    pen.feed(event(0x6A, [5] + le(upTime, 8) + [UInt8](repeating: 0, count: 10)))
}

func storedChunk() -> [UInt8] {
    var body: [UInt8] = []
    // Stroke header: page, down time, up time, tip type, color, dot count.
    for part in [le(5, 4), le(downTime, 8), le(upTime, 8), [0], le(colorARGB, 4), le(2, 2)] { body += part }
    for dot in [dotBytes(delta: 10, x: 0xC0, y: 0x7D), dotBytes(delta: 12, x: 20, y: 30)] {
        let bytes: [UInt8] = dot + [0, 0]
        let checksum = bytes.reduce(0) { $0 + Int($1) }
        body += bytes + [UInt8(truncatingIfNeeded: checksum)]
    }
    var data: [UInt8] = []
    // Chunk header: packet, not zipped, sizes, position (end), owner, note, stroke count.
    for part in [le(1, 2), [0], le(UInt64(body.count), 2), le(0, 2), [2],
                 le(sectionOwner, 4), le(617, 4), le(1, 2)] { data += part }
    return event(0x24, data + body)
}

func simulatedPen() -> (PenController, NeoStream, () -> [NeoEvent]) {
    final class Box { var events: [NeoEvent] = [] }
    let box = Box()
    let pen = PenController()
    let stream = NeoStream()
    stream.attach(pen)
    stream.onEvent = { box.events.append($0) }
    // Pen state sets the pressure range before any dot.
    pen.feed(settingPacket(locked: false))
    return (pen, stream, { box.events })
}

func strokes(_ events: [NeoEvent]) -> [(InkPage, Data)] {
    events.compactMap { if case let .stroke(page, packets) = $0 { return (page, packets) } else { return nil } }
}

func liveAndStoredCopiesMatch() throws {
    let (pen, stream, events) = simulatedPen()
    defer { withExtendedLifetime(stream) {} }
    liveStroke(pen)
    pen.feed(storedChunk())
    let live = strokes(events())
    try expect(live.count == 1 && !live[0].1.isEmpty)
    let page = live[0].0
    try expect(page.identity == PageIdentity(section: 3, owner: 27, note: 617, page: 5))
    let stroke = page.strokes[0]
    try expect(stroke.startMilliseconds == downTime && stroke.endMilliseconds == upTime)
    try expect(stroke.color == UInt32(colorARGB))
    try expect(stroke.points.count == 2)
    try expect(stroke.points[0].x == 0xC0 && stroke.points[0].y == 0x7D && stroke.points[0].fractionX == 25)
    try expect(stroke.points[0].pressure == 128)
    try expect(stroke.points[0].timestampMilliseconds == downTime + 10)
    try expect(stroke.points[1].timestampMilliseconds == upTime)
    let stored = events().compactMap { if case let .stored(pages, _) = $0 { return pages } else { return nil } }
    try expect(stored.count == 1 && stored[0] == [page])
}

func offlineRequestKeepsWriting() throws {
    let pen = PenController()
    var written: [[UInt8]] = []
    pen.onWrite = { written.append($0) }
    pen.requestOfflineData(3, 27, 617, false)
    // The SDK writes on its own queue.
    Thread.sleep(forTimeInterval: 0.2)
    // [STX, command, length, length, transfer option]; option 2 keeps the data on the pen.
    let request = written.first ?? []
    try expect(request.count > 4 && request[1] == 0x23)
    try expect(request[4] == 2)
}

func lockedPenReportsTries() throws {
    let pen = PenController()
    let stream = NeoStream()
    stream.attach(pen)
    var requests: [(UInt8, UInt8)] = []
    stream.onEvent = {
        if case let .message(.PEN_PASSWORD_REQUEST(request)) = $0 {
            requests.append((request.retryCount, request.resetCount))
        }
    }
    pen.feed(settingPacket(locked: true, retries: 3))
    try expect(requests.count == 1 && requests[0] == (3, 10))
}

let checks: [(String, () throws -> Void)] = [
    ("experimental pen: live and stored strokes match", liveAndStoredCopiesMatch),
    ("experimental pen: import keeps writing on the pen", offlineRequestKeepsWriting),
    ("experimental pen: PIN reset limit", lockedPenReportsTries),
]
var failures = 0
for (name, check) in checks {
    do { try check(); print("PASS \(name)") }
    catch { failures += 1; print("FAIL \(name): \(error)") }
}
exit(failures == 0 ? 0 : 1)
