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
    /// Directs ⌘A and Esc to the page rather than the page list.
    let focus: () -> Void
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
                layer.focus()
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

/// Swatches for the book, applied to the selected strokes of this page.
struct InkColorControls: View {
    @ObservedObject var model: HandwritingModel
    let page: InkPage
    @Binding var selecting: Bool
    @Binding var selection: Set<String>

    var body: some View {
        let notebook = page.identity.notebook
        let palette = model.palettes[notebook] ?? InkColors.defaultPalette
        Text("Colour")
        HStack(spacing: 6) {
            ForEach(palette.indices, id: \.self) { index in
                swatch(palette[index], index: index, notebook: notebook)
            }
        }
        HStack {
            Toggle("Select ink", isOn: $selecting)
                .toggleStyle(.button)
                .help("Click a stroke, double-click a word or drag a box. Shift-click selects a range, ⌘-click adds or removes.")
            Button("Original") { model.setColor(nil, for: selection, page: page.identity) }
                .disabled(selection.isEmpty)
                .help("Return the selected ink to its recorded colour")
        }
        if selecting {
            HStack {
                Button("Select All") { selection = Set(page.strokes.map(\.contentKey)) }
                Button("Clear") { selection = [] }.disabled(selection.isEmpty)
            }
            .controlSize(.small)
        }
        Text(selection.isEmpty
             ? "Select ink, then click a colour. Double-click a colour to change it."
             : "\(selection.count) stroke(s) selected")
            .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func swatch(_ color: UInt32, index: Int, notebook: NotebookIdentity) -> some View {
        let edit = {
            let keys = selection, identity = page.identity
            SwatchEditor.shared.edit(color) { chosen in
                model.setSwatch(chosen, at: index, notebook: notebook)
                model.setColor(chosen, for: keys, page: identity)
            }
        }
        return Button {
            // The first click of a double-click applies; the second opens the colour wheel.
            if NSApp.currentEvent?.clickCount == 2 { edit() }
            else { model.setColor(color, for: selection, page: page.identity) }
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
