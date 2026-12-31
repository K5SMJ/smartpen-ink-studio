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

/// Remembered pen PINs in a file only the macOS account can read. Not Keychain, because
/// Keychain prompts again for every rebuild of an ad-hoc signed app.
public struct PenPINStore {
    private let file: URL

    public init(file: URL? = nil) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NeoLegacyKit/pen-pins.json")
    }

    public func pin(for pen: String) throws -> String? {
        try read()[pen.lowercased()]
    }

    public func save(_ pin: String, for pen: String) throws {
        var pins = try read()
        pins[pen.lowercased()] = pin
        try write(pins)
    }

    public func remove(for pen: String) throws {
        var pins = try read()
        if pins.removeValue(forKey: pen.lowercased()) != nil { try write(pins) }
    }

    private func read() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }

    private func write(_ pins: [String: String]) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Restricted from creation, then moved into place.
        let temporary = file.appendingPathExtension("tmp")
        try? manager.removeItem(at: temporary)
        guard manager.createFile(atPath: temporary.path, contents: try JSONEncoder().encode(pins),
                                 attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, file.path) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
