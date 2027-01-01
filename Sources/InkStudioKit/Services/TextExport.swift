import Foundation

public enum TextExport {
    /// A Word-compatible document in which each entry starts on a new page.
    public static func rtf(_ pages: [(title: String?, body: String)]) -> Data {
        func escaped(_ string: String) -> String {
            string.utf16.map { unit -> String in
                switch unit {
                case 0x5C, 0x7B, 0x7D: return "\\" + String(UnicodeScalar(UInt8(unit)))
                case 0x0A: return "\\par\n"
                case 0x20..<0x80: return String(UnicodeScalar(UInt8(unit)))
                default: return "\\u\(Int16(bitPattern: unit))?"
                }
            }.joined()
        }
        let body = pages.map { page in
            (page.title.map { "{\\b \(escaped($0))}\\par\n\\par\n" } ?? "") + escaped(page.body) + "\\par\n"
        }.joined(separator: "\\page\n")
        return Data("{\\rtf1\\ansi\\uc1{\\fonttbl{\\f0\\fswiss Helvetica;}}\\f0\\fs24\n\(body)}\n".utf8)
    }
}
