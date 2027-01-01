import AppKit
import InkStudioKit
import SwiftUI

/// A canvas that pans and zooms its content. Gestures only transform what is already drawn;
/// `settled` lets the owner redraw it sharply once they pause.
struct PanZoomCanvas<Content: View>: View {
    /// The scale `content` is laid out at.
    let renderScale: Double
    /// Content size at scale 1.
    let natural: CGSize
    let viewport: CGSize
    /// The scale asked for by the Fit button, 100% and the slider.
    let requested: Double
    let fitting: Bool
    /// A column of pages: the plain wheel scrolls it and it starts at the top.
    let column: Bool
    /// Height of one column row at scale 1, to report which rows are in view.
    let rowStride: Double
    let settled: (_ scale: Double, _ byGesture: Bool) -> Void
    let showRows: (ClosedRange<Int>) -> Void
    let content: Content

    @State private var transform: ViewportTransform
    @State private var byGesture = false

    init(renderScale: Double, natural: CGSize, viewport: CGSize, requested: Double, fitting: Bool,
         column: Bool, rowStride: Double, settled: @escaping (Double, Bool) -> Void,
         showRows: @escaping (ClosedRange<Int>) -> Void, content: Content) {
        self.renderScale = renderScale
        self.natural = natural
        self.viewport = viewport
        self.requested = requested
        self.fitting = fitting
        self.column = column
        self.rowStride = rowStride
        self.settled = settled
        self.showRows = showRows
        self.content = content
        _transform = State(initialValue: ViewportTransform(scale: requested))
    }

    private func clamped(_ value: ViewportTransform) -> ViewportTransform {
        value.clamped(content: natural, viewport: viewport, topAligned: column)
    }

    private var rows: ClosedRange<Int> {
        let shown = clamped(transform)
        let height = max(1, rowStride * shown.scale)
        let first = max(0, Int((-shown.offset.y / height).rounded(.down)) - 1)
        let last = max(first, Int(((viewport.height - shown.offset.y) / height).rounded(.down)) + 1)
        return first...last
    }

    var body: some View {
        let shown = clamped(transform)
        Color.clear
            .overlay(alignment: .topLeading) {
                content
                    .scaleEffect(shown.scale / renderScale, anchor: .topLeading)
                    .frame(width: natural.width * renderScale, height: natural.height * renderScale,
                           alignment: .topLeading)
                    .offset(x: shown.offset.x, y: shown.offset.y)
            }
            .clipped()
            .contentShape(Rectangle())
            .background(CanvasGestures(wheelScrolls: column, zoom: zoom, pan: pan))
            .onChange(of: requested) { next in
                guard abs(next - transform.scale) > 0.0001 else { return }
                byGesture = false
                if fitting {
                    transform = ViewportTransform(scale: next)
                } else {
                    var value = clamped(transform)
                    value.zoom(to: next, at: CGPoint(x: viewport.width / 2, y: viewport.height / 2))
                    transform = clamped(value)
                }
            }
            .task(id: transform.scale) {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if !Task.isCancelled { settled(transform.scale, byGesture) }
            }
            .onAppear { showRows(rows) }
            .onChange(of: rows) { showRows($0) }
    }

    private func zoom(factor: Double, at point: CGPoint) {
        var value = clamped(transform)
        let next = min(4, max(min(0.25, value.scale), value.scale * factor))
        guard next != value.scale else { return }
        value.zoom(to: next, at: point)
        byGesture = true
        transform = clamped(value)
    }

    /// Returns false when everything is already in view.
    @discardableResult
    private func pan(by delta: CGSize) -> Bool {
        var value = clamped(transform)
        value.offset.x += delta.width
        value.offset.y += delta.height
        transform = clamped(value)
        return natural.width * value.scale > viewport.width - 2 * ViewportTransform.margin
            || natural.height * value.scale > viewport.height - 2 * ViewportTransform.margin
    }
}

/// Wheel and pinch zoom about the pointer, trackpad scrolling and Space-drag panning.
private struct CanvasGestures: NSViewRepresentable {
    let wheelScrolls: Bool
    let zoom: (Double, CGPoint) -> Void
    let pan: (CGSize) -> Bool

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.wheelScrolls = wheelScrolls
        view.zoom = zoom
        view.pan = pan
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var wheelScrolls = false
        var zoom: (Double, CGPoint) -> Void = { _, _ in }
        var pan: (CGSize) -> Bool = { _ in false }
        private var monitor: Any?
        private var observer: NSObjectProtocol?
        private var spaceHeld = false
        private var dragging = false
        /// Wheel zoom still to be applied, eased in so that notches do not jump.
        private var pending = 1.0
        private var pointer = CGPoint.zero
        private var easing: Timer?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.scrollWheel, .magnify, .keyDown, .keyUp,
                           .leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved]
            ) { [weak self] event in
                guard let self else { return event }
                return self.handle(event) ? nil : event
            }
            // A Space released in another app is never reported here.
            observer = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.releaseSpace() }
        }

        func stop() {
            releaseSpace()
            stopEasing()
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            monitor = nil
            observer = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            if event.type == .keyUp {
                guard event.keyCode == 49, spaceHeld else { return false }
                releaseSpace()
                return true
            }
            guard let window, event.window === window, window.attachedSheet == nil else { return false }
            func inside(_ location: NSPoint) -> CGPoint? {
                let point = convert(location, from: nil)
                return bounds.contains(point) ? point : nil
            }
            switch event.type {
            case .scrollWheel:
                guard let point = inside(event.locationInWindow) else { return false }
                // Trackpad gestures carry a phase; wheels do not, even those reporting precise deltas.
                let wheel = event.phase.isEmpty && event.momentumPhase.isEmpty
                if event.modifierFlags.contains(.command) || (wheel && !wheelScrolls) {
                    guard event.scrollingDeltaY != 0 else { return true }
                    let steps = event.hasPreciseScrollingDeltas
                        ? max(-1, min(1, event.scrollingDeltaY / 10))
                        : (event.scrollingDeltaY > 0 ? 1 : -1)
                    ease(by: pow(1.06, Double(steps)), at: point)
                } else {
                    let unit: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
                    _ = pan(CGSize(width: event.scrollingDeltaX * unit, height: event.scrollingDeltaY * unit))
                }
                return true
            case .magnify:
                guard let point = inside(event.locationInWindow) else { return false }
                stopEasing()
                zoom(max(0.5, 1 + event.magnification), point)
                return true
            case .keyDown:
                guard event.keyCode == 49, !(window.firstResponder is NSText),
                      event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
                if spaceHeld { return true }
                guard inside(window.mouseLocationOutsideOfEventStream) != nil, pan(.zero) else { return false }
                spaceHeld = true
                NSCursor.openHand.push()
                return true
            case .leftMouseDown:
                guard spaceHeld, inside(event.locationInWindow) != nil else { return false }
                dragging = true
                NSCursor.closedHand.set()
                return true
            case .leftMouseDragged:
                guard dragging else { return false }
                NSCursor.closedHand.set()
                _ = pan(CGSize(width: event.deltaX, height: event.deltaY))
                return true
            case .leftMouseUp:
                guard dragging else { return false }
                dragging = false
                NSCursor.openHand.set()
                return true
            default:
                if spaceHeld { NSCursor.openHand.set() }
                return false
            }
        }

        private func ease(by factor: Double, at point: CGPoint) {
            pointer = point
            pending = min(2, max(0.5, pending * factor))
            guard easing == nil else { return }
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                guard let self else { return }
                let last = abs(log(self.pending)) < 0.004
                let step = last ? self.pending : pow(self.pending, 0.3)
                self.pending /= step
                self.zoom(step, self.pointer)
                if last { self.stopEasing() }
            }
            RunLoop.main.add(timer, forMode: .common)
            easing = timer
        }

        private func stopEasing() {
            easing?.invalidate()
            easing = nil
            pending = 1
        }

        private func releaseSpace() {
            guard spaceHeld else { return }
            spaceHeld = false
            dragging = false
            NSCursor.pop()
        }
    }
}
