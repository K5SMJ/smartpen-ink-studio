import AppKit
import InkStudioKit
import SwiftUI

/// The drawn choices for layout and orientation, from Resources/Icons. The words remain as their
/// accessibility descriptions.
private func choiceIcon(_ name: String, _ title: String) -> Image {
    let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons")
    guard let image = url.flatMap(NSImage.init(contentsOf:)), image.size.height > 0 else { return Image(systemName: "questionmark") }
    image.size = NSSize(width: image.size.width * 18 / image.size.height, height: 18)
    // Tinted like the text around it.
    image.isTemplate = true
    image.accessibilityDescription = title
    return Image(nsImage: image)
}

extension BookDisplayStyle {
    var icon: Image { choiceIcon(self == .single ? "page-single" : "page-spread", rawValue) }
}

extension PresentationHold {
    var icon: Image {
        let name: String
        switch self {
        case .bindingLeft: name = "binding-left"
        case .bindingRight: name = "binding-right"
        case .bindingTop: name = "binding-top"
        case .bindingBottom: name = "binding-bottom"
        }
        return choiceIcon(name, title)
    }
}
