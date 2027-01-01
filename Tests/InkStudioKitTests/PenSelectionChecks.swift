import Foundation
#if SWIFT_PACKAGE
@testable import InkStudioKit
#endif

// Simulated pens: selection, switching and reconnection rules without any hardware.
enum PenSelectionChecks {
    struct Failure: Error { let line: UInt }
    static func expect(_ condition: Bool, line: UInt = #line) throws {
        if !condition { throw Failure(line: line) }
    }

    static let f110 = PenRecord(id: "aa-bb-cc-dd-ee-ff", name: "NWP-F110", link: .classic)
    static let lamy = PenRecord(id: "11111111-2222-3333-4444-555555555555", name: "LAMY", link: .ble)
    static let other = PenRecord(id: "99999999-2222-3333-4444-555555555555", name: "Neosmartpen_M1", link: .ble)

    static func selection() throws {
        var roster = PenRoster()
        // A single F110 connects without asking; experimental pens are never picked unasked.
        try expect(roster.automaticChoice(roster.choices(paired: [f110], found: [])) == f110)
        try expect(roster.automaticChoice(roster.choices(paired: [], found: [lamy])) == nil)
        roster.select(lamy)
        roster.identify(lamy.id, model: "NWP-F80")
        let stored = try JSONDecoder().decode(PenRoster.self, from: JSONEncoder().encode(roster))
        let overBLE = PenRecord(id: "x", name: "NWP-F110", link: .ble)
        let list = stored.choices(paired: [f110], found: [lamy, other, overBLE])
        try expect(list.map(\.id) == [lamy.id, f110.id, other.id])
        try expect(stored.automaticChoice(list)?.model == "NWP-F80")
        // An unpaired F110 is not offered, and a forgotten pen is not reconnected.
        roster.select(f110)
        try expect(roster.choices(paired: [], found: []).map(\.id) == [lamy.id])
        roster.forget(f110.id)
        try expect(roster.lastID == nil)
    }

    static func switching() throws {
        var link = PenLink()
        try expect(link.choose(f110) == .open(f110))
        link.opening(f110)
        link.ready()
        try expect(link.choose(f110) == .none)
        try expect(link.choose(lamy) == .close)
        // The other backend's events do not end this connection.
        try expect(link.ended(.ble) == nil && link.current == f110)
        try expect(link.ended(.classic) == lamy && link.current == nil)
        // Leaving a pen on purpose never brings it back.
        try expect(link.retry(last: lamy, presenting: false) == nil)
    }

    static func reconnection() throws {
        var link = PenLink()
        // A pen that never became ready is not retried on its own.
        link.opening(lamy)
        _ = link.ended(.ble)
        try expect(link.retry(last: lamy, presenting: false) == nil)
        link.opening(lamy)
        link.ready()
        try expect(link.retry(last: lamy, presenting: false) == nil)
        _ = link.ended(.ble)
        try expect(link.retry(last: other, presenting: false) == nil)
        for _ in 0..<PenLink.retryLimit {
            try expect(link.retry(last: lamy, presenting: false) == lamy)
            link.opening(lamy)
            _ = link.ended(.ble)
        }
        try expect(link.retry(last: lamy, presenting: false) == nil)
        try expect(link.retry(last: lamy, presenting: true) == lamy)
        link.userDisconnected()
        try expect(link.retry(last: lamy, presenting: false) == nil)
        link.opening(f110)
        link.ready()
        link.userDisconnected()
        _ = link.ended(.classic)
        try expect(link.retry(last: f110, presenting: false) == nil)
    }

    static func privacy() throws {
        let log = "Connecting to aa-bb-cc-dd-ee-ff.\nRaw 1B 03 00 00 69 02.\nPen \(lamy.id)\n"
            + "Log saved to /Users/Jane Doe/Desktop/a.log.\nFirmware: 2.15, battery 77%, PIN requested: retry 1."
        let safe = DiagnosticPrivacy.redact(log)
        for secret in ["aa-bb", "1B 03", "11111111", "Jane"] { try expect(!safe.contains(secret)) }
        try expect(safe.contains("Firmware: 2.15, battery 77%, PIN requested: retry 1."))
        try expect(safe.contains("~/Desktop/a.log"))
    }
}
