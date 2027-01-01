import Foundation

/// Where the app keeps its files, and where it kept them under earlier names.
public enum AppFolders {
    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// The one folder for everything the app saves. Redirected only if older notebooks cannot be copied.
    public static var support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("SmartPen Ink Studio")
    public static var backups: URL { support.appendingPathComponent("Backups") }
    public static var previousSupport: URL { home.appendingPathComponent("Library/Application Support/SmartPen Ink Studio") }
    public static var previousBackups: URL { home.appendingPathComponent("SmartPen Ink Studio Backups") }
    public static var inkfolioSupport: URL { home.appendingPathComponent("Library/Application Support/Smartpen Inkfolio") }
    public static var inkfolioBackups: URL { home.appendingPathComponent("Inkfolio Backups") }
    public static var legacySupport: URL { home.appendingPathComponent("Library/Application Support/NeoLegacyKit") }
    public static var legacyBackups: URL { home.appendingPathComponent("Neo Pen Backups") }

    /// Copies a folder once and leaves the source alone. An existing destination is never
    /// touched, and a failed copy leaves no destination behind.
    @discardableResult
    public static func copyOnce(from source: URL, to destination: URL, excluding: [String] = []) throws -> Bool {
        let manager = FileManager.default
        guard manager.fileExists(atPath: source.path), !manager.fileExists(atPath: destination.path) else { return false }
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = destination.appendingPathExtension("migrating")
        try? manager.removeItem(at: partial)
        do {
            try manager.copyItem(at: source, to: partial)
            for name in excluding where manager.fileExists(atPath: partial.appendingPathComponent(name).path) {
                try manager.removeItem(at: partial.appendingPathComponent(name))
            }
            try manager.moveItem(at: partial, to: destination)
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
        return true
    }
}
