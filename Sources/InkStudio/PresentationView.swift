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
        static let shortcut = "inkStudioPresentShortcut"
        static let shortcutColors = "inkStudioPresentShortcutColors"
        static let shortcutThicknesses = "inkStudioPresentShortcutThicknesses"
    }

    static let thicknesses: [(title: String, points: Double)] =
        [("Fine", 1.2), ("Medium", 3), ("Bold", 5), ("Extra Bold", 8)]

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
    var shortcut: PaperShortcut
    /// What the shortcut steps through, in order.
    var shortcutColors: [Int]
    var shortcutThicknesses: [Double]

    init(defaults: UserDefaults = .standard) {
        layout = defaults.string(forKey: Key.layout).flatMap(BookDisplayStyle.init) ?? .single
        hold = defaults.string(forKey: Key.hold).flatMap(PresentationHold.init)
        background = defaults.string(forKey: Key.background).flatMap(PaperBackground.init)
        color = defaults.integer(forKey: Key.color)
        shape = defaults.string(forKey: Key.shape).flatMap(InkLineStyle.init)
        thickness = defaults.double(forKey: Key.thickness)
        shortcut = defaults.string(forKey: Key.shortcut).flatMap(PaperShortcut.init) ?? .off
        shortcutColors = defaults.array(forKey: Key.shortcutColors) as? [Int]
            ?? InkColors.defaultPalette.prefix(3).map { Int($0) }
        shortcutThicknesses = defaults.array(forKey: Key.shortcutThicknesses) as? [Double] ?? [1.2, 3, 5]
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(layout.rawValue, forKey: Key.layout)
        saveHold(to: defaults)
        defaults.set(background?.rawValue, forKey: Key.background)
        defaults.set(color, forKey: Key.color)
        defaults.set(shape?.rawValue, forKey: Key.shape)
        defaults.set(thickness, forKey: Key.thickness)
        defaults.set(shortcut.rawValue, forKey: Key.shortcut)
        defaults.set(shortcutColors, forKey: Key.shortcutColors)
        defaults.set(shortcutThicknesses, forKey: Key.shortcutThicknesses)
    }

    func saveHold(to defaults: UserDefaults = .standard) {
        defaults.set(hold?.rawValue, forKey: Key.hold)
    }
}

/// The running presentation's choices. Only the orientation is remembered for the next one;
/// the other saved starting settings are left alone.
final class PresentSession: ObservableObject {
    @Published var options = PresentOptions() {
        didSet { if options.hold != oldValue.hold { options.saveHold() } }
    }
    /// Confirms what a shortcut tap just chose.
    @Published private(set) var notice: (text: String, color: UInt32?)?
    private var dismissal: DispatchWorkItem?

    /// Moves the pen to the next choice. `notebookShape` is drawn until a shape is chosen.
    func advance(palette: [UInt32], notebookShape: InkLineStyle) {
        switch options.shortcut {
        case .off: return
        case .color:
            guard let color = PaperShortcut.next(options.shortcutColors, after: options.color) else { return }
            options.color = color
            let argb = UInt32(truncatingIfNeeded: color)
            show(palette.firstIndex(of: argb).map { PresentPickers.name(argb, at: $0) } ?? "Custom Color", color: argb)
        case .thickness:
            guard let points = PaperShortcut.next(options.shortcutThicknesses, after: options.thickness),
                  let choice = PresentOptions.thicknesses.first(where: { $0.points == points }) else { return }
            options.thickness = points
            show(choice.title)
        case .shape:
            guard let shape = PaperShortcut.next(InkLineStyle.allCases, after: options.shape ?? notebookShape)
            else { return }
            options.shape = shape
            show(shape.rawValue)
        }
    }

    private func show(_ text: String, color: UInt32? = nil) {
        notice = (text, color)
        dismissal?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.notice = nil }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

// MARK: - Setup

struct PresentButton: View {
    let pen: DiagnosticModel
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Label("Present", systemImage: "play.square").labelStyle(.titleAndIcon)
        }
            .help("Presentation settings and start (⇧⌘P starts at once)")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                PresentSetup(model: pen.handwriting) {
                    showing = false
                    PresentationWindow.show(pen: pen)
                }
            }
    }
}

/// The choices offered both before presenting and from the on-screen menu.
private struct PresentPickers: View {
    @ObservedObject var model: HandwritingModel
    @Binding var options: PresentOptions
    /// Only how the page is shown, without the pen's settings.
    var viewOnly = false

    var body: some View {
        Picker("Layout", selection: $options.layout) {
            ForEach(BookDisplayStyle.allCases, id: \.self) { $0.icon.tag($0) }
        }
        // An option not yet chosen follows the notebook; its menu ticks what that currently gives.
        let notebook = model.selectedPage?.notebook
        let paper = notebook.map(model.paper(for:)) ?? PaperSettings()
        // The tick changes sides between front and back pages.
        let page = model.selectedPage?.page ?? 1
        let spread = options.layout == .spread
        Picker("Orientation", selection: Binding<PresentationHold?>(
            get: { (options.hold ?? paper.turn.hold).pictured(onPage: page, spread: spread) },
            set: { options.hold = $0?.pictured(onPage: page, spread: spread) })) {
            ForEach(PresentationHold.allCases, id: \.self) { $0.icon.tag(Optional($0)) }
        }
        Picker("Background", selection: shown(\.background, or: paper.background)) {
            ForEach(PaperBackground.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
        if !viewOnly { penPickers }
    }

    @ViewBuilder
    private var penPickers: some View {
        let notebook = model.selectedPage?.notebook
        let ownColor = Int(notebook.flatMap { model.notebookColors[$0] } ?? 0xFF00_0000)
        Picker("Pen Color", selection: Binding(
            get: { options.color == 0 ? ownColor : options.color }, set: { options.color = $0 })) {
            ForEach(Array(palette.enumerated()), id: \.offset) { index, argb in
                colorChoice(argb, Self.name(argb, at: index))
            }
            // Colors in use that are not among this notebook's swatches.
            ForEach(Set([ownColor, options.color]).subtracting(palette.map { Int($0) } + [0]).sorted(), id: \.self) {
                colorChoice(UInt32(truncatingIfNeeded: $0), "Custom Color")
            }
        }
        Picker("Pen Shape", selection: shown(\.shape, or: notebook.flatMap { model.notebookLineStyles[$0] } ?? .round)) {
            ForEach(InkLineStyle.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
        }
        let ownPoints = notebook.flatMap { model.notebookThickness[$0] } ?? 2.2
        let isPreset = PresentOptions.thicknesses.contains { $0.points == ownPoints }
        let thicknesses: [(title: String, points: Double, tag: Double)] = (
            PresentOptions.thicknesses.map { ($0.title, $0.points, $0.points) }
            + (isPreset ? [] : [(String(format: "%g pt", ownPoints), ownPoints, 0.0)])
        ).sorted { (a: (String, Double, Double), b: (String, Double, Double)) in a.1 < b.1 }
        Picker("Thickness", selection: Binding(
            get: { options.thickness == 0 && isPreset ? ownPoints : options.thickness },
            set: { options.thickness = $0 })) {
            ForEach(thicknesses, id: \.tag) { Text($0.title).tag($0.tag) }
        }
    }

    private func shown<Value>(_ key: WritableKeyPath<PresentOptions, Value?>, or own: Value?) -> Binding<Value?> {
        Binding(get: { options[keyPath: key] ?? own }, set: { options[keyPath: key] = $0 })
    }

    private func colorChoice(_ argb: UInt32, _ name: String) -> some View {
        Label { Text(name) } icon: { Image(nsImage: Self.swatch(argb)) }
            .labelStyle(.titleAndIcon)
            .tag(Int(argb))
    }

    private var palette: [UInt32] {
        model.selectedPage.flatMap { model.palettes[$0.notebook] } ?? InkColors.defaultPalette
    }

    fileprivate static func name(_ argb: UInt32, at index: Int) -> String {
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
            Picker("Envelope Icon", selection: $options.shortcut) {
                ForEach(PaperShortcut.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            shortcutChoices
            if NSScreen.screens.count > 1 {
                Picker("Screen", selection: Binding(
                    get: { PresentationWindow.screen(named: screen)?.localizedName ?? "" }, set: { screen = $0 })) {
                    ForEach(NSScreen.screens.map(\.localizedName), id: \.self) { Text($0).tag($0) }
                }
            }
            Text("Saved as your starting settings. Click while presenting to change them; only the "
                 + "orientation is remembered afterward. Press Esc to finish.")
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

    @ViewBuilder
    private var shortcutChoices: some View {
        switch options.shortcut {
        case .off: EmptyView()
        case .color:
            caption("Each envelope tap moves to the next ticked color.")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 9), spacing: 4) {
                ForEach(swatches, id: \.self) { argb in
                    let chosen = options.shortcutColors.contains(Int(argb))
                    Button { toggle(Int(argb)) } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(.sRGB, red: Double((argb >> 16) & 255) / 255,
                                        green: Double((argb >> 8) & 255) / 255, blue: Double(argb & 255) / 255))
                            .frame(width: 24, height: 24)
                            .overlay(Image(systemName: "checkmark").font(.caption.bold()).foregroundColor(.white)
                                .shadow(color: .black, radius: 1).opacity(chosen ? 1 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PresentPickers.name(argb, at: swatches.firstIndex(of: argb) ?? 0))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        case .thickness:
            caption("Each envelope tap moves to the next ticked thickness.")
            HStack {
                ForEach(PresentOptions.thicknesses, id: \.points) { choice in
                    Toggle(choice.title, isOn: Binding(
                        get: { options.shortcutThicknesses.contains(choice.points) },
                        set: { on in
                            options.shortcutThicknesses = PresentOptions.thicknesses.map(\.points).filter {
                                $0 == choice.points ? on : options.shortcutThicknesses.contains($0)
                            }
                        }))
                        .toggleStyle(.checkbox)
                }
            }
        case .shape:
            caption("Each envelope tap switches between Round and Calligraphy.")
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// The notebook's swatches, then any ticked for another notebook so they can be unticked.
    private var swatches: [UInt32] {
        let palette = model.selectedPage.flatMap { model.palettes[$0.notebook] } ?? InkColors.defaultPalette
        var seen: Set<UInt32> = []
        return (palette + options.shortcutColors.map { UInt32(truncatingIfNeeded: $0) })
            .filter { seen.insert($0).inserted }
    }

    /// Ticked colors are cycled in swatch order.
    private func toggle(_ color: Int) {
        let chosen = Set(options.shortcutColors).symmetricDifference([color])
        options.shortcutColors = swatches.map { Int($0) }.filter(chosen.contains)
    }
}

// MARK: - Window

/// A second view of the open notebook, full screen on the chosen display.
final class PresentationWindow: NSWindow, NSWindowDelegate {
    private static var current: PresentationWindow?
    private var model: HandwritingModel?
    private let session = PresentSession()
    /// Set when the window is replaying rather than presenting.
    private var clock: ReplayClock?
    private var awake: NSObjectProtocol?

    /// The remembered screen, or else an external display when there is one.
    static func screen(named name: String) -> NSScreen? {
        NSScreen.screens.first { $0.localizedName == name }
            ?? NSScreen.screens.dropFirst().first ?? NSScreen.screens.first
    }

    static func show(pen: DiagnosticModel) {
        open(model: pen.handwriting, title: "Presentation") { window in
            AnyView(PresentationView(pen: pen, model: pen.handwriting, session: window.session,
                                     exit: { [weak window] in window?.leave() }))
        }
    }

    /// Plays a page's writing full screen, laid out as a presentation would show it.
    static func replay(model: HandwritingModel, page: PageIdentity, speed: Binding<Double>,
                       timeline: @escaping (PageIdentity) -> InkPlaybackTimeline) {
        open(model: model, title: "Playback") { window in
            // As when presenting, the envelope icon's taps are not writing.
            let hidesTaps = window.session.options.shortcut != .off
            let clock = ReplayClock(model: model, page: page, speed: speed) { identity in
                let recorded = timeline(identity)
                guard hidesTaps else { return recorded }
                let page = InkPage(identity: identity, strokes: recorded.strokes.map(\.stroke))
                let kept = Set(EnvelopeTap.removing(from: page).strokes.map(\.contentKey))
                return recorded.keeping { kept.contains($0.contentKey) }
            }
            window.clock = clock
            return AnyView(ReplayView(model: model, clock: clock, session: window.session))
        }
    }

    private static func open(model: HandwritingModel, title: String, content: (PresentationWindow) -> AnyView) {
        if let current { current.makeKeyAndOrderFront(nil); return }
        guard let screen = screen(named: UserDefaults.standard.string(forKey: screenKey) ?? "") else { return }
        let window = PresentationWindow(
            contentRect: screen.visibleFrame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = title
        window.model = model
        window.isReleasedWhenClosed = false
        window.delegate = window
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .white
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = NSHostingView(rootView: content(window).preferredColorScheme(.dark))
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

    /// A plain click opens the same menu as a right-click.
    override func sendEvent(_ event: NSEvent) {
        // The title bar's own buttons lie outside the content and keep their clicks.
        if event.type == .leftMouseDown, let content = contentView,
           content.superview?.hitTest(event.locationInWindow)?.isDescendant(of: content) == true,
           let click = NSEvent.mouseEvent(
               with: .rightMouseDown, location: event.locationInWindow, modifierFlags: event.modifierFlags,
               timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
               eventNumber: event.eventNumber, clickCount: 1, pressure: 1) {
            super.sendEvent(click)
        } else {
            super.sendEvent(event)
        }
    }

    override func cancelOperation(_ sender: Any?) { leave() }

    override func keyDown(with event: NSEvent) {
        if let clock, event.keyCode != 53 {
            switch event.keyCode {
            case 49: clock.toggle()
            case 123: clock.changeSpeed(by: -1)
            case 124: clock.changeSpeed(by: 1)
            case 125, 126: if !event.isARepeat { clock.jump(forward: event.keyCode == 126, at: event.timestamp) }
            default: super.keyDown(with: event)
            }
            return
        }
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
        model?.live.envelopeTapped = nil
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
        .overlay(confirmation)
        .contentShape(Rectangle())
        .contextMenu { menu }
        .onReceive(model.live.$finished) { finished = $0 }
        .onChange(of: style) { model.live.style = $0 }
        .onChange(of: session.options.shortcut) { arm($0) }
        .onChange(of: pen.penHasStoredWriting) { _ in importMissed() }
        .onReceive(timer) { _ in tick() }
        .onAppear {
            model.live.style = style
            arm(session.options.shortcut)
            reconnect()
            importMissed()
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { showHint = false }
        }
    }

    /// Envelope taps are only intercepted while the icon has a job.
    private func arm(_ shortcut: PaperShortcut) {
        model.live.envelopeTapped = shortcut == .off ? nil : { [weak model, weak session] in
            guard let model, let session, let notebook = model.selectedPage?.notebook else { return }
            session.advance(palette: model.palettes[notebook] ?? InkColors.defaultPalette,
                            notebookShape: model.notebookLineStyles[notebook] ?? .round)
            // The very next stroke must already have the new setting.
            let options = session.options
            model.live.style = InkStyle(
                color: options.color == 0 ? nil : UInt32(truncatingIfNeeded: options.color),
                shape: options.shape, thickness: options.thickness > 0 ? options.thickness : nil)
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
        Picker("Envelope Icon", selection: $session.options.shortcut) {
            ForEach(PaperShortcut.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Button("Exit Presentation", action: exit)
    }

    @ViewBuilder
    private var status: some View {
        let message: String? = {
            if pen.canSubmitPIN { return "The pen needs its PIN. Press Esc to enter it." }
            if pen.offlineInProgress { return "Bringing in writing stored on the pen…" }
            if let tries = pen.neo.pinTriesLeft, tries > 1 { return "The pen needs its PIN. Press Esc to enter it." }
            if !pen.penReady, pen.neo.state != .ready {
                return "Pen not connected. Turn it on; reconnecting automatically."
            }
            return showHint ? "Click for options · Esc to finish" : nil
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

    @ViewBuilder
    private var confirmation: some View {
        if let notice = session.notice {
            HStack(spacing: 20) {
                if let argb = notice.color {
                    Circle()
                        .fill(Color(.sRGB, red: Double((argb >> 16) & 255) / 255,
                                    green: Double((argb >> 8) & 255) / 255, blue: Double(argb & 255) / 255))
                        .overlay(Circle().stroke(Color.white, lineWidth: 3))
                        .frame(width: 56, height: 56)
                }
                Text(notice.text)
            }
            .font(.system(size: 48, weight: .semibold)).foregroundColor(.white)
            .padding(.horizontal, 40).padding(.vertical, 24)
            .background(Capsule().fill(Color.black.opacity(0.7)))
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
        pen.reconnect(presenting: true)
    }

    /// The pen does not keep stored writing reliably across a connection, so it is saved at once.
    private func importMissed() {
        if pen.penHasStoredWriting, !pen.offlineInProgress { pen.refreshAndImportOffline() }
    }
}

// MARK: - Full-screen playback

enum PlaybackSpeed {
    static let choices = [0.5, 1, 2, 4, 10]

    /// The neighboring choice, stopping at the slowest and fastest.
    static func next(after speed: Double, by step: Int) -> Double {
        let index = choices.firstIndex(of: speed) ?? 1
        return choices[min(choices.count - 1, max(0, index + step))]
    }
}

/// The page being replayed full screen and the time reached; the window's keys and the view share it.
final class ReplayClock: ObservableObject {
    @Published private(set) var elapsed = 0.0
    @Published private(set) var page: PageIdentity
    private(set) var timeline: InkPlaybackTimeline
    private(set) var playing = true
    private let model: HandwritingModel
    private let load: (PageIdentity) -> InkPlaybackTimeline
    private var lastJump: (forward: Bool, time: TimeInterval)?
    @Published private(set) var current: Double
    /// The playback bar's speed, so a change here is kept there.
    private let store: Binding<Double>

    init(model: HandwritingModel, page: PageIdentity, speed: Binding<Double>,
         load: @escaping (PageIdentity) -> InkPlaybackTimeline) {
        self.model = model
        self.page = page
        self.load = load
        timeline = load(page)
        current = speed.wrappedValue
        store = speed
    }

    private var duration: Double { timeline.durationSeconds }

    func changeSpeed(by step: Int) {
        current = PlaybackSpeed.next(after: current, by: step)
        store.wrappedValue = current
    }

    /// Goes to the start, or forward to the end; twice quickly goes to the previous or next page.
    func jump(forward: Bool, at time: TimeInterval) {
        if let lastJump, lastJump.forward == forward, time - lastJump.time <= NSEvent.doubleClickInterval {
            self.lastJump = nil
            model.selectedPage = page
            model.turnPage(forward ? 1 : -1, spread: false)
            guard let next = model.selectedPage, next != page else { return }
            timeline = load(next)
            (page, elapsed, playing) = (next, 0, true)
        } else {
            lastJump = (forward, time)
            elapsed = forward ? duration : 0
        }
    }

    /// Pauses or resumes; a finished replay starts again.
    func toggle() {
        if elapsed >= duration { (elapsed, playing) = (0, true) } else { playing.toggle() }
    }

    func tick() {
        guard playing, elapsed < duration else { return }
        elapsed = min(duration, elapsed + current / 30)
    }
}

private struct ReplayView: View {
    let model: HandwritingModel
    @ObservedObject var clock: ReplayClock
    @ObservedObject var session: PresentSession
    @AppStorage("neoLegacyPaperBackgroundOpacity") private var opacity = 1.0
    @State private var showHint = true
    /// The new speed, shown briefly after a change.
    @State private var speedNotice: String?
    @State private var speedChanges = 0
    private let timer = Timer.publish(every: 1 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        PresentationCanvas(model: model, options: session.options, finished: [], hidden: [], opacity: opacity,
                           replay: (clock.page, clock.timeline, clock.elapsed))
            .ignoresSafeArea()
            .overlay(hint, alignment: .bottom)
            .contentShape(Rectangle())
            .contextMenu { PresentPickers(model: model, options: $session.options, viewOnly: true) }
            .onReceive(timer) { _ in clock.tick() }
            .onChange(of: clock.current) { speed in
                speedNotice = String(format: "Speed %g×", speed)
                speedChanges += 1
                let change = speedChanges
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if change == speedChanges { speedNotice = nil }
                }
            }
            .onAppear {
                NSCursor.setHiddenUntilMouseMoves(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { showHint = false }
            }
    }

    @ViewBuilder
    private var hint: some View {
        if let message = speedNotice
            ?? (showHint ? "Space to pause · ← → speed · ↑ ↓ jump · Click for options · Esc to finish" : nil) {
            Text(message)
                .font(.callout).foregroundColor(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(0.7)))
                .padding(12)
                .allowsHitTesting(false)
        }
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
    /// A page being replayed, with the time reached.
    var replay: (page: PageIdentity, timeline: InkPlaybackTimeline, elapsed: Double)?

    private var focus: PageIdentity? { replay?.page ?? model.selectedPage }

    /// The pages on screen, left to right; nil holds the empty side of a spread.
    var sheets: [PageIdentity?] {
        guard let selected = focus else { return [] }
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
                if let selected = focus {
                    book(model.definition(for: selected).geometry, degrees: degrees(for: selected), in: proxy.size)
                } else {
                    Text("Start writing in your notebook").font(.title).foregroundColor(.gray)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func degrees(for page: PageIdentity) -> Double {
        options.hold?.degrees ?? model.paper(for: page.notebook).turn.degrees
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
            if let replay, replay.page == identity {
                InkPreview(page: written(identity), timeline: replay.timeline, elapsed: replay.elapsed,
                           thickness: model.notebookThickness[identity.notebook] ?? 2.2,
                           lineStyle: model.notebookLineStyles[identity.notebook] ?? .round,
                           geometry: geometry, zoom: scale, overrides: model.inkStyles[identity] ?? PageInkStyle())
            } else {
                WrittenInk(page: written(identity), styles: model.inkStyles[identity] ?? PageInkStyle(),
                           thickness: model.notebookThickness[identity.notebook] ?? 2.2,
                           lineStyle: model.notebookLineStyles[identity.notebook] ?? .round,
                           geometry: geometry, zoom: scale)
                    .equatable()
                DrawingInk(live: model.live, model: model, identity: identity, geometry: geometry, zoom: scale)
            }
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
        let page = model.inked(InkPage(identity: identity, strokes: strokes)).excluding(hidden)
        // While the icon has a job its taps are controls, not writing, however they arrived.
        return options.shortcut == .off ? page : EnvelopeTap.removing(from: page)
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
