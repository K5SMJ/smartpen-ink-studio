import Foundation

/// Colour swatches offered for a notebook's ink.
public enum InkColors {
    /// ARGB: black, blue, red, green, orange, purple, brown, grey.
    public static let defaultPalette: [UInt32] = [
        0xFF000000, 0xFF1565C0, 0xFFC62828, 0xFF2E7D32, 0xFFEF6C00, 0xFF6A1B9A, 0xFF6D4C41, 0xFF757575,
    ]
}

/// How ink is drawn. A missing value is inherited from the level above: selection, page, then book.
public struct InkStyle: Codable, Equatable {
    public var color: UInt32?
    public var shape: InkLineStyle?
    public var thickness: Double?

    public init(color: UInt32? = nil, shape: InkLineStyle? = nil, thickness: Double? = nil) {
        self.color = color
        self.shape = shape
        self.thickness = thickness
    }

    public var isEmpty: Bool { color == nil && shape == nil && thickness == nil }

    public func over(_ base: InkStyle) -> InkStyle {
        InkStyle(color: color ?? base.color, shape: shape ?? base.shape, thickness: thickness ?? base.thickness)
    }
}

/// The choices made for one page. Recorded strokes never change.
public struct PageInkStyle: Codable, Equatable {
    public var page: InkStyle
    /// Keyed by `InkStroke.contentKey`.
    public var strokes: [String: InkStyle]

    public init(page: InkStyle = InkStyle(), strokes: [String: InkStyle] = [:]) {
        self.page = page
        self.strokes = strokes
    }

    public func style(for key: String) -> InkStyle { strokes[key]?.over(page) ?? page }

    public mutating func modify(strokes keys: Set<String>, _ change: (inout InkStyle) -> Void) {
        for key in keys {
            var style = strokes[key] ?? InkStyle()
            change(&style)
            strokes[key] = style.isEmpty ? nil : style
        }
    }
}

extension InkStroke {
    /// Identifies a stroke by content, so a choice survives strokes being imported around it.
    public var contentKey: String {
        "\(startMilliseconds) \(endMilliseconds) \(points.count) \(points.first?.x ?? 0) \(points.first?.y ?? 0)"
    }
}

extension InkPage {
    /// The page with chosen colours in place of recorded ones.
    public func colored(_ styles: PageInkStyle, book: UInt32? = nil) -> InkPage {
        guard book != nil || styles.page.color != nil || !styles.strokes.isEmpty else { return self }
        return InkPage(identity: identity, strokes: strokes.map { stroke in
            guard let color = styles.style(for: stroke.contentKey).color ?? book else { return stroke }
            return InkStroke(startMilliseconds: stroke.startMilliseconds, endMilliseconds: stroke.endMilliseconds,
                             color: color, points: stroke.points)
        })
    }
}

extension InkArchive {
    private func styleURL(_ identity: PageIdentity) -> URL {
        root.appendingPathComponent("styles/\(identity.key).json")
    }

    /// Colour-only files written before page styles existed.
    private func colorsURL(_ identity: PageIdentity) -> URL {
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

    public func styles(for identity: PageIdentity) throws -> PageInkStyle {
        if let styles = try decodeIfPresent(PageInkStyle.self, at: styleURL(identity)) { return styles }
        let colors = try decodeIfPresent([String: UInt32].self, at: colorsURL(identity)) ?? [:]
        return PageInkStyle(strokes: colors.mapValues { InkStyle(color: $0) })
    }

    public func saveStyles(_ styles: PageInkStyle, for identity: PageIdentity) throws {
        try encode(styles, to: styleURL(identity))
    }

    public func palette(for notebook: NotebookIdentity) throws -> [UInt32] {
        let saved = try decodeIfPresent([UInt32].self, at: paletteURL(notebook))
        return saved?.count == InkColors.defaultPalette.count ? saved! : InkColors.defaultPalette
    }

    public func savePalette(_ palette: [UInt32], for notebook: NotebookIdentity) throws {
        try encode(palette, to: paletteURL(notebook))
    }
}
