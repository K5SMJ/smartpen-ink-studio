import AppKit

/// Generic drawings of the printed layout of known notebooks, used when no artwork has been
/// imported: rules, holes and the envelope box. Decoration only, not Ncode.
enum PrintedPaper {
    private static let cache = NSCache<NSString, NSImage>()
    private static let rule = NSColor(white: 0.6, alpha: 1)

    /// Nil for a notebook whose layout is not known.
    static func image(notebook: String, page: UInt32, width: Double, height: Double) -> NSImage? {
        // Each layout is laid out on its own grid of this width.
        let units: Double
        switch notebook {
        case "3-27-601": units = 490
        case "3-27-617": units = 1276
        default: return nil
        }
        let right = notebook == "3-27-617" && page % 2 == 0
        let key = "\(notebook) \(right) \(width) \(height)" as NSString
        if let image = cache.object(forKey: key) { return image }
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            let transform = NSAffineTransform()
            transform.scale(by: rect.width / units)
            transform.concat()
            if notebook == "3-27-601" { pocketNote() } else { collegeNote(holesOnRight: right) }
            return true
        }
        cache.setObject(image, forKey: key)
        return image
    }

    /// A grid 12 cells wide and 43 high.
    private static func pocketNote() {
        let lines = NSBezierPath()
        for column in 0...12 {
            let x = 36.5 + Double(column) * 35
            line(lines, from: NSPoint(x: x, y: 88.5), to: NSPoint(x: x, y: 840.5))
        }
        for row in 0...43 {
            let y = 88.5 + Double(row) * 752 / 43
            line(lines, from: NSPoint(x: 36.5, y: y), to: NSPoint(x: 456.5, y: y))
        }
        stroke(lines, color: rule, width: 1)
        envelope(in: NSRect(x: 420, y: 49, width: 23, height: 14), width: 2)
    }

    /// Thirty ruled lines, a red margin and three holes.
    private static func collegeNote(holesOnRight: Bool) {
        let lines = NSBezierPath()
        for row in 0..<30 {
            let y = 207.5 + Double(row) * 1370 / 29
            line(lines, from: NSPoint(x: 65, y: y), to: NSPoint(x: 1205, y: y))
        }
        stroke(lines, color: rule, width: 1)
        let margin = NSBezierPath()
        line(margin, from: NSPoint(x: 230.5, y: 0), to: NSPoint(x: 230.5, y: 1654))
        stroke(margin, color: NSColor(srgbRed: 0.85, green: 0.25, blue: 0.22, alpha: 1), width: 1.2)
        NSColor(white: 0.91, alpha: 1).setFill()
        for y in [189.0, 826.5, 1464] {
            NSBezierPath(ovalIn: NSRect(x: (holesOnRight ? 1169 : 106) - 23.5, y: y - 23.5,
                                        width: 47, height: 47)).fill()
        }
        envelope(in: NSRect(x: 1134, y: 90, width: 39, height: 23), width: 3)
    }

    private static func envelope(in box: NSRect, width: Double) {
        let path = NSBezierPath(rect: box)
        let middle = NSPoint(x: box.midX, y: box.minY + box.height * 0.6)
        line(path, from: NSPoint(x: box.minX, y: box.minY), to: middle)
        path.line(to: NSPoint(x: box.maxX, y: box.minY))
        line(path, from: NSPoint(x: box.minX, y: box.maxY),
             to: NSPoint(x: box.minX + box.width * 0.36, y: box.minY + box.height * 0.45))
        line(path, from: NSPoint(x: box.maxX, y: box.maxY),
             to: NSPoint(x: box.maxX - box.width * 0.36, y: box.minY + box.height * 0.45))
        stroke(path, color: rule, width: width)
    }

    private static func line(_ path: NSBezierPath, from: NSPoint, to: NSPoint) {
        path.move(to: from)
        path.line(to: to)
    }

    private static func stroke(_ path: NSBezierPath, color: NSColor, width: Double) {
        color.setStroke()
        path.lineWidth = width
        path.stroke()
    }
}
