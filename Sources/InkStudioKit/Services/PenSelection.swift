import Foundation

/// A pen the app can connect to. The link decides which backend drives it.
public struct PenRecord: Codable, Equatable, Identifiable {
    public enum Link: String, Codable { case classic, ble }

    /// Bluetooth address (Classic) or the Mac's identifier for the pen (BLE).
    public let id: String
    public var name: String
    public let link: Link
    /// Reported by the pen once connected.
    public var model: String?

    public init(id: String, name: String, link: Link, model: String? = nil) {
        self.id = id
        self.name = name
        self.link = link
        self.model = model
    }

    public var experimental: Bool { link == .ble }
    public var detail: String {
        link == .classic ? "F110 · Bluetooth Classic" : "Experimental · Bluetooth LE"
    }
}

/// Pens the user has selected before, and which one was last.
public struct PenRoster: Codable, Equatable {
    public private(set) var remembered: [PenRecord] = []
    public private(set) var lastID: String?

    public init() {}

    public mutating func select(_ pen: PenRecord) {
        var record = pen
        if let index = remembered.firstIndex(where: { $0.id == pen.id }) {
            record.model = pen.model ?? remembered[index].model
            remembered[index] = record
        } else {
            remembered.append(record)
        }
        lastID = pen.id
    }

    public mutating func identify(_ id: String, model: String) {
        guard !model.isEmpty, let index = remembered.firstIndex(where: { $0.id == id }) else { return }
        remembered[index].model = model
    }

    public mutating func forget(_ id: String) {
        remembered.removeAll { $0.id == id }
        if lastID == id { lastID = nil }
    }

    /// The selector's list: paired F110s, remembered pens and pens found by searching, last used first.
    public func choices(paired: [PenRecord], found: [PenRecord]) -> [PenRecord] {
        var list: [PenRecord] = []
        func add(_ pen: PenRecord) {
            guard !list.contains(where: { $0.id == pen.id }) else { return }
            var pen = pen
            pen.model = pen.model ?? remembered.first { $0.id == pen.id }?.model
            list.append(pen)
        }
        paired.forEach(add)
        // An F110 is only usable while macOS still has it paired.
        remembered.filter { $0.link == .ble }.forEach(add)
        // The F110 is driven over Classic, never by the experimental backend.
        found.filter { !$0.name.localizedCaseInsensitiveContains("F110") }.forEach(add)
        if let index = list.firstIndex(where: { $0.id == lastID }) {
            list.insert(list.remove(at: index), at: 0)
        }
        return list
    }

    /// What Connect opens without asking: the last pen, or the only paired F110.
    public func automaticChoice(_ choices: [PenRecord]) -> PenRecord? {
        if let last = choices.first(where: { $0.id == lastID }) { return last }
        return choices.count == 1 && choices[0].link == .classic ? choices[0] : nil
    }
}

/// Keeps one pen connected at a time, across switching and dropped connections.
public struct PenLink {
    public enum Step: Equatable {
        case none
        case open(PenRecord)
        /// Disconnect the current pen; `ended` then returns the one to open.
        case close
    }

    /// About two minutes of retries outside presentation mode.
    public static let retryLimit = 15

    public private(set) var current: PenRecord?
    private var next: PenRecord?
    private var dropped: PenRecord?
    private var isReady = false
    private var attempts = 0

    public init() {}

    public mutating func choose(_ pen: PenRecord) -> Step {
        dropped = nil
        guard let current else { return .open(pen) }
        next = current.id == pen.id ? nil : pen
        return next == nil ? .none : .close
    }

    public mutating func opening(_ pen: PenRecord) {
        current = pen
        isReady = false
    }

    public mutating func ready() {
        isReady = true
        dropped = nil
        attempts = 0
    }

    public mutating func userDisconnected() {
        next = nil
        dropped = nil
        isReady = false
    }

    /// A backend reports its connection gone. Returns the pen to switch to, if any.
    public mutating func ended(_ link: PenRecord.Link) -> PenRecord? {
        guard let pen = current, pen.link == link else { return nil }
        // A ready pen that goes away unasked is worth reconnecting.
        if isReady, next == nil {
            dropped = pen
            attempts = 0
        }
        current = nil
        isReady = false
        defer { next = nil }
        return next
    }

    /// The pen to reconnect now: a dropped one, or the last one while presenting. Never any other.
    public mutating func retry(last: PenRecord?, presenting: Bool) -> PenRecord? {
        guard current == nil else { return nil }
        if presenting { return dropped ?? last }
        guard let dropped, dropped.id == last?.id, attempts < Self.retryLimit else { return nil }
        attempts += 1
        return dropped
    }
}
