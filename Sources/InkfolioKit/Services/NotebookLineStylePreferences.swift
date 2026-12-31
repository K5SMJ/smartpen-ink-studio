import Foundation

public final class NotebookLineStylePreferences {
    private let defaults: UserDefaults
    private let legacyStyle: InkLineStyle

    public init(defaults: UserDefaults = .standard) throws {
        self.defaults = defaults
        legacyStyle = try Self.read(defaults.object(forKey: "neoLegacyInkStyle")) ?? .round
    }

    public func style(for notebook: NotebookIdentity) throws -> InkLineStyle {
        try Self.read(defaults.object(forKey: key(notebook))) ?? legacyStyle
    }

    public func setStyle(_ style: InkLineStyle, for notebook: NotebookIdentity) {
        defaults.set(style.rawValue, forKey: key(notebook))
    }

    /// Books without their own value inherit the earlier shared thickness.
    public func thickness(for notebook: NotebookIdentity) -> Double {
        defaults.object(forKey: thicknessKey(notebook)) as? Double
            ?? defaults.object(forKey: "neoLegacyInkThickness") as? Double
            ?? 2.2
    }

    public func setThickness(_ thickness: Double, for notebook: NotebookIdentity) {
        defaults.set(thickness, forKey: thicknessKey(notebook))
    }

    private func thicknessKey(_ notebook: NotebookIdentity) -> String {
        "neoLegacyNotebookInkThickness.\(notebook.key)"
    }

    private func key(_ notebook: NotebookIdentity) -> String {
        "neoLegacyNotebookInkStyle.\(notebook.key)"
    }

    private static func read(_ value: Any?) throws -> InkLineStyle? {
        guard let value else { return nil }
        guard let raw = value as? String, let style = InkLineStyle(rawValue: raw) else {
            throw LegacyError.invalidData("Unrecognized saved notebook line style")
        }
        return style
    }
}
