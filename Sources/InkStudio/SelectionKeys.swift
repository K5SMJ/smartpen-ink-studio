import AppKit
import SwiftUI

/// ⌘A and Esc for whichever selection was clicked last. Text fields, sheets and other windows keep theirs,
/// until Return, Esc or a click elsewhere gives the keyboard back.
struct SelectionKeys: ViewModifier {
    let selectAll: () -> Bool
    let deselect: () -> Bool
    /// ⌫ or forward delete on selected ink.
    let delete: () -> Bool
    /// Any other shortcut; true when used.
    let other: (NSEvent) -> Bool
    func body(content: Content) -> some View {
        content.background(SelectionKeyMonitor(actions: self).allowsHitTesting(false))
    }

    func key(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "a" { return selectAll() }
        if flags.isEmpty, event.keyCode == 53 { return deselect() }
        if flags.isEmpty || flags == .command, event.keyCode == 51 || event.keyCode == 117 { return delete() }
        return other(event)
    }
}

/// The monitor outlives a SwiftUI render, but its actions must not keep the state from that render.
struct SelectionKeyMonitor: NSViewRepresentable {
    let actions: SelectionKeys

    func makeNSView(context: Context) -> KeyView { KeyView(actions: actions) }
    func updateNSView(_ view: KeyView, context: Context) { view.actions = actions }
    static func dismantleNSView(_ view: KeyView, coordinator: ()) { view.stop() }

    final class KeyView: NSView {
        var actions: SelectionKeys
        private var monitor: Any?

        init(actions: SelectionKeys) {
            self.actions = actions
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
                guard let self else { return event }
                return self.handle(event)
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        func handle(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window, window.attachedSheet == nil else { return event }
            if let editor = window.firstResponder as? NSText {
                release(editor, in: window, after: event)
                return event
            }
            guard event.type == .keyDown else { return event }
            return actions.key(event) ? nil : event
        }

        /// Ends typing on a click outside the field, or once the field has had its Return or Esc.
        private func release(_ editor: NSText, in window: NSWindow, after event: NSEvent) {
            if event.type == .keyDown {
                guard [36, 76, 53].contains(event.keyCode) else { return }
            } else {
                let field = editor.isFieldEditor ? editor.delegate as? NSView : editor
                guard let field, !field.convert(field.bounds, to: nil).contains(event.locationInWindow) else { return }
            }
            DispatchQueue.main.async { window.makeFirstResponder(nil) }
        }
    }
}
