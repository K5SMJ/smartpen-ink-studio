import Foundation

public enum InkLineStyle: String, CaseIterable, Codable {
    case round = "Round"
    case calligraphy = "Calligraphy"
}

public enum InkRendering {
    public static func width(thickness: Double, pressure: UInt8) -> Double {
        thickness * (0.8 + Double(pressure) / 255 * 1.4) / 2.2
    }

    /// Sweeps a fixed 45-degree flat nib, retaining a narrow edge for parallel motion.
    public static func calligraphyOutline(from start: CGPoint, to end: CGPoint,
                                          startWidth: Double, endWidth: Double) -> [CGPoint] {
        let corners = (nibCorners(at: start, width: startWidth) + nibCorners(at: end, width: endWidth))
            .sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        var unique: [CGPoint] = []
        for corner in corners where unique.last?.x != corner.x || unique.last?.y != corner.y {
            unique.append(corner)
        }
        func cross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        var lower: [CGPoint] = []
        for point in unique {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 {
                lower.removeLast()
            }
            lower.append(point)
        }
        var upper: [CGPoint] = []
        for point in unique.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 {
                upper.removeLast()
            }
            upper.append(point)
        }
        return Array(lower.dropLast()) + Array(upper.dropLast())
    }

    private static func nibCorners(at center: CGPoint, width: Double) -> [CGPoint] {
        let half = width / 2 / sqrt(2)
        let edge = half * 0.12
        return [
            CGPoint(x: center.x + half - edge, y: center.y + half + edge),
            CGPoint(x: center.x + half + edge, y: center.y + half - edge),
            CGPoint(x: center.x - half + edge, y: center.y - half - edge),
            CGPoint(x: center.x - half - edge, y: center.y - half + edge),
        ]
    }
}
