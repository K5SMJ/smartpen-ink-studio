import Foundation

/// One portable file holding the whole handwriting archive, and the book styles kept outside it.
/// See docs/archive-format.md.
public enum NotebookBackup {
    public struct Book: Codable, Equatable {
        public let section: UInt8
        public let owner: UInt32
        public let note: UInt32
        public let style: InkStyle
        /// Absent in backups made before paper could be chosen.
        public let paper: PaperSettings?

        public init(_ notebook: NotebookIdentity, style: InkStyle, paper: PaperSettings? = nil) {
            section = notebook.section
            owner = notebook.owner
            note = notebook.note
            self.style = style
            self.paper = paper
        }

        public var notebook: NotebookIdentity { NotebookIdentity(section: section, owner: owner, note: note) }
    }

    private static let archiveName = "Handwriting"
    private static let booksName = "books.json"
    /// Kept as first received, so they are only ever added.
    private static let originals = ["raw", "live", "records"]
    private static let edits = ["text", "colors", "styles", "deleted", "sequences"]

    public static func save(archive: URL, books: [Book], to destination: URL) throws {
        let manager = FileManager.default
        let staging = temporaryFolder()
        defer { try? manager.removeItem(at: staging) }
        let content = staging.appendingPathComponent("SmartPen Ink Studio Backup")
        try manager.createDirectory(at: content, withIntermediateDirectories: true)
        try manager.copyItem(at: archive, to: content.appendingPathComponent(archiveName))
        try JSONEncoder().encode(books).write(to: content.appendingPathComponent(booksName))
        let zip = staging.appendingPathComponent("backup.zip")
        try ditto(["-c", "-k", "--keepParent", content.path, zip.path])
        // Replaces an earlier file only once the new one is complete.
        _ = try Data(contentsOf: zip, options: .mappedIfSafe)
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: zip)
        } else {
            try manager.moveItem(at: zip, to: destination)
        }
    }

    /// An unpacked backup. Everything in it has been read before anything is changed.
    public final class Opened {
        public let books: [Book]
        private let staging: URL
        private let archive: URL
        private let pages: [InkPage]

        public init(_ file: URL) throws {
            let manager = FileManager.default
            let staging = temporaryFolder()
            do {
                try ditto(["-x", "-k", file.path, staging.path])
                let content = staging.appendingPathComponent("SmartPen Ink Studio Backup")
                let archive = content.appendingPathComponent(archiveName)
                guard manager.fileExists(atPath: archive.appendingPathComponent("format.json").path) else {
                    throw LegacyError.invalidData("This is not a SmartPen Ink Studio backup")
                }
                // Refuses an archive from a newer version.
                let source = try InkArchive(root: archive)
                books = try JSONDecoder().decode(
                    [Book].self, from: Data(contentsOf: content.appendingPathComponent(booksName)))
                pages = try source.pages()
                for page in pages {
                    _ = try source.text(for: page.identity)
                    _ = try source.styles(for: page.identity)
                    _ = try source.deletions(for: page.identity)
                    _ = try source.sequence(for: page.identity)
                    _ = try source.palette(for: page.identity.notebook)
                }
                self.staging = staging
                self.archive = archive
            } catch {
                try? manager.removeItem(at: staging)
                throw error
            }
        }

        deinit { try? FileManager.default.removeItem(at: staging) }

        /// Edits that differ from the ones already in `root`.
        public func conflicts(with root: URL) throws -> [String] {
            try BackupFiles.edits(in: archive).filter { path in
                let mine = root.appendingPathComponent(path)
                guard FileManager.default.fileExists(atPath: mine.path) else { return false }
                return try !BackupFiles.same(mine, archive.appendingPathComponent(path))
            }
        }

        /// Adds the backup's writing to `target`. Edits it already has are kept unless `replacingEdits`.
        public func restore(into target: InkArchive, replacingEdits: Bool) throws {
            let manager = FileManager.default
            for path in try originals.flatMap({ try BackupFiles.files($0, in: archive) }) {
                let to = target.root.appendingPathComponent(path)
                guard !manager.fileExists(atPath: to.path) else { continue }
                try manager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: archive.appendingPathComponent(path), to: to)
            }
            for page in pages { try target.merge(page) }
            for path in try BackupFiles.edits(in: archive) {
                let to = target.root.appendingPathComponent(path)
                guard replacingEdits || !manager.fileExists(atPath: to.path) else { continue }
                try manager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(contentsOf: archive.appendingPathComponent(path)).write(to: to, options: .atomic)
            }
        }
    }

    private enum BackupFiles {
        /// Plain files only, so a link in a backup is never followed.
        static func files(_ folder: String, in archive: URL) throws -> [String] {
            let url = archive.appendingPathComponent(folder)
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey])
                .filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
                .map { "\(folder)/\($0.lastPathComponent)" }
        }

        static func edits(in archive: URL) throws -> [String] {
            try NotebookBackup.edits.flatMap { try files($0, in: archive) }.filter { $0.hasSuffix(".json") }
        }

        static func same(_ left: URL, _ right: URL) throws -> Bool {
            func value(_ url: URL) throws -> NSObject? {
                try JSONSerialization.jsonObject(with: Data(contentsOf: url), options: .fragmentsAllowed) as? NSObject
            }
            return try value(left) == value(right)
        }
    }

    private static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ink-backup-\(UUID().uuidString)")
    }

    private static func ditto(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LegacyError.invalidData("The backup file could not be read or written")
        }
    }
}
