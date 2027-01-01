import CryptoKit
import Darwin
import Foundation

public struct ArchiveRecord: Codable, Sendable {
    public let sha256: String
    public let source: String
    public let byteCount: Int
    public let importedAt: Date
    public let pages: [PageIdentity]
    public let containerSHA256: String?
}

/// Serial access only. Raw content is committed before decoding; failures never discard it.
public final class InkArchive {
    public let root: URL
    private let encoder: JSONEncoder
    private let manager = FileManager.default

    public init(root: URL) throws {
        self.root = root
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for directory in ["raw", "records", "pages", "live"] {
            try manager.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        try checkFormat()
    }

    /// See docs/archive-format.md. Archives written before the marker existed are version 1.
    public static let formatVersion = 1

    private struct Format: Codable {
        let format: String
        let version: Int
    }

    private func checkFormat() throws {
        let url = root.appendingPathComponent("format.json")
        guard manager.fileExists(atPath: url.path) else {
            let marker = Format(format: "smartpen-ink-studio-archive", version: Self.formatVersion)
            return try commit(encoder.encode(marker), to: url, immutable: false)
        }
        let marker = try JSONDecoder().decode(Format.self, from: Data(contentsOf: url))
        guard marker.version <= Self.formatVersion else {
            throw LegacyError.invalidData("This archive needs a newer version of SmartPen Ink Studio")
        }
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    public func importPen(_ data: Data, source: String, expected: PageIdentity? = nil, container: Data? = nil) throws -> InkPage {
        let hash = Self.digest(data)
        if let container { try preserveRaw(container) }
        try commit(data, to: root.appendingPathComponent("raw/\(hash).bin"), immutable: true)
        let page = try PenFileDecoder.decode(data, expected: expected)
        try merge(page)
        let record = ArchiveRecord(sha256: hash, source: source, byteCount: data.count, importedAt: Date(),
                                   pages: [page.identity], containerSHA256: container.map(Self.digest))
        let recordID = Self.digest(Data((hash + source).utf8))
        try commit(encoder.encode(record), to: root.appendingPathComponent("records/\(recordID).json"), immutable: false)
        return page
    }

    public func preserveRaw(_ data: Data) throws {
        try commit(data, to: root.appendingPathComponent("raw/\(Self.digest(data)).bin"), immutable: true)
    }

    public func importLive(_ page: InkPage, packets: Data) throws {
        let hash = Self.digest(packets)
        try commit(packets, to: root.appendingPathComponent("live/\(hash).bin"), immutable: true)
        try merge(page)
    }

    public func pages() throws -> [InkPage] {
        try manager.contentsOfDirectory(at: root.appendingPathComponent("pages"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .map { try JSONDecoder().decode(InkPage.self, from: Data(contentsOf: $0)) }
            .sorted { $0.identity < $1.identity }
    }

    public func compareTransports() throws -> [String] {
        let records = try manager.contentsOfDirectory(at: root.appendingPathComponent("records"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .map { try JSONDecoder().decode(ArchiveRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.importedAt > $1.importedAt }
        var usb: [PageIdentity: ArchiveRecord] = [:]
        var classic: [PageIdentity: ArchiveRecord] = [:]
        for record in records {
            for identity in record.pages {
                if record.source.hasPrefix("USB"), usb[identity] == nil { usb[identity] = record }
                if record.source.hasPrefix("Classic:"), classic[identity] == nil { classic[identity] = record }
            }
        }
        return try usb.keys.sorted().map { identity in
            guard let left = usb[identity], let right = classic[identity] else {
                return "\(identity.key): waiting for Classic counterpart"
            }
            let a = try PenFileDecoder.decode(Data(contentsOf: root.appendingPathComponent("raw/\(left.sha256).bin")))
            let b = try PenFileDecoder.decode(Data(contentsOf: root.appendingPathComponent("raw/\(right.sha256).bin")))
            return "\(identity.key): \(a == b ? "USB/Classic decoded records identical" : "USB/Classic snapshots differ — compare recording times and content")"
        }
    }

    private func merge(_ incoming: InkPage) throws {
        let url = root.appendingPathComponent("pages/\(incoming.identity.key).json")
        var page = InkPage(identity: incoming.identity, strokes: [])
        if manager.fileExists(atPath: url.path) {
            let old = try JSONDecoder().decode(InkPage.self, from: Data(contentsOf: url))
            guard old.identity == incoming.identity else { throw LegacyError.invalidData("Archive identity mismatch") }
            page.strokes = old.strokes
        }
        // Live and offline can disagree only in the final point's interpreted timestamp.
        func key(_ stroke: InkStroke) -> String {
            var canonical = Data()
            for point in stroke.points {
                canonical.append(contentsOf: [UInt8(point.x & 255), UInt8(point.x >> 8),
                                               UInt8(point.y & 255), UInt8(point.y >> 8),
                                               point.fractionX, point.fractionY, point.pressure, point.deltaMilliseconds])
            }
            return "\(stroke.startMilliseconds)-\(stroke.endMilliseconds)-\(stroke.color)-\(Self.digest(canonical))"
        }
        var oldIndices: [String: [Int]] = [:]
        for (index, stroke) in page.strokes.enumerated() { oldIndices[key(stroke), default: []].append(index) }
        var occurrences: [String: Int] = [:]
        for stroke in incoming.strokes {
            let identifier = key(stroke)
            let occurrence = occurrences[identifier, default: 0]
            occurrences[identifier] = occurrence + 1
            if let indices = oldIndices[identifier], occurrence < indices.count {
                page.strokes[indices[occurrence]] = stroke
            } else {
                page.strokes.append(stroke)
            }
        }
        // Maximum multiplicity across snapshots, not a set: identical strokes within one file survive.
        page.strokes = page.strokes.enumerated().sorted {
            if $0.element.startMilliseconds != $1.element.startMilliseconds {
                return $0.element.startMilliseconds < $1.element.startMilliseconds
            }
            return $0.offset < $1.offset
        }.map(\.element)
        try commit(encoder.encode(page), to: url, immutable: false)
    }

    private func commit(_ data: Data, to url: URL, immutable: Bool) throws {
        if immutable, manager.fileExists(atPath: url.path) {
            guard try Data(contentsOf: url) == data else { throw LegacyError.invalidData("Archived binary integrity mismatch") }
            return
        }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).partial")
        do {
            try data.write(to: temp, options: .withoutOverwriting)
            let handle = try FileHandle(forWritingTo: temp)
            do { try handle.synchronize(); try handle.close() }
            catch { try? handle.close(); throw error }
            guard try Data(contentsOf: temp) == data else { throw LegacyError.invalidData("Archive verification failed") }
            guard rename(temp.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let descriptor = open(url.deletingLastPathComponent().path, O_RDONLY)
            guard descriptor >= 0 else { throw POSIXError(.EIO) }
            let result = fsync(descriptor)
            close(descriptor)
            guard result == 0 else { throw POSIXError(.EIO) }
        } catch {
            if manager.fileExists(atPath: temp.path) { try manager.removeItem(at: temp) }
            throw error
        }
    }
}
