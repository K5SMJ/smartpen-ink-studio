import Foundation

/// A second copy of each downloaded page, kept apart from the app's archive. A dated folder can be
/// read back with "Import backup folder…".
public enum PenBackup {
    public static var defaultRoot: URL {
        // Not Documents or Desktop, which would add a macOS permission prompt.
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Neo Pen Backups")
    }

    @discardableResult
    public static func write(_ pen: Data, page: PageIdentity, root: URL, date: Date = Date()) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let folder = root.appendingPathComponent(formatter.string(from: date))
            .appendingPathComponent("Data/\(UInt32(page.section) << 24 | page.owner)/\(page.note)/\(page.page)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Named by content, so a different download never replaces an earlier one.
        let file = folder.appendingPathComponent("\(InkArchive.digest(pen).prefix(16)).pen")
        if (try? Data(contentsOf: file)) != pen { try pen.write(to: file, options: .atomic) }
        return file
    }
}
