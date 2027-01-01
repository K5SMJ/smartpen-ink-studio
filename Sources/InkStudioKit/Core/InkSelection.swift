import CoreGraphics

/// Choosing strokes on a page. All positions are in Ncode dot units.
public enum InkSelection {
    /// The stroke passing closest to `point`, within `tolerance`.
    public static func stroke(at point: CGPoint, in page: InkPage, tolerance: Double) -> InkStroke? {
        func distance(_ stroke: InkStroke) -> Double {
            let path = stroke.points.map { CGPoint(x: $0.coordinateX, y: $0.coordinateY) }
            guard var previous = path.first else { return .infinity }
            var best = hypot(point.x - previous.x, point.y - previous.y)
            for next in path.dropFirst() {
                let dx = next.x - previous.x, dy = next.y - previous.y
                let length = dx * dx + dy * dy
                let along = length == 0 ? 0
                    : max(0, min(1, ((point.x - previous.x) * dx + (point.y - previous.y) * dy) / length))
                best = min(best, hypot(point.x - previous.x - along * dx, point.y - previous.y - along * dy))
                previous = next
            }
            return best
        }
        let nearest = page.strokes.map { ($0, distance($0)) }.min { $0.1 < $1.1 }
        return nearest.flatMap { $0.1 <= tolerance ? $0.0 : nil }
    }

    /// Strokes with at least half their points inside the hand-drawn outline.
    public static func strokes(of page: InkPage, inside lasso: [CGPoint]) -> [InkStroke] {
        guard lasso.count > 2 else { return [] }
        let path = CGMutablePath()
        path.addLines(between: lasso)
        path.closeSubpath()
        return page.strokes.filter { stroke in
            stroke.points.filter {
                path.contains(CGPoint(x: $0.coordinateX, y: $0.coordinateY), using: .evenOdd)
            }.count * 2 >= max(1, stroke.points.count)
        }
    }

    private static func bounds(_ stroke: InkStroke) -> CGRect {
        let x = stroke.points.map(\.coordinateX), y = stroke.points.map(\.coordinateY)
        let minX = x.min() ?? 0, minY = y.min() ?? 0
        return CGRect(x: minX, y: minY, width: (x.max() ?? 0) - minX, height: (y.max() ?? 0) - minY)
    }

    /// The word around `stroke`: a recognised word box when there is one, else the strokes written
    /// close enough together to read as one (gaps of about 2 mm across and 1 mm down).
    public static func group(around stroke: InkStroke, in page: InkPage, words: [CGRect] = []) -> [InkStroke] {
        let own = bounds(stroke)
        if let word = words.first(where: { $0.contains(CGPoint(x: own.midX, y: own.midY)) }) {
            return InkTextRecognizer.strokes(of: page, in: word)
        }
        var group = [stroke]
        var area = [own]
        var rest = page.strokes.filter { $0 != stroke }.map { ($0, bounds($0)) }
        var index = 0
        while index < area.count {
            let reach = area[index].insetBy(dx: -0.9, dy: -0.4)
            for near in rest where reach.minX <= near.1.maxX && near.1.minX <= reach.maxX
                && reach.minY <= near.1.maxY && near.1.minY <= reach.maxY {
                group.append(near.0)
                area.append(near.1)
            }
            rest.removeAll { group.contains($0.0) }
            index += 1
        }
        return group
    }

    /// The selection after a click or box, with the same modifiers as the page list: Shift-click selects
    /// the range in writing order from the anchor, ⌘ toggles and ⌘-Shift adds a range. A box has no
    /// anchor, so Shift adds what it covers.
    public static func selecting(_ picked: [InkStroke], in page: InkPage, selection: Set<String>,
                                 anchor: String?, extend: Bool, toggle: Bool) -> Set<String> {
        let keys = Set(picked.map(\.contentKey))
        if extend, picked.count == 1, let anchor,
           let start = page.strokes.firstIndex(where: { $0.contentKey == anchor }),
           let end = page.strokes.firstIndex(where: { $0.contentKey == picked[0].contentKey }) {
            let range = Set(page.strokes[min(start, end)...max(start, end)].map(\.contentKey))
            return toggle ? selection.union(range) : range
        }
        if extend { return selection.union(keys) }
        if toggle { return selection.symmetricDifference(keys) }
        return keys
    }
}
