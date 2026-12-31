import AppKit
import SwiftUI

/// ⌘A and Esc for whichever selection was clicked last. Text fields, sheets and other windows keep theirs.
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
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard let window = event.window, window === NSApp.mainWindow, window.attachedSheet == nil,
                          !(window.firstResponder is NSText) else { return event }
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
}
