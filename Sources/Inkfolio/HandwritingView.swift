import InkfolioKit
import SwiftUI

struct HandwritingView<Connection: View, Guide: View>: View {
    @ObservedObject var model: HandwritingModel
    let penStatus: String
    @ViewBuilder let connectionControls: Connection
    /// Pen prompts; told whether there are notebooks on screen.
    @ViewBuilder let guide: (Bool) -> Guide
    @State private var playing = false
    @State private var elapsed = 0.0
    @State private var speed = 1.0
    @State private var fitPage = true
    @State private var zoom = 1.0
    @State private var fittedZoom = 1.0
    @State private var showingComparison = false
    @AppStorage("neoLegacyTextMode") private var textMode = false
    @State private var textSelection: Set<Int> = []
    @State private var textArea: CGRect?
    @AppStorage(TextScope.key) private var textScope = TextScope.page
    @State private var inkSelecting = false
    @State private var inkSelection: Set<String> = []
    @State private var inkAnchor: String?
    @FocusState private var correctionFocused: Bool
    @AppStorage("neoLegacyShowLibraryPanel") private var showLibrary = true
    @AppStorage("neoLegacyShowInspectorPanel") private var showInspector = true
    @AppStorage("neoLegacyShowPlaybackBar") private var showPlaybackBar = true
    @AppStorage(AppTheme.darknessKey) private var darkness = AppTheme.defaultDarkness
    @AppStorage("neoLegacyBookDisplayStyle") private var displayStyle: BookDisplayStyle = .spread
    @AppStorage("neoLegacyShowFollowingPages") private var showFollowingPages = false
    @AppStorage("neoLegacyLimitPlaybackPauses") private var limitPauses = false
    @AppStorage("neoLegacyPlaybackMaximumGap") private var maximumGap = 0.5
    @AppStorage("neoLegacyShowPaperBackground") private var showPaperBackground = true
    @AppStorage("neoLegacyCleanPage") private var cleanPage = false
    // Defaults to the equivalent of the transparency saved by earlier builds.
    @AppStorage("neoLegacyPaperBackgroundOpacity") private var backgroundOpacity
        = 1 - UserDefaults.standard.double(forKey: "neoLegacyPaperBackgroundTransparency")
    private let timer = Timer.publish(every: 1 / 30, on: .main, in: .common).autoconnect()

    private var page: InkPage? {
        guard let identity = model.selectedPage else { return nil }
        return model.pages.first { $0.identity == identity }
            ?? (model.paperDefinitions[identity] == nil ? nil : InkPage(identity: identity, strokes: []))
    }
    private var lineStyle: InkLineStyle? {
        guard let notebook = model.selectedPage?.notebook else { return nil }
        return model.notebookLineStyles[notebook]
    }
    private var selectedLineStyle: Binding<InkLineStyle?> {
        Binding(get: { lineStyle }, set: { style in
            guard let style, let notebook = model.selectedPage?.notebook else { return }
            model.setLineStyle(style, for: notebook)
        })
    }
    private var thickness: Double {
        model.selectedPage.flatMap { model.notebookThickness[$0.notebook] } ?? 2.2
    }
    private var selectedThickness: Binding<Double> {
        Binding(get: { thickness }, set: { value in
            guard let notebook = model.selectedPage?.notebook else { return }
            model.setThickness(value, for: notebook)
        })
    }
    private var layout: BookPageLayout {
        let notebook = model.selectedPage?.notebook
        let catalog = model.paperDefinitions.keys.filter { $0.notebook == notebook }.map(\.page)
        return BookPageLayout(catalogPages: catalog.isEmpty
                              ? model.pages.filter { $0.identity.notebook == notebook }.map(\.identity.page) : catalog)
    }
    private var timeline: InkPlaybackTimeline? {
        guard let page else { return nil }
        return InkPlaybackTimeline(page: model.inked(page), maximumGapMilliseconds: limitPauses
                                   ? UInt64(min(5, max(0, maximumGap)) * 1000) : nil)
    }
    /// Notebook controls stay hidden until there is a page to use them on.
    private var hasContent: Bool { !model.pages.isEmpty || model.selectedPage != nil }
    private var duration: Double { timeline?.durationSeconds ?? 0 }
    private var displayScale: Double { fitPage ? fittedZoom : zoom }
    private var pageText: PageText? { page.flatMap { model.pageTexts[$0.identity] } }
    private var textTaskKey: String {
        textMode ? "\(model.selectedPage?.key ?? "") \(model.pages.count)" : ""
    }
    private var textLayer: TextLayer? {
        guard textMode, elapsed >= duration else { return nil }
        return TextLayer(words: pageText?.words ?? [], selection: $textSelection,
                         area: textScope == .area ? $textArea : nil,
                         edit: {
                             showInspector = true
                             DispatchQueue.main.async { correctionFocused = true }
                         },
                         focus: { model.pageListFocused = false })
    }

    private var inkLayer: InkLayer? {
        guard inkSelecting, elapsed >= duration, let page else { return nil }
        let words = pageText?.words.map(\.box) ?? []
        return InkLayer(page: page, words: words, selection: $inkSelection, anchor: $inkAnchor,
                        focus: { model.pageListFocused = false })
    }

    /// Selection keys go to the page list when it was clicked last or the page has nothing selectable.
    private var keysSelectPages: Bool { model.pageListFocused || !(inkSelecting || textMode) }

    private func selectAll() -> Bool {
        guard let page else { return false }
        if keysSelectPages {
            model.chosenPages = Set(model.pages.filter {
                $0.identity.notebook == page.identity.notebook && !$0.strokes.isEmpty
            }.map(\.identity))
            if textMode { textScope = .chosen }
        } else if inkSelecting {
            inkSelection = Set(page.strokes.map(\.contentKey))
        } else {
            let words = pageText?.words ?? []
            textSelection = Set(words.indices.filter { !words[$0].text.isEmpty })
        }
        return true
    }

    private func deselect() -> Bool {
        if keysSelectPages {
            guard !model.chosenPages.isEmpty else { return false }
            model.chosenPages = []
        } else if inkSelecting {
            guard !inkSelection.isEmpty else { return false }
            inkSelection = []
            inkAnchor = nil
        } else {
            guard !textSelection.isEmpty || textArea != nil else { return false }
            textSelection = []
            textArea = nil
        }
        return true
    }

    var body: some View {
        panels
            .modifier(SelectionKeys(selectAll: selectAll, deselect: deselect))
            .onChange(of: model.selectedPage) { _ in
                playing = false; elapsed = duration; textSelection = []; textArea = nil
                inkSelection = []; inkAnchor = nil
            }
            // Text and ink selection share the clicks on the page, so only one is on at a time.
            .onChange(of: inkSelecting) { enabled in
                inkSelection = []
                inkAnchor = nil
                model.pageListFocused = false
                if enabled { textMode = false; playing = false; elapsed = duration }
            }
            .onChange(of: textScope) { _ in textSelection = []; textArea = nil }
            .onChange(of: textMode) { enabled in
                textSelection = []
                textArea = nil
                model.pageListFocused = false
                if enabled { inkSelecting = false; playing = false; elapsed = duration; showInspector = true }
            }
            .task(id: textTaskKey) {
                // Shows text saved earlier; nothing is read until asked.
                guard textMode else { return }
                for page in model.pages { model.loadSavedText(page.identity) }
            }
            .onChange(of: model.pages) { _ in if !playing { elapsed = duration } }
            .onChange(of: limitPauses) { _ in playing = false; elapsed = 0 }
            .onChange(of: maximumGap) { _ in if limitPauses { playing = false; elapsed = 0 } }
            .onAppear { elapsed = duration }
            .onReceive(timer) { _ in
                guard playing else { return }
                elapsed = min(duration, elapsed + speed / 30)
                if elapsed >= duration { playing = false }
            }
    }

    private var panels: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            if hasContent { guide(true) }
            HStack(spacing: 0) {
                if showLibrary, hasContent {
                    LibraryPanel(model: model).frame(width: 232)
                    Divider()
                }
                VStack(spacing: 0) {
                    canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if hasContent {
                        Divider()
                        bottomBarHandle
                        if showPlaybackBar { playbackBar }
                    }
                }
                if showInspector, hasContent {
                    Divider()
                    inspector.frame(width: 270)
                }
            }
            if hasContent || model.importStatus != "Ready" {
                Divider()
                statusBar
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if hasContent {
                Button { showLibrary.toggle() } label: { Image(systemName: "sidebar.left") }
                    .help("Show or hide notebooks and pages")
            }
            connectionControls
            Spacer()
            if hasContent {
                Toggle(isOn: $textMode) { Label("Text", systemImage: "text.viewfinder") }
                    .toggleStyle(.button)
                    .help("Highlight recognised words to select, correct and export them")
            }
            Menu("Files") {
                Button("Import backup folder…") { model.chooseFolder() }.disabled(model.importing)
                Button("Show Archive in Finder") { model.revealArchive() }
                Button("Show Backups in Finder") { model.revealBackups() }
                Divider()
                Toggle("USB import (optional)", isOn: $model.usbEnabled).disabled(model.importing)
                Button("Retry USB") { model.retryUSB() }.disabled(!model.usbEnabled || model.importing)
            }.fixedSize()
            if hasContent {
                Button { showPlaybackBar.toggle() } label: { Image(systemName: "rectangle.bottomthird.inset.filled") }
                    .help("Show or hide the playback, page and zoom bar")
                    .accessibilityLabel("Toggle bottom bar")
                Button { showInspector.toggle() } label: { Image(systemName: "sidebar.right") }
                    .help("Show or hide theme, display, paper and ink controls")
            }
        }
        .padding(8)
    }

    @ViewBuilder
    private var canvas: some View {
        if let page, let timeline {
            if let definition = model.paperDefinitions[page.identity], let lineStyle {
                PaperViewport(page: page, definition: definition, definitions: model.paperDefinitions,
                              importedPages: model.pages.map(model.inked), backgrounds: model.paperBackgrounds,
                              timeline: timeline, elapsed: elapsed, thickness: thickness, lineStyle: lineStyle,
                              showBackground: showPaperBackground, backgroundOpacity: backgroundOpacity,
                              cleanPage: cleanPage,
                              displayStyle: displayStyle, showFollowingPages: showFollowingPages,
                              fitPage: fitPage, zoom: zoom, fittedZoom: $fittedZoom,
                              selectPage: { model.selectedPage = $0 }, textLayer: textLayer, inkLayer: inkLayer)
            } else {
                Text("Paper geometry or line style unavailable for \(page.identity.key). See diagnostics; the ink archive is unchanged.")
                    .padding()
            }
        } else {
            guide(false)
        }
    }

    private var bottomBarHandle: some View {
        Button { showPlaybackBar.toggle() } label: {
            Label(showPlaybackBar ? "Hide playback bar" : "Show playback bar",
                  systemImage: showPlaybackBar ? "chevron.down" : "chevron.up")
                .font(.caption).foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var playbackBar: some View {
        VStack(spacing: 6) {
            transport
            playbackControls
            Divider()
            navigation
        }
        .toggleStyle(.checkbox)
        .padding(8)
    }

    private var transport: some View {
        HStack {
            Button(playing ? "Pause" : "Play") {
                if !playing, elapsed >= duration { elapsed = 0 }
                playing.toggle()
            }.disabled(page == nil || duration == 0).frame(minWidth: 56)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Play or pause the writing (⌘↩)")
            Button("Restart") { elapsed = 0; playing = false }
                .help("Return to the first stroke")
            Button("Show all") { elapsed = duration; playing = false }
                .help("Show the finished page")
            Slider(value: $elapsed, in: 0...max(duration, 0.001)).accessibilityLabel("Playback position")
            Text("\(elapsed, specifier: "%.1f") / \(duration, specifier: "%.1f") s").monospacedDigit()
        }
    }

    private var navigation: some View {
        HStack {
            Button { navigate(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(layout.pages.first == model.selectedPage?.page)
                .accessibilityLabel("Previous page")
                .keyboardShortcut("[")
                .help("Previous page (⌘[)")
            Text(model.selectedPage.map { "Page \($0.page) of \(layout.pages.count)" } ?? "No page")
                .monospacedDigit().fixedSize()
            Button { navigate(1) } label: { Image(systemName: "chevron.right") }
                .disabled(layout.pages.last == model.selectedPage?.page)
                .accessibilityLabel("Next page")
                .keyboardShortcut("]")
                .help("Next page (⌘])")
            Spacer()
            Button("Fit") { fitPage = true }.fontWeight(fitPage ? .bold : .regular)
                .keyboardShortcut("0")
                .help("Fit the page to the window (⌘0)")
            Button("100%") { fitPage = false; zoom = 1 }
                .keyboardShortcut("1")
                .help("Actual size (⌘1): one document point per screen point; ruler matching depends on your display.")
            Slider(value: Binding(get: { min(4, max(0.25, displayScale)) },
                                  set: { fitPage = false; zoom = $0 }), in: 0.25...4)
                .frame(minWidth: 60, maxWidth: 130).accessibilityLabel("Page zoom")
            Text("\(displayScale * 100, specifier: "%.0f")%").monospacedDigit().frame(width: 44, alignment: .trailing)
        }
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if textMode, let page {
                    TextPanel(model: model, page: page, selection: $textSelection, area: $textArea,
                              correctionFocused: $correctionFocused) { playing = false; elapsed = duration }
                    Divider()
                }
                displayControls
                Divider()
                inkControls
                pageInfo
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }

    @ViewBuilder
    private var displayControls: some View {
        PanelHeader("Theme")
        Text("Darkness \(darkness, specifier: "%.0f")%")
        Slider(value: $darkness, in: 0...100)
            .accessibilityLabel("Theme darkness")
        Divider()
        PanelHeader("Display")
        Picker("Display", selection: $displayStyle) {
            ForEach(BookDisplayStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.radioGroup).labelsHidden()
        Toggle("Show pages below", isOn: $showFollowingPages)
        Divider()
        PanelHeader("Paper")
        Toggle("Clean page", isOn: $cleanPage)
            .toggleStyle(.button)
            .help("Ink on plain white: no cover, rings, shadow or printed lines")
        Group {
            Toggle("Printed lines", isOn: $showPaperBackground)
                .help("Show imported paper artwork, when you have imported it")
            Text("Opacity \(backgroundOpacity * 100, specifier: "%.0f")%")
            Slider(value: $backgroundOpacity, in: 0...1, step: 0.05)
                .disabled(!showPaperBackground)
                .accessibilityLabel("Paper background opacity")
        }
        .disabled(cleanPage)
    }

    @ViewBuilder
    private var inkControls: some View {
        PanelHeader("Ink · this book")
        Picker("Book line style", selection: selectedLineStyle) {
            ForEach(InkLineStyle.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            if lineStyle == nil { Text("Unavailable").tag(nil as InkLineStyle?).disabled(true) }
        }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden().disabled(lineStyle == nil)
        Text("Thickness \(thickness, specifier: "%.1f") pt")
        Slider(value: selectedThickness, in: 0.2...8, step: 0.1)
            .disabled(lineStyle == nil)
            .accessibilityLabel("Ink thickness")
            .help("Maximum nib width at 100%; scales with zoom and responds to pressure.")
        if let page {
            InkColorControls(model: model, page: page, selecting: $inkSelecting, selection: $inkSelection)
        }
    }

    @ViewBuilder
    private var playbackControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { speedControl; pauseControl; Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 6) { speedControl; pauseControl }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var speedControl: some View {
        HStack {
            Text("Speed (×)")
            Picker("Playback speed", selection: $speed) {
                ForEach([0.5, 1, 2, 4, 10], id: \.self) { Text("\($0, specifier: "%g")").tag($0) }
            }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
        }.fixedSize()
    }

    private var pauseControl: some View {
        HStack {
            Toggle("Shorten long pauses", isOn: $limitPauses).fixedSize()
            Slider(value: $maximumGap, in: 0...5, step: 0.05)
                .frame(minWidth: 50, maxWidth: 130).disabled(!limitPauses)
                .accessibilityLabel("Longest pause kept during playback")
            Text("to \(maximumGap, specifier: "%.2f") s")
                .monospacedDigit().foregroundColor(limitPauses ? .primary : .secondary).fixedSize()
            InfoButton(pauseExplanation)
        }
    }

    private var pauseExplanation: String {
        guard limitPauses, let timeline else {
            return "Pauses with the pen lifted play as long as they really lasted."
        }
        return String(format: "Pen-up pauses longer than %.2f s are cut to %.2f s; writing speed is unchanged. "
                      + "This page: %.0f s → %.0f s.",
                      maximumGap, maximumGap, timeline.originalDurationSeconds, duration)
    }

    @ViewBuilder
    private var pageInfo: some View {
        if let page {
            Divider()
            PanelHeader("Page info")
            Text("\(page.identity.notebook.title) · page \(page.identity.page)")
            Text("\(page.strokes.count) strokes")
            if let geometry = model.paperDefinitions[page.identity]?.geometry {
                Text("\(geometry.widthMM, specifier: "%.0f") × \(geometry.heightMM, specifier: "%.0f") mm")
            }
            Text("Position in book (approximate)").font(.caption).foregroundColor(.secondary)
            ProgressView(value: layout.position(of: page.identity.page) ?? 0)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 14) {
            Text(penStatus)
            Text(model.importStatus)
            if model.usbEnabled { Text("USB: \(model.usbStatus)") }
            Spacer()
            if !model.comparison.isEmpty {
                Button("USB/Bluetooth comparison") { showingComparison = true }
                    .popover(isPresented: $showingComparison) {
                        VStack(alignment: .leading) {
                            ForEach(model.comparison, id: \.self) { Text($0).textSelection(.enabled) }
                        }.padding()
                    }
            }
        }
        .font(.caption)
        .lineLimit(1)
        .help("\(penStatus)\n\(model.importStatus)")
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private func navigate(_ direction: Int) {
        let pages = layout.pages
        guard let current = model.selectedPage, let index = pages.firstIndex(of: current.page),
              pages.indices.contains(index + direction) else { return }
        model.selectedPage = PageIdentity(section: current.section, owner: current.owner,
                                          note: current.note, page: pages[index + direction])
    }
}

struct InkPreview: View {
    let page: InkPage
    let timeline: InkPlaybackTimeline
    let elapsed: Double
    let thickness: Double
    let lineStyle: InkLineStyle
    let geometry: PaperGeometry
    let zoom: Double

    var body: some View {
        Canvas { context, _ in
            func location(_ point: InkPoint) -> CGPoint {
                geometry.location(dotX: point.coordinateX, dotY: point.coordinateY, zoom: zoom)
            }
            for entry in timeline.strokes {
                let stroke = entry.stroke
                let visible = stroke.points.prefix { entry.timeSeconds(for: $0) <= elapsed }
                guard let head = visible.first else { continue }
                let rgb = stroke.color & 0xFFFFFF
                let color = Color(red: Double((rgb >> 16) & 255) / 255,
                                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
                if visible.count == 1 {
                    let at = location(head)
                    let width = InkRendering.width(thickness: thickness * zoom, pressure: head.pressure)
                    let path = lineStyle == .round
                        ? Path(ellipseIn: CGRect(x: at.x - width / 2, y: at.y - width / 2, width: width, height: width))
                        : outlinePath(InkRendering.calligraphyOutline(from: at, to: at, startWidth: width, endWidth: width))
                    context.fill(path, with: .color(color))
                } else {
                    var previous = head
                    for point in visible.dropFirst() {
                        let width = InkRendering.width(thickness: thickness * zoom, pressure: point.pressure)
                        if lineStyle == .round {
                            var path = Path()
                            path.move(to: location(previous))
                            path.addLine(to: location(point))
                            context.stroke(path, with: .color(color),
                                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        } else {
                            let startWidth = InkRendering.width(thickness: thickness * zoom, pressure: previous.pressure)
                            let path = outlinePath(InkRendering.calligraphyOutline(
                                from: location(previous), to: location(point), startWidth: startWidth, endWidth: width
                            ))
                            context.fill(path, with: .color(color))
                        }
                        previous = point
                    }
                }
            }
        }
        .accessibilityLabel("Handwriting preview, notebook \(page.identity.note), page \(page.identity.page)")
    }

    private func outlinePath(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }
}
