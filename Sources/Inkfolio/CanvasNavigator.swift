import AppKit
import SwiftUI

/// Mouse-wheel zoom about the pointer and Space-drag panning for the page canvas.
/// Sits behind the scrolled pages, so its bounds grow and shrink with them.
struct CanvasNavigator: NSViewRepresentable {
    let scale: Double
    /// Following pages need the plain wheel for scrolling; ⌘-wheel zooms there.
    let wheelScrolls: Bool
    let zoomTo: (Double) -> Void

    func makeNSView(context: Context) -> Navigator { Navigator() }

    func updateNSView(_ view: Navigator, context: Context) {
        view.scale = scale
        view.wheelScrolls = wheelScrolls
        view.zoomTo = zoomTo
    }

    static func dismantleNSView(_ view: Navigator, coordinator: ()) { view.stop() }

    final class Navigator: NSView {
        var scale = 1.0
        var wheelScrolls = false
        var zoomTo: (Double) -> Void = { _ in }
        /// The spot to keep under the pointer once the pages have been laid out at the new size.
        private var anchor: (page: CGPoint, offset: CGPoint)?
        private var monitor: Any?
        private var observer: NSObjectProtocol?
        private var spaceHeld = false
        private var dragging = false

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.scrollWheel, .keyDown, .keyUp, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved]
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
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            monitor = nil
            observer = nil
        }

        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            if anchor != nil { DispatchQueue.main.async { [weak self] in self?.restoreAnchor() } }
        }

        private func handle(_ event: NSEvent) -> Bool {
            if event.type == .keyUp {
                guard event.keyCode == 49, spaceHeld else { return false }
                releaseSpace()
                return true
            }
            guard let window, event.window === window, window.attachedSheet == nil,
                  let scroll = enclosingScrollView else { return false }
            let clip = scroll.contentView
            func over(_ location: NSPoint) -> Bool {
                clip.bounds.contains(clip.convert(location, from: nil))
            }
            switch event.type {
            case .scrollWheel:
                // Trackpad gestures carry a phase; wheels do not, even those reporting precise deltas.
                let wheel = event.phase.isEmpty && event.momentumPhase.isEmpty
                guard event.modifierFlags.contains(.command) || (wheel && !wheelScrolls),
                      event.scrollingDeltaY != 0, over(event.locationInWindow) else { return false }
                // At most one 4% step an event; precise devices send many small ones.
                let steps = event.hasPreciseScrollingDeltas
                    ? max(-1, min(1, event.scrollingDeltaY / 10))
                    : (event.scrollingDeltaY > 0 ? 1 : -1)
                zoom(by: pow(1.04, Double(steps)), at: event.locationInWindow, in: clip)
                return true
            case .keyDown:
                guard event.keyCode == 49, !(window.firstResponder is NSText),
                      event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
                if spaceHeld { return true }
                guard over(window.mouseLocationOutsideOfEventStream), let content = scroll.documentView?.frame.size,
                      content.width > clip.bounds.width + 1 || content.height > clip.bounds.height + 1
                else { return false }
                spaceHeld = true
                NSCursor.openHand.push()
                return true
            case .leftMouseDown:
                guard spaceHeld, over(event.locationInWindow) else { return false }
                dragging = true
                NSCursor.closedHand.set()
                return true
            case .leftMouseDragged:
                guard dragging else { return false }
                NSCursor.closedHand.set()
                let down: CGFloat = scroll.documentView?.isFlipped == true ? 1 : -1
                self.scroll(to: CGPoint(x: clip.bounds.minX - event.deltaX,
                                        y: clip.bounds.minY - down * event.deltaY), in: clip)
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

        private func zoom(by factor: Double, at location: CGPoint, in clip: NSClipView) {
            let next = min(4, max(min(0.25, scale), scale * factor))
            guard next != scale, bounds.width > 0, bounds.height > 0 else { return }
            if anchor == nil {
                let point = convert(location, from: nil)
                let inClip = clip.convert(location, from: nil)
                anchor = (CGPoint(x: point.x / bounds.width, y: point.y / bounds.height),
                          CGPoint(x: inClip.x - clip.bounds.minX, y: inClip.y - clip.bounds.minY))
            }
            scale = next
            zoomTo(next)
        }

        private func restoreAnchor() {
            guard let anchor, let clip = enclosingScrollView?.contentView else { return }
            self.anchor = nil
            let target = clip.convert(CGPoint(x: anchor.page.x * bounds.width, y: anchor.page.y * bounds.height),
                                      from: self)
            scroll(to: CGPoint(x: target.x - anchor.offset.x, y: target.y - anchor.offset.y), in: clip)
        }

        private func scroll(to origin: CGPoint, in clip: NSClipView) {
            clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
            enclosingScrollView?.reflectScrolledClipView(clip)
        }

        private func releaseSpace() {
            guard spaceHeld else { return }
            spaceHeld = false
            dragging = false
            NSCursor.pop()
        }
    }
}
