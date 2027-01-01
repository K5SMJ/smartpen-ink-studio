import AppKit
import InkStudioKit
import SwiftUI
import UniformTypeIdentifiers

/// What the selected page needs to show and select its recognised words.
struct TextLayer {
    let words: [RecognizedWord]
    let selection: Binding<Set<Int>>
    /// Non-nil when reading a drawn area; the box is in Ncode dot units.
    let area: Binding<CGRect?>?
    let edit: () -> Void
}

enum TextScope: String, CaseIterable {
    case page = "This page"
    case area = "Drawn area"
    case chosen = "Chosen pages"
    case book = "All pages in this book"

    static let key = "neoLegacyTextScope"
}

/// Highlight boxes over the ink. Click, drag, Shift-click and ⌘-click follow reading order.
struct TextOverlay: View {
    let layer: TextLayer
    let geometry: PaperGeometry
    let zoom: Double
    @State private var anchor: Int?
    @State private var dragging = false
    @State private var drawing = false
    /// The selection a ⌘-Shift range is added to.
    @State private var base: Set<Int> = []

    private var visible: [Int] { layer.words.indices.filter { !layer.words[$0].text.isEmpty } }

    private func rect(_ box: CGRect) -> CGRect {
        let start = geometry.location(dotX: box.minX, dotY: box.minY, zoom: zoom)
        let end = geometry.location(dotX: box.maxX, dotY: box.maxY, zoom: zoom)
        return CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
    }

    private func rect(_ index: Int) -> CGRect { rect(layer.words[index].box).insetBy(dx: -2, dy: -2) }

    private func word(at point: CGPoint) -> Int? { visible.first { rect($0).contains(point) } }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
            ForEach(visible, id: \.self) { index in
                let box = rect(index)
                let selected = layer.selection.wrappedValue.contains(index)
                let color: Color = layer.words[index].correction == nil ? .accentColor : .green
                Rectangle()
                    .fill(color.opacity(selected ? 0.4 : 0.12))
                    .overlay(Rectangle().stroke(color.opacity(selected ? 1 : 0.5), lineWidth: 1))
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
                    .accessibilityLabel(layer.words[index].text)
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { layer.selection.wrappedValue = [index] }
            }
            if let area = layer.area?.wrappedValue {
                let box = rect(area)
                Rectangle()
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            }
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let flags = NSEvent.modifierFlags
                let toggling = flags.contains(.command) && !flags.contains(.shift)
                if !dragging {
                    dragging = true
                    base = flags.contains(.command) ? layer.selection.wrappedValue : []
                    let start = word(at: value.startLocation)
                    // In area mode, a drag that starts on blank paper draws the box.
                    drawing = layer.area != nil && start == nil
                    if drawing {
                        layer.area?.wrappedValue = nil
                        layer.selection.wrappedValue = []
                    } else if toggling {
                        if let start { layer.selection.wrappedValue.formSymmetricDifference([start]) }
                        anchor = nil
                        return
                    } else if flags.contains(.shift) {
                        anchor = anchor ?? layer.selection.wrappedValue.min()
                    } else {
                        anchor = start
                        layer.selection.wrappedValue = start.map { [$0] } ?? []
                    }
                }
                if drawing {
                    let width = abs(value.translation.width), height = abs(value.translation.height)
                    guard width > 8, height > 8 else { return }
                    let start = geometry.dot(at: value.startLocation, zoom: zoom)
                    let end = geometry.dot(at: value.location, zoom: zoom)
                    layer.area?.wrappedValue = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                                      width: abs(end.x - start.x), height: abs(end.y - start.y))
                    return
                }
                guard !toggling, let end = word(at: value.location) else { return }
                let first = anchor ?? end
                anchor = first
                layer.selection.wrappedValue = base.union(visible.filter { $0 >= min(first, end) && $0 <= max(first, end) })
            }
            .onEnded { value in
                dragging = false
                if !drawing, NSApp.currentEvent?.clickCount == 2, word(at: value.location) != nil { layer.edit() }
            })
    }
}

/// Inspector section for reading, selecting, correcting, copying and exporting text.
struct TextPanel: View {
    @ObservedObject var model: HandwritingModel
    let page: InkPage
    @Binding var selection: Set<Int>
    @Binding var area: CGRect?
    var correctionFocused: FocusState<Bool>.Binding
    /// Brings the page to its fully drawn state so the results can be highlighted.
    let showComplete: () -> Void
    @AppStorage(TextScope.key) private var scope = TextScope.page
    @State private var exportError: String?

    private var text: PageText? { model.shownText(page.identity) }
    private var words: [RecognizedWord] { text?.words ?? [] }
    private var selectedString: String { text?.string(for: selection) ?? "" }

    /// Pages with ink covered by the chosen reading option.
    private var targets: [InkPage] {
        switch scope {
        case .page, .area: return page.strokes.isEmpty ? [] : [page]
        case .chosen: return model.pages.filter { model.chosenPages.contains($0.identity) && model.hasInk($0) }
            .map(model.visible)
        case .book: return model.pages.filter { $0.identity.notebook == page.identity.notebook && model.hasInk($0) }
            .map(model.visible)
        }
    }
    private var multiplePages: Bool { scope == .chosen || scope == .book }

    private func allText(_ page: InkPage) -> String {
        guard let text = model.shownText(page.identity) else { return "" }
        return text.string(for: Set(text.words.indices))
    }

    var body: some View {
        PanelHeader("Text")
        Picker("Read", selection: $scope) {
            ForEach(TextScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.radioGroup).labelsHidden()
        if scope == .area {
            caption(area == nil ? "Drag a box on blank paper around the writing." : "Area drawn. Click Read.")
        } else if scope == .chosen {
            caption("\(targets.count) page(s) chosen. Shift-click or ⌘-click pages in the list on the left.")
            Button("Clear selection") { model.chosenPages = [] }.disabled(model.chosenPages.isEmpty)
        }
        readControls
        if multiplePages { multiPageActions } else { selectionActions }
        if let exportError { Text(exportError).font(.caption).foregroundColor(.red) }
    }

    @ViewBuilder
    private var readControls: some View {
        if let reading = model.reading {
            HStack {
                ProgressView().controlSize(.small)
                Text("Reading \(reading.current) of \(reading.total)…")
                Button("Stop") { model.stopReading() }.disabled(reading.total == 1)
            }
        } else {
            let unread = scope == .area ? [] : targets.filter(hasNewWriting)
            if !unread.isEmpty {
                Button(multiplePages ? "Read new writing (\(unread.count) page(s))" : "Read new writing") {
                    read(unread, newOnly: true)
                }
                .buttonStyle(.borderedProminent)
                .help("Reads only lines with writing that has not been read. Other text is left as it is.")
                Button(multiplePages ? "Reread all \(targets.count) page(s)" : "Reread whole page") { read(targets) }
            } else {
                Button(multiplePages ? "Read \(targets.count) page(s)" : scope == .area ? "Read area" : "Read page") {
                    read(targets)
                }
                .buttonStyle(.borderedProminent)
                .disabled(targets.isEmpty || (scope == .area && area == nil))
            }
        }
    }

    /// Never read counts as new only among several pages; a single unread page just offers "Read page".
    private func hasNewWriting(_ target: InkPage) -> Bool {
        guard let text = model.pageTexts[target.identity] else { return multiplePages }
        return !(text.unreadStrokes(of: target)?.isEmpty ?? true)
    }

    private func read(_ pages: [InkPage], newOnly: Bool = false) {
        showComplete()
        selection = []
        let shown = page.identity
        model.read(pages, area: scope == .area ? area : nil, newOnly: newOnly) { found in
            guard model.selectedPage == shown else { return }
            selection = found
            area = nil
        }
    }

    @ViewBuilder
    private var selectionActions: some View {
        let visible = words.indices.filter { !words[$0].text.isEmpty }
        if page.strokes.isEmpty {
            caption("No handwriting on this page.")
        } else if let text {
            caption("\(visible.count) words on this page")
            if !text.isCurrent(for: page) { caption("This page has writing that has not been read.") }
        } else {
            caption("This page has not been read yet.")
        }
        HStack {
            Button("Select All") { selection = Set(visible) }
                .disabled(visible.isEmpty)
            Button("Clear") { selection = [] }.disabled(selection.isEmpty)
        }
        HStack {
            Button("Copy") { copy(selectedString) }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(selectedString.isEmpty || correctionFocused.wrappedValue)
            Button("Export .txt…") {
                export(selectedString, name: "\(page.identity.notebook.title) page \(page.identity.page)")
            }.disabled(selectedString.isEmpty)
        }
        preview(selectedString)
        if selection.count == 1, let index = selection.first, words.indices.contains(index) {
            let word = words[index]
            WordEditor(word: word, focused: correctionFocused) { correction in
                model.setCorrection(correction, for: word, page: page.identity)
                if correction == "" { selection = [] }
            }
            // A new editor for each word, so text never carries over between words.
            .id("\(page.identity.key) \(word.minX) \(word.minY) \(word.recognized)")
        }
        let hidden = words.filter { $0.text.isEmpty }
        if !hidden.isEmpty {
            Button("Restore \(hidden.count) hidden") {
                let group = UUID().uuidString
                hidden.forEach { model.setCorrection(nil, for: $0, page: page.identity, group: group) }
            }
        }
        caption("Drag to select; Shift or ⌘-click to adjust. Double-click a word to correct it.")
    }

    @ViewBuilder
    private var multiPageActions: some View {
        let sections = targets.compactMap { target -> String? in
            let string = allText(target)
            guard !string.isEmpty else { return nil }
            return "\(target.identity.notebook.title) · page \(target.identity.page)\n\(string)"
        }
        let combined = sections.joined(separator: "\n\n")
        caption("\(sections.count) of \(targets.count) page(s) have text")
        HStack {
            Button("Copy all") { copy(combined) }.disabled(combined.isEmpty)
            Button("Export .txt…") {
                export(combined, name: scope == .book ? page.identity.notebook.title : "Chosen pages")
            }.disabled(combined.isEmpty)
        }
        preview(combined)
    }

    private func caption(_ string: String) -> some View {
        Text(string).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func preview(_ string: String) -> some View {
        if !string.isEmpty {
            ScrollView {
                Text(string).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 110)
        }
    }

    private func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    private func export(_ string: String, name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(name).txt"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try string.write(to: url, atomically: true, encoding: .utf8)
                exportError = nil
            } catch {
                exportError = "Export failed: \(error.localizedDescription)"
            }
        }
    }
}

private struct WordEditor: View {
    let word: RecognizedWord
    var focused: FocusState<Bool>.Binding
    let setCorrection: (String?) -> Void
    @State private var draft: String

    init(word: RecognizedWord, focused: FocusState<Bool>.Binding, setCorrection: @escaping (String?) -> Void) {
        self.word = word
        self.focused = focused
        self.setCorrection = setCorrection
        _draft = State(initialValue: word.text)
    }

    var body: some View {
        // Saved as you type, so clicking elsewhere never discards an edit.
        TextField("Correct word", text: Binding(get: { draft }, set: { value in
            draft = value
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { setCorrection(trimmed) }
        }))
        .focused(focused)
        .onSubmit { focused.wrappedValue = false }
        HStack {
            Button("Hide") { setCorrection("") }
                .help("Removes a false detection from the text. The ink is unchanged.")
            Button("Revert") {
                draft = word.recognized
                setCorrection(nil)
            }.disabled(word.correction == nil)
        }
        Text("Edits save as you type.").font(.caption).foregroundColor(.secondary)
    }
}
