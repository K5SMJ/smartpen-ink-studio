import CoreGraphics

/// Where a zoomable canvas's content sits: `offset` is its top-left corner in the viewport,
/// `scale` the screen points per content point.
public struct ViewportTransform: Equatable {
    public var scale: Double
    public var offset: CGPoint
    public static let margin = 20.0

    public init(scale: Double, offset: CGPoint = .zero) {
        self.scale = scale
        self.offset = offset
    }

    /// Changes the scale while the content under `point` stays there.
    public mutating func zoom(to next: Double, at point: CGPoint) {
        let factor = next / scale
        offset = CGPoint(x: point.x - (point.x - offset.x) * factor, y: point.y - (point.y - offset.y) * factor)
        scale = next
    }

    /// Centres content that fits and stops larger content leaving the viewport.
    /// `topAligned` keeps short content at the top, for a column of pages.
    public func clamped(content: CGSize, viewport: CGSize, topAligned: Bool = false) -> ViewportTransform {
        func axis(_ offset: Double, _ length: Double, _ room: Double, _ leading: Bool) -> Double {
            let size = length * scale
            guard size > room - 2 * Self.margin else { return leading ? Self.margin : (room - size) / 2 }
            return min(Self.margin, max(room - size - Self.margin, offset))
        }
        return ViewportTransform(scale: scale, offset: CGPoint(
            x: axis(offset.x, content.width, viewport.width, false),
            y: axis(offset.y, content.height, viewport.height, topAligned)))
    }
}
