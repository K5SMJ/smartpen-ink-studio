import AppKit
import InkStudioKit
import SwiftUI

extension HandwritingModel {
    func paper(for notebook: NotebookIdentity) -> PaperSettings {
        notebookPaper[notebook] ?? lineStylePreferences?.paper(for: notebook) ?? PaperSettings()
    }

    func setPaper(_ paper: PaperSettings, for notebook: NotebookIdentity) {
        lineStylePreferences?.setPaper(paper, for: notebook)
        notebookPaper[notebook] = paper
    }

    func paperBinding(for notebook: NotebookIdentity) -> BookBinding {
        switch paper(for: notebook).binding {
        case .spiral: return .spiral
        case .sewn: return .sewn
        case .automatic, .none: return BookBinding(notebook: notebook)
        }
    }

    private static let trimmedArtwork = NSCache<NSString, NSImage>()

    /// Artwork on a slightly smaller sheet is cut at the right and bottom, not squeezed away from the ink.
    private static func trimmed(_ artwork: NSImage, named name: String,
                                from full: PaperGeometry, to sheet: PaperGeometry) -> NSImage {
        guard full.widthPoints > sheet.widthPoints || full.heightPoints > sheet.heightPoints else { return artwork }
        let key = "\(name) \(sheet.widthPoints) \(sheet.heightPoints)" as NSString
        if let image = trimmedArtwork.object(forKey: key) { return image }
        let size = NSSize(width: sheet.widthPoints, height: sheet.heightPoints)
        let image = NSImage(size: size, flipped: true) { _ in
            artwork.draw(in: NSRect(x: 0, y: 0, width: full.widthPoints, height: full.heightPoints),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
        trimmedArtwork.setObject(image, forKey: key)
        return image
    }

    /// A page's sheet with the notebook's chosen size applied.
    func definition(for identity: PageIdentity) -> PaperPageDefinition {
        let known = paperDefinitions[identity]
        return PaperPageDefinition(
            page: identity.page, geometry: paper(for: identity.notebook).geometry(verified: known?.geometry),
            backgroundFileName: known?.backgroundFileName)
    }

    /// Every sheet of a notebook: its known pages and any others written on.
    func definitions(in notebook: NotebookIdentity) -> [UInt32: PaperPageDefinition] {
        var numbers = Set(paperDefinitions.keys.filter { $0.notebook == notebook }.map(\.page))
        numbers.formUnion(pages.filter { $0.identity.notebook == notebook }.map(\.identity.page))
        if let selected = selectedPage, selected.notebook == notebook { numbers.insert(selected.page) }
        return Dictionary(uniqueKeysWithValues: numbers.map { number in
            (number, definition(for: PageIdentity(section: notebook.section, owner: notebook.owner,
                                                  note: notebook.note, page: number)))
        })
    }

    /// The artwork or ruled pattern behind a page's ink, upright; nil for plain paper.
    func background(for identity: PageIdentity) -> NSImage? {
        background(for: identity, as: nil)
    }

    /// As above, showing `choice` in place of the notebook's background when given.
    func background(for identity: PageIdentity, as choice: PaperBackground?) -> NSImage? {
        let chosen = choice ?? paper(for: identity.notebook).background
        let geometry = definition(for: identity).geometry
        switch chosen {
        case .plain: return nil
        case .printed:
            // Artwork drawn for one size would be distorted on another.
            guard let known = paperDefinitions[identity],
                  abs(known.geometry.widthPoints - geometry.widthPoints) < 2,
                  abs(known.geometry.heightPoints - geometry.heightPoints) < 2 else { return nil }
            return known.backgroundFileName.flatMap { name in
                    paperBackgrounds[name].map { Self.trimmed($0, named: name, from: known.geometry, to: geometry) }
                }
                ?? PrintedPaper.image(notebook: identity.notebook.key, page: identity.page,
                                      width: geometry.widthPoints, height: geometry.heightPoints)
        case .lined, .grid, .dotted:
            return PaperPattern.image(chosen, width: geometry.widthPoints, height: geometry.heightPoints)
        }
    }
}

/// Ruled backgrounds drawn by the app. They are decoration only, not Ncode.
enum PaperPattern {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(_ background: PaperBackground, width: Double, height: Double) -> NSImage {
        let key = "\(background.rawValue) \(width) \(height)" as NSString
        if let image = cache.object(forKey: key) { return image }
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { rect in
            draw(background, in: rect.size, scale: rect.width / width)
            return true
        }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func draw(_ background: PaperBackground, in size: NSSize, scale: Double) {
        let pitch = (background == .lined ? 7.0 : 5) * 72 / 25.4 * scale
        let columns = Array(stride(from: pitch, to: size.width, by: pitch))
        let rows = Array(stride(from: pitch, to: size.height, by: pitch))
        NSColor(srgbRed: 0.62, green: 0.70, blue: 0.80, alpha: 1).set()
        if background == .dotted {
            let dot = 1.3 * scale
            for x in columns {
                for y in rows {
                    NSBezierPath(ovalIn: NSRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)).fill()
                }
            }
            return
        }
        let lines = NSBezierPath()
        lines.lineWidth = 0.6 * scale
        for y in rows {
            lines.move(to: NSPoint(x: 0, y: y))
            lines.line(to: NSPoint(x: size.width, y: y))
        }
        if background == .grid {
            for x in columns {
                lines.move(to: NSPoint(x: x, y: 0))
                lines.line(to: NSPoint(x: x, y: size.height))
            }
        }
        lines.stroke()
    }
}

extension PaperBackground {
    var title: String { self == .printed ? "Printed layout" : rawValue.capitalized }
}

extension PaperBinding {
    var title: String { rawValue.capitalized }
}

extension PageTurn {
    var title: String {
        switch self {
        case .portrait: return "Portrait"
        case .topLeft: return "Landscape, top left"
        case .topRight: return "Landscape, top right"
        }
    }
}

/// The inspector's paper choices for one notebook.
struct PaperControls: View {
    @ObservedObject var model: HandwritingModel
    let notebook: NotebookIdentity
    @AppStorage("neoLegacyPaperBackgroundOpacity") private var opacity = 1.0
    private static let printables = URL(string: "https://neolab.net/en/customer/ncode-pdf")!

    private func setting<Value>(_ key: WritableKeyPath<PaperSettings, Value>) -> Binding<Value> {
        Binding(get: { model.paper(for: notebook)[keyPath: key] }, set: {
            var paper = model.paper(for: notebook)
            paper[keyPath: key] = $0
            model.setPaper(paper, for: notebook)
        })
    }

    var body: some View {
        let paper = model.paper(for: notebook)
        let verified = model.selectedPage.flatMap { $0.notebook == notebook ? model.paperDefinitions[$0]?.geometry : nil }
        let ownSize = PaperSize.own(notebook: notebook, verified: verified)
        let ownBinding: PaperBinding = BookBinding(notebook: notebook) == .spiral ? .spiral : .sewn
        // US Letter and College Note 1 are one sheet: the notebook's own name stands for both.
        let isOwn = { (size: PaperSize) in
            size == .automatic || size.millimetres.map { $0 == ownSize?.millimetres ?? (0, 0) } == true
        }
        // The notebook's own size and binding are stored as "automatic", which keeps its measured sheet.
        Picker("Size", selection: Binding(
            get: { isOwn(paper.size) ? ownSize ?? .automatic : paper.size },
            set: { setting(\.size).wrappedValue = $0 == ownSize ? .automatic : $0 })) {
            if ownSize == nil, let verified {
                Text(String(format: "%.0f × %.0f mm", verified.widthPoints * 25.4 / 72,
                            verified.heightPoints * 25.4 / 72)).tag(PaperSize.automatic)
            }
            ForEach(PaperSize.allCases.filter { $0 == ownSize || !isOwn($0) }, id: \.self) { Text($0.title).tag($0) }
        }
        if paper.size == .custom {
            HStack {
                TextField("Width", value: setting(\.customWidthMM), format: .number).accessibilityLabel("Width in mm")
                Text("×")
                TextField("Height", value: setting(\.customHeightMM), format: .number).accessibilityLabel("Height in mm")
                Text("mm")
            }
        }
        Picker("Background", selection: setting(\.background)) {
            ForEach(PaperBackground.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if paper.background != .plain {
            Text("Opacity \(opacity * 100, specifier: "%.0f")%")
            Slider(value: $opacity, in: 0...1, step: 0.05).accessibilityLabel("Paper background opacity")
        }
        Picker("Binding", selection: Binding(
            get: { paper.binding == .automatic ? ownBinding : paper.binding },
            set: { setting(\.binding).wrappedValue = $0 == ownBinding ? .automatic : $0 })) {
            ForEach(PaperBinding.allCases.filter { $0 != .automatic }, id: \.self) { Text($0.title).tag($0) }
        }
        Picker("Orientation", selection: setting(\.turn)) {
            ForEach(PageTurn.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        HStack {
            Link("Get Printable Paper", destination: Self.printables)
            InfoButton("Neo's free Ncode PDFs. Print at Actual Size (100%), not Fit to Page; "
                       + "a color laser printer is recommended, so test one page first. "
                       + "Then choose the matching size here. Ink position on paper other than "
                       + "Pocket Note and College Note 1 may be slightly offset. "
                       + "These settings are remembered for this notebook.")
        }
    }
}
