import Foundation

/// Colour choices for a notebook's ink. They are kept beside the archive; recorded strokes never change.
public enum InkColors {
    /// ARGB: black, blue, red, green, orange, purple, brown, grey.
    public static let defaultPalette: [UInt32] = [
        0xFF000000, 0xFF1565C0, 0xFFC62828, 0xFF2E7D32, 0xFFEF6C00, 0xFF6A1B9A, 0xFF6D4C41, 0xFF757575,
    ]
}

extension InkStroke {
    /// Identifies a stroke by content, so a choice survives strokes being imported around it.
    public var contentKey: String {
        "\(startMilliseconds) \(endMilliseconds) \(points.count) \(points.first?.x ?? 0) \(points.first?.y ?? 0)"
    }
}

extension InkPage {
    /// The page as it should be drawn, with chosen colours in place of recorded ones.
    public func colored(_ colors: [String: UInt32]) -> InkPage {
        guard !colors.isEmpty else { return self }
        return InkPage(identity: identity, strokes: strokes.map { stroke in
            guard let color = colors[stroke.contentKey] else { return stroke }
            return InkStroke(startMilliseconds: stroke.startMilliseconds, endMilliseconds: stroke.endMilliseconds,
                             color: color, points: stroke.points)
        })
    }
}

extension InkArchive {
    private func pageColorsURL(_ identity: PageIdentity) -> URL {
        root.appendingPathComponent("colors/\(identity.key).json")
    }

    private func paletteURL(_ notebook: NotebookIdentity) -> URL {
        root.appendingPathComponent("colors/palette-\(notebook.key).json")
    }

    private func decodeIfPresent<T: Decodable>(_ type: T.Type, at url: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func encode<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    public func colors(for identity: PageIdentity) throws -> [String: UInt32] {
        try decodeIfPresent([String: UInt32].self, at: pageColorsURL(identity)) ?? [:]
    }

    public func saveColors(_ colors: [String: UInt32], for identity: PageIdentity) throws {
        try encode(colors, to: pageColorsURL(identity))
    }

    public func palette(for notebook: NotebookIdentity) throws -> [UInt32] {
        let saved = try decodeIfPresent([UInt32].self, at: paletteURL(notebook))
        return saved?.count == InkColors.defaultPalette.count ? saved! : InkColors.defaultPalette
    }

    public func savePalette(_ palette: [UInt32], for notebook: NotebookIdentity) throws {
        try encode(palette, to: paletteURL(notebook))
    }
}
