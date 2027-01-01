import CoreGraphics
import Foundation

/// Deleting ink only lists the strokes to leave out; the captured writing is never rewritten.
extension InkPage {
    public func excluding(_ keys: Set<String>) -> InkPage {
        keys.isEmpty ? self : InkPage(identity: identity, strokes: strokes.filter { !keys.contains($0.contentKey) })
    }
}

extension PageText {
    /// Leaves out words that were read from deleted ink alone.
    public func hiding(_ keys: Set<String>, of page: InkPage) -> PageText {
        guard !keys.isEmpty else { return self }
        var result = self
        result.words = words.filter { word in
            let box = word.box.insetBy(dx: -0.1, dy: -0.1)
            func inside(_ stroke: InkStroke) -> Bool {
                stroke.points.contains { box.contains(CGPoint(x: $0.coordinateX, y: $0.coordinateY)) }
            }
            var deleted = false
            for stroke in page.strokes where inside(stroke) {
                if !keys.contains(stroke.contentKey) { return true }
                deleted = true
            }
            return !deleted
        }
        return result
    }
}

extension InkArchive {
    private func deletionsURL(_ identity: PageIdentity) -> URL {
        root.appendingPathComponent("deleted/\(identity.key).json")
    }

    public func deletions(for identity: PageIdentity) throws -> Set<String> {
        let url = deletionsURL(identity)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: url)))
    }

    public func saveDeletions(_ keys: Set<String>, for identity: PageIdentity) throws {
        let url = deletionsURL(identity)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(keys.sorted()).write(to: url, options: .atomic)
    }
}
