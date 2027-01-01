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

    /// `nil` draws each stroke in its recorded color.
    public func color(for notebook: NotebookIdentity) -> UInt32? {
        (defaults.object(forKey: colorKey(notebook)) as? Int).map { UInt32(truncatingIfNeeded: $0) }
    }

    public func setColor(_ color: UInt32?, for notebook: NotebookIdentity) {
        if let color { defaults.set(Int(color), forKey: colorKey(notebook)) }
        else { defaults.removeObject(forKey: colorKey(notebook)) }
    }

    /// Books without their own paper start from the earlier shared "Printed lines" and "Clean page" choices.
    public func paper(for notebook: NotebookIdentity) -> PaperSettings {
        if let data = defaults.data(forKey: paperKey(notebook)),
           let paper = try? JSONDecoder().decode(PaperSettings.self, from: data) { return paper }
        var paper = PaperSettings()
        if defaults.object(forKey: "neoLegacyShowPaperBackground") as? Bool == false { paper.background = .plain }
        if defaults.bool(forKey: "neoLegacyCleanPage") {
            paper.binding = .none
            paper.background = .plain
        }
        return paper
    }

    public func setPaper(_ paper: PaperSettings, for notebook: NotebookIdentity) {
        defaults.set(try? JSONEncoder().encode(paper), forKey: paperKey(notebook))
    }

    private func paperKey(_ notebook: NotebookIdentity) -> String {
        "inkStudioNotebookPaper.\(notebook.key)"
    }

    private func colorKey(_ notebook: NotebookIdentity) -> String {
        "inkStudioNotebookInkColor.\(notebook.key)"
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
