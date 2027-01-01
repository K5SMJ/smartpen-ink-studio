import AppKit
import InkStudioKit
import SwiftUI

/// The centre canvas: the open book, as large as the window allows.
struct PaperViewport: View {
    let page: InkPage
    let definition: PaperPageDefinition
    let definitions: [UInt32: PaperPageDefinition]
    let importedPages: [InkPage]
    let background: (PageIdentity) -> NSImage?
    let timeline: InkPlaybackTimeline
    let elapsed: Double
    let thickness: Double
    let lineStyle: InkLineStyle
    let styles: [PageIdentity: PageInkStyle]
    let backgroundOpacity: Double
    let binding: BookBinding
    /// Ink on the paper alone, without the book drawn around it.
    let cleanPage: Bool
    let turn: PageTurn
    let displayStyle: BookDisplayStyle
    let showFollowingPages: Bool
    @Binding var fitPage: Bool
    @Binding var zoom: Double
    @Binding var fittedZoom: Double
    let selectPage: (PageIdentity) -> Void
    let textLayer: TextLayer?
    let inkLayer: InkLayer?
    /// Strokes of the selected page drawn complete whatever the playback position.
    let whole: Set<String>
    let dimmed: Set<String>
    @AppStorage(AppTheme.darknessKey) private var darkness = AppTheme.defaultDarkness
    /// The scale the pages were last drawn at; gestures stretch that drawing until they pause.
    @State private var drawnScale: Double?
    @State private var visibleRows = 0...2

    private var bookDefinitions: [UInt32: PaperPageDefinition] { definitions }
    private var rows: [BookSpread] {
        let layout = BookPageLayout(catalogPages: Array(bookDefinitions.keys))
        let all = displayStyle == .spread ? layout.spreads : layout.pages.map { BookSpread(left: nil, right: $0) }
        guard let index = all.firstIndex(where: { $0.pages.contains(page.identity.page) }) else { return [] }
        return showFollowingPages ? Array(all.dropFirst(index)) : [all[index]]
    }

    var body: some View {
        GeometryReader { proxy in
            let book = frame(for: BookSpread(left: nil, right: page.identity.page))
            let sheets = displayStyle == .spread ? 2.0 : 1
            let upright = cleanPage
                ? CGSize(width: book.pageWidth * sheets + BookRow.cleanGap * (sheets - 1), height: book.pageHeight)
                : CGSize(width: book.width, height: book.height)
            let row = turn.size(upright)
            let fitted = max(0.01, min(max(1, proxy.size.width - 48) / row.width,
                                       max(1, proxy.size.height - 40) / (row.height + BookRow.captionSpace)))
            let requested = fitPage ? fitted : zoom
            let scale = drawnScale ?? requested
            let shown = rows
            let stride = row.height + BookRow.captionSpace + BookRow.rowGap
            let natural = CGSize(width: row.width, height: Double(shown.count) * stride - BookRow.rowGap)
            // Another page or notebook starts again at Fit.
            let key = "\(page.identity.notebook.key)-\(shown.first?.id ?? 0)-\(displayStyle.rawValue)-\(showFollowingPages)-\(natural.width)x\(natural.height)"
            PanZoomCanvas(renderScale: scale, natural: natural, viewport: proxy.size, requested: requested,
                          fitting: fitPage, column: showFollowingPages, rowStride: stride,
                          settled: { settledScale, byGesture in
                              drawnScale = settledScale
                              if byGesture { zoom = settledScale; fitPage = false }
                          },
                          showRows: { visibleRows = $0 },
                          content: pages(shown, scale: scale))
                .id(key)
                .onChange(of: key) { _ in fitPage = true; drawnScale = nil; visibleRows = 0...2 }
                .onAppear { fittedZoom = fitted }
                .onChange(of: fitted) { fittedZoom = $0 }
        }
        .background(AppTheme(darkness: darkness).canvas)
    }

    private func pages(_ shown: [BookSpread], scale: Double) -> some View {
        VStack(spacing: BookRow.rowGap * scale) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                // Rows out of view only hold their place.
                if visibleRows.contains(index) {
                    BookRow(row: row, frame: frame(for: row), selected: page.identity,
                            definitions: bookDefinitions, importedPages: importedPages,
                            backgrounds: background, timeline: timeline, elapsed: elapsed, scale: scale,
                            thickness: thickness, lineStyle: lineStyle, styles: styles,
                            backgroundOpacity: backgroundOpacity, cleanPage: cleanPage, turn: turn,
                            selectPage: selectPage, textLayer: textLayer, inkLayer: inkLayer,
                            whole: whole, dimmed: dimmed)
                } else {
                    let frame = frame(for: row)
                    let sheets = displayStyle == .spread ? 2.0 : 1
                    let upright = cleanPage
                        ? CGSize(width: frame.pageWidth * sheets + BookRow.cleanGap * (sheets - 1),
                                 height: frame.pageHeight)
                        : CGSize(width: frame.width, height: frame.height)
                    Color.clear.frame(height: (turn.size(upright).height + BookRow.captionSpace) * scale)
                }
            }
        }
    }

    private func frame(for row: BookSpread) -> BookFrame {
        BookFrame(binding: binding,
                  pageWidth: definition.geometry.widthPoints, pageHeight: definition.geometry.heightPoints,
                  isSpread: displayStyle == .spread, bindsLeft: (row.pages.first ?? 1) % 2 == 1)
    }
}

private enum BookImages {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(_ key: String, svg: () -> String) -> NSImage? {
        if let image = cache.object(forKey: key as NSString) { return image }
        guard let image = NSImage(data: Data(svg().utf8)) else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }
}

private struct BookRow: View {
    static let cleanGap = 12.0
    static let rowGap = 24.0
    /// Room under each book for its page numbers; it scales with the book.
    static let captionSpace = 22.0
    let row: BookSpread
    let frame: BookFrame
    let selected: PageIdentity
    let definitions: [UInt32: PaperPageDefinition]
    let importedPages: [InkPage]
    let backgrounds: (PageIdentity) -> NSImage?
    let timeline: InkPlaybackTimeline
    let elapsed: Double
    let scale: Double
    let thickness: Double
    let lineStyle: InkLineStyle
    let styles: [PageIdentity: PageInkStyle]
    let backgroundOpacity: Double
    let cleanPage: Bool
    let turn: PageTurn
    let selectPage: (PageIdentity) -> Void
    let textLayer: TextLayer?
    let inkLayer: InkLayer?
    let whole: Set<String>
    let dimmed: Set<String>

    var body: some View {
        VStack(spacing: 6 * scale) {
            let upright = cleanPage
                ? CGSize(width: frame.pageWidth * (frame.isSpread ? 2 : 1) + (frame.isSpread ? Self.cleanGap : 0),
                         height: frame.pageHeight)
                : CGSize(width: frame.width, height: frame.height)
            let turned = turn.size(upright)
            Group {
                if cleanPage { plainSheets } else { book }
            }
            .rotationEffect(.degrees(turn.degrees))
            .frame(width: turned.width * scale, height: turned.height * scale)
            caption.font(.system(size: 9 * scale)).foregroundColor(.secondary).lineLimit(1)
                .frame(height: (Self.captionSpace - 6) * scale)
        }
    }

    private var plainSheets: some View {
        HStack(spacing: Self.cleanGap * scale) {
            // A spread keeps each side's place, so single first and last pages do not jump.
            if frame.isSpread {
                plainSide(row.left)
                plainSide(row.right)
            } else {
                sheet(row.pages.first)
            }
        }
    }

    @ViewBuilder
    private func plainSide(_ number: UInt32?) -> some View {
        if number != nil {
            sheet(number)
        } else {
            Color.clear.frame(width: frame.pageWidth * scale, height: frame.pageHeight * scale)
        }
    }

    private var book: some View {
        ZStack(alignment: .topLeading) {
            artwork("cover") { frame.coverSVG }
                .shadow(color: .black.opacity(0.45), radius: 8 * scale, y: 4 * scale)
            if frame.isSpread {
                sheet(row.left).offset(x: frame.leftPageX * scale, y: frame.margin * scale)
                sheet(row.right).offset(x: frame.rightPageX * scale, y: frame.margin * scale)
            } else {
                sheet(row.pages.first).offset(x: frame.leftPageX * scale, y: frame.margin * scale)
            }
            artwork("binding") { frame.bindingSVG }.allowsHitTesting(false)
        }
        .frame(width: frame.width * scale, height: frame.height * scale, alignment: .topLeading)
    }

    /// The selected page is bold; a clean page has no outline to show it.
    private var caption: Text {
        row.pages.enumerated().reduce(Text("")) { text, entry in
            let (index, number) = entry
            let imported = importedPages.contains { $0.identity.notebook == selected.notebook && $0.identity.page == number }
            let label = Text("Page \(number)\(imported ? "" : " — not imported")")
                .fontWeight(cleanPage && number == selected.page ? .bold : .regular)
            return text + Text(index == 0 ? "" : "  |  ") + label
        }
    }

    @ViewBuilder
    private func artwork(_ layer: String, svg: () -> String) -> some View {
        if let image = BookImages.image("\(layer)-\(frame)", svg: svg) {
            Image(nsImage: image).resizable()
                .frame(width: frame.width * scale, height: frame.height * scale)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func sheet(_ number: UInt32?) -> some View {
        if let number, let definition = definitions[number] {
            let identity = PageIdentity(section: selected.section, owner: selected.owner, note: selected.note, page: number)
            let ink = importedPages.first { $0.identity == identity }
            let active = identity == selected
            let pageTimeline = active ? timeline : ink.map { InkPlaybackTimeline(page: $0) }
            let geometry = definition.geometry
            ZStack {
                Color.white
                if let background = backgrounds(identity) {
                    Image(nsImage: background).resizable().opacity(backgroundOpacity)
                }
                if let ink, let pageTimeline {
                    InkPreview(page: ink, timeline: pageTimeline,
                               elapsed: active ? elapsed : pageTimeline.durationSeconds,
                               thickness: thickness, lineStyle: lineStyle, geometry: geometry, zoom: scale,
                               overrides: styles[identity] ?? PageInkStyle(), whole: active ? whole : [],
                               dimmed: active ? dimmed : [])
                }
            }
            .frame(width: geometry.widthPoints * scale, height: geometry.heightPoints * scale)
            .clipped()
            .overlay(Rectangle().stroke(Color.accentColor, lineWidth: active && frame.isSpread && !cleanPage ? 2 : 0))
            .contentShape(Rectangle())
            .onTapGesture { selectPage(identity) }
            .overlay { if active, let textLayer { TextOverlay(layer: textLayer, geometry: geometry, zoom: scale) } }
            .overlay { if active, let inkLayer { InkSelectionOverlay(layer: inkLayer, geometry: geometry, zoom: scale) } }
            .accessibilityLabel("Page \(number), \(ink == nil ? "not imported" : "imported handwriting")")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { selectPage(identity) }
        } else {
            Color(white: 0.82)
                .frame(width: frame.pageWidth * scale, height: frame.pageHeight * scale)
                .overlay(Text("Inside cover").font(.caption).foregroundColor(.black.opacity(0.45)))
        }
    }
}
