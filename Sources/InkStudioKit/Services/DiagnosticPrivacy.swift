import Foundation

/// Removes what a shared diagnostic log must not carry.
public enum DiagnosticPrivacy {
    private static let rules: [(pattern: String, replacement: String)] = [
        // Bluetooth addresses and macOS device identifiers.
        (#"\b[0-9A-Fa-f]{2}([:-][0-9A-Fa-f]{2}){5}\b"#, "<address>"),
        (#"\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\b"#, "<id>"),
        // Raw packet dumps, which can carry handwriting or pen data.
        (#"\b[0-9A-F]{2}( [0-9A-F]{2}){3,}\b"#, "<bytes>"),
        // Account names in file paths.
        (#"/Users/[^/\n]+"#, "~"),
    ]

    public static func redact(_ text: String) -> String {
        rules.reduce(text) {
            $0.replacingOccurrences(of: $1.pattern, with: $1.replacement, options: .regularExpression)
        }
    }
}
