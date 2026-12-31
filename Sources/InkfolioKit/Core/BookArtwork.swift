import Foundation

public enum BookBinding: Hashable, Sendable {
    case sewn, spiral

    public init(notebook: NotebookIdentity) {
        self = notebook.section == 3 && notebook.owner == 27 && notebook.note == 617 ? .spiral : .sewn
    }
}

/// Original vector notebook framing, generated at the exact paper size so nothing is stretched.
/// All values are document points; pages themselves are drawn by the app between the two layers.
public struct BookFrame: Hashable, Sendable {
    public static let spiralRingCount = 30

    public let binding: BookBinding
    public let pageWidth: Double
    public let pageHeight: Double
    public let isSpread: Bool
    /// Binding edge of a single page: odd (right-hand) pages bind on their left.
    public let bindsLeft: Bool

    public init(binding: BookBinding, pageWidth: Double, pageHeight: Double, isSpread: Bool, bindsLeft: Bool = true) {
        self.binding = binding
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.isSpread = isSpread
        self.bindsLeft = isSpread || bindsLeft
    }

    public var margin: Double { 14 }
    public var gutter: Double { binding == .spiral ? 24 : 0 }
    public var leftPageX: Double { margin + (!isSpread && bindsLeft ? gutter : 0) }
    public var rightPageX: Double { leftPageX + pageWidth + gutter }
    public var width: Double {
        margin * 2 + pageWidth * (isSpread ? 2 : 1) + (isSpread || binding == .spiral ? gutter : 0)
    }
    public var height: Double { margin * 2 + pageHeight }

    private var bindingX: Double {
        if isSpread { return leftPageX + pageWidth + gutter / 2 }
        return bindsLeft ? leftPageX - gutter / 2 : leftPageX + pageWidth + gutter / 2
    }
    private var pageOrigins: [Double] { isSpread ? [leftPageX, rightPageX] : [leftPageX] }

    /// Cover board and stacked page edges, drawn behind the pages.
    public var coverSVG: String {
        let cover = binding == .spiral ? "#a2a9ad" : "#eef1f2"
        let trim = binding == .spiral ? "#f4f5f6" : "#6fd5cc"
        var body = rect(1, 1, width - 2, height - 2, fill: cover, radius: 7)
        body += "<rect x=\"3\" y=\"3\" width=\"\(width - 6)\" height=\"\(height - 6)\" rx=\"5\" fill=\"none\" stroke=\"\(trim)\" stroke-width=\"2\"/>"
        for (index, x) in pageOrigins.enumerated() {
            // Outer edge of each leaf stack faces away from the binding.
            let direction: Double = isSpread ? (index == 0 ? -1 : 1) : (bindsLeft ? 1 : -1)
            for leaf in stride(from: 3, through: 1, by: -1) {
                let offset = Double(leaf) * 2.2
                body += rect(x + direction * offset, margin + offset / 2, pageWidth, pageHeight,
                             fill: leaf % 2 == 0 ? "#d4d4d0" : "#f1f1ee")
            }
            body += rect(x, margin, pageWidth, pageHeight, fill: "#ffffff")
        }
        return document(body)
    }

    /// Spiral wire or sewn gutter shading, drawn over the pages.
    public var bindingSVG: String {
        binding == .spiral ? document(spiral) : document(sewnGutter)
    }

    private var sewnGutter: String {
        let shade = 22.0
        var body = "<defs><linearGradient id=\"l\"><stop offset=\"0\" stop-color=\"#000000\" stop-opacity=\"0\"/>"
            + "<stop offset=\"1\" stop-color=\"#000000\" stop-opacity=\"0.17\"/></linearGradient>"
            + "<linearGradient id=\"r\"><stop offset=\"0\" stop-color=\"#000000\" stop-opacity=\"0.17\"/>"
            + "<stop offset=\"1\" stop-color=\"#000000\" stop-opacity=\"0\"/></linearGradient></defs>"
        if isSpread || !bindsLeft { body += rect(bindingX - shade, margin, shade, pageHeight, fill: "url(#l)") }
        if bindsLeft { body += rect(bindingX, margin, shade, pageHeight, fill: "url(#r)") }
        if isSpread { body += rect(bindingX - 0.5, margin, 1, pageHeight, fill: "#8d8a83") }
        return body
    }

    private var spiral: String {
        let x = bindingX
        let reach = gutter / 2 + 8
        let inset = 20.0
        let pitch = (pageHeight - inset * 2) / Double(Self.spiralRingCount - 1)
        var body = ""
        for index in 0..<Self.spiralRingCount {
            let y = margin + inset + pitch * Double(index)
            body += "<g class=\"ring\">"
            if isSpread || !bindsLeft { body += rect(x - reach - 3, y - 6, 6, 12, fill: "#4a4f54", radius: 2) }
            if isSpread || bindsLeft { body += rect(x + reach - 3, y - 6, 6, 12, fill: "#4a4f54", radius: 2) }
            for wire in [-3.2, 3.2] {
                body += line(x - reach, y + wire, x + reach, y + wire, color: "#50575d", width: 4)
                body += line(x - reach + 2, y + wire - 0.8, x + reach - 2, y + wire - 0.8, color: "#d9dde0", width: 1.3)
            }
            body += "</g>"
        }
        return body
    }

    private func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double,
                      fill: String, radius: Double = 0) -> String {
        "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(width)\" height=\"\(height)\" rx=\"\(radius)\" fill=\"\(fill)\"/>"
    }

    private func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, color: String, width: Double) -> String {
        "<line x1=\"\(x1)\" y1=\"\(y1)\" x2=\"\(x2)\" y2=\"\(y2)\" stroke=\"\(color)\" stroke-width=\"\(width)\" stroke-linecap=\"round\"/>"
    }

    private func document(_ body: String) -> String {
        // Intrinsic size is oversampled so zoomed artwork stays crisp.
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width * 3)\" height=\"\(height * 3)\" viewBox=\"0 0 \(width) \(height)\">\(body)</svg>"
    }
}
