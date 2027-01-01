import Foundation

/// What tapping the printed envelope changes during a presentation.
public enum PaperShortcut: String, CaseIterable, Sendable {
    case off, color, thickness, shape

    public var title: String {
        switch self {
        case .off: return "Off"
        case .color: return "Cycle Pen Color"
        case .thickness: return "Cycle Pen Thickness"
        case .shape: return "Cycle Pen Shape"
        }
    }

    /// The choice after `current`, wrapping around; the first when `current` is not one of them.
    public static func next<Value: Equatable>(_ choices: [Value], after current: Value?) -> Value? {
        guard let current, let index = choices.firstIndex(of: current) else { return choices.first }
        return choices[(index + 1) % choices.count]
    }
}

/// The envelope box of the notebooks whose definitions are verified. It is not a pen button: a tap
/// arrives as a very short stroke and is told apart by position, size and duration.
public enum EnvelopeTap {
    /// About 1.2 mm, since taps tend to land on the lower edge of the icon.
    private static let margin = 0.5
    private static let travel = 0.5
    private static let milliseconds: UInt64 = 600

    /// In pen dot units, from the rectangles in Neo's notebook definitions, given there in points.
    private static func box(_ page: PageIdentity) -> CGRect? {
        let points: CGRect
        switch (page.section, page.owner, page.note) {
        case (3, 27, 601): points = CGRect(x: 235.817, y: 58.6463, width: 20.0657, height: 9.34821)
        case (3, 27, 617): points = CGRect(x: 580.16, y: 79.0597, width: 20.6984, height: 12.5714)
        default: return nil
        }
        let dots = 1 / PaperGeometry.pointsPerDot
        return points.applying(CGAffineTransform(scaleX: dots, y: dots))
    }

    /// The page without its envelope taps, including ones already saved as ink.
    public static func removing(from page: InkPage) -> InkPage {
        InkPage(identity: page.identity, strokes: page.strokes.filter {
            !matches(InkPage(identity: page.identity, strokes: [$0]))
        })
    }

    /// Whether a stroke is a tap on the envelope, or may still turn out to be one while being written.
    public static func matches(_ page: InkPage) -> Bool {
        guard let box = box(page.identity)?.insetBy(dx: -margin, dy: -margin), page.strokes.count == 1,
              let stroke = page.strokes.first, !stroke.points.isEmpty,
              stroke.endMilliseconds >= stroke.startMilliseconds,
              stroke.endMilliseconds - stroke.startMilliseconds < milliseconds else { return false }
        let x = stroke.points.map { Double($0.x) + Double($0.fractionX) / 100 }
        let y = stroke.points.map { Double($0.y) + Double($0.fractionY) / 100 }
        let (left, right, top, bottom) = (x.min()!, x.max()!, y.min()!, y.max()!)
        return left >= box.minX && right <= box.maxX && top >= box.minY && bottom <= box.maxY &&
            right - left < travel && bottom - top < travel
    }
}
