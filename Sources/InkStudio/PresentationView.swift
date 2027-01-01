import AppKit
import InkStudioKit
import SwiftUI

private let screenKey = "inkStudioPresentScreen"

/// What a presentation shows. The saved copy is where each one starts.
struct PresentOptions: Equatable {
    private enum Key {
        static let layout = "inkStudioPresentLayout"
        static let hold = "inkStudioPresentHold"
        static let background = "inkStudioPresentBackground"
        static let color = "inkStudioPresentColor"
        static let shape = "inkStudioPresentShape"
        static let thickness = "inkStudioPresentThickness"
    }

    var layout: BookDisplayStyle
    /// Nil follows the notebook, as does a nil background.
    var hold: PresentationHold?
    var background: PaperBackground?
    /// ARGB, or zero for the pen's own color.
    var color: Int
    /// Nil uses the notebook's pen shape.
    var shape: InkLineStyle?
    /// Points, or zero for the notebook's thickness.
    var thickness: Double

    init(defaults: UserDefaults = .standard) {
        layout = defaults.string(forKey: Key.layout).flatMap(BookDisplayStyle.init) ?? .single
        hold = defaults.string(forKey: Key.hold).flatMap(PresentationHold.init)
        background = defaults.string(forKey: Key.background).flatMap(PaperBackground.init)
        color = defaults.integer(forKey: Key.color)
        shape = defaults.string(forKey: Key.shape).flatMap(InkLineStyle.init)
        thickness = defaults.double(forKey: Key.thickness)
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(layout.rawValue, forKey: Key.layout)
        defaults.set(hold?.rawValue, forKey: Key.hold)
        defaults.set(background?.rawValue, forKey: Key.background)
        defaults.set(color, forKey: Key.color)
        defaults.set(shape?.rawValue, forKey: Key.shape)
        defaults.set(thickness, forKey: Key.thickness)
    }
}

/// The running presentation's choices. Changing them leaves the saved starting settings alone.
final class PresentSession: ObservableObject {
    @Published var options = PresentOptions()
}

// MARK: - Setup

struct PresentButton: View {
    let pen: DiagnosticModel
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { Label("Present", systemImage: "play.rectangle") }
            .help("Presentation settings and start (⇧⌘P starts at once)")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                PresentSetup(model: pen.handwriting) {
                    showing = false
                    PresentationWindow.show(pen: pen)
                }
            }
    }
}

/// The choices offered both before presenting and on right-click.
private struct PresentPickers: View {
    @ObservedObject var model: HandwritingModel
    @Binding var options: PresentOptions

    var body: some View {
        Picker("Pages", selection: $options.layout) {
            ForEach(BookDisplayStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        Picker("Orientation", selection: $options.hold) {
            Text("As Notebook").tag(PresentationHold?.none)
            ForEach(PresentationHold.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
        Picker("Background", selection: $options.background) {
            Text("As Notebook").tag(PaperBackground?.none)
            ForEach(PaperBackground.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
        Picker("Pen Color", selection: $options.color) {
            Text("Pen's Own Color").tag(0)
            ForEach(Array(palette.enumerated()), id: \.offset) { index, argb in
                Label { Text(Self.name(argb, at: index)) } icon: { Image(nsImage: Self.swatch(argb)) }
                    .labelStyle(.titleAndIcon)
                    .tag(Int(argb))
            }
            // A color saved from another notebook's swatches.
            if options.color != 0, !palette.contains(UInt32(truncatingIfNeeded: options.color)) {
                Text("Saved Color").tag(options.color)
            }
        }
        Picker("Pen Shape", selection: $options.shape) {
            Text("As Notebook").tag(InkLineStyle?.none)
            ForEach(InkLineStyle.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
        }
        Picker("Thickness", selection: $options.thickness) {
            Text("Notebook Thickness").tag(0.0)
            Text("Fine").tag(1.2)
            Text("Medium").tag(3.0)
            Text("Bold").tag(5.0)
            Text("Extra Bold").tag(8.0)
        }
    }

    private var palette: [UInt32] {
        model.selectedPage.flatMap { model.palettes[$0.notebook] } ?? InkColors.defaultPalette
    }

    private static func name(_ argb: UInt32, at index: Int) -> String {
        let names = ["Black", "Red", "Blue", "Green", "Orange", "Purple", "Brown", "Gray", "Navy", "Sky",
                     "Pink", "Lime", "Yellow", "Violet", "Teal", "Silver", "Olive", "Maroon"]
        guard names.indices.contains(index), InkColors.defaultPalette.indices.contains(index),
              InkColors.defaultPalette[index] == argb else { return "Custom Color \(index + 1)" }
        return names[index]
    }

    private static func swatch(_ argb: UInt32) -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            NSColor(srgbRed: Double((argb >> 16) & 255) / 255, green: Double((argb >> 8) & 255) / 255,
                    blue: Double(argb & 255) / 255, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

struct PresentSetup: View {
    let model: HandwritingModel
    let start: () -> Void
    @State private var options = PresentOptions()
    @AppStorage(screenKey) private var screen = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Presentation Settings").font(.headline)
            PresentPickers(model: model, options: $options)
            if NSScreen.screens.count > 1 {
                Picker("Screen", selection: Binding(
                    get: { PresentationWindow.screen(named: screen)?.localizedName ?? "" }, set: { screen = $0 })) {
                    ForEach(NSScreen.screens.map(\.localizedName), id: \.self) { Text($0).tag($0) }
                }
            }
            Text("Saved as your starting settings. Right-click while presenting to change them for "
                 + "that session only. Press Esc to finish.")
                .font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Start Presentation", action: start).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onChange(of: options) { $0.save() }
    }
}

// MARK: - Window

/// A second view of the open notebook, full screen on the chosen display.
final class PresentationWindow: NSWindow, NSWindowDelegate {
    private static var current: PresentationWindow?
    private var model: HandwritingModel?
    private let session = PresentSession()
    private var awake: NSObjectProtocol?

    /// The remembered screen, or else an external display when there is one.
    static func screen(named name: String) -> NSScreen? {
        NSScreen.screens.first { $0.localizedName == name }
            ?? NSScreen.screens.dropFirst().first ?? NSScreen.screens.first
    }

    static func show(pen: DiagnosticModel) {
        if let current { current.makeKeyAndOrderFront(nil); return }
        guard let screen = screen(named: UserDefaults.standard.string(forKey: screenKey) ?? "") else { return }
        let window = PresentationWindow(
            contentRect: screen.visibleFrame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Presentation"
        window.model = pen.handwriting
        window.isReleasedWhenClosed = false
        window.delegate = window
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .white
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = NSHostingView(rootView: PresentationView(
            pen: pen, model: pen.handwriting, session: window.session, exit: { [weak window] in window?.leave() })
            .preferredColorScheme(.dark))
        window.setFrame(screen.visibleFrame, display: false)
        window.awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Presenting handwriting")
        current = window
        window.makeKeyAndOrderFront(nil)
        window.toggleFullScreen(nil)
    }

    private func leave() {
        if styleMask.contains(.fullScreen) { toggleFullScreen(nil) } else { close() }
    }

    override func cancelOperation(_ sender: Any?) { leave() }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: leave()
        case 123: model?.turnPage(-1, spread: session.options.layout == .spread)
        case 124: model?.turnPage(1, spread: session.options.layout == .spread)
        default: super.keyDown(with: event)
        }
    }

    func windowDidExitFullScreen(_ notification: Notification) { close() }

    func windowWillClose(_ notification: Notification) {
        model?.live.style = InkStyle()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        contentView = nil
        Self.current = nil
    }
}

extension HandwritingModel {
    /// The previous or next page, or spread, of the open notebook.
    func turnPage(_ step: Int, spread: Bool) {
        guard let selected = selectedPage else { return }
        let numbers = Array(definitions(in: selected.notebook).keys)
        let layout = BookPageLayout(catalogPages: numbers)
        let groups = spread ? layout.spreads.map(\.pages) : layout.pages.map { [$0] }
        guard let index = groups.firstIndex(where: { $0.contains(selected.page) }),
              groups.indices.contains(index + step), let page = groups[index + step].last else { return }
        selectedPage = PageIdentity(section: selected.section, owner: selected.owner, note: selected.note, page: page)
    }
}

// MARK: - Presentation

struct PresentationView: View {
    @ObservedObject var pen: DiagnosticModel
    @ObservedObject var model: HandwritingModel
    @ObservedObject var session: PresentSession
    let exit: () -> Void
    @AppStorage("neoLegacyPaperBackgroundOpacity") private var opacity = 1.0
    @State private var finished: [InkPage] = []
    /// Strokes cleared from the display. They stay in the notebook.
    @State private var hidden: Set<String> = []
    @State private var showHint = true
    @State private var mouse = CGPoint.zero
    private let timer = Timer.publish(every: 8, on: .main, in: .common).autoconnect()

    private var style: InkStyle {
        let options = session.options
        return InkStyle(color: options.color == 0 ? nil : UInt32(truncatingIfNeeded: options.color),
                        shape: options.shape, thickness: options.thickness > 0 ? options.thickness : nil)
    }

    private var canvas: PresentationCanvas {
        PresentationCanvas(model: model, options: session.options, finished: finished, hidden: hidden,
                           opacity: opacity)
    }

    var body: some View {
        canvas
        .ignoresSafeArea()
        .overlay(status, alignment: .bottom)
        .contentShape(Rectangle())
        .contextMenu { menu }
        .onReceive(model.live.$finished) { finished = $0 }
        // Follows the pen to the page being written on.
        .onReceive(model.live.$drawing.map { $0?.identity }.removeDuplicates()) { identity in
            if let identity, model.selectedPage != identity { model.selectedPage = identity }
        }
        .onChange(of: style) { model.live.style = $0 }
        .onChange(of: pen.penHasStoredWriting) { _ in importMissed() }
        .onReceive(timer) { _ in tick() }
        .onAppear {
            model.live.style = style
            reconnect()
            importMissed()
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { showHint = false }
        }
    }

    // MARK: Controls

    @ViewBuilder
    private var menu: some View {
        PresentPickers(model: model, options: $session.options)
        Divider()
        Button("Clear Display") {
            let canvas = self.canvas
            hidden.formUnion(canvas.sheets.compactMap { $0 }.flatMap { canvas.written($0).strokes.map(\.contentKey) })
        }
        if !hidden.isEmpty {
            Button("Show Cleared Writing") { hidden = [] }
        }
        Divider()
        Button("Previous Page") { model.turnPage(-1, spread: session.options.layout == .spread) }
        Button("Next Page") { model.turnPage(1, spread: session.options.layout == .spread) }
        Divider()
        Button("Exit Presentation", action: exit)
    }

    @ViewBuilder
    private var status: some View {
        let message: String? = {
            if pen.canSubmitPIN { return "The pen needs its PIN. Press Esc to enter it." }
            if pen.offlineInProgress { return "Bringing in writing stored on the pen…" }
            if !pen.penReady { return "Pen not connected. Turn it on; reconnecting automatically." }
            return showHint ? "Right-click for options · Esc to finish" : nil
        }()
        if let message {
            Text(message)
                .font(.callout).foregroundColor(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(0.7)))
                .padding(12)
                .allowsHitTesting(false)
        }
    }

    // MARK: Pen

    private func tick() {
        reconnect()
        importMissed()
        // Puts the pointer away once it has rested.
        if NSEvent.mouseLocation == mouse { NSCursor.setHiddenUntilMouseMoves(true) }
        mouse = NSEvent.mouseLocation
    }

    private func reconnect() {
        if pen.canConnect, !pen.canSubmitPIN { pen.connect() }
    }

    /// The pen does not keep stored writing reliably across a connection, so it is saved at once.
    private func importMissed() {
        if pen.penHasStoredWriting, !pen.offlineInProgress { pen.refreshAndImportOffline() }
    }
}

/// The page or spread being presented, turned to match how the notebook is held.
struct PresentationCanvas: View {
    @ObservedObject var model: HandwritingModel
    let options: PresentOptions
    let finished: [InkPage]
    /// Strokes cleared from the display.
    let hidden: Set<String>
    let opacity: Double

    /// The pages on screen, left to right; nil holds the empty side of a spread.
    var sheets: [PageIdentity?] {
        guard let selected = model.selectedPage else { return [] }
        guard options.layout == .spread else { return [selected] }
        let numbers = Array(model.definitions(in: selected.notebook).keys)
        guard let spread = BookPageLayout(catalogPages: numbers).spread(containing: selected.page) else {
            return [selected]
        }
        return [spread.left, spread.right].map { number in
            number.map { PageIdentity(section: selected.section, owner: selected.owner, note: selected.note, page: $0) }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Same white as the paper, so the page has no visible edge.
                Color.white
                if let selected = model.selectedPage {
                    book(model.definition(for: selected).geometry, degrees: degrees(for: selected), in: proxy.size)
                } else {
                    Text("Start writing in your notebook").font(.title).foregroundColor(.gray)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func degrees(for page: PageIdentity) -> Double {
        options.hold?.degrees(page: page.page, spread: options.layout == .spread)
            ?? model.paper(for: page.notebook).turn.degrees
    }

    private func book(_ geometry: PaperGeometry, degrees: Double, in viewport: CGSize) -> some View {
        let shown = sheets
        let width = geometry.widthPoints * Double(shown.count)
        let height = geometry.heightPoints
        let turned = abs(degrees) == 90 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        let scale = max(0.01, min(viewport.width / turned.width, viewport.height / turned.height))
        return HStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, identity in
                if let identity {
                    sheet(identity, scale: scale)
                } else {
                    Color.clear.frame(width: geometry.widthPoints * scale, height: height * scale)
                }
            }
        }
        .rotationEffect(.degrees(degrees))
        .frame(width: turned.width * scale, height: turned.height * scale)
    }

    private func sheet(_ identity: PageIdentity, scale: Double) -> some View {
        let geometry = model.definition(for: identity).geometry
        return ZStack {
            Color.white
            if let background = model.background(for: identity, as: options.background) {
                Image(nsImage: background).resizable().opacity(opacity)
            }
            WrittenInk(page: written(identity), styles: model.inkStyles[identity] ?? PageInkStyle(),
                       thickness: model.notebookThickness[identity.notebook] ?? 2.2,
                       lineStyle: model.notebookLineStyles[identity.notebook] ?? .round,
                       geometry: geometry, zoom: scale)
                .equatable()
            DrawingInk(live: model.live, model: model, identity: identity, geometry: geometry, zoom: scale)
        }
        .frame(width: geometry.widthPoints * scale, height: geometry.heightPoints * scale)
        .clipped()
    }

    /// Saved strokes and those still being saved, without deleted or cleared ones.
    func written(_ identity: PageIdentity) -> InkPage {
        var strokes = model.pages.first { $0.identity == identity }?.strokes ?? []
        let arriving = finished.filter { $0.identity == identity }.flatMap(\.strokes)
        if !arriving.isEmpty {
            let saved = Set(strokes.map(\.contentKey))
            strokes += arriving.filter { !saved.contains($0.contentKey) }
        }
        let page = model.inked(InkPage(identity: identity, strokes: strokes))
        return page.excluding(hidden)
    }
}

/// Finished ink, redrawn only when it changes.
private struct WrittenInk: View, Equatable {
    let page: InkPage
    let styles: PageInkStyle
    let thickness: Double
    let lineStyle: InkLineStyle
    let geometry: PaperGeometry
    let zoom: Double

    var body: some View {
        InkPreview(page: page, timeline: InkPlaybackTimeline(page: page), elapsed: .infinity,
                   thickness: thickness, lineStyle: lineStyle, geometry: geometry, zoom: zoom, overrides: styles)
    }
}

/// The stroke under the pen.
private struct DrawingInk: View {
    @ObservedObject var live: LiveInk
    let model: HandwritingModel
    let identity: PageIdentity
    let geometry: PaperGeometry
    let zoom: Double

    var body: some View {
        if let drawing = live.drawing, drawing.identity == identity, let stroke = drawing.strokes.first {
            let styles = PageInkStyle(page: model.inkStyles[identity]?.page ?? InkStyle(),
                                      strokes: [stroke.contentKey: live.style])
            let page = drawing.colored(styles, book: model.notebookColors[identity.notebook])
            InkPreview(page: page, timeline: InkPlaybackTimeline(page: page), elapsed: .infinity,
                       thickness: model.notebookThickness[identity.notebook] ?? 2.2,
                       lineStyle: model.notebookLineStyles[identity.notebook] ?? .round,
                       geometry: geometry, zoom: zoom, overrides: styles)
        }
    }
}
