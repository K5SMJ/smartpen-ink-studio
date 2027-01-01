import AppKit
import SwiftUI

/// Where a horizontal scroll view is looking, as a fraction of its content, and a way to move it.
final class ScrollPosition: ObservableObject {
    @Published private(set) var start = 0.0
    fileprivate weak var scrollView: NSScrollView?
    /// A left edge waiting for the content to reach the width of its zoom.
    private var pending: (start: Double, zoom: Double)?

    func scroll(to fraction: Double, at zoom: Double) {
        pending = (fraction, zoom)
        apply()
    }

    /// Moves once the content has its width; until then a move would stop at the old edge.
    func apply() {
        guard let pending, let scrollView, let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        guard abs(document.frame.width - clip.bounds.width * pending.zoom) < 2 else { return }
        self.pending = nil
        let x = min(max(0, pending.start * document.frame.width), max(0, document.frame.width - clip.bounds.width))
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
        scrollView.reflectScrolledClipView(clip)
    }

    fileprivate func read() {
        guard let scrollView, let width = scrollView.documentView?.frame.width, width > 0 else { return }
        let new = Double(scrollView.contentView.bounds.minX / width)
        if abs(new - start) > 0.00001 { start = new }
    }
}

/// Goes inside the scroll view's content to find it.
struct ScrollReader: NSViewRepresentable {
    let position: ScrollPosition

    final class Finder: NSView {
        var position: ScrollPosition?
        private var observers: [NSObjectProtocol] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard window != nil, let scrollView = enclosingScrollView, let document = scrollView.documentView
            else { return }
            position?.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            document.postsFrameChangedNotifications = true
            for (name, view) in [(NSView.boundsDidChangeNotification, scrollView.contentView as NSView),
                                 (NSView.frameDidChangeNotification, document)] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: view, queue: .main) {
                    [weak self] _ in
                    // Not while SwiftUI is still laying out.
                    DispatchQueue.main.async {
                        self?.position?.apply()
                        self?.position?.read()
                    }
                })
            }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.position = position
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}

/// The bar under the timeline: drag an end to zoom, the middle to move along.
struct TimelineZoomBar: View {
    let zoom: Double
    let start: Double
    /// The new zoom and left edge.
    let change: (Double, Double) -> Void
    @State private var drag: (part: Part, start: Double, end: Double)?

    private enum Part { case left, middle, right }
    static let height = 14.0, limit = 40.0

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let thumb = max(24, width / zoom)
            let x = min(start * width, width - thumb)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(Color.secondary.opacity(0.6))
                    .overlay(HStack {
                        handle
                        Spacer(minLength: 0)
                        handle
                    })
                    .frame(width: thumb)
                    .offset(x: x)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if drag == nil { begin(value.startLocation.x, x: x, thumb: thumb, width: width) }
                    move(value.translation.width / width)
                }
                .onEnded { _ in drag = nil })
        }
        .frame(height: Self.height)
        .help("Drag an end to zoom the timeline, or the middle to move along it")
        .accessibilityElement()
        .accessibilityLabel("Timeline zoom")
        .accessibilityValue(String(format: "%.1f times", zoom))
        .accessibilityAdjustableAction { direction in
            let new = min(Self.limit, max(1, zoom * (direction == .increment ? 1.5 : 1 / 1.5)))
            change(new, min(start, 1 - 1 / new))
        }
    }

    private var handle: some View {
        Circle().fill(Color.white).overlay(Circle().stroke(Color.black.opacity(0.35)))
            .padding(1)
    }

    private func begin(_ point: Double, x: Double, thumb: Double, width: Double) {
        // Typing in the Segment panel ends here, as it does on the timeline.
        NSApp.mainWindow?.makeFirstResponder(nil)
        let span = 1 / zoom
        var from = start
        let part: Part
        if point >= x - 4, point < x + Self.height {
            part = .left
        } else if point > x + thumb - Self.height, point <= x + thumb + 4 {
            part = .right
        } else {
            part = .middle
            // A click beside the thumb brings it there.
            if point < x || point > x + thumb {
                from = min(1 - span, max(0, point / width - span / 2))
                change(zoom, from)
            }
        }
        drag = (part, from, from + span)
    }

    private func move(_ delta: Double) {
        guard let drag else { return }
        let narrowest = 1 / Self.limit
        switch drag.part {
        case .middle:
            change(zoom, min(1 - (drag.end - drag.start), max(0, drag.start + delta)))
        case .left:
            let left = min(drag.end - narrowest, max(0, drag.start + delta))
            change(1 / (drag.end - left), left)
        case .right:
            let right = max(drag.start + narrowest, min(1, drag.end + delta))
            change(1 / (right - drag.start), drag.start)
        }
    }
}
