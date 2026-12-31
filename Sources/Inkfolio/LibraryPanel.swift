import AppKit
import InkfolioKit
import SwiftUI

/// Left panel: notebooks above, page thumbnails laid out as spreads below.
struct LibraryPanel: View {
    @ObservedObject var model: HandwritingModel
    @AppStorage("neoLegacyOnlyInkThumbnails") private var onlyInk = false
    @AppStorage("neoLegacyShowPaperBackground") private var showPaperBackground = true
    @AppStorage("neoLegacyTextMode") private var textMode = false
    @AppStorage(TextScope.key) private var textScope = TextScope.page
    @State private var anchor: PageIdentity?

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
        let start = anchor.flatMap { $0.notebook == identity.notebook ? $0 : nil } ?? model.selectedPage ?? identity
        let available = model.pages.filter { !$0.strokes.isEmpty }.map(\.identity)
        guard available.contains(identity) else { return }
        model.chosenPages = PageSelection.clicked(identity, in: model.chosenPages, anchor: start,
                                                  available: available, extend: extend, toggle: toggle)
        anchor = extend ? start : identity
        if textMode { textScope = .chosen }
    }

    private func notebookRow(_ notebook: NotebookIdentity) -> some View {
        let selected = model.selectedPage?.notebook == notebook
        return Button {
            if !selected { model.selectedPage = model.pages.first { $0.identity.notebook == notebook }?.identity }
        } label: {
            HStack(spacing: 10) {
                NotebookCover(image: model.notebookCovers[notebook.key])
                VStack(alignment: .leading, spacing: 2) {
                    Text(notebook.title).font(.headline)
                    Text("\(model.pages.filter { $0.identity.notebook == notebook }.count) page(s) with ink")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.3) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Section \(notebook.section), owner \(notebook.owner), notebook \(notebook.note)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var thumbnails: some View {
        let notebook = model.selectedPage?.notebook
        let imported = Dictionary(uniqueKeysWithValues: model.pages.filter { $0.identity.notebook == notebook }
            .map { ($0.identity.page, $0) })
        let catalog = model.paperDefinitions.keys.filter { $0.notebook == notebook }.map(\.page)
        let layout = BookPageLayout(catalogPages: catalog.isEmpty ? Array(imported.keys) : catalog)
        let spreads = onlyInk ? layout.spreads.filter { $0.pages.contains { imported[$0] != nil } } : layout.spreads
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(spreads) { spread in
                        HStack(alignment: .top, spacing: 2) {
                            thumbnail(spread.left, imported: imported)
                            thumbnail(spread.right, imported: imported)
                        }.id(spread.id)
                    }
                }.frame(maxWidth: .infinity)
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
            let definition = model.paperDefinitions[identity]
            let selected = model.selectedPage == identity
            let chosen = model.chosenPages.contains(identity)
            Button { click(identity) } label: {
                VStack(spacing: 2) {
                    PageThumbnail(page: imported[number], geometry: definition?.geometry,
                                  background: showPaperBackground
                                    ? definition?.backgroundFileName.flatMap { model.paperBackgrounds[$0] } : nil,
                                  width: width)
                        .equatable()
                        .overlay(Color.accentColor.opacity(chosen ? 0.3 : 0))
                        .overlay(Rectangle().stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
                    Text("\(number)")
                        .font(.caption2.weight(imported[number] == nil ? .regular : .bold))
                        .foregroundColor(imported[number] == nil ? .secondary : .primary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Page \(number), \(imported[number] == nil ? "not imported" : "imported handwriting")")
            .accessibilityAddTraits(selected || chosen ? .isSelected : [])
            .overlay(alignment: .topTrailing) {
                if chosen || (textMode && textScope == .chosen), imported[number] != nil { tick(identity) }
            }
        } else {
            Color.clear.frame(width: width, height: 1)
        }
    }

    private func tick(_ identity: PageIdentity) -> some View {
        let ticked = model.chosenPages.contains(identity)
        return Button { model.chosenPages.formSymmetricDifference([identity]) } label: {
            Image(systemName: ticked ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundColor(ticked ? .accentColor : .gray)
                .background(Circle().fill(Color.white))
                .padding(4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Select page \(identity.page)")
        .accessibilityAddTraits(ticked ? .isSelected : [])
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
        Text(title.uppercased()).font(.caption.bold()).foregroundColor(.secondary)
    }
}
