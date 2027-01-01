import AppKit
import InkStudioKit
import SwiftUI
import UniformTypeIdentifiers

/// Which writing goes into the files.
enum ExportContent: String {
    case page = "Full page"
    case ink = "Selected ink"
    case sequences = "Included sequences"
    case chosen = "Chosen pages"
}

/// What the export sheet was opened on.
struct ExportRequest: Identifiable {
    let id = UUID()
    let page: PageIdentity
    let selection: Set<String>
    let content: ExportContent
}

/// Still pictures and text; animation is exported from the sequences.
private enum StillFormat: String, CaseIterable {
    case png = "PNG", pdf = "PDF", svg = "SVG", txt = "TXT"

    var drawing: InkExportSettings.Format? {
        switch self {
        case .png: return .png
        case .pdf: return .pdf
        case .svg: return .svg
        case .txt: return nil
        }
    }
}

final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var requested: Bool {
        get { lock.lock(); defer { lock.unlock() }; return value }
        set { lock.lock(); defer { lock.unlock() }; value = newValue }
    }
}

private func safeFileName(_ name: String) -> String {
    name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
}

extension HandwritingModel {
    /// A page's kept ink, drawn with its own colors, line and paper.
    func renderer(for identity: PageIdentity, settings: InkExportSettings,
                  including: (InkStroke) -> Bool) -> InkRenderer? {
        guard let recorded = pages.first(where: { $0.identity == identity }) else { return nil }
        let definition = definition(for: identity)
        let turn = paper(for: identity.notebook).turn
        let page = inked(recorded)
        let strokes = page.strokes.filter(including)
        guard let first = strokes.map(\.startMilliseconds).min(),
              let last = strokes.map(\.startMilliseconds).max() else { return nil }
        let kept = Set(strokes.map(\.contentKey))
        let sheet = background(for: identity).flatMap {
            Self.flattened($0, geometry: definition.geometry, turn: turn)
        }
        return InkRenderer(
            page: InkPage(identity: identity, strokes: strokes),
            omitted: page.strokes.filter {
                !kept.contains($0.contentKey) && $0.startMilliseconds > first && $0.startMilliseconds < last
            },
            geometry: definition.geometry, style: inkStyles[identity] ?? PageInkStyle(),
            thickness: notebookThickness[identity.notebook] ?? 2.2,
            lineStyle: notebookLineStyles[identity.notebook] ?? .round,
            settings: settings, paper: sheet,
            paperOpacity: UserDefaults.standard.object(forKey: "neoLegacyPaperBackgroundOpacity") as? Double ?? 1,
            turn: turn)
    }

    /// Paper art turned and laid on white, at print resolution.
    private static func flattened(_ image: NSImage, geometry: PaperGeometry, turn: PageTurn) -> CGImage? {
        let upright = CGSize(width: geometry.widthPoints, height: geometry.heightPoints)
        var proposed = CGRect(x: 0, y: 0, width: upright.width * 4, height: upright.height * 4)
        guard let source = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return nil }
        let drawn = CGSize(width: source.width, height: source.height), output = turn.size(drawn)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(output.width), height: Int(output.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: output))
        context.translateBy(x: output.width / 2, y: output.height / 2)
        // Core Graphics turns counterclockwise.
        context.rotate(by: -turn.degrees * .pi / 180)
        context.draw(source, in: CGRect(x: -drawn.width / 2, y: -drawn.height / 2,
                                        width: drawn.width, height: drawn.height))
        return context.makeImage()
    }

    /// Writes an MP4 of some of a page's ink, played as it is in the app.
    func exportVideo(of strokes: Set<String>, page: PageIdentity, name: String, speed: Double,
                     maximumPause: Double?, plainPaper: Bool) {
        guard videoProgress == nil else { return }
        var settings = InkExportSettings()
        settings.format = .mp4
        settings.speed = speed
        settings.maximumPause = maximumPause
        settings.background = plainPaper ? .clean : .paper
        guard let renderer = renderer(for: page, settings: settings,
                                      including: { strokes.contains($0.contentKey) }) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = safeFileName(name) + ".mp4"
        panel.allowedContentTypes = [.mpeg4Movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        videoMessage = ""
        videoProgress = 0
        let flag = videoCancellation
        flag.requested = false
        DispatchQueue.global(qos: .userInitiated).async {
            let result: String
            do {
                var shown = 0.0
                try renderer.writeVideo(to: url) { part in
                    if part - shown > 0.01 || part == 1 {
                        shown = part
                        DispatchQueue.main.async { if self.videoProgress != nil { self.videoProgress = part } }
                    }
                    return !flag.requested
                }
                result = "Saved \(url.lastPathComponent)"
            } catch is CancellationError {
                result = "Export canceled"
            } catch {
                result = "Export failed: \(error.localizedDescription)"
            }
            DispatchQueue.main.async {
                self.videoProgress = nil
                self.videoMessage = result
            }
        }
    }
}

struct ExportSheet: View {
    @ObservedObject var model: HandwritingModel
    let request: ExportRequest
    @Environment(\.dismiss) private var dismiss
    @State private var content: ExportContent
    @State private var format = StillFormat.png
    @State private var settings = InkExportSettings()
    @State private var separateSequences = false
    @State private var message = ""

    init(model: HandwritingModel, request: ExportRequest) {
        self.model = model
        self.request = request
        _content = State(initialValue: request.content)
    }

    private struct Job {
        let name: String
        let renderer: InkRenderer
    }

    private var chosenPages: [PageIdentity] {
        model.chosenPages.filter { $0.notebook == request.page.notebook }.sorted()
    }
    private var contents: [ExportContent] {
        var result = [ExportContent.page]
        if !request.selection.isEmpty { result.append(.ink) }
        if sequence(request.page).parts != InkSequence().parts { result.append(.sequences) }
        if !chosenPages.isEmpty { result.append(.chosen) }
        return result
    }
    private var identities: [PageIdentity] { content == .chosen ? chosenPages : [request.page] }

    var body: some View {
        let jobs = format == .txt ? [] : makeJobs()
        let text = format == .txt ? recognizedText() : ""
        let empty = format == .txt ? text.isEmpty : jobs.isEmpty
        HStack(alignment: .top, spacing: 16) {
            preview(jobs, text)
            VStack(alignment: .leading, spacing: 10) {
                Form { options }
                Text(summary(jobs, text)).font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !message.isEmpty {
                    Text(message).font(.caption).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Export…") {
                        if format == .txt { exportText(text) } else { export(jobs) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(empty)
                }
            }
            .frame(width: 320)
        }
        .padding(16)
        .onAppear {
            let saved = sequence(request.page).output.format
            format = StillFormat.allCases.first { $0.drawing == saved } ?? .png
            loadSettings()
            loadText()
        }
        .onChange(of: content) { _ in
            loadSettings()
            loadText()
        }
        .onChange(of: format) { new in
            message = ""
            if let drawing = new.drawing { settings.format = drawing }
        }
        .onChange(of: settings) { new in
            // A cut-out of selected ink does not change how the page is usually exported.
            var sequence = sequence(request.page)
            guard content != .ink, sequence.output != new else { return }
            sequence.output = new
            model.saveSequence(sequence, for: request.page)
        }
    }

    @ViewBuilder
    private var options: some View {
        Picker("Content", selection: $content) {
            ForEach(contents, id: \.self) {
                Text($0 == .chosen ? "Chosen pages (\(chosenPages.count))" : $0.rawValue).tag($0)
            }
        }
        if content == .sequences, format != .txt {
            Toggle("One file per sequence", isOn: $separateSequences)
        }
        Picker("Format", selection: $format) {
            ForEach(StillFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        if format != .txt {
            Picker("Area", selection: $settings.bounds) {
                ForEach(InkExportSettings.Bounds.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if settings.bounds == .custom {
                millimetres("Left", \.origin.x)
                millimetres("Top", \.origin.y)
                millimetres("Width", \.size.width)
                millimetres("Height", \.size.height)
            }
            Picker("Aspect ratio", selection: $settings.aspect) {
                Text("Match area").tag(0.0)
                Text("16:9").tag(16.0 / 9)
                Text("9:16").tag(9.0 / 16)
                Text("4:3").tag(4.0 / 3)
                Text("1:1").tag(1.0)
            }
            if format == .png {
                Picker("Size (longer side)", selection: $settings.longEdge) {
                    ForEach([1080, 1920, 2560, 3840], id: \.self) { Text("\($0) px").tag($0) }
                }
            }
            Picker("Background", selection: $settings.background) {
                ForEach(InkExportSettings.Background.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if settings.background == .color {
                ColorPicker("Background color", selection: Binding(
                    get: { CGColor(srgbRed: Double((settings.color >> 16) & 255) / 255,
                                   green: Double((settings.color >> 8) & 255) / 255,
                                   blue: Double(settings.color & 255) / 255, alpha: 1) },
                    set: { settings.color = Self.argb($0) }), supportsOpacity: false)
            }
        }
    }

    private func millimetres(_ label: String, _ path: WritableKeyPath<CGRect, CGFloat>) -> some View {
        let rect = settings.custom.width > 0 && settings.custom.height > 0 ? settings.custom : pageRect(request.page)
        return TextField("\(label) (mm)", value: Binding(
            get: { (rect[keyPath: path] * 25.4 / 72 * 10).rounded() / 10 },
            set: { value in
                var changed = rect
                changed[keyPath: path] = max(0, value) * 72 / 25.4
                settings.custom = changed
            }), format: .number)
    }

    private func preview(_ jobs: [Job], _ text: String) -> some View {
        ZStack {
            Color.gray.opacity(0.15)
            if format == .txt, !text.isEmpty {
                ScrollView {
                    Text(text).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
            } else if let renderer = jobs.first?.renderer, let image = try? renderer.image(at: nil, fitting: 900) {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .background(Checkerboard())
                    .padding(8)
            } else {
                Text("Nothing to export").foregroundColor(.secondary)
            }
        }
        .frame(width: 460, height: 460)
        .accessibilityLabel("Export preview")
    }

    private func summary(_ jobs: [Job], _ text: String) -> String {
        if format == .txt {
            return text.isEmpty
                ? "No recognized text. Close this, open Text in the right panel and read the page first."
                : "Recognized text, with your corrections."
        }
        guard let renderer = jobs.first?.renderer else { return "No ink matches this content." }
        var parts: [String] = []
        let size = renderer.size
        if format == .png {
            parts.append("\(Int(size.width)) × \(Int(size.height)) px")
        } else {
            parts.append(String(format: "%.0f × %.0f mm", size.width * 25.4 / 72, size.height * 25.4 / 72))
        }
        if format == .pdf, content == .chosen { parts.append("one PDF, \(jobs.count) pages") }
        else if jobs.count > 1 { parts.append("\(jobs.count) files; preview shows the first") }
        return parts.joined(separator: " · ")
    }

    private static func argb(_ color: CGColor) -> UInt32 {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: space, intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count >= 3 else { return 0xFF00_0000 }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((max(0, min(1, value)) * 255).rounded()) }
        return 0xFF00_0000 | byte(parts[0]) << 16 | byte(parts[1]) << 8 | byte(parts[2])
    }

    private func sequence(_ identity: PageIdentity) -> InkSequence {
        model.sequences[identity] ?? InkSequence()
    }

    private func pageRect(_ identity: PageIdentity) -> CGRect {
        let geometry = model.definition(for: identity).geometry
        let size = model.paper(for: identity.notebook).turn.size(
            CGSize(width: geometry.widthPoints, height: geometry.heightPoints))
        return CGRect(origin: .zero, size: size)
    }

    private func wants(_ stroke: InkStroke, on identity: PageIdentity) -> Bool {
        switch content {
        case .page, .chosen: return true
        case .ink: return request.selection.contains(stroke.contentKey)
        case .sequences: return sequence(identity).includes(stroke)
        }
    }

    private func pageName(_ identity: PageIdentity) -> String {
        "\(identity.notebook.title) page \(identity.page)"
    }

    private func makeJobs() -> [Job] {
        identities.flatMap { identity -> [Job] in
            func job(_ suffix: String, _ including: (InkStroke) -> Bool) -> Job? {
                model.renderer(for: identity, settings: settings, including: including)
                    .map { Job(name: pageName(identity) + suffix, renderer: $0) }
            }
            guard content == .sequences, separateSequences else {
                return [job("") { wants($0, on: identity) }].compactMap { $0 }
            }
            guard let recorded = model.pages.first(where: { $0.identity == identity }) else { return [] }
            return sequence(identity).segments(of: model.inked(recorded)).compactMap { segment in
                let keys = Set(segment.strokes.filter { wants($0, on: identity) }.map(\.contentKey))
                return job(" - \(String(format: "%02d", segment.number)) \(segment.title)") {
                    keys.contains($0.contentKey)
                }
            }
        }
    }

    /// The page's usual choices; selected ink starts as a transparent cut-out.
    private func loadSettings() {
        var loaded = sequence(request.page).output
        loaded.format = format.drawing ?? .png
        if content == .ink {
            loaded.bounds = .content
            loaded.background = .clear
        }
        settings = loaded
    }

    // MARK: Text

    private func loadText() {
        for identity in identities { _ = model.loadSavedText(identity) }
    }

    private func recognizedText() -> String {
        identities.compactMap { identity -> String? in
            guard let recorded = model.pages.first(where: { $0.identity == identity }),
                  let text = model.shownText(identity) else { return nil }
            let page = model.visible(recorded)
            let unwanted = Set(page.strokes.filter { !wants($0, on: identity) }.map(\.contentKey))
            let shown = text.hiding(unwanted, of: page)
            let string = shown.string(for: Set(shown.words.indices))
            guard !string.isEmpty else { return nil }
            return content == .chosen ? "\(identity.notebook.title) · page \(identity.page)\n\(string)" : string
        }
        .joined(separator: "\n\n")
    }

    // MARK: Writing

    private func savePanel(_ name: String, _ fileExtension: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = safeFileName(name) + "." + fileExtension
        if let type = UTType(filenameExtension: fileExtension) { panel.allowedContentTypes = [type] }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private var combinedName: String {
        content == .chosen && chosenPages.count > 1
            ? "\(request.page.notebook.title) pages" : pageName(identities.first ?? request.page)
    }

    private func exportText(_ text: String) {
        guard let url = savePanel(combinedName, "txt") else { return }
        write { try Data((text + "\n").utf8).write(to: url, options: .atomic); return "Saved \(url.lastPathComponent)" }
    }

    private func export(_ jobs: [Job]) {
        guard let drawing = format.drawing else { return }
        let onePDF = drawing == .pdf && content == .chosen
        if jobs.count == 1 || onePDF {
            guard let url = savePanel(jobs.count > 1 ? combinedName : jobs[0].name, drawing.fileExtension)
            else { return }
            write {
                try data(for: jobs.map(\.renderer), drawing).write(to: url, options: .atomic)
                return "Saved \(url.lastPathComponent)"
            }
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Export \(jobs.count) Files"
            guard panel.runModal() == .OK, let folder = panel.url else { return }
            write {
                // Nothing already in the folder is replaced.
                for job in jobs {
                    var number = 1
                    var url = folder.appendingPathComponent(safeFileName(job.name) + "." + drawing.fileExtension)
                    while FileManager.default.fileExists(atPath: url.path) {
                        number += 1
                        url = folder.appendingPathComponent(
                            "\(safeFileName(job.name)) \(number).\(drawing.fileExtension)")
                    }
                    try data(for: [job.renderer], drawing).write(to: url, options: .atomic)
                }
                return "Saved \(jobs.count) files"
            }
        }
    }

    private func data(for renderers: [InkRenderer], _ drawing: InkExportSettings.Format) throws -> Data {
        switch drawing {
        case .svg: return Data(renderers[0].svg().utf8)
        case .pdf: return try InkRenderer.pdf(renderers)
        default: return try renderers[0].png()
        }
    }

    private func write(_ work: () throws -> String) {
        do { message = try work() }
        catch { message = "Export failed: \(error.localizedDescription)" }
    }
}

private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            for row in 0..<Int(size.height / 10 + 1) {
                for column in stride(from: row % 2, to: Int(size.width / 10 + 1), by: 2) {
                    context.fill(Path(CGRect(x: column * 10, y: row * 10, width: 10, height: 10)),
                                 with: .color(.gray.opacity(0.35)))
                }
            }
        }
    }
}
