import AppKit
import InkStudioKit
import SwiftUI

extension Color {
    init(argb: UInt32) {
        self.init(red: Double((argb >> 16) & 255) / 255, green: Double((argb >> 8) & 255) / 255,
                  blue: Double(argb & 255) / 255)
    }
}

/// The selected page's stroke selection and what can be done with it, shared by the canvas and timeline.
struct InkLayer {
    /// The strokes that can be chosen; includes deleted ones while they are being shown.
    let page: InkPage
    let words: [CGRect]
    let selection: Binding<Set<String>>
    let anchor: Binding<String?>
    /// Deleted strokes drawn faintly so that they can be restored.
    let ghosts: Set<String>
    let lasso: Bool
    let hasDeleted: Bool
    let revealed: Binding<Bool>
    let delete: () -> Void
    let restore: () -> Void
    let export: () -> Void

    /// Applies a click, box or time range with the standard modifiers.
    func choose(_ picked: [InkStroke], boxed: Bool = false) {
        let flags = NSEvent.modifierFlags
        let extend = flags.contains(.shift)
        selection.wrappedValue = InkSelection.selecting(
            picked, in: page, selection: selection.wrappedValue,
            anchor: boxed ? nil : anchor.wrappedValue, extend: extend, toggle: flags.contains(.command))
        if !extend || anchor.wrappedValue == nil {
            anchor.wrappedValue = picked.count == 1 ? picked[0].contentKey : nil
        }
    }

    /// A right-click on an unselected stroke selects it first, as elsewhere on the Mac.
    func menu(under: InkStroke?) -> [(String, (() -> Void)?)?] {
        if let under, !selection.wrappedValue.contains(under.contentKey) {
            selection.wrappedValue = [under.contentKey]
            anchor.wrappedValue = under.contentKey
        }
        let selected = selection.wrappedValue
        let live = selected.subtracting(ghosts).count, gone = selected.count - live
        var items: [(String, (() -> Void)?)?] = [
            ("Delete Ink" + (live > 0 ? " (\(live))" : ""), live > 0 ? delete : nil),
        ]
        if gone > 0 { items.append(("Restore Ink (\(gone))", restore)) }
        if hasDeleted {
            let shown = revealed.wrappedValue
            items.append((shown ? "Hide Deleted Ink" : "Show Deleted Ink", { revealed.wrappedValue = !shown }))
        }
        items.append(nil)
        if let under {
            let burst = InkBursts.split(page.strokes, pauseMilliseconds: burstPauseMilliseconds)
                .first { $0.contains { $0.contentKey == under.contentKey } } ?? []
            items.append(("Select Writing Burst", { selection.wrappedValue = Set(burst.map(\.contentKey)) }))
            items.append(("Select This and Everything Later", {
                selection.wrappedValue = Set(page.strokes
                    .filter { $0.startMilliseconds >= under.startMilliseconds }.map(\.contentKey))
            }))
        }
        items.append(("Select All", { selection.wrappedValue = Set(page.strokes.map(\.contentKey)) }))
        items.append(("Deselect", selected.isEmpty ? nil : { selection.wrappedValue = [] }))
        items.append(nil)
        items.append(("Export…", export))
        return items
    }
}

/// Pauses shorter than this keep strokes in one burst of writing.
private let burstPauseMilliseconds: UInt64 = 2000

/// Click a stroke, double-click a word or drag a box or lasso; Shift and ⌘ work as in the page list.
struct InkSelectionOverlay: View {
    let layer: InkLayer
    let geometry: PaperGeometry
    let zoom: Double
    @State private var box: CGRect?
    @State private var trail: [CGPoint] = []

    var body: some View {
        Canvas { context, _ in
            func path(_ stroke: InkStroke) -> Path {
                let points = stroke.points.map {
                    geometry.location(dotX: $0.coordinateX, dotY: $0.coordinateY, zoom: zoom)
                }
                var path = Path()
                guard let first = points.first else { return path }
                path.move(to: first)
                for point in points { path.addLine(to: point) }
                return path
            }
            func draw(_ stroke: InkStroke, _ color: Color, width: Double) {
                context.stroke(path(stroke), with: .color(color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            // One translucent layer, so that crowded strokes do not build up to a blot.
            var highlight = context
            highlight.opacity = 0.4
            highlight.drawLayer { band in
                for stroke in layer.page.strokes where layer.selection.wrappedValue.contains(stroke.contentKey) {
                    band.stroke(path(stroke), with: .color(.accentColor),
                                style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                }
            }
            for stroke in layer.page.strokes where layer.ghosts.contains(stroke.contentKey) {
                draw(stroke, .red.opacity(0.4), width: max(1, 1.5 * zoom))
            }
            let dashed = StrokeStyle(lineWidth: 1, dash: [5, 3])
            if let box { context.stroke(Path(box), with: .color(.accentColor), style: dashed) }
            if trail.count > 1 {
                var outline = Path()
                outline.addLines(trail)
                context.stroke(outline, with: .color(.accentColor), style: dashed)
            }
        }
        // Multiplied over the page, the highlight colors the paper and leaves the ink readable.
        .blendMode(.multiply)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let dragged = hypot(value.translation.width, value.translation.height) > 4
                if layer.lasso {
                    if trail.isEmpty { trail = [value.startLocation] }
                    if dragged || trail.count > 1 { trail.append(value.location) }
                    return
                }
                guard dragged else { return box = nil }
                box = CGRect(x: min(value.startLocation.x, value.location.x),
                             y: min(value.startLocation.y, value.location.y),
                             width: abs(value.translation.width), height: abs(value.translation.height))
            }
            .onEnded { value in
                if let box { select(in: box) }
                else if trail.count > 2 { select(inLasso: trail) }
                else { click(value.startLocation) }
                box = nil
                trail = []
            })
        .overlay(ContextClick { layer.menu(under: stroke(at: $0)) })
        .accessibilityLabel("Ink selection, \(layer.selection.wrappedValue.count) strokes selected")
    }

    private func select(in box: CGRect) {
        let start = geometry.dot(at: box.origin, zoom: zoom)
        let end = geometry.dot(at: CGPoint(x: box.maxX, y: box.maxY), zoom: zoom)
        let area = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
        layer.choose(InkTextRecognizer.strokes(of: layer.page, in: area), boxed: true)
    }

    private func select(inLasso trail: [CGPoint]) {
        layer.choose(InkSelection.strokes(of: layer.page, inside: trail.map { geometry.dot(at: $0, zoom: zoom) }),
                     boxed: true)
    }

    private func stroke(at location: CGPoint) -> InkStroke? {
        let point = geometry.dot(at: location, zoom: zoom)
        // Six screen points of slack at any zoom.
        let tolerance = abs(geometry.dot(at: CGPoint(x: location.x + 6, y: location.y), zoom: zoom).x - point.x)
        return InkSelection.stroke(at: CGPoint(x: point.x, y: point.y), in: layer.page, tolerance: tolerance)
    }

    private func click(_ location: CGPoint) {
        guard let stroke = stroke(at: location) else {
            if NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]) { layer.choose([]) }
            return
        }
        if NSApp.currentEvent?.clickCount == 2 {
            let group = InkSelection.group(around: stroke, in: layer.page, words: layer.words)
            let keys = Set(group.map(\.contentKey))
            if NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]) { layer.selection.wrappedValue = keys }
            else { layer.selection.wrappedValue.formUnion(keys) }
        } else {
            layer.choose([stroke])
        }
    }
}

/// A native contextual menu that knows where it was opened. Other clicks pass through.
struct ContextClick: NSViewRepresentable {
    /// Titles with actions; no action disables the item and nil is a separator.
    let menu: (CGPoint) -> [(String, (() -> Void)?)?]

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.items = menu }

    final class Catcher: NSView {
        var items: (CGPoint) -> [(String, (() -> Void)?)?] = { _ in [] }
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown
                    || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) else { return nil }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for item in items(convert(event.locationInWindow, from: nil)) {
                guard let item else { menu.addItem(.separator()); continue }
                menu.addItem(ActionItem(item.0, item.1))
            }
            return menu
        }
    }

    private final class ActionItem: NSMenuItem {
        private let run: (() -> Void)?

        init(_ title: String, _ run: (() -> Void)?) {
            self.run = run
            super.init(title: title, action: #selector(choose), keyEquivalent: "")
            target = self
            isEnabled = run != nil
        }

        required init(coder: NSCoder) { fatalError("Not used from a nib") }

        @objc private func choose() { run?() }
    }
}

/// Drives the macOS color panel for the swatch being edited.
private final class SwatchEditor: NSObject {
    static let shared = SwatchEditor()
    private var changed: ((UInt32) -> Void)?

    func edit(_ color: UInt32, changed: @escaping (UInt32) -> Void) {
        let panel = NSColorPanel.shared
        // Detached first, so setting the starting color does not count as a change.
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

/// Shape, thickness and color for the book, the page or the selected strokes.
struct InkControls: View {
    @ObservedObject var model: HandwritingModel
    let page: InkPage
    @Binding var scope: InkScope
    @Binding var selection: Set<String>
    /// False while Text takes the clicks on the page.
    let selectable: Bool
    /// Counts slider drags so that each one undoes as a single step.
    @State private var drag = 0
    @AppStorage("inkStudioLasso") private var lasso = false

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
        HStack {
            Text("Apply to")
            Spacer()
            InfoButton("Selection overrides Page, which overrides Book. To select ink, click a stroke, "
                       + "double-click a word or drag on the page. ⌘Z undoes a change.")
        }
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
            Text("Color")
            // One dark gray box: fixed black over red, then two editable rows of eight, with the same
            // gap everywhere. Measurements are in units of a 1462 x 280 drawing, so it scales with the panel.
            GeometryReader { box in
                let unit = box.size.width / 1462
                let gap = 24 * unit
                HStack(spacing: gap) {
                    VStack(spacing: gap) {
                        ForEach(palette.indices.prefix(2), id: \.self) { swatch(palette[$0], index: $0) }
                    }
                    .frame(width: 276 * unit)
                    VStack(spacing: gap) {
                        ForEach(Array(stride(from: 2, to: palette.count, by: 8)), id: \.self) { start in
                            HStack(spacing: gap) {
                                ForEach(start..<min(start + 8, palette.count), id: \.self) {
                                    swatch(palette[$0], index: $0)
                                }
                            }
                        }
                    }
                }
                .padding(gap)
                .background(Color(argb: 0xFF484848))
            }
            .aspectRatio(1462 / 280, contentMode: .fit)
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
            Text("Drag selects")
            Picker("Drag selects", selection: $lasso) {
                Text("Box").tag(false)
                Text("Lasso").tag(true)
            }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
        }
        .disabled(!selectable)
        if let caption {
            Text(caption).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String? {
        if !selectable { return "Close Text to select ink." }
        return selection.isEmpty ? nil : "\(selection.count) stroke(s) selected"
    }

    private var resetHelp: String {
        switch scope {
        case .book: return "Return the book to recorded color, round shape and 2.2 pt"
        case .page: return "Return this page, including its selections, to the book style"
        case .selection: return "Return the selected ink to the page style"
        }
    }

    private func swatch(_ color: UInt32, index: Int) -> some View {
        let locked = InkColors.lockedSwatches.contains(index)
        let edit = {
            let notebook = page.identity.notebook
            SwatchEditor.shared.edit(color) { model.setSwatch($0, at: index, notebook: notebook) }
        }
        let click = "swatch click \(page.identity.key) \(index)"
        return Button {
            // The first click of a double-click applies; the second takes that back and opens the color
            // wheel, so that editing a swatch never repaints anything by itself.
            if !locked, NSApp.currentEvent?.clickCount == 2 {
                if model.history.lastGroup?.hasPrefix(click) == true { model.undo() }
                edit()
            } else {
                model.setStyle(target, page: page.identity, group: "\(click) \(UUID())") { $0.color = color }
            }
        } label: {
            Rectangle().fill(Color(argb: color))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { if !locked { Button("Change Color…", action: edit) } }
        .help(locked ? "Fixed color. Click to apply." : "Click to apply. Double-click to change this color everywhere in the notebook.")
        .accessibilityLabel("Color swatch \(index + 1)\(locked ? ", fixed" : "")")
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
        _open = AppStorage(wrappedValue: true, "inkStudioSectionOpen.\(title)")
    }

    var body: some View {
        TonedSection(open: open) { DisclosureHeader(title: title, open: $open) } content: { content }
    }
}

/// A header band over a slightly lighter body, both shaded from the theme's darkness.
struct TonedSection<Header: View, Content: View>: View {
    let open: Bool
    var inset: CGFloat = 12
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @AppStorage(AppTheme.darknessKey) private var darkness = AppTheme.defaultDarkness

    var body: some View {
        let theme = AppTheme(darkness: darkness)
        VStack(spacing: 0) {
            header
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, inset).padding(.vertical, 6)
                .background(theme.header)
            if open {
                VStack(alignment: .leading, spacing: 10) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, inset).padding(.vertical, 8)
                    .background(theme.content)
            }
        }
    }
}

/// The twirl-down title of a collapsible section. Only the arrow and title take clicks.
struct DisclosureHeader: View {
    let title: String
    @Binding var open: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button { open.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2).frame(width: 10)
                    PanelHeader(title)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "expanded" : "collapsed")
            Spacer(minLength: 0)
        }
    }
}
