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
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
                    guard let window = event.window, window === NSApp.mainWindow, window.attachedSheet == nil
                    else { return event }
                    if let editor = window.firstResponder as? NSText {
                        release(editor, in: window, after: event)
                        return event
                    }
                    guard event.type == .keyDown else { return event }
                    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
                    if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "a" {
                        return selectAll() ? nil : event
                    }
                    if flags.isEmpty, event.keyCode == 53 { return deselect() ? nil : event }
                    if flags.isEmpty || flags == .command, event.keyCode == 51 || event.keyCode == 117 {
                        return delete() ? nil : event
                    }
                    return other(event) ? nil : event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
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
