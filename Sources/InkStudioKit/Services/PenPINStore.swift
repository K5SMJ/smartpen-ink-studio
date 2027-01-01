import Foundation

/// Which PIN may be sent without asking. Wrong tries can reset the pen, so the factory
/// PIN is only tried on an untouched try counter and never twice for the same pen.
public enum AutoPIN: Equatable {
    case saved(String), factory, ask

    public static let factoryPIN = "0000"

    public static func choose(savedPIN: String?, retry: UInt8, reset: UInt8, factoryTried: Bool) -> AutoPIN {
        guard Int(reset) - Int(retry) > 1 else { return .ask }
        if let savedPIN { return .saved(savedPIN) }
        return retry == 0 && !factoryTried ? .factory : .ask
    }
}

/// Remembered pen PINs in a file only this user account can read. Not the Keychain:
/// without a Developer ID it asks for the login password again after every update.
public struct PenPINStore {
    private let file: URL

    public init(file: URL = AppFolders.support.appendingPathComponent("pen-pins.json")) {
        self.file = file
    }

    public func hasPIN(for pen: String) throws -> Bool {
        try pin(for: pen) != nil
    }

    public func pin(for pen: String) throws -> String? {
        try load()[pen.lowercased()]
    }

    public func save(_ pin: String, for pen: String) throws {
        var pins = try load()
        pins[pen.lowercased()] = pin
        try write(pins)
    }

    public func remove(for pen: String) throws {
        var pins = try load()
        if pins.removeValue(forKey: pen.lowercased()) != nil { try write(pins) }
    }

    /// Adds PINs from the research app's file that are not saved yet.
    /// That file is left as it is.
    @discardableResult
    public func importPINs(from file: URL) throws -> Int {
        guard FileManager.default.fileExists(atPath: file.path) else { return 0 }
        let pins = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        var added = 0
        for (pen, pin) in pins where try !hasPIN(for: pen) {
            try save(pin, for: pen)
            added += 1
        }
        return added
    }

    private func load() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }

    /// Replaces the file in one step, so it is never partly written or readable by others.
    private func write(_ pins: [String: String]) throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appendingPathComponent(".pen-pins-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: try JSONEncoder().encode(pins),
                                             attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, file.path) == 0
        else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path]) }
    }
}
