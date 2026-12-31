import AppKit
import InkfolioKit
import SwiftUI

/// Where each segment of a page sits on the playback timeline.
struct PlacedSegment {
    let segment: InkSequence.Segment
    let start: Double
    let end: Double
    /// Where its brackets are: the ends of the writing it keeps.
    let inSeconds: Double
    let outSeconds: Double

    static func place(_ segments: [InkSequence.Segment], on timeline: InkPlaybackTimeline) -> [PlacedSegment] {
        let times = Dictionary(timeline.strokes.map { ($0.stroke.contentKey, ($0.startSeconds, $0.endSeconds)) },
                               uniquingKeysWith: { first, _ in first })
        let begins = segments.map { $0.strokes.first.flatMap { times[$0.contentKey]?.0 } ?? 0 }
        return segments.indices.map { index in
            let segment = segments[index], kept = segment.kept
            let start = index == 0 ? 0 : begins[index]
            let end = index + 1 < segments.count ? begins[index + 1] : timeline.durationSeconds
            return PlacedSegment(
                segment: segment, start: start, end: end,
                inSeconds: segment.inPoint == nil ? start
                    : kept.first.flatMap { times[$0.contentKey]?.0 } ?? end,
                outSeconds: segment.outPoint == nil ? end
                    : kept.last.flatMap { times[$0.contentKey]?.1 } ?? start)
        }
    }
}

/// Stroke activity and segments over time. Drag the ruler or blank space to move the playhead; click or
/// drag across strokes to select ink, click a segment to select it, and drag its brackets to trim it.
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
        GeometryReader { proxy in
            let width = max(1, proxy.size.width * zoom)
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: true) {
                    track(width: width)
                        .frame(width: width, height: Self.ruler + Self.strip + Self.activity)
                        .overlay(alignment: .topLeading) { marker("playhead", at: playhead, width) }
                        .overlay(alignment: .topLeading) {
                            marker("chosen", at: strokes.first {
                                selection.contains($0.stroke.contentKey)
                            }?.startSeconds ?? 0, width)
                        }
                }
                .onChange(of: zoom) { _ in scroll.scrollTo("playhead", anchor: .center) }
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
        .frame(height: Self.ruler + Self.strip + Self.activity + 12)
        .accessibilityLabel("Sequencing timeline, \(segments.count) segments, \(selection.count) strokes selected")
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
            [(Bracket(segment: placed.segment, inEnd: true, seconds: placed.inSeconds), 3.0),
             (Bracket(segment: placed.segment, inEnd: false, seconds: placed.outSeconds), -3.0)]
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

    /// A segment written in one chosen colour takes it.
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
                    context.fill(Path(CGRect(x: x, y: bottom - 2, width: length, height: 2)),
                                 with: .color(.secondary.opacity(0.35)))
                    continue
                }
                let pressure = Double(entry.stroke.points.reduce(0) { $0 + Int($1.pressure) })
                    / Double(max(1, entry.stroke.points.count))
                let height = 8 + pressure / 255 * (Self.activity - 12)
                let rect = CGRect(x: x, y: bottom - height, width: length, height: height)
                let chosen = selection.contains(key), ghost = layer.ghosts.contains(key)
                // Selection is marked around the bar, which keeps the ink's own colour.
                if chosen {
                    context.fill(Path(CGRect(x: x - 1, y: middle, width: length + 2, height: Self.activity)),
                                 with: .color(.accentColor.opacity(0.3)))
                }
                context.fill(Path(rect), with: .color(ghost ? .red.opacity(0.55)
                    : Self.color(of: entry.stroke).opacity(sequence.includes(entry.stroke) ? 0.8 : 0.18)))
                if chosen || ghost {
                    context.fill(Path(CGRect(x: x, y: bottom - 3, width: length, height: 3)),
                                 with: .color(ghost ? .red : .accentColor))
                }
            }
            if let span {
                context.fill(Path(CGRect(x: position(span.lowerBound, width), y: middle,
                                         width: position(span.upperBound - span.lowerBound, width),
                                         height: Self.activity)), with: .color(.accentColor.opacity(0.2)))
            }
            for placed in segments {
                let shown = current.contains(placed.segment.part)
                guard shown || placed.segment.trimmed else { continue }
                for inEnd in [true, false] {
                    var at = inEnd ? placed.inSeconds : placed.outSeconds
                    if case .bracket(let held) = drag, held.inEnd == inEnd,
                       held.segment.part == placed.segment.part { at = held.seconds }
                    let x = position(at, width), inward = inEnd ? 1.0 : -1.0
                    var path = Path()
                    path.addLines([CGPoint(x: x + 7 * inward, y: top + 1), CGPoint(x: x + inward, y: top + 1),
                                   CGPoint(x: x + inward, y: bottom - 1), CGPoint(x: x + 7 * inward, y: bottom - 1)])
                    context.stroke(path, with: .color(.orange.opacity(shown ? 1 : 0.5)), lineWidth: shown ? 2.5 : 1.5)
                    if shown {
                        context.fill(Path(roundedRect: CGRect(x: inEnd ? x : x - 6, y: top + 3, width: 6,
                                                              height: Self.strip - 6), cornerRadius: 2),
                                     with: .color(.orange))
                    }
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
                : point.y < Self.ruler + Self.strip ? .pointingHand
                : stroke(at: point.x, width) == nil ? .resizeLeftRight : .crosshair).set()
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                if drag == nil { drag = begin(value.startLocation, width) }
                switch drag {
                case .scrub:
                    scrub(seconds(value.location.x, width))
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
                    // A click on blank space also clears the selection.
                    if value.startLocation.y >= Self.ruler, abs(value.translation.width) <= 3, plain {
                        layer.choose([])
                    }
                case .select:
                    if let span {
                        layer.choose(strokes.filter {
                            $0.startSeconds <= span.upperBound && $0.endSeconds >= span.lowerBound
                        }.map(\.stroke), boxed: true)
                    } else {
                        let picked = stroke(at: value.startLocation.x, width)
                        if picked != nil || plain { layer.choose([picked].compactMap { $0 }) }
                    }
                case .segment:
                    if let placed = segment(at: value.startLocation.x, width) { select(placed) }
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
                select(placed)
            }
            return layer.menu(under: under)
        })
    }

    private func begin(_ point: CGPoint, _ width: Double) -> Drag {
        // Typing in the Segment panel ends here, so that shortcuts work again.
        NSApp.mainWindow?.makeFirstResponder(nil)
        if point.y < Self.ruler { return .scrub }
        if point.y < Self.ruler + Self.strip { return bracket(at: point, width).map(Drag.bracket) ?? .segment }
        let selects = !NSEvent.modifierFlags.isDisjoint(with: [.shift, .command])
        return selects || stroke(at: point.x, width) != nil ? .select : .scrub
    }

    private func segment(at x: Double, _ width: Double) -> PlacedSegment? {
        segments.last { $0.start <= seconds(x, width) }
    }

    /// Segments select like pages: Shift takes the range, ⌘ toggles one.
    private func select(_ placed: PlacedSegment) {
        let chosen = segments.indices.filter { index in
            segments[index].segment.strokes.contains { selection.contains($0.contentKey) }
        }
        if NSEvent.modifierFlags.contains(.shift), let first = chosen.first,
           let clicked = segments.firstIndex(where: { $0.segment.part == placed.segment.part }) {
            layer.selection.wrappedValue = Set(segments[min(first, clicked)...max(chosen.last!, clicked)]
                .flatMap { $0.segment.strokes.map(\.contentKey) })
        } else {
            layer.choose(placed.segment.strokes, boxed: true)
        }
    }

    static func time(_ seconds: Double) -> String {
        seconds < 60 ? String(format: "%g s", seconds)
            : String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

/// Inspector section for the selected segments, or the one under the playhead.
struct SegmentPanel: View {
    @ObservedObject var model: HandwritingModel
    /// The page without deleted ink.
    let page: InkPage
    /// The segments the controls act on.
    let current: [PlacedSegment]
    let editing: SequenceEditing
    @AppStorage("inkfolioSegmentPause") private var pause = 2.0

    var body: some View {
        if let only = current.first, current.count == 1 {
            TextField(only.segment.title, text: Binding(get: { only.segment.name }, set: { name in
                model.setSequence(page: page.identity, group: "name \(page.identity.key) \(only.segment.start)") {
                    $0.set(part: only.segment.part, name: name)
                }
            }))
            .accessibilityLabel("Segment name")
        } else {
            Text("\(current.count) segments")
        }
        if let first = current.first, let last = current.last {
            Toggle("Include in export", isOn: Binding(get: { current.allSatisfy(\.segment.included) },
                                                      set: { editing.include($0) }))
                .help("Excluded writing stays in the notebook (⇧E)")
            if current.count == 1 {
                end("In (s)", first, inEnd: true)
                end("Out (s)", first, inEnd: false)
            }
            row("Duration", String(format: "%.1f s", current.reduce(0) {
                $0 + max(0, $1.outSeconds - $1.inSeconds)
            }))
            row("Strokes", "\(current.reduce(0) { $0 + $1.segment.kept.count })")
            if let written = first.segment.strokes.first?.startMilliseconds {
                row("Written", Date(timeIntervalSince1970: Double(written) / 1000)
                    .formatted(date: .abbreviated, time: .standard))
            }
            HStack {
                Button("Set In") { editing.setIn() }.help("Start this segment at the playhead (I)")
                Button("Set Out") { editing.setOut() }.help("End this segment at the playhead (O)")
                Button("Clear") { editing.clearTrim() }
                    .disabled(!current.contains { $0.segment.trimmed })
                    .help("Remove the trim from the selected segments (X)")
            }
            .controlSize(.small)
            let strokes = first.segment.part == last.segment.part ? "Delete Segment Ink" : "Delete Segments' Ink"
            HStack {
                Button("Split") { editing.split() }.help("Split at the playhead (⌘B)")
                Button("Merge") { editing.merge() }
                    .help("Join the selected segments, or this one and the next (⇧⌘B)")
            }
            .controlSize(.small)
            Button(strokes) { editing.delete() }
                .controlSize(.small)
                .help("Deletes the ink from the notebook; it can be restored. To leave it out of exports "
                      + "only, turn off Include in export.")
        }
        Text("Split automatically at pauses over \(pause, specifier: "%.1f") s")
        Slider(value: $pause, in: 0.5...30, step: 0.5).accessibilityLabel("Segment pause")
        Button("Auto Segment") {
            model.setSequence(page: page.identity) {
                $0.segment(page, pauseMilliseconds: UInt64(pause * 1000))
            }
        }
        .controlSize(.small)
        .help("Replaces the present segments; Undo brings them back.")
        Text("I / O in and out · X clear · ⌘B split · ⇧E include · ← → frame · ↑ ↓ segments · K or Space play"
             + " · + − \\ zoom")
            .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// An in or out time, dragged or typed, which moves the bracket to the nearest stroke.
    private func end(_ label: String, _ placed: PlacedSegment, inEnd: Bool) -> some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            ScrubbableNumber(
                value: inEnd ? placed.inSeconds : placed.outSeconds,
                // About 300 points of dragging cross the whole segment.
                perPoint: max(0.05, (placed.end - placed.start) / 300),
                range: inEnd ? placed.start...max(placed.start, placed.outSeconds)
                    : min(placed.inSeconds, placed.end)...placed.end,
                set: { editing.trim(placed.segment, inEnd, $0, $1) })
                .id("\(placed.segment.start) \(inEnd)")
                .accessibilityLabel(inEnd ? "Segment in time" : "Segment out time")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            Text(value).monospacedDigit()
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
    let split: () -> Void
    let merge: () -> Void
    let include: (Bool) -> Void
    let setIn: () -> Void
    let setOut: () -> Void
    let clearTrim: () -> Void
    /// Moves a segment's in (true) or out end to the stroke nearest a time; changes sharing a group
    /// undo together.
    let trim: (InkSequence.Segment, Bool, Double, String?) -> Void
    let delete: () -> Void
}
