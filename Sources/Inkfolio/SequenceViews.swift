import AppKit
import InkfolioKit
import SwiftUI

/// Where each segment of a page sits on the playback timeline.
struct PlacedSegment {
    let segment: InkSequence.Segment
    let start: Double
    let end: Double

    static func place(_ segments: [InkSequence.Segment], on timeline: InkPlaybackTimeline) -> [PlacedSegment] {
        let starts = Dictionary(timeline.strokes.map { ($0.stroke.contentKey, $0.startSeconds) },
                                uniquingKeysWith: min)
        let begins = segments.map { $0.strokes.first.flatMap { starts[$0.contentKey] } ?? 0 }
        return segments.indices.map { index in
            PlacedSegment(segment: segments[index], start: index == 0 ? 0 : begins[index],
                          end: index + 1 < segments.count ? begins[index + 1] : timeline.durationSeconds)
        }
    }
}

/// Stroke activity and segments over time. Drag the ruler to scrub the playhead; click or drag the
/// activity below to select ink, or click a segment to select it.
struct SequenceTrack: View {
    let timeline: InkPlaybackTimeline
    let sequence: InkSequence
    let segments: [PlacedSegment]
    @Binding var elapsed: Double
    /// The same selection and actions as the canvas.
    let layer: InkLayer
    /// 1 fits the whole page in the width.
    @Binding var zoom: Double
    let scrubbed: () -> Void
    @State private var span: ClosedRange<Double>?
    @State private var pinch: Double?
    /// The selection last made here, so that only choices made elsewhere scroll the track.
    @State private var own: Set<String> = []

    private static let ruler = 18.0, strip = 20.0, activity = 44.0
    private var selection: Set<String> { layer.selection.wrappedValue }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width * zoom)
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: true) {
                    track(width: width)
                        .frame(width: width, height: Self.ruler + Self.strip + Self.activity)
                        .overlay(alignment: .topLeading) { marker("playhead", at: elapsed, width) }
                        .overlay(alignment: .topLeading) {
                            marker("chosen", at: timeline.strokes.first {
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
        return timeline.strokes.min { distance($0) < distance($1) }
            .flatMap { distance($0) <= slack ? $0.stroke : nil }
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
                    : .accentColor.opacity(chosen ? 0.75 : index % 2 == 0 ? 0.35 : 0.22)))
                if rect.width > 24 {
                    var label = context
                    label.clip(to: Path(rect))
                    label.draw(Text(placed.segment.title).font(.system(size: 10))
                        .strikethrough(!placed.segment.included),
                               at: CGPoint(x: rect.minX + 4, y: rect.midY), anchor: .leading)
                }
                context.fill(Path(CGRect(x: rect.minX, y: top, width: 1, height: Self.strip + Self.activity)),
                             with: .color(.secondary.opacity(0.5)))
            }
            for entry in timeline.strokes {
                let key = entry.stroke.contentKey
                let pressure = Double(entry.stroke.points.reduce(0) { $0 + Int($1.pressure) })
                    / Double(max(1, entry.stroke.points.count))
                let height = 8 + pressure / 255 * (Self.activity - 12)
                let rect = CGRect(x: position(entry.startSeconds, width), y: bottom - height,
                                  width: max(1.5, position(entry.endSeconds - entry.startSeconds, width)),
                                  height: height)
                let color: Color = selection.contains(key) ? .accentColor
                    : layer.ghosts.contains(key) ? .red.opacity(0.55)
                    : sequence.includes(entry.stroke) ? .primary.opacity(0.55) : .primary.opacity(0.18)
                context.fill(Path(rect), with: .color(color))
                // Deleted ink keeps a red foot when selected.
                if layer.ghosts.contains(key) {
                    context.fill(Path(CGRect(x: rect.minX, y: bottom - 3, width: rect.width, height: 3)),
                                 with: .color(.red))
                }
            }
            if let span {
                context.fill(Path(CGRect(x: position(span.lowerBound, width), y: middle,
                                         width: position(span.upperBound - span.lowerBound, width),
                                         height: Self.activity)), with: .color(.accentColor.opacity(0.2)))
            }
            for (point, mark) in [(sequence.inPoint, "["), (sequence.outPoint, "]")] {
                guard let point, let entry = mark == "["
                        ? timeline.strokes.first(where: { $0.stroke.startMilliseconds >= point })
                        : timeline.strokes.last(where: { $0.stroke.startMilliseconds <= point }) else { continue }
                let x = position(mark == "[" ? entry.startSeconds : entry.endSeconds, width)
                context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: bottom)), with: .color(.orange))
                context.draw(Text(mark).font(.headline).foregroundColor(.orange), at: CGPoint(x: x, y: 8))
            }
            let playhead = position(elapsed, width)
            context.fill(Path(CGRect(x: playhead - 0.5, y: 0, width: 1.5, height: bottom)), with: .color(.red))
            var knob = Path()
            knob.addLines([CGPoint(x: playhead - 5, y: 0), CGPoint(x: playhead + 5, y: 0),
                           CGPoint(x: playhead, y: 8)])
            context.fill(knob, with: .color(.red))
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard case .active(let point) = phase else { return NSCursor.arrow.set() }
            (point.y < Self.ruler ? NSCursor.resizeLeftRight
                : point.y < Self.ruler + Self.strip ? .pointingHand : .crosshair).set()
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                if value.startLocation.y < Self.ruler {
                    scrubbed()
                    elapsed = seconds(value.location.x, width)
                } else if value.startLocation.y >= Self.ruler + Self.strip,
                          abs(value.translation.width) > 3 {
                    let a = seconds(value.startLocation.x, width), b = seconds(value.location.x, width)
                    span = min(a, b)...max(a, b)
                }
            }
            .onEnded { value in
                let y = value.startLocation.y
                if let span {
                    layer.choose(timeline.strokes.filter {
                        $0.startSeconds <= span.upperBound && $0.endSeconds >= span.lowerBound
                    }.map(\.stroke), boxed: true)
                } else if y >= Self.ruler + Self.strip {
                    let picked = stroke(at: value.startLocation.x, width)
                    if picked != nil || NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]) {
                        layer.choose([picked].compactMap { $0 })
                    }
                } else if y >= Self.ruler, let placed = segment(at: value.startLocation.x, width) {
                    select(placed)
                }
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
    let sequence: InkSequence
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
            row("Starts", SequenceTrack.time((first.start * 10).rounded() / 10))
            row("Duration", String(format: "%.1f s", last.end - first.start))
            row("Strokes", "\(current.reduce(0) { $0 + $1.segment.strokes.count })")
            if let written = first.segment.strokes.first?.startMilliseconds {
                row("Written", Date(timeIntervalSince1970: Double(written) / 1000)
                    .formatted(date: .abbreviated, time: .standard))
            }
        }
        HStack {
            Button("Split") { editing.split() }.help("Split at the playhead (⌘B)")
            Button("Merge") { editing.merge() }
                .help("Join the selected segments, or this one and the next (⇧⌘B)")
        }
        .controlSize(.small)
        HStack {
            Button("Set In") { editing.setIn() }.help("Trim everything before the playhead (I)")
            Button("Set Out") { editing.setOut() }.help("Trim everything after the playhead (O)")
            Button("Clear") { editing.clearTrim() }
                .disabled(sequence.inPoint == nil && sequence.outPoint == nil)
                .help("Remove the in and out points (X)")
        }
        .controlSize(.small)
        Text("Split automatically at pauses over \(pause, specifier: "%.1f") s")
        Slider(value: $pause, in: 0.5...30, step: 0.5).accessibilityLabel("Segment pause")
        Button("Auto Segment") {
            model.setSequence(page: page.identity) {
                $0.segment(page, pauseMilliseconds: UInt64(pause * 1000))
            }
        }
        .controlSize(.small)
        .help("Replaces the present segments; Undo brings them back.")
        Text("I / O trim · ⌘B split · ⇧E include · ← → frame · ↑ ↓ segments · K or Space play · + − \\ zoom")
            .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundColor(.secondary)
            Spacer()
            Text(value).monospacedDigit()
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
}
