import AppKit
import InkfolioKit
import SwiftUI

extension Color {
    init(argb: UInt32) {
        self.init(red: Double((argb >> 16) & 255) / 255, green: Double((argb >> 8) & 255) / 255,
                  blue: Double(argb & 255) / 255)
    }
}

/// What the selected page needs to choose strokes.
struct InkLayer {
    let page: InkPage
    let words: [CGRect]
    let selection: Binding<Set<String>>
    let anchor: Binding<String?>
}

/// Click a stroke, double-click a word or drag a box; Shift and ⌘ work as in the page list.
struct InkSelectionOverlay: View {
    let layer: InkLayer
    let geometry: PaperGeometry
    let zoom: Double
    @State private var box: CGRect?

    var body: some View {
        Canvas { context, _ in
            for stroke in layer.page.strokes where layer.selection.wrappedValue.contains(stroke.contentKey) {
                let points = stroke.points.map {
                    geometry.location(dotX: $0.coordinateX, dotY: $0.coordinateY, zoom: zoom)
                }
                guard let first = points.first else { continue }
                var path = Path()
                path.move(to: first)
                for point in points { path.addLine(to: point) }
                context.stroke(path, with: .color(.accentColor.opacity(0.35)),
                               style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            }
            if let box {
                context.stroke(Path(box), with: .color(.accentColor), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard hypot(value.translation.width, value.translation.height) > 4 else { return box = nil }
                box = CGRect(x: min(value.startLocation.x, value.location.x),
                             y: min(value.startLocation.y, value.location.y),
                             width: abs(value.translation.width), height: abs(value.translation.height))
            }
            .onEnded { value in
                if let box { select(in: box) } else { click(value.startLocation) }
                box = nil
            })
        .accessibilityLabel("Ink selection, \(layer.selection.wrappedValue.count) strokes selected")
    }

    private func select(in box: CGRect) {
        let start = geometry.dot(at: box.origin, zoom: zoom)
        let end = geometry.dot(at: CGPoint(x: box.maxX, y: box.maxY), zoom: zoom)
        let area = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
        apply(InkTextRecognizer.strokes(of: layer.page, in: area), boxed: true)
    }

    private func click(_ location: CGPoint) {
        let point = geometry.dot(at: location, zoom: zoom)
        // Six screen points of slack at any zoom.
        let tolerance = abs(geometry.dot(at: CGPoint(x: location.x + 6, y: location.y), zoom: zoom).x - point.x)
        guard let stroke = InkSelection.stroke(at: CGPoint(x: point.x, y: point.y), in: layer.page,
                                               tolerance: tolerance) else {
            if NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]) { apply([]) }
            return
        }
        if NSApp.currentEvent?.clickCount == 2 {
            let group = InkSelection.group(around: stroke, in: layer.page, words: layer.words)
            let keys = Set(group.map(\.contentKey))
            if NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]) { layer.selection.wrappedValue = keys }
            else { layer.selection.wrappedValue.formUnion(keys) }
        } else {
            apply([stroke])
        }
    }

    private func apply(_ picked: [InkStroke], boxed: Bool = false) {
        let flags = NSEvent.modifierFlags
        let extend = flags.contains(.shift)
        layer.selection.wrappedValue = InkSelection.selecting(
            picked, in: layer.page, selection: layer.selection.wrappedValue,
            anchor: boxed ? nil : layer.anchor.wrappedValue, extend: extend, toggle: flags.contains(.command))
        if !extend || layer.anchor.wrappedValue == nil {
            layer.anchor.wrappedValue = picked.count == 1 ? picked[0].contentKey : nil
        }
    }
}

/// Drives the macOS colour panel for the swatch being edited.
private final class SwatchEditor: NSObject {
    static let shared = SwatchEditor()
    private var changed: ((UInt32) -> Void)?

    func edit(_ color: UInt32, changed: @escaping (UInt32) -> Void) {
        let panel = NSColorPanel.shared
        // Detached first, so setting the starting colour does not count as a change.
        self.changed = nil
        panel.setTarget(nil)
        panel.showsAlpha = false
        panel.mode = .wheel
        panel.color = NSColor(srgbRed: Double((color >> 16) & 255) / 255, green: Double((color >> 8) & 255) / 255,
                              blue: Double(color & 255) / 255, alpha: 1)
        self.changed = changed
        panel.setTarget(self)
        panel.setAction(#selector(pick(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func pick(_ panel: NSColorPanel) {
        guard let color = panel.color.usingColorSpace(.sRGB) else { return }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((max(0, min(1, value)) * 255).rounded()) }
        changed?(0xFF00_0000 | byte(color.redComponent) << 16 | byte(color.greenComponent) << 8
                 | byte(color.blueComponent))
    }
}

/// Which level the ink controls change.
enum InkScope: String, CaseIterable {
    case book = "Book"
    case page = "Page"
    case selection = "Selection"
}

/// Shape, thickness and colour for the book, the page or the selected strokes.
struct InkControls: View {
    @ObservedObject var model: HandwritingModel
    let page: InkPage
    @Binding var scope: InkScope
    @Binding var selection: Set<String>
    /// False while Text takes the clicks on the page.
    let selectable: Bool
    /// Counts slider drags so that each one undoes as a single step.
    @State private var drag = 0

    private var target: InkTarget {
        switch scope {
        case .book: return .book
        case .page: return .page
        case .selection: return .selection(selection)
        }
    }
    private var canStyle: Bool { scope != .selection || !selection.isEmpty }

    var body: some View {
        let notebook = page.identity.notebook
        let palette = model.palettes[notebook] ?? InkColors.defaultPalette
        let shown = model.shownStyle(target, page: page.identity)
        Text("Apply to")
        Picker("Apply to", selection: $scope) {
            ForEach(InkScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
        Group {
            Picker("Line shape", selection: Binding(get: { shown.shape }, set: { shape in
                guard let shape else { return }
                model.setStyle(target, page: page.identity) { $0.shape = shape }
            })) {
                ForEach(InkLineStyle.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
            Text(shown.thickness.map { String(format: "Thickness %.1f pt", $0) } ?? "Thickness: mixed")
            Slider(value: Binding(get: { shown.thickness ?? model.bookStyle(notebook).thickness ?? 2.2 }, set: { value in
                // Keyboard steps report no drag, so the target keeps separate changes apart.
                let group = "thickness \(drag) \(page.identity.key) \(scope.rawValue) \(selection.hashValue)"
                model.setStyle(target, page: page.identity, group: group) { $0.thickness = value }
            }), in: 0.2...8, step: 0.1, onEditingChanged: { if $0 { drag += 1 } })
                .accessibilityLabel("Ink thickness")
                .help("Maximum nib width at 100%; scales with zoom and responds to pressure.")
            Text("Colour")
            HStack(spacing: 6) {
                ForEach(palette.indices, id: \.self) { swatch(palette[$0], index: $0) }
            }
        }
        .disabled(!canStyle)
        HStack {
            Button("Select All") { selection = Set(page.strokes.map(\.contentKey)) }
                .disabled(!selectable || page.strokes.isEmpty)
            Button("Clear") { selection = [] }.disabled(selection.isEmpty)
            Button("Reset") { model.resetStyle(target, page: page.identity) }
                .disabled(!canStyle)
                .help(resetHelp)
        }
        .controlSize(.small)
        HStack {
            Button("Undo") { model.undo() }.disabled(!model.history.canUndo).help("Undo (⌘Z)")
            Button("Redo") { model.redo() }.disabled(!model.history.canRedo).help("Redo (⇧⌘Z)")
        }
        .controlSize(.small)
        Text(caption).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var caption: String {
        if !selectable { return "Turn off Text to select ink." }
        if !selection.isEmpty { return "\(selection.count) stroke(s) selected" }
        if scope == .selection { return "Click a stroke, double-click a word or drag a box on the page." }
        return "Selection overrides Page, which overrides Book."
    }

    private var resetHelp: String {
        switch scope {
        case .book: return "Return the book to recorded colour, round shape and 2.2 pt"
        case .page: return "Return this page, including its selections, to the book style"
        case .selection: return "Return the selected ink to the page style"
        }
    }

    private func swatch(_ color: UInt32, index: Int) -> some View {
        let edit = {
            let target = target, identity = page.identity, group = UUID().uuidString
            SwatchEditor.shared.edit(color) { chosen in
                model.setSwatch(chosen, at: index, target: target, page: identity, group: group)
            }
        }
        let apply = { model.setStyle(target, page: page.identity) { $0.color = color } }
        return Button {
            // The first click of a double-click applies; the second opens the colour wheel.
            if NSApp.currentEvent?.clickCount == 2 { edit() } else { apply() }
        } label: {
            RoundedRectangle(cornerRadius: 4).fill(Color(argb: color))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.4), lineWidth: 1))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Change Colour…", action: edit) }
        .accessibilityLabel("Colour swatch \(index + 1)")
    }
}

/// A collapsible part of the inspector that remembers whether it is open.
struct InspectorSection<Content: View>: View {
    let title: String
    let content: Content
    @AppStorage private var open: Bool

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        _open = AppStorage(wrappedValue: true, "inkfolioSectionOpen.\(title)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { open.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2).frame(width: 10)
                    PanelHeader(title)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "expanded" : "collapsed")
            if open { content }
        }
    }
}
