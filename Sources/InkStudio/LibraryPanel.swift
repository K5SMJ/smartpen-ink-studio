import AppKit
import InkStudioKit
import SwiftUI

/// Left panel: notebooks above, page thumbnails laid out as spreads below.
struct LibraryPanel: View {
    @ObservedObject var model: HandwritingModel
    @AppStorage("neoLegacyOnlyInkThumbnails") private var onlyInk = false
    @AppStorage("neoLegacyTextMode") private var textMode = false
    @AppStorage(TextScope.key) private var textScope = TextScope.page
    @State private var anchor: PageIdentity?
    @State private var renaming: NotebookIdentity?
    @State private var newName = ""
    @FocusState private var nameFocused: Bool

    private var notebooks: [NotebookIdentity] { Set(model.pages.map { $0.identity.notebook }).sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PanelHeader("Notebooks")
            ForEach(notebooks, id: \.self) { notebookRow($0) }
            if notebooks.isEmpty { Text("Nothing imported yet").font(.caption).foregroundColor(.secondary) }
            Divider()
            HStack {
                PanelHeader("Pages")
                Spacer()
                Picker("Pages shown", selection: $onlyInk) {
                    Text("All").tag(false)
                    Text("With ink").tag(true)
                }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
            }
            thumbnails
            if !model.chosenPages.isEmpty { selectionBar }
        }
        .padding(10)
    }

    private var selectionBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            Text("\(model.chosenPages.count) page(s) selected").font(.caption)
            HStack {
                if !(textMode && textScope == .chosen) {
                    Button("Use for Text") { textMode = true; textScope = .chosen }
                        .help("Opens Text with these pages chosen. Nothing is read until you click Read.")
                }
                Button("Clear") { model.chosenPages = []; anchor = nil }
            }.controlSize(.small)
        }
    }

    /// Click opens a page; Shift-click selects a range; ⌘-click adds or removes one.
    private func click(_ identity: PageIdentity) {
        let flags = NSEvent.modifierFlags
        let extend = flags.contains(.shift)
        let toggle = flags.contains(.command)
        guard extend || toggle else {
            model.chosenPages = []
            anchor = nil
            model.selectedPage = identity
            return
        }
        // A range left over from a cleared selection starts again at the open page.
        let kept = model.chosenPages.isEmpty ? nil : anchor
        let start = kept.flatMap { $0.notebook == identity.notebook ? $0 : nil } ?? model.selectedPage ?? identity
        let available = model.pages.filter(model.hasInk).map(\.identity)
        guard available.contains(identity) else { return }
        model.chosenPages = PageSelection.clicked(identity, in: model.chosenPages, anchor: start,
                                                  available: available, extend: extend, toggle: toggle)
        anchor = extend ? start : identity
        if textMode { textScope = .chosen }
    }

    @ViewBuilder
    private func notebookRow(_ notebook: NotebookIdentity) -> some View {
        if renaming == notebook {
            notebookLabel(notebook)
        } else {
            Button {
                model.open(notebook)
            } label: {
                notebookLabel(notebook)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture(count: 2).onEnded { startRenaming(notebook) })
            .contextMenu { Button("Rename") { startRenaming(notebook) } }
            .help("Double-click to rename. Section \(notebook.section), owner \(notebook.owner), "
                  + "notebook \(notebook.note)")
            .accessibilityAddTraits(model.selectedPage?.notebook == notebook ? .isSelected : [])
            .accessibilityAction(named: "Rename") { startRenaming(notebook) }
        }
    }

    private func notebookLabel(_ notebook: NotebookIdentity) -> some View {
        let selected = model.selectedPage?.notebook == notebook
        return HStack(spacing: 10) {
            NotebookCover(image: model.notebookCovers[notebook.key])
            VStack(alignment: .leading, spacing: 2) {
                if renaming == notebook {
                    TextField("Notebook name", text: $newName)
                        .font(.headline)
                        .focused($nameFocused)
                        .onAppear { DispatchQueue.main.async { nameFocused = true } }
                        .onSubmit(finishRenaming)
                        .onExitCommand { renaming = nil }
                        .onChange(of: nameFocused) { if !$0 { finishRenaming() } }
                        .onChange(of: model.selectedPage) { _ in finishRenaming() }
                } else {
                    Text(notebook.title).font(.headline)
                }
                Text("\(model.pages.filter { $0.identity.notebook == notebook && model.hasInk($0) }.count) page(s) with ink")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.3) : .clear))
        .contentShape(Rectangle())
    }

    private func startRenaming(_ notebook: NotebookIdentity) {
        finishRenaming()
        newName = notebook.title
        renaming = notebook
    }

    private func finishRenaming() {
        guard let notebook = renaming else { return }
        renaming = nil
        notebook.rename(newName)
        // Names appear outside this panel too.
        model.objectWillChange.send()
    }

    private var thumbnails: some View {
        let notebook = model.selectedPage?.notebook
        let definitions = notebook.map(model.definitions) ?? [:]
        let imported = Dictionary(uniqueKeysWithValues: model.pages.filter { $0.identity.notebook == notebook }
            .map { ($0.identity.page, $0) })
        let layout = BookPageLayout(catalogPages: Array(definitions.keys))
        let spreads = onlyInk ? layout.spreads.filter { $0.pages.contains { imported[$0].map(model.hasInk) == true } }
            : layout.spreads
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(spreads) { spread in
                        HStack(alignment: .top, spacing: 2) {
                            thumbnail(spread.left, imported: imported)
                            thumbnail(spread.right, imported: imported)
                        }.id(spread.id)
                    }
                }
                .frame(maxWidth: .infinity)
                // Clicking between thumbnails deselects, as in Finder.
                .contentShape(Rectangle())
                .onTapGesture { model.chosenPages = [] }
            }
            .onAppear { scroll(proxy, to: model.selectedPage) }
            .onChange(of: model.selectedPage) { scroll(proxy, to: $0) }
        }
        .id(notebook)
    }

    /// Spread rows are identified by their left (even) page; page 1 stands alone.
    private func scroll(_ proxy: ScrollViewProxy, to identity: PageIdentity?) {
        guard let page = identity?.page else { return }
        // The lazy list has no size on its first pass, so scroll after layout settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            proxy.scrollTo(page == 1 ? 1 : page - page % 2, anchor: .center)
        }
    }

    @ViewBuilder
    private func thumbnail(_ number: UInt32?, imported: [UInt32: InkPage]) -> some View {
        let width = 96.0
        if let number, let notebook = model.selectedPage?.notebook {
            let identity = PageIdentity(section: notebook.section, owner: notebook.owner, note: notebook.note, page: number)
            let definition = model.definition(for: identity)
            let selected = model.selectedPage == identity
            let chosen = model.chosenPages.contains(identity)
            // One outline: the multiple selection if there is one in this notebook, else the open page.
            let outlined = model.chosenPages.contains { $0.notebook == notebook } ? chosen : selected
            Button { click(identity) } label: {
                VStack(spacing: 2) {
                    PageThumbnail(page: imported[number].map(model.inked), geometry: definition.geometry,
                                  background: model.background(for: identity),
                                  width: width)
                        .equatable()
                        .overlay(Rectangle().stroke(outlined ? Color.accentColor : .clear, lineWidth: 3))
                    Text("\(number)")
                        .font(.caption2.weight(imported[number] == nil ? .regular : .bold))
                        .foregroundColor(imported[number] == nil ? .secondary : .primary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Page \(number), \(imported[number] == nil ? "not imported" : "imported handwriting")")
            .accessibilityAddTraits(outlined ? .isSelected : [])
        } else {
            Color.clear.frame(width: width, height: 1)
        }
    }
}

private struct PageThumbnail: View, Equatable {
    let page: InkPage?
    let geometry: PaperGeometry?
    let background: NSImage?
    let width: Double

    var body: some View {
        let height = geometry.map { width * $0.heightPoints / $0.widthPoints } ?? width * 1.4
        ZStack {
            Color.white
            if let background { Image(nsImage: background).resizable() }
            if let page, let geometry {
                let zoom = width / geometry.widthPoints
                let timeline = InkPlaybackTimeline(page: page)
                InkPreview(page: page, timeline: timeline, elapsed: timeline.durationSeconds,
                           thickness: 0.8 / zoom, lineStyle: .round, geometry: geometry, zoom: zoom)
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }
}

struct NotebookCover: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.2))
            }
        }
        .frame(width: 52, height: 78)
        .accessibilityHidden(true)
    }
}

struct PanelHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased()).font(.caption.bold()).foregroundColor(.primary.opacity(0.75))
    }
}
