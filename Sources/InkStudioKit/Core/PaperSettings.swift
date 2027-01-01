import Foundation

/// A sheet size. Choosing one never changes which notebook the pen reports.
public enum PaperSize: String, Codable, CaseIterable, Sendable {
    case automatic, letter, a4, a5, pocket, handy, professional, lamy, custom

    /// Earlier versions also saved US Letter under a notebook's name, "college".
    public init(from decoder: Decoder) throws {
        let saved = try decoder.singleValueContainer().decode(String.self)
        guard let size = saved == "college" ? .letter : PaperSize(rawValue: saved) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Paper size"))
        }
        self = size
    }

    /// Dimensions only, so a size never repeats or contradicts a notebook's name.
    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .letter: return "8.5 × 11 in"
        case .custom: return "Custom"
        default: return millimetres.map { String(format: "%.0f × %.0f mm", $0.width, $0.height) } ?? rawValue
        }
    }

    /// The listed size that is the notebook's own, so a menu can name it instead of "automatic".
    /// Nil when its measured sheet matches no listed size.
    public static func own(notebook: NotebookIdentity, verified: PaperGeometry?) -> PaperSize? {
        switch notebook.key {
        case "3-27-601": return .pocket
        // Neo's definition (216 × 280 mm) is a fraction larger than the sheet.
        case "3-27-617": return .letter
        default: break
        }
        let sheet = PaperSettings().geometry(verified: verified)
        return allCases.first {
            guard let size = $0.millimetres else { return false }
            return abs(size.width * 72 / 25.4 - sheet.widthPoints) < 2
                && abs(size.height * 72 / 25.4 - sheet.heightPoints) < 2
        }
    }

    /// Width and height in millimetres of the fixed sizes.
    public var millimetres: (width: Double, height: Double)? {
        switch self {
        case .automatic, .custom: return nil
        case .letter: return (215.9, 279.4)
        case .a4: return (210, 297)
        case .a5: return (148, 210)
        case .pocket: return (83, 148)
        case .handy: return (112, 185)
        case .professional: return (140, 205)
        case .lamy: return (145, 210)
        }
    }
}

public enum PaperBackground: String, Codable, CaseIterable, Sendable {
    case printed, plain, lined, grid, dotted
}

public enum PaperBinding: String, Codable, CaseIterable, Sendable {
    case automatic, spiral, sewn, none
}

/// How the notebook is turned. Only views and exports turn; recorded coordinates do not change.
public enum PageTurn: String, Codable, CaseIterable, Sendable {
    case portrait, topLeft, topRight

    /// Degrees clockwise.
    public var degrees: Double {
        switch self {
        case .portrait: return 0
        case .topLeft: return -90
        case .topRight: return 90
        }
    }

    /// The presentation hold that turns a spread the same way.
    public var hold: PresentationHold {
        switch self {
        case .portrait: return .bindingLeft
        case .topLeft: return .bindingBottom
        case .topRight: return .bindingTop
        }
    }

    public func size(_ size: CGSize) -> CGSize {
        self == .portrait ? size : CGSize(width: size.height, height: size.width)
    }

    /// Where a point of an upright page of `size` lands on the turned page.
    public func point(_ point: CGPoint, in size: CGSize) -> CGPoint {
        switch self {
        case .portrait: return point
        case .topLeft: return CGPoint(x: point.y, y: size.width - point.x)
        case .topRight: return CGPoint(x: size.height - point.y, y: point.x)
        }
    }
}

/// One notebook's paper. Size, background, binding and orientation are independent.
public struct PaperSettings: Codable, Equatable, Sendable {
    public var size = PaperSize.automatic
    public var customWidthMM = 210.0
    public var customHeightMM = 297.0
    public var background = PaperBackground.printed
    public var binding = PaperBinding.automatic
    public var turn = PageTurn.portrait

    public init() {}

    /// The sheet to draw. `verified` is the notebook's known mapping; its origin is kept for any size.
    /// Other paper borrows the origin both verified notebooks share, so ink position there is approximate.
    public func geometry(verified: PaperGeometry?) -> PaperGeometry {
        let chosen = size == .custom
            ? (width: min(1000, max(20, customWidthMM)), height: min(1000, max(20, customHeightMM)))
            : size.millimetres
        if chosen == nil, let verified {
            // College Note 1 sheets are US Letter.
            guard abs(verified.widthPoints - 612.283) < 0.01, abs(verified.heightPoints - 793.7) < 0.01
            else { return verified }
            return PaperGeometry(widthPoints: 612, heightPoints: 792,
                                 originDotX: verified.originDotX, originDotY: verified.originDotY)
        }
        let millimetres = chosen ?? PaperSize.letter.millimetres!
        return PaperGeometry(widthPoints: millimetres.width * 72 / 25.4, heightPoints: millimetres.height * 72 / 25.4,
                             originDotX: verified?.originDotX ?? 5.48369, originDotY: verified?.originDotY ?? 5.48369)
    }
}
