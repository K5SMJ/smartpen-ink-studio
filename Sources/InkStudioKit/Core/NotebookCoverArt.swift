import Foundation

/// Cover drawings made for this app: patterns only, with no logos or lettering.
public enum NotebookCoverArt {
    public static func svg(for notebook: NotebookIdentity) -> String? {
        switch (notebook.section, notebook.owner, notebook.note) {
        case (3, 27, 601): return document(chevrons)
        case (3, 27, 617): return document(lattice)
        default: return nil
        }
    }

    private static func document(_ body: String) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"530\" height=\"790\" viewBox=\"0 0 530 790\">"
            + "<rect width=\"530\" height=\"790\" rx=\"10\" fill=\"#fbfbfb\"/>\(body)"
            + "<rect x=\"1\" y=\"1\" width=\"528\" height=\"788\" rx=\"10\" fill=\"none\" stroke=\"#c9cdd0\" stroke-width=\"2\"/>"
            + "</svg>"
    }

    private static var chevrons: String {
        let teal = "#6fd8cc", grey = "#b4b6b9"
        var body = ""
        for row in 0..<6 {
            for column in 0..<6 {
                let x = Double(column) * 530 / 6 + 2, y = 312 + row * 57
                let middle = x + 42, right = x + 84
                let (thick, thin) = column.isMultiple(of: 2) ? (teal, grey) : (grey, teal)
                body += "<path d=\"M\(x) \(y)L\(middle) \(y + 22)L\(right) \(y)V\(y + 27)"
                    + "L\(middle) \(y + 49)L\(x) \(y + 27)Z\" fill=\"\(thick)\"/>"
                    + "<path d=\"M\(x) \(y + 35)L\(middle) \(y + 57)L\(right) \(y + 35)\" fill=\"none\" "
                    + "stroke=\"\(thin)\" stroke-width=\"4\"/>"
            }
        }
        return body
    }

    private static var lattice: String {
        // Three sets of parallel lines make the triangles; the grey panel then covers the middle.
        let side = 44.0, rise = side * 3.0.squareRoot() / 2, slant = 800 / 3.0.squareRoot()
        var lines = ""
        for row in 0...Int(800 / rise) {
            let y = Double(row) * rise
            lines += "M0 \(y)H530"
        }
        for column in -11...23 {
            let x = Double(column) * side
            lines += "M\(x) 0L\(x + slant) 800M\(x) 0L\(x - slant) 800"
        }
        var body = "<path d=\"\(lines)\" fill=\"none\" stroke=\"#e4e7e9\" stroke-width=\"2\"/>"
            + "<rect y=\"87\" width=\"530\" height=\"553\" fill=\"#a2a9ad\"/>"
        for y in [527, 550, 573, 596, 618] {
            body += "<path d=\"M0 \(y)H530\" stroke=\"#92999d\" stroke-width=\"1.5\"/>"
        }
        for y in [87, 395, 702] {
            body += "<circle cx=\"27\" cy=\"\(y)\" r=\"12\" fill=\"#6b6f72\"/>"
        }
        return body
    }
}
