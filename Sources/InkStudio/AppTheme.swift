import SwiftUI

/// Interface shade from a 0–100 darkness setting. The paper itself is never tinted.
struct AppTheme {
    static let darknessKey = "neoLegacyThemeDarkness"
    static let defaultDarkness = 90.0

    let darkness: Double

    // Each half stays clear of mid-grey, where neither black nor white text reads well.
    var scheme: ColorScheme { darkness < 50 ? .light : .dark }
    var panel: Color { Color(white: panelWhite) }
    var canvas: Color { Color(white: panelWhite + (darkness < 50 ? -0.1 : 0.1)) }
    /// Section headers and the toolbar, a step darker than the sidebars.
    var header: Color { Color(white: panelWhite - 0.04) }
    /// The inside of an open section, a step lighter.
    var content: Color { Color(white: panelWhite + 0.025) }

    private var panelWhite: Double {
        darkness < 50 ? 0.96 - darkness / 50 * 0.2 : 0.32 - (darkness - 50) / 50 * 0.26
    }
}
