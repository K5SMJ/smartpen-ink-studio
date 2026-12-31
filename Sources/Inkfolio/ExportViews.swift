import AppKit
import InkfolioKit
import SwiftUI
import UniformTypeIdentifiers

/// Which writing goes into the files.
enum ExportContent: String, CaseIterable {
    case sequence = "Sequence"
    case page = "Full page"
    case ink = "Selected ink"
    case segments = "Selected segments"
    case chosen = "Chosen pages"
}

/// What the export sheet was opened on.
struct ExportRequest: Identifiable {
    let id = UUID()
    let page: PageIdentity
    let selection: Set<String>
}

struct ExportSheet: View {
    @ObservedObject var model: HandwritingModel
    let request: ExportRequest
    @Environment(\.dismiss) private var dismiss
    @State private var content = ExportContent.sequence
    @State private var settings = InkExportSettings()
    @State private var separateSegments = false
    /// Video preview position, as a part of the whole.
    @State private var position = 1.0
    @State private var progress: Double?
    @State private var cancelled = Cancellation()
    @State private var message = ""

    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var requested: Bool {
            get { lock.lock(); defer { lock.unlock() }; return value }
            set { lock.lock(); defer { lock.unlock() }; value = newValue }
        }
    }

    private struct Job {
        let name: String
        let renderer: InkRenderer
    }

    private var chosenPages: [PageIdentity] {
        model.chosenPages.filter { $0.notebook == request.page.notebook }.sorted()
    }
    private var contents: [ExportContent] {
        ExportContent.allCases.filter {
            switch $0 {
            case .ink, .segments: return !request.selection.isEmpty
            case .chosen: return !chosenPages.isEmpty
            default: return true
            }
        }
    }
    private var splitsBySegment: Bool { separateSegments && (content == .sequence || content == .segments) }

    var body: some View {
        let jobs = makeJobs()
        HStack(alignment: .top, spacing: 16) {
            preview(jobs)
            VStack(alignment: .leading, spacing: 10) {
                Form { options }
                Text(summary(jobs)).font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !message.isEmpty {
                    Text(message).font(.caption).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let progress { ProgressView(value: progress) }
                HStack {
                    Spacer()
                    Button(progress == nil ? "Close" : "Cancel Export") {
                        if progress == nil { dismiss() } else { cancelled.requested = true }
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("Export…") { export(jobs) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(jobs.isEmpty || progress != nil)
                }
            }
            .frame(width: 320)
        }
        .padding(16)
        .onAppear {
            settings = sequence(request.page).output
            if !request.selection.isEmpty { content = .ink }
            if !chosenPages.isEmpty { content = .chosen }
        }
        .onDisappear { cancelled.requested = true }
        .onChange(of: settings) { new in
            var sequence = sequence(request.page)
            guard sequence.output != new else { return }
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
        if content == .sequence || content == .segments {
            Toggle("One file per segment", isOn: $separateSegments)
        }
        Picker("Format", selection: $settings.format) {
            ForEach(InkExportSettings.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        Picker("Bounds", selection: $settings.bounds) {
            ForEach(InkExportSettings.Bounds.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        if settings.bounds == .custom {
            millimetres("Left", \.origin.x)
            millimetres("Top", \.origin.y)
            millimetres("Width", \.size.width)
            millimetres("Height", \.size.height)
        }
        Picker("Aspect ratio", selection: $settings.aspect) {
            Text("Match bounds").tag(0.0)
            Text("16:9").tag(16.0 / 9)
            Text("9:16").tag(9.0 / 16)
            Text("4:3").tag(4.0 / 3)
            Text("1:1").tag(1.0)
        }
        if settings.format == .png || settings.format.isVideo {
            Picker("Longer side", selection: $settings.longEdge) {
                ForEach([1080, 1920, 2560, 3840], id: \.self) { Text("\($0) px").tag($0) }
            }
        }
        Picker("Background", selection: $settings.background) {
            ForEach(InkExportSettings.Background.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        if settings.background == .color {
            ColorPicker("Background colour", selection: Binding(
                get: { CGColor(srgbRed: Double((settings.color >> 16) & 255) / 255,
                               green: Double((settings.color >> 8) & 255) / 255,
                               blue: Double(settings.color & 255) / 255, alpha: 1) },
                set: { settings.color = Self.argb($0) }), supportsOpacity: false)
        }
        if settings.format.isVideo {
            Picker("Frame rate", selection: $settings.framesPerSecond) {
                ForEach([24, 25, 30, 60], id: \.self) { Text("\($0) fps").tag($0) }
            }
            Picker("Writing speed", selection: $settings.speed) {
                ForEach([0.5, 1, 2, 4, 10], id: \.self) { Text("\($0, specifier: "%g")×").tag($0) }
            }
            Picker("Longest pause", selection: $settings.maximumPause) {
                Text("As recorded").tag(nil as Double?)
                ForEach([0.25, 0.5, 1, 2, 5], id: \.self) { Text("\($0, specifier: "%g") s").tag(Optional($0)) }
            }
            seconds("Hold at start", $settings.initialHold)
            seconds("Hold at end", $settings.finalHold)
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

    private func seconds(_ label: String, _ value: Binding<Double>) -> some View {
        Stepper("\(label): \(value.wrappedValue, specifier: "%.1f") s", value: value, in: 0...30, step: 0.5)
    }

    private func preview(_ jobs: [Job]) -> some View {
        VStack {
            ZStack {
                Color.gray.opacity(0.15)
                if let renderer = jobs.first?.renderer,
                   let image = try? renderer.image(at: settings.format.isVideo && position < 1
                        ? renderer.timelineSeconds(atVideo: position * renderer.videoDuration) : nil,
                                                   fitting: 900) {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .background(Checkerboard())
                        .padding(8)
                } else {
                    Text("Nothing to export").foregroundColor(.secondary)
                }
            }
            .frame(width: 460, height: 460)
            .accessibilityLabel("Export preview")
            if settings.format.isVideo {
                Slider(value: $position, in: 0...1).accessibilityLabel("Preview position")
                    .frame(width: 460)
            }
        }
    }

    private func summary(_ jobs: [Job]) -> String {
        guard let renderer = jobs.first?.renderer else { return "No ink matches this content." }
        var parts: [String] = []
        let size = renderer.size
        if settings.format == .png || settings.format.isVideo {
            parts.append("\(Int(size.width)) × \(Int(size.height)) px")
        } else {
            parts.append(String(format: "%.0f × %.0f mm", size.width * 25.4 / 72, size.height * 25.4 / 72))
        }
        if settings.format.isVideo {
            parts.append(String(format: "%.1f s", jobs.reduce(0) { $0 + $1.renderer.videoDuration }))
        }
        if settings.background == .clear, !settings.format.supportsTransparency {
            parts.append("MP4 has no transparency, so white is used")
        }
        if settings.format == .pdf, content == .chosen { parts.append("one PDF, \(jobs.count) pages") }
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
        let geometry = model.paperDefinitions[identity]?.geometry
        return CGRect(x: 0, y: 0, width: geometry?.widthPoints ?? 0, height: geometry?.heightPoints ?? 0)
    }

    private func makeJobs() -> [Job] {
        let identities = content == .chosen ? chosenPages : [request.page]
        return identities.flatMap { identity -> [Job] in
            guard let recorded = model.pages.first(where: { $0.identity == identity }),
                  let definition = model.paperDefinitions[identity] else { return [] }
            let page = model.inked(model.visible(recorded))
            let sequence = sequence(identity)
            let paper = definition.backgroundFileName.flatMap { model.paperBackgrounds[$0] }?
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
            let opacity = UserDefaults.standard.object(forKey: "neoLegacyPaperBackgroundOpacity") as? Double ?? 1

            func job(_ strokes: [InkStroke], _ suffix: String) -> Job? {
                guard !strokes.isEmpty else { return nil }
                let kept = Set(strokes.map(\.contentKey))
                let first = strokes.map(\.startMilliseconds).min()!, last = strokes.map(\.startMilliseconds).max()!
                let renderer = InkRenderer(
                    page: InkPage(identity: identity, strokes: strokes),
                    omitted: page.strokes.filter {
                        !kept.contains($0.contentKey) && $0.startMilliseconds > first && $0.startMilliseconds < last
                    },
                    geometry: definition.geometry, style: model.inkStyles[identity] ?? PageInkStyle(),
                    thickness: model.notebookThickness[identity.notebook] ?? 2.2,
                    lineStyle: model.notebookLineStyles[identity.notebook] ?? .round,
                    settings: settings, paper: paper, paperOpacity: opacity)
                return Job(name: "\(identity.notebook.title) page \(identity.page)\(suffix)", renderer: renderer)
            }

            let wanted: [InkStroke]
            switch content {
            case .page, .chosen: wanted = page.strokes
            case .ink: wanted = page.strokes.filter { request.selection.contains($0.contentKey) }
            case .sequence: wanted = page.strokes.filter(sequence.includes)
            case .segments:
                wanted = sequence.segments(of: page)
                    .filter { $0.strokes.contains { request.selection.contains($0.contentKey) } }
                    .flatMap(\.strokes)
            }
            guard splitsBySegment else {
                // A file made from chosen writing carries the names of the segments it came from.
                var suffix = ""
                if content != .page, content != .chosen {
                    let keys = Set(wanted.map(\.contentKey))
                    let names = sequence.segments(of: page)
                        .filter { !$0.name.isEmpty && $0.strokes.contains { keys.contains($0.contentKey) } }
                        .map(\.name)
                    if !names.isEmpty, names.count <= 3 { suffix = " - " + names.joined(separator: " + ") }
                }
                return [job(wanted, suffix)].compactMap { $0 }
            }
            let keys = Set(wanted.map(\.contentKey))
            return sequence.segments(of: page).compactMap { segment in
                job(segment.strokes.filter { keys.contains($0.contentKey) },
                    " - \(String(format: "%02d", segment.number)) \(segment.title)")
            }
        }
    }

    // MARK: Writing

    private func export(_ jobs: [Job]) {
        message = ""
        let format = settings.format
        let onePDF = format == .pdf && content == .chosen
        if jobs.count == 1 || onePDF {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = safe(onePDF && jobs.count > 1
                ? "\(request.page.notebook.title) pages" : jobs[0].name) + "." + format.fileExtension
            if let type = UTType(filenameExtension: format.fileExtension) { panel.allowedContentTypes = [type] }
            guard panel.runModal() == .OK, let url = panel.url else { return }
            write(onePDF ? [(jobs, url)] : [([jobs[0]], url)], format: format)
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Export \(jobs.count) Files"
            guard panel.runModal() == .OK, let folder = panel.url else { return }
            // Nothing already in the folder is replaced.
            var taken: Set<String> = []
            write(jobs.map { job in
                var name = safe(job.name), number = 1
                var url = folder.appendingPathComponent(name + "." + format.fileExtension)
                while taken.contains(url.path) || FileManager.default.fileExists(atPath: url.path) {
                    number += 1
                    name = "\(safe(job.name)) \(number)"
                    url = folder.appendingPathComponent(name + "." + format.fileExtension)
                }
                taken.insert(url.path)
                return ([job], url)
            }, format: format)
        }
    }

    private func safe(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
    }

    private func write(_ files: [([Job], URL)], format: InkExportSettings.Format) {
        cancelled.requested = false
        progress = 0
        let flag = cancelled
        let work = files.map { (renderers: $0.0.map(\.renderer), url: $0.1) }
        DispatchQueue.global(qos: .userInitiated).async {
            var done = 0
            var result = ""
            do {
                for file in work {
                    if flag.requested { throw CancellationError() }
                    switch format {
                    case .svg: try Data(file.renderers[0].svg().utf8).write(to: file.url, options: .atomic)
                    case .png: try file.renderers[0].png().write(to: file.url, options: .atomic)
                    case .pdf: try InkRenderer.pdf(file.renderers).write(to: file.url, options: .atomic)
                    case .mp4, .proRes:
                        var shown = 0.0
                        try file.renderers[0].writeVideo(to: file.url) { part in
                            let overall = (Double(done) + part) / Double(work.count)
                            if overall - shown > 0.01 || part == 1 {
                                shown = overall
                                DispatchQueue.main.async { if progress != nil { progress = overall } }
                            }
                            return !flag.requested
                        }
                    }
                    done += 1
                }
                result = work.count == 1 ? "Saved \(work[0].url.lastPathComponent)" : "Saved \(done) files"
            } catch is CancellationError {
                result = "Export cancelled" + (done > 0 ? " after \(done) file(s)" : "")
            } catch {
                result = "Export failed: \(error.localizedDescription)"
            }
            DispatchQueue.main.async { progress = nil; message = result }
        }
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
