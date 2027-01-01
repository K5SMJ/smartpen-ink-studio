import AppKit
import InkStudioKit
import SwiftUI

/// Where each segment of a page sits on the playback timeline.
struct PlacedSegment {
    let segment: InkSequence.Segment
    /// The ends of its writing, where its brackets are.
    let start: Double
    let end: Double

    static func place(_ segments: [InkSequence.Segment], on timeline: InkPlaybackTimeline) -> [PlacedSegment] {
        let times = Dictionary(timeline.strokes.map { ($0.stroke.contentKey, ($0.startSeconds, $0.endSeconds)) },
                               uniquingKeysWith: { first, _ in first })
        return segments.map { segment in
            let placed = segment.strokes.compactMap { times[$0.contentKey] }
            return PlacedSegment(segment: segment, start: placed.map(\.0).min() ?? 0,
                                 end: placed.map(\.1).max() ?? 0)
        }
    }
}

/// Stroke activity and segments over time. Drag the ruler to move the playhead, or click blank space;
/// click or drag across strokes to select ink, click a segment to select it, and drag its brackets to trim.
struct SequenceTrack: View {
    let timeline: InkPlaybackTimeline
    let sequence: InkSequence
    let segments: [PlacedSegment]
    /// The segments showing brackets.
    let current: Set<Int>
    /// Deleted ink that is not being shown; its time stays on the track as blank space.
    let hidden: Set<String>
    let playhead: Double
    let scrub: (Double) -> Void
    let trim: (InkSequence.Segment, Bool, Double) -> Void
    /// The same selection and actions as the canvas.
    let layer: InkLayer
    /// 1 fits the whole page in the width.
    @Binding var zoom: Double
    @State private var drag: Drag?
    @State private var span: ClosedRange<Double>?
    @State private var pinch: Double?
    @StateObject private var position = ScrollPosition()
    /// Set when the zoom bar changed the zoom and places the view itself.
    @State private var byBar = false
    /// The selection last made here, so that only choices made elsewhere scroll the track.
    @State private var own: Set<String> = []

    private struct Bracket {
        let segment: InkSequence.Segment
        let inEnd: Bool
        var seconds: Double
    }
    private enum Drag {
        case scrub, select, segment
        case bracket(Bracket)
    }

    private static let ruler = 18.0, strip = 20.0, activity = 44.0
    private var selection: Set<String> { layer.selection.wrappedValue }
    private var strokes: [InkPlaybackStroke] {
        timeline.strokes.filter { !hidden.contains($0.stroke.contentKey) }
    }

    var body: some View {
        VStack(spacing: 4) {
            timelineView
            zoomBar
        }
    }

    private var timelineView: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width * zoom)
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: false) {
                    track(width: width)
                        .background(ScrollReader(position: position))
                        .frame(width: width, height: Self.ruler + Self.strip + Self.activity)
                        .overlay(alignment: .topLeading) { marker("playhead", at: playhead, width) }
                        .overlay(alignment: .topLeading) {
                            marker("chosen", at: strokes.first {
                                selection.contains($0.stroke.contentKey)
                            }?.startSeconds ?? 0, width)
                        }
                }
                // The zoom bar holds its other end still; every other zoom keeps the playhead in view.
                .onChange(of: zoom) { _ in
                    if byBar {
                        byBar = false
                        DispatchQueue.main.async { position.apply() }
                    } else {
                        scroll.scrollTo("playhead", anchor: .center)
                    }
                }
                .onChange(of: selection) { new in
                    guard new != own, !new.isEmpty, zoom > 1 else { return }
                    DispatchQueue.main.async { scroll.scrollTo("chosen", anchor: .center) }
                }
            }
            .gesture(MagnificationGesture()
                .onChanged { value in
                    let base = pinch ?? zoom
                    pinch = base
                    zoom = min(40, max(1, base * value))
                }
                .onEnded { _ in pinch = nil })
        }
        .frame(height: Self.ruler + Self.strip + Self.activity)
        .accessibilityLabel("Sequencing timeline, \(segments.count) sequences, \(selection.count) strokes selected")
    }

    private var zoomBar: some View {
        TimelineZoomBar(zoom: zoom, start: position.start) { new, left in
            byBar = abs(new - zoom) > 0.00001
            position.scroll(to: left, at: new)
            zoom = new
        }
    }

    /// Somewhere for the scroll view to scroll to.
    private func marker(_ id: String, at seconds: Double, _ width: Double) -> some View {
        Color.clear.frame(width: 1, height: 1).id(id)
            .padding(.leading, max(0, position(seconds, width)))
            .allowsHitTesting(false)
    }

    private func position(_ seconds: Double, _ width: Double) -> Double {
        seconds / max(timeline.durationSeconds, 0.001) * width
    }

    private func seconds(_ x: Double, _ width: Double) -> Double {
        min(1, max(0, x / width)) * timeline.durationSeconds
    }

    private func stroke(at x: Double, _ width: Double) -> InkStroke? {
        let time = seconds(x, width), slack = seconds(4, width)
        // The nearest stroke within a few points.
        func distance(_ entry: InkPlaybackStroke) -> Double {
            max(0, entry.startSeconds - time, time - entry.endSeconds)
        }
        return strokes.min { distance($0) < distance($1) }
            .flatMap { distance($0) <= slack ? $0.stroke : nil }
    }

    /// Brackets are grabbed in the segment strip, clear of the strokes below.
    private func bracket(at point: CGPoint, _ width: Double) -> Bracket? {
        guard point.y >= Self.ruler, point.y < Self.ruler + Self.strip else { return nil }
        let handles = segments.filter { current.contains($0.segment.part) }.flatMap { placed in
            [(Bracket(segment: placed.segment, inEnd: true, seconds: placed.start), 3.0),
             (Bracket(segment: placed.segment, inEnd: false, seconds: placed.end), -3.0)]
        }
        // The grab area leans inwards, so neighbouring segments' brackets stay apart.
        func distance(_ handle: (Bracket, Double)) -> Double {
            abs(point.x - position(handle.0.seconds, width) - handle.1)
        }
        return handles.min { distance($0) < distance($1) }.flatMap { distance($0) <= 7 ? $0.0 : nil }
    }

    private static func color(of stroke: InkStroke) -> Color {
        // Black ink follows the appearance so that it shows in Dark Mode.
        stroke.color & 0xFFFFFF == 0 ? .primary : Color(argb: stroke.color)
    }

    /// A segment written in one chosen color takes it.
    private static func tint(of segment: InkSequence.Segment) -> Color {
        let colors = Set(segment.strokes.map { $0.color & 0xFFFFFF })
        guard colors.count == 1, let only = colors.first, only != 0 else { return .accentColor }
        return Color(argb: only)
    }

    private func track(width: Double) -> some View {
        Canvas { context, size in
            let top = Self.ruler, middle = top + Self.strip, bottom = middle + Self.activity
            // The ruler moves the playhead and is shaded to set it apart from the areas that select.
            context.fill(Path(CGRect(x: 0, y: 0, width: width, height: top)), with: .color(.primary.opacity(0.08)))
            // About one label every 80 points.
            let step = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600]
                .first { position($0, width) >= 80 } ?? 3600
            for tick in stride(from: 0, through: timeline.durationSeconds, by: step) {
                let x = position(tick, width)
                context.fill(Path(CGRect(x: x, y: 10, width: 1, height: 8)), with: .color(.secondary))
                context.draw(Text(Self.time(tick)).font(.system(size: 9)).foregroundColor(.secondary),
                             at: CGPoint(x: x + 3, y: 8), anchor: .leading)
            }
            for (index, placed) in segments.enumerated() {
                let rect = CGRect(x: position(placed.start, width), y: top,
                                  width: max(2, position(placed.end - placed.start, width) - 1), height: Self.strip)
                let chosen = placed.segment.strokes.contains { selection.contains($0.contentKey) }
                context.fill(Path(rect), with: .color(!placed.segment.included ? .gray.opacity(0.25)
                    : Self.tint(of: placed.segment).opacity(chosen ? 0.75 : index % 2 == 0 ? 0.35 : 0.22)))
                if rect.width > 24 {
                    var label = context
                    label.clip(to: Path(rect))
                    label.draw(Text(placed.segment.title).font(.system(size: 10))
                        .strikethrough(!placed.segment.included),
                               at: CGPoint(x: rect.minX + 10, y: rect.midY), anchor: .leading)
                }
                context.fill(Path(CGRect(x: rect.minX, y: top, width: 1, height: Self.strip + Self.activity)),
                             with: .color(.secondary.opacity(0.5)))
            }
            for entry in timeline.strokes {
                let key = entry.stroke.contentKey
                let x = position(entry.startSeconds, width)
                let length = max(1.5, position(entry.endSeconds - entry.startSeconds, width))
                if hidden.contains(key) {
                    // Where deleted ink was.
                    context.fill(Path(CGRect(x: x, y: bottom - 5, width: length, height: 5)),
                                 with: .color(.secondary.opacity(0.7)))
                    continue
                }
                let pressure = Double(entry.stroke.points.reduce(0) { $0 + Int($1.pressure) })
                    / Double(max(1, entry.stroke.points.count))
                let height = 8 + pressure / 255 * (Self.activity - 12)
                let rect = CGRect(x: x, y: bottom - height, width: length, height: height)
                let chosen = selection.contains(key), ghost = layer.ghosts.contains(key)
                // Selection is a solid band and an outline; the bar keeps the ink's own color.
                if chosen {
                    context.fill(Path(CGRect(x: x - 1.5, y: middle, width: length + 3, height: Self.activity)),
                                 with: .color(.accentColor.opacity(0.85)))
                }
                context.fill(Path(rect), with: .color(ghost ? .red.opacity(0.55)
                    : Self.color(of: entry.stroke).opacity(chosen ? 1
                        : sequence.includes(entry.stroke) ? 0.8 : 0.4)))
                if chosen {
                    context.stroke(Path(rect), with: .color(.yellow), lineWidth: 1.5)
                } else if ghost {
                    context.fill(Path(CGRect(x: x, y: bottom - 3, width: length, height: 3)), with: .color(.red))
                } else if !sequence.includes(entry.stroke) {
                    // Unassigned and excluded writing stays plain to see.
                    context.stroke(Path(rect), with: .color(Self.color(of: entry.stroke)), lineWidth: 1)
                }
            }
            if let span {
                context.fill(Path(CGRect(x: position(span.lowerBound, width), y: middle,
                                         width: position(span.upperBound - span.lowerBound, width),
                                         height: Self.activity)), with: .color(.accentColor.opacity(0.2)))
            }
            for placed in segments where current.contains(placed.segment.part) {
                for inEnd in [true, false] {
                    var at = inEnd ? placed.start : placed.end
                    if case .bracket(let held) = drag, held.inEnd == inEnd,
                       held.segment.part == placed.segment.part { at = held.seconds }
                    let x = position(at, width), inward = inEnd ? 1.0 : -1.0
                    var path = Path()
                    path.addLines([CGPoint(x: x + 7 * inward, y: top + 1), CGPoint(x: x + inward, y: top + 1),
                                   CGPoint(x: x + inward, y: bottom - 1), CGPoint(x: x + 7 * inward, y: bottom - 1)])
                    context.stroke(path, with: .color(.orange), lineWidth: 2.5)
                    context.fill(Path(roundedRect: CGRect(x: inEnd ? x : x - 6, y: top + 3, width: 6,
                                                          height: Self.strip - 6), cornerRadius: 2),
                                 with: .color(.orange))
                }
            }
            let head = position(playhead, width)
            context.fill(Path(CGRect(x: head - 0.5, y: 0, width: 1.5, height: bottom)), with: .color(.red))
            var knob = Path()
            knob.addLines([CGPoint(x: head - 5, y: 0), CGPoint(x: head + 5, y: 0), CGPoint(x: head, y: 8)])
            context.fill(knob, with: .color(.red))
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard case .active(let point) = phase else { return NSCursor.arrow.set() }
            if bracket(at: point, width) != nil { return NSCursor.resizeLeftRight.set() }
            (point.y < Self.ruler ? NSCursor.resizeLeftRight
                : point.y < Self.ruler + Self.strip ? .pointingHand : .crosshair).set()
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                if drag == nil { drag = begin(value.startLocation, width) }
                switch drag {
                case .scrub:
                    scrub(seconds(value.location.x, width))
                case .segment where abs(value.translation.width) > 3:
                    drag = .select
                case .select where abs(value.translation.width) > 3:
                    let a = seconds(value.startLocation.x, width), b = seconds(value.location.x, width)
                    span = min(a, b)...max(a, b)
                case .bracket(var held) where abs(value.translation.width) > 1:
                    held.seconds = seconds(value.location.x, width)
                    drag = .bracket(held)
                default: break
                }
            }
            .onEnded { value in
                let plain = NSEvent.modifierFlags.isDisjoint(with: [.shift, .command])
                switch drag {
                case .scrub:
                    break
                case .select:
                    if let span {
                        layer.choose(strokes.filter {
                            $0.startSeconds <= span.upperBound && $0.endSeconds >= span.lowerBound
                        }.map(\.stroke), boxed: true)
                    } else if let picked = stroke(at: value.startLocation.x, width) {
                        layer.choose([picked])
                    } else if plain {
                        // A click on blank space moves the playhead and clears the selection.
                        scrub(seconds(value.location.x, width))
                        layer.choose([])
                    }
                case .segment:
                    if let placed = segment(at: value.startLocation.x, width) {
                        layer.select(placed, among: segments)
                    } else if plain {
                        layer.choose([])
                    }
                case .bracket(let held) where abs(value.translation.width) > 1:
                    trim(held.segment, held.inEnd, held.seconds)
                default: break
                }
                drag = nil
                span = nil
                own = selection
            })
        .overlay(ContextClick { point in
            var under: InkStroke?
            if point.y >= Self.ruler + Self.strip {
                under = stroke(at: point.x, width)
            } else if let placed = segment(at: point.x, width),
                      !placed.segment.strokes.contains(where: { selection.contains($0.contentKey) }) {
                layer.select(placed, among: segments)
            }
            return layer.menu(under: under)
        })
    }

    private func begin(_ point: CGPoint, _ width: Double) -> Drag {
        // Typing in the Segment panel ends here, so that shortcuts work again.
        NSApp.mainWindow?.makeFirstResponder(nil)
        if point.y < Self.ruler { return .scrub }
        if point.y < Self.ruler + Self.strip { return bracket(at: point, width).map(Drag.bracket) ?? .segment }
        return .select
    }

    private func segment(at x: Double, _ width: Double) -> PlacedSegment? {
        let time = seconds(x, width), slack = seconds(2, width)
        return segments.last { $0.start - slack <= time && time <= $0.end + slack }
    }

    static func time(_ seconds: Double) -> String {
        seconds < 60 ? String(format: "%g s", seconds)
            : String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

/// Inspector section listing the page's sequences; the selected one opens to show its times.
struct SegmentPanel: View {
    @ObservedObject var model: HandwritingModel
    /// The page without deleted ink.
    let page: InkPage
    let segments: [PlacedSegment]
    /// The segments the controls act on.
    let current: [PlacedSegment]
    let selection: Set<String>
    let editing: SequenceEditing
    /// Saves these segments' writing as one video.
    let export: ([PlacedSegment]) -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 2) {
                    // By number: a segment's start moves with its in bracket, during a drag too.
                    ForEach(segments, id: \.segment.number) { row($0) }
                }
            }
            .frame(maxHeight: 340)
            .onChange(of: current.first?.segment.number) { number in
                if let number { scroll.scrollTo(number) }
            }
        }
        let included = segments.filter(\.segment.included)
        Text(String(format: "Total included: %.1f s", included.reduce(0) { $0 + max(0, $1.end - $1.start) }))
            .monospacedDigit()
        HStack {
            Button("New Sequence") { editing.add() }
                .disabled(selection.isEmpty || segments.contains {
                    Set($0.segment.strokes.map(\.contentKey)) == selection
                })
                .help("Make a sequence from the first to the last selected stroke (⌘B)")
            Button("Clear") { editing.clearTrim() }
                .disabled(!current.contains { editing.canClear($0.segment) })
                .help("Move the brackets out over the unassigned writing beside the selected sequence (X)")
            Spacer()
            InfoButton("""
                Select ink on the page or timeline, then New Sequence (⌘B).
                With the Sequencer open:
                I / O  set in and out
                X  clear
                ⇧E  include or exclude
                ← →  one frame
                ↑ ↓  previous or next sequence
                K or Space  play
                + − \\  zoom the timeline
                """)
        }
        .controlSize(.small)
        if included.count > 1 {
            Button("Export All Sequences") { export(included) }
                .disabled(model.videoProgress != nil)
                .help("Save the included sequences as one MP4 video")
        }
        if let progress = model.videoProgress {
            HStack {
                ProgressView(value: progress)
                Button("Cancel") { model.videoCancellation.requested = true }.controlSize(.small)
            }
        } else if !model.videoMessage.isEmpty {
            Text(model.videoMessage).font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ placed: PlacedSegment) -> some View {
        let segment = placed.segment
        let chosen = current.contains { $0.segment.part == segment.part }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle("Include \(segment.title) in export", isOn: Binding(get: { segment.included }, set: { on in
                    model.setSequence(page: page.identity) { $0.set(part: segment.part, included: on) }
                }))
                .labelsHidden()
                .help("Include in export (⇧E)")
                Button { editing.select(placed) } label: {
                    Text("\(segment.number)").monospacedDigit().frame(minWidth: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Select this sequence; Shift-click takes a range, ⌘-click adds or removes")
                .accessibilityLabel("Select \(segment.title)")
                TextField(segment.title, text: Binding(get: { segment.name }, set: { name in
                    model.setSequence(page: page.identity, group: "name \(page.identity.key) \(segment.start)") {
                        $0.set(part: segment.part, name: name)
                    }
                }))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Sequence \(segment.number) name")
                Text(String(format: "%.1f s", max(0, placed.end - placed.start)))
                    .monospacedDigit().foregroundColor(.secondary).fixedSize()
                if segments.count > 1 {
                    Button {
                        model.setSequence(page: page.identity) { $0.remove(part: segment.part, of: page) }
                    } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .help("Remove this sequence; its writing is kept, unassigned")
                    .accessibilityLabel("Remove \(segment.title)")
                }
            }
            if chosen, current.count == 1 {
                end("In (s)", placed, inEnd: true)
                end("Out (s)", placed, inEnd: false)
                let written = segment.strokes.first.map {
                    Date(timeIntervalSince1970: Double($0.startMilliseconds) / 1000)
                        .formatted(date: .abbreviated, time: .standard)
                }
                Text("\(segment.strokes.count) strokes · \(written ?? "")")
                    .font(.caption).foregroundColor(.secondary)
            }
            Button("Export Sequence") { export([placed]) }
                .controlSize(.small)
                .disabled(model.videoProgress != nil)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help("Save this sequence as an MP4 video, with the playback speed and pause settings")
                .accessibilityLabel("Export \(segment.title) as video")
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(chosen ? Color.accentColor.opacity(0.3) : Color.primary.opacity(0.04)))
        .contentShape(Rectangle())
        .onTapGesture { editing.select(placed) }
        .id(segment.number)
    }

    /// An in or out time, dragged or typed, which moves the bracket to the nearest stroke.
    private func end(_ label: String, _ placed: PlacedSegment, inEnd: Bool) -> some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            ScrubbableNumber(
                value: inEnd ? placed.start : placed.end,
                // About 300 points of dragging cross the whole segment.
                perPoint: max(0.05, (placed.end - placed.start) / 300),
                range: inEnd ? 0...max(0, placed.end) : placed.start...Double.greatestFiniteMagnitude,
                set: { editing.trim(placed.segment, inEnd, $0, $1) })
                .id("\(placed.segment.number) \(inEnd)")
                .accessibilityLabel(inEnd ? "Sequence in time" : "Sequence out time")
        }
    }
}

extension InkLayer {
    /// Segments select like pages: Shift takes the range, ⌘ toggles one.
    func select(_ placed: PlacedSegment, among segments: [PlacedSegment]) {
        let selected = selection.wrappedValue
        let chosen = segments.indices.filter { index in
            segments[index].segment.strokes.contains { selected.contains($0.contentKey) }
        }
        if NSEvent.modifierFlags.contains(.shift), let first = chosen.first,
           let clicked = segments.firstIndex(where: { $0.segment.part == placed.segment.part }) {
            selection.wrappedValue = Set(segments[min(first, clicked)...max(chosen.last!, clicked)]
                .flatMap { $0.segment.strokes.map(\.contentKey) })
        } else {
            choose(placed.segment.strokes, boxed: true)
        }
    }
}

/// A number changed by dragging it sideways, or typed after a double-click.
struct ScrubbableNumber: View {
    let value: Double
    let perPoint: Double
    let range: ClosedRange<Double>
    /// The new value, and a name shared by every change of one drag.
    let set: (Double, String?) -> Void
    @State private var drag: (from: Double, group: String)?
    @State private var typed: String?
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if typed != nil {
                TextField("Seconds", text: Binding(get: { typed ?? "" }, set: { typed = $0 }))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { typed = nil }
                    .onChange(of: focused) { if !$0 { commit() } }
                    .onAppear { DispatchQueue.main.async { focused = true } }
            } else {
                Text(String(format: "◂ %.1f ▸", value)).monospacedDigit()
                    .foregroundColor(.accentColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { typed = String(format: "%.1f", value) }
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { gesture in
                            let held = drag ?? (value, "scrub \(UUID().uuidString)")
                            drag = held
                            let next = held.from + gesture.translation.width * perPoint
                            set(min(range.upperBound, max(range.lowerBound, next)), held.group)
                        }
                        .onEnded { _ in drag = nil })
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .help("Drag left or right to change; double-click to type")
            }
        }
        .frame(width: 96)
        .accessibilityValue(String(format: "%.1f seconds", value))
        .accessibilityAdjustableAction { direction in
            set(value + (direction == .increment ? 1 : -1) * max(1, perPoint), nil)
        }
    }

    private func commit() {
        guard let text = typed else { return }
        typed = nil
        if let entered = Double(text.replacingOccurrences(of: ",", with: ".")), abs(entered - value) > 0.05 {
            set(entered, nil)
        }
    }
}

/// The edits shared by the Segment panel and the keyboard.
struct SequenceEditing {
    /// A segment from the selected ink.
    let add: () -> Void
    let select: (PlacedSegment) -> Void
    let include: (Bool) -> Void
    let setIn: () -> Void
    let setOut: () -> Void
    let clearTrim: () -> Void
    let canClear: (InkSequence.Segment) -> Bool
    /// Moves a segment's in (true) or out end to the stroke nearest a time; changes sharing a group
    /// undo together.
    let trim: (InkSequence.Segment, Bool, Double, String?) -> Void
}
