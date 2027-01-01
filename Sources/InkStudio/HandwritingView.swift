import InkStudioKit
import SwiftUI

struct HandwritingView<Connection: View, Guide: View>: View {
    @ObservedObject var model: HandwritingModel
    let penStatus: String
    @ViewBuilder let connectionControls: Connection
    /// Pen prompts; told whether there are notebooks on screen.
    @ViewBuilder let guide: (Bool) -> Guide
    @State private var playing = false
    @State private var elapsed = 0.0
    /// The marker left at a new gap while the page stays fully drawn; `pendingPark` is set by a delete.
    @State private var parked: Double?
    @State private var pendingPark: Double?
    @State private var speed = 1.0
    @State private var fitPage = true
    @State private var zoom = 1.0
    @State private var fittedZoom = 1.0
    @State private var showingComparison = false
    @AppStorage("neoLegacyTextMode") private var textMode = false
    @State private var textSelection: Set<Int> = []
    @State private var textArea: CGRect?
    @AppStorage(TextScope.key) private var textScope = TextScope.page
    @State private var inkSelection: Set<String> = []
    @State private var inkAnchor: String?
    @State private var inkScope = InkScope.book
    /// The level to return to once the selection that switched to Selection is cleared.
    @State private var priorInkScope = InkScope.book
    @State private var showDeleted = false
    @AppStorage("inkStudioSequencing") private var sequencing = false
    @AppStorage("inkStudioTimelineZoom") private var timelineZoom = 1.0
    @State private var export: ExportRequest?
    @AppStorage("inkStudioLasso") private var lasso = false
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

    /// The selected page as captured, deleted strokes included.
    private var recorded: InkPage? {
        guard let identity = model.selectedPage else { return nil }
        return model.pages.first { $0.identity == identity }
            ?? (model.paperDefinitions[identity] == nil ? nil : InkPage(identity: identity, strokes: []))
    }
    private var page: InkPage? { recorded.map(model.visible) }
    /// The page as on screen, with deleted ink while it is being shown.
    private var shown: InkPage? { showDeleted ? recorded : page }
    private var deleted: Set<String> {
        model.selectedPage.flatMap { model.deletions[$0] } ?? []
    }
    private var deletedCount: Int { (recorded?.strokes.count ?? 0) - (page?.strokes.count ?? 0) }
    private var lineStyle: InkLineStyle? {
        guard let notebook = model.selectedPage?.notebook else { return nil }
        return model.notebookLineStyles[notebook]
    }
    private var thickness: Double {
        model.selectedPage.flatMap { model.notebookThickness[$0.notebook] } ?? 2.2
    }
    private var layout: BookPageLayout {
        let notebook = model.selectedPage?.notebook
        let catalog = model.paperDefinitions.keys.filter { $0.notebook == notebook }.map(\.page)
        return BookPageLayout(catalogPages: catalog.isEmpty
                              ? model.pages.filter { $0.identity.notebook == notebook }.map(\.identity.page) : catalog)
    }
    /// Includes deleted strokes while they are shown or sequencing, so that their time keeps its place.
    private var timeline: InkPlaybackTimeline? {
        guard let page = isSequencing ? recorded : shown else { return nil }
        return InkPlaybackTimeline(page: model.colored(page), maximumGapMilliseconds: limitPauses
                                   ? UInt64(min(5, max(0, maximumGap)) * 1000) : nil)
    }
    /// The same timing without deleted ink: what is drawn, played and cut.
    private var liveTimeline: InkPlaybackTimeline? {
        let deleted = deleted
        return timeline?.keeping { !deleted.contains($0.contentKey) }
    }
    /// Notebook controls stay hidden until there is a page to use them on.
    private var hasContent: Bool { !model.pages.isEmpty || model.selectedPage != nil }
    private var duration: Double { timeline?.durationSeconds ?? 0 }
    private var displayScale: Double { fitPage ? fittedZoom : zoom }
    private var pageText: PageText? { page.flatMap { model.shownText($0.identity) } }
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
                         })
    }

    private var selectionLayer: InkLayer? {
        guard let shown else { return nil }
        let words = pageText?.words.map(\.box) ?? []
        return InkLayer(page: shown, words: words, selection: $inkSelection, anchor: $inkAnchor,
                        ghosts: showDeleted ? deleted : [], lasso: lasso,
                        hasDeleted: deletedCount > 0, revealed: $showDeleted,
                        delete: { deleteSelected() }, restore: { restoreSelected() },
                        export: { openExport() })
    }

    private var inkLayer: InkLayer? {
        // While sequencing, ink can also be chosen with the playhead part way.
        guard !textMode, elapsed >= duration || (isSequencing && !playing) else { return nil }
        return selectionLayer
    }

    private var isSequencing: Bool { sequencing && showPlaybackBar }
    private var sequence: InkSequence {
        model.selectedPage.flatMap { model.sequences[$0] } ?? InkSequence()
    }
    private var placedSegments: [PlacedSegment] {
        guard let page, let timeline else { return [] }
        return PlacedSegment.place(sequence.segments(of: model.inked(page)), on: timeline)
    }
    /// The segments holding selected ink, or else the one under the playhead. With nothing selected and
    /// the playhead at the end, none is.
    private var currentSegments: [PlacedSegment] {
        let placed = placedSegments
        let chosen = placed.filter { $0.segment.strokes.contains { inkSelection.contains($0.contentKey) } }
        if !chosen.isEmpty { return chosen }
        guard playhead < duration else { return [] }
        return placed.last { $0.start <= playhead + 0.001 && playhead <= $0.end + 0.001 }.map { [$0] } ?? []
    }
    /// Where the marker is: parked at a new gap, or the playback position.
    private var playhead: Double { min(duration, parked ?? elapsed) }
    /// The playback slider and timeline move the marker.
    private var playheadBinding: Binding<Double> {
        Binding(get: { playhead }, set: { parked = nil; elapsed = $0 })
    }
    /// What playback and a part-way scrub leave out. Selected ink stays visible while paused.
    private var canvasTimeline: InkPlaybackTimeline? {
        guard let liveTimeline, isSequencing, playing || elapsed < duration else { return liveTimeline }
        let sequence = sequence
        let selected = playing ? [] : inkSelection
        return liveTimeline.keeping { sequence.includes($0) || selected.contains($0.contentKey) }
    }

    private func openExport() {
        guard let identity = model.selectedPage else { return }
        playing = false
        export = ExportRequest(page: identity, selection: inkSelection.subtracting(deleted))
    }

    /// The stroke an edit applies to: at the playhead, or with the playhead at the end, the selected ink.
    private func strokeStart(last: Bool) -> UInt64? {
        guard let timeline = liveTimeline else { return nil }
        if playhead >= duration {
            let chosen = timeline.strokes.filter { inkSelection.contains($0.stroke.contentKey) }
            return (last ? chosen.last : chosen.first)?.stroke.startMilliseconds
        }
        return (last ? timeline.strokes.last { $0.startSeconds <= playhead + 0.001 }
                : timeline.strokes.first { $0.startSeconds >= playhead - 0.001 })?.stroke.startMilliseconds
    }

    private func editSequence(_ change: (inout InkSequence) -> Void) {
        guard let identity = model.selectedPage else { return }
        playing = false
        model.setSequence(page: identity, change)
    }

    /// Changes where segments begin and end; a selected segment stays selected as it grows or shrinks.
    private func reshape(group: String? = nil, _ change: (inout InkSequence, InkPage) -> Void) {
        guard let page else { return }
        let inked = model.inked(page)
        func keys(_ segment: InkSequence.Segment) -> Set<String> { Set(segment.strokes.map(\.contentKey)) }
        let selected = sequence.segments(of: inked).filter {
            !inkSelection.isEmpty && keys($0).isSubset(of: inkSelection)
        }
        let whole = selected.reduce(into: Set<String>()) { $0.formUnion(keys($1)) } == inkSelection
        playing = false
        model.setSequence(page: page.identity, group: group) { change(&$0, inked) }
        guard whole, !selected.isEmpty else { return }
        let numbers = Set(selected.map(\.number))
        inkSelection = sequence.segments(of: inked).filter { numbers.contains($0.number) }
            .reduce(into: Set<String>()) { $0.formUnion(keys($1)) }
    }

    /// I and O: moves a bracket to the playhead, or with the playhead at the end, to the selected ink.
    /// Between segments, I takes the next one and O the one before.
    private func setEnd(inEnd: Bool) {
        // At the end of the timeline with nothing selected, the marker is on the last stroke.
        guard let timeline = liveTimeline,
              let time = strokeStart(last: !inEnd) ?? timeline.strokes.last?.stroke.startMilliseconds
        else { return }
        let segments = placedSegments.map(\.segment)
        let target = inEnd
            ? segments.first { ($0.strokes.last?.startMilliseconds ?? 0) >= time } ?? segments.last
            : segments.last { $0.start <= time } ?? segments.first
        guard let target else { return }
        reshape { sequence, inked in sequence.move(target, inEnd: inEnd, to: time, of: inked) }
    }

    private var sequenceEditing: SequenceEditing {
        SequenceEditing(
            add: {
                guard let page else { return }
                let inked = model.inked(page)
                let chosen = inked.strokes.filter { inkSelection.contains($0.contentKey) }
                guard !chosen.isEmpty else { return }
                editSequence { $0.isolate(chosen, in: inked) }
            },
            select: { placed in
                model.pageListFocused = false
                selectionLayer?.select(placed, among: placedSegments)
            },
            include: { included in
                let parts = currentSegments.map(\.segment.part)
                editSequence { sequence in parts.forEach { sequence.set(part: $0, included: included) } }
            },
            setIn: { setEnd(inEnd: true) },
            setOut: { setEnd(inEnd: false) },
            clearTrim: {
                let numbers = currentSegments.map(\.segment.number)
                reshape { sequence, inked in
                    for number in numbers {
                        let all = sequence.segments(of: inked)
                        if all.indices.contains(number - 1) { sequence.extend(all[number - 1], of: inked) }
                    }
                }
            },
            canClear: { segment in page.map { sequence.canExtend(segment, of: model.inked($0)) } ?? false },
            trim: { segment, inEnd, seconds, group in
                guard let timeline = liveTimeline else { return }
                // Found again by number, as earlier moves of the same drag renumber the parts.
                reshape(group: group) { sequence, inked in
                    let all = sequence.segments(of: inked)
                    guard all.indices.contains(segment.number - 1) else { return }
                    sequence.trim(all[segment.number - 1], on: timeline, inEnd: inEnd, near: seconds, of: inked)
                }
            })
    }

    private func togglePlay() {
        if !playing {
            if let parked { elapsed = parked }
            if elapsed >= duration { elapsed = 0 }
        }
        parked = nil
        playing.toggle()
    }

    private func move(to seconds: Double) {
        playing = false
        parked = nil
        elapsed = min(duration, max(0, seconds))
    }

    /// The finished page with no ink or segment selected.
    private func showAll() {
        move(to: duration)
        inkSelection = []
        inkAnchor = nil
    }

    private func zoomTimeline(_ factor: Double) {
        timelineZoom = min(40, max(1, timelineZoom * factor))
    }

    /// Timeline shortcuts, borrowed from video editors.
    private func sequencingKey(_ event: NSEvent) -> Bool {
        guard isSequencing, page != nil else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        // Zoom works whichever panel was clicked last; + also arrives from the keypad or with Shift.
        if flags.subtracting(.shift).isEmpty {
            switch key {
            case "=", "+": zoomTimeline(1.5); return true
            case "-", "_": zoomTimeline(1 / 1.5); return true
            case "\\": timelineZoom = 1; return true
            default: break
            }
        }
        // These, like zoom, work whichever panel was clicked last.
        switch (flags, key) {
        case ([], "i"): sequenceEditing.setIn(); return true
        case ([], "o"): sequenceEditing.setOut(); return true
        case ([], "x"): sequenceEditing.clearTrim(); return true
        default: break
        }
        guard !textMode, !keysSelectPages else { return false }
        switch (flags, key) {
        case (.command, "b"): sequenceEditing.add()
        case (.shift, "e"): sequenceEditing.include(!currentSegments.allSatisfy(\.segment.included))
        case ([], "k"), ([], " "): togglePlay()
        default:
            guard flags.subtracting(.shift).isEmpty else { return false }
            let step = flags.contains(.shift) ? 5.0 / 30 : 1.0 / 30
            switch event.keyCode {
            case 123: move(to: playhead - step)
            case 124: move(to: playhead + step)
            case 126: move(to: placedSegments.last { $0.start < playhead - 0.001 }?.start ?? 0)
            case 125: move(to: placedSegments.first { $0.start > playhead + 0.001 }?.start ?? duration)
            case 115: move(to: 0)
            case 119: move(to: duration)
            default: return false
            }
        }
        return true
    }

    /// Moves past deleted, excluded and unassigned writing while playing in the sequencing view.
    private func skipExcluded() {
        guard isSequencing, let timeline else { return }
        let sequence = sequence, deleted = deleted
        func plays(_ stroke: InkStroke) -> Bool {
            !deleted.contains(stroke.contentKey) && sequence.includes(stroke)
        }
        guard let next = timeline.strokes.first(where: { plays($0.stroke) && $0.endSeconds > elapsed })
        else {
            if let last = timeline.strokes.last, !plays(last.stroke) {
                elapsed = timeline.strokes.last { plays($0.stroke) }?.endSeconds ?? 0
                playing = false
            }
            return
        }
        let skips = timeline.strokes.contains {
            !plays($0.stroke) && $0.endSeconds > elapsed && $0.startSeconds < next.startSeconds
        }
        if skips { elapsed = max(elapsed, next.startSeconds - 0.5) }
    }

    private var keysSelectPages: Bool { showLibrary && model.pageListFocused }

    @discardableResult
    private func deleteSelected() -> Bool {
        guard !textMode, !keysSelectPages, let identity = model.selectedPage,
              !inkSelection.subtracting(deleted).isEmpty else { return false }
        if isSequencing {
            // The marker goes to where the ink was.
            pendingPark = timeline?.strokes.first {
                inkSelection.contains($0.stroke.contentKey) && !deleted.contains($0.stroke.contentKey)
            }?.startSeconds
        }
        model.delete(inkSelection, page: identity)
        return true
    }

    private func restoreSelected() {
        guard let identity = model.selectedPage else { return }
        model.restoreDeleted(inkSelection, page: identity)
    }

    private func selectAll() -> Bool {
        guard let page = shown else { return false }
        if keysSelectPages {
            model.chosenPages = Set(model.pages.filter {
                $0.identity.notebook == page.identity.notebook && model.hasInk($0)
            }.map(\.identity))
            if textMode { textScope = .chosen }
        } else if !textMode {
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
        } else if !textMode {
            guard !inkSelection.isEmpty || (isSequencing && playhead < duration) else { return false }
            showAll()
        } else {
            guard !textSelection.isEmpty || textArea != nil else { return false }
            textSelection = []
            textArea = nil
        }
        return true
    }

    var body: some View {
        panels
            .modifier(SelectionKeys(selectAll: selectAll, deselect: deselect, delete: { deleteSelected() },
                                    other: sequencingKey))
            .sheet(item: $export) { ExportSheet(model: model, request: $0) }
            .onChange(of: model.exportRequested) { requested in
                guard requested else { return }
                model.exportRequested = false
                openExport()
            }
            .onChange(of: model.selectedPage) { _ in
                playing = false; elapsed = duration; textSelection = []; textArea = nil
                inkSelection = []; inkAnchor = nil; showDeleted = false; parked = nil
            }
            // Deleted ink leaves the selection unless it is being shown; also covers undo and redo.
            .onChange(of: model.deletions) { _ in
                playing = false; elapsed = duration; textSelection = []
                parked = pendingPark; pendingPark = nil
                if deletedCount == 0 { showDeleted = false }
                if !showDeleted { inkSelection.subtract(deleted) }
            }
            .onChange(of: isSequencing) { _ in playing = false; elapsed = duration; parked = nil }
            .onChange(of: showDeleted) { revealed in
                // Revealing or hiding changes the length of the timeline.
                playing = false
                if revealed { textMode = false }
                else { inkSelection.subtract(deleted) }
                elapsed = duration
                parked = nil
            }
            // The inspector's Select All also makes the page the active panel.
            .onChange(of: inkSelection) { selection in
                if !selection.isEmpty {
                    model.pageListFocused = false
                    // Choosing ink on the timeline leaves Text mode.
                    textMode = false
                    if inkScope != .selection { priorInkScope = inkScope; inkScope = .selection }
                } else if inkScope == .selection {
                    inkScope = priorInkScope
                }
            }
            .onChange(of: textSelection) { if !$0.isEmpty { model.pageListFocused = false } }
            .onChange(of: textScope) { _ in textSelection = []; textArea = nil }
            .onChange(of: textMode) { enabled in
                textSelection = []
                textArea = nil
                // Text takes over the clicks on the page from ink selection.
                if enabled { inkSelection = []; inkAnchor = nil }
                model.pageListFocused = false
                if enabled { playing = false; elapsed = duration; showInspector = true }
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
                skipExcluded()
                if elapsed >= duration { playing = false }
            }
    }

    private var panels: some View {
        VStack(spacing: 0) {
            topBar.zIndex(1)
            Divider()
            if hasContent { guide(true) }
            HStack(spacing: 0) {
                if showLibrary, hasContent {
                    LibraryPanel(model: model).frame(width: 232)
                        .modifier(ActivePane { model.pageListFocused = true })
                        // Zoomed pages are clipped but would still take clicks beyond the canvas.
                        .zIndex(1)
                    Divider()
                }
                VStack(spacing: 0) {
                    canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .modifier(ActivePane { model.pageListFocused = false })
                    if hasContent {
                        Divider()
                        playbackBar
                        Divider()
                        navigation.padding(8)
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
                if deletedCount > 0 { restoreMenu }
                Button { openExport() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    .labelStyle(.titleAndIcon)
                    .disabled(page == nil)
                    .help("Export images and video (⌘E)")
                Toggle(isOn: $textMode) { Label("Text", systemImage: "text.viewfinder") }
                    .toggleStyle(.button)
                    .help("Highlight recognized words to select, correct and export them")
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
                    .help("Show or hide the playback bar")
                    .accessibilityLabel("Toggle playback bar")
                Button { showInspector.toggle() } label: { Image(systemName: "sidebar.right") }
                    .help("Show or hide theme, display, paper and ink controls")
            }
        }
        .padding(8)
    }

    /// Shown only while the page has deleted ink.
    private var restoreMenu: some View {
        Menu {
            Toggle("Show Deleted Ink", isOn: $showDeleted)
            Button("Restore Selected Ink") { restoreSelected() }
                .disabled(inkSelection.isDisjoint(with: deleted))
            Button("Restore All Deleted Ink on This Page") {
                if let identity = model.selectedPage { model.restoreDeleted(page: identity) }
            }
        } label: {
            Label("\(deletedCount) deleted", systemImage: "arrow.uturn.backward.circle")
                .labelStyle(.titleAndIcon)
        }
        .fixedSize()
        .help("Show or restore ink deleted from this page. The captured writing is always kept.")
    }

    @ViewBuilder
    private var canvas: some View {
        if let page, let timeline = canvasTimeline {
            if let definition = model.paperDefinitions[page.identity], let lineStyle {
                PaperViewport(page: page, definition: definition, definitions: model.paperDefinitions,
                              importedPages: model.pages.map(model.inked), backgrounds: model.paperBackgrounds,
                              timeline: timeline, elapsed: elapsed, thickness: thickness, lineStyle: lineStyle,
                              styles: model.inkStyles,
                              showBackground: showPaperBackground, backgroundOpacity: backgroundOpacity,
                              cleanPage: cleanPage,
                              displayStyle: displayStyle, showFollowingPages: showFollowingPages,
                              fitPage: $fitPage, zoom: $zoom, fittedZoom: $fittedZoom,
                              selectPage: { model.selectedPage = $0 }, textLayer: textLayer, inkLayer: inkLayer,
                              // Selected ink shows even when written after the paused playhead.
                              whole: isSequencing && !playing ? inkSelection : [])
            } else {
                Text("Paper geometry or line style unavailable for \(page.identity.key). See diagnostics; the ink archive is unchanged.")
                    .padding()
            }
        } else {
            guide(false)
        }
    }

    /// Playback twirls down, and the sequencer twirls down beneath it; both are remembered.
    private var playbackBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            DisclosureHeader(title: "Playback", open: $showPlaybackBar)
            if showPlaybackBar {
                transport
                playbackControls
                HStack(spacing: 4) {
                    DisclosureHeader(title: "Sequencer", open: $sequencing)
                    if sequencing {
                        Button { zoomTimeline(1 / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                            .disabled(timelineZoom <= 1)
                            .help("Zoom the timeline out (−)").accessibilityLabel("Zoom timeline out")
                        Button { zoomTimeline(1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                            .disabled(timelineZoom >= 40)
                            .help("Zoom the timeline in (+)").accessibilityLabel("Zoom timeline in")
                    }
                }
                .controlSize(.small)
                if sequencing, let page, let timeline, let selectionLayer {
                    SequenceTrack(timeline: timeline, sequence: sequence, segments: placedSegments,
                                  current: Set(currentSegments.map(\.segment.part)),
                                  hidden: showDeleted ? [] : deleted, playhead: playhead,
                                  scrub: { move(to: $0) },
                                  trim: { sequenceEditing.trim($0, $1, $2, nil) },
                                  layer: selectionLayer, zoom: $timelineZoom)
                        .id(page.identity)
                        .modifier(ActivePane { model.pageListFocused = false })
                }
            }
        }
        .toggleStyle(.checkbox)
        .padding(8)
    }

    private var transport: some View {
        HStack {
            Button(playing ? "Pause" : "Play") { togglePlay() }
                .disabled(page == nil || duration == 0).frame(minWidth: 56)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Play or pause the writing (⌘↩)")
            Button("Restart") { move(to: 0) }
                .help("Return to the first stroke")
            Button("Show all") { showAll() }
                .help("Show the finished page with nothing selected (Esc)")
            Slider(value: playheadBinding, in: 0...max(duration, 0.001)).accessibilityLabel("Playback position")
            Text("\(playhead, specifier: "%.1f") / \(duration, specifier: "%.1f") s").monospacedDigit()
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
                InspectorSection("Theme") { themeControls }
                Divider()
                InspectorSection("Ink") {
                    if let page {
                        InkControls(model: model, page: page, scope: $inkScope, selection: $inkSelection,
                                    selectable: !textMode)
                    }
                }
                if isSequencing, let page {
                    Divider()
                    InspectorSection("Segment") {
                        SegmentPanel(model: model, page: model.inked(page), segments: placedSegments,
                                     current: currentSegments, selection: inkSelection, editing: sequenceEditing)
                        Button("Export…") { openExport() }.controlSize(.small)
                    }
                }
                if page != nil {
                    Divider()
                    InspectorSection("Page info") { pageInfo }
                }
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }

    @ViewBuilder
    private var themeControls: some View {
        Text("Darkness \(darkness, specifier: "%.0f")%")
        Slider(value: $darkness, in: 0...100)
            .accessibilityLabel("Theme darkness")
        InspectorSection("Display") { displayControls }
        InspectorSection("Paper") { paperControls }
    }

    @ViewBuilder
    private var displayControls: some View {
        Picker("Display", selection: $displayStyle) {
            ForEach(BookDisplayStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.radioGroup).labelsHidden()
        Toggle("Show pages below", isOn: $showFollowingPages)
    }

    @ViewBuilder
    private var paperControls: some View {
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
            Text("\(page.identity.notebook.title) · page \(page.identity.page)")
            Text("\(page.strokes.count) strokes" + (deletedCount > 0 ? " · \(deletedCount) deleted" : ""))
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
    /// Page and stroke choices that replace the book's shape and thickness.
    var overrides = PageInkStyle()
    var whole: Set<String> = []

    var body: some View {
        Canvas { context, _ in
            func location(_ point: InkPoint) -> CGPoint {
                geometry.location(dotX: point.coordinateX, dotY: point.coordinateY, zoom: zoom)
            }
            let plain = overrides.page.isEmpty && overrides.strokes.isEmpty
            for entry in timeline.strokes {
                let stroke = entry.stroke
                let complete = !whole.isEmpty && whole.contains(stroke.contentKey)
                let visible = stroke.points.prefix { complete || entry.timeSeconds(for: $0) <= elapsed }
                guard let head = visible.first else { continue }
                let own = plain ? InkStyle() : overrides.style(for: stroke.contentKey)
                let thickness = own.thickness ?? self.thickness, lineStyle = own.shape ?? self.lineStyle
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
