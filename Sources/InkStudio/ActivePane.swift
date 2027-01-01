import AppKit
import SwiftUI

/// A click anywhere inside a panel makes it the one ⌘A and Esc act on.
struct ActivePane: ViewModifier {
    let activate: () -> Void

    func body(content: Content) -> some View {
        content.background(ClickWatcher(clicked: activate))
    }
}

/// Sees clicks inside its bounds without taking them from the controls and pages above.
private struct ClickWatcher: NSViewRepresentable {
    let clicked: () -> Void

    final class Watcher: NSView {
        var clicked: () -> Void = {}
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                if let self, event.window === self.window,
                   self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                    self.clicked()
                }
                return event
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) { view.clicked = clicked }
}
