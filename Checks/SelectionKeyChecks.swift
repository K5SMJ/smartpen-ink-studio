import AppKit
import SwiftUI

private final class KeyState: ObservableObject {
    @Published var sequencing = false
    @Published var playhead = 0
    var received: [String] = []
}

private struct KeyFixture: View {
    @ObservedObject var state: KeyState

    var body: some View {
        let enabled = state.sequencing, playhead = state.playhead
        Color.white.modifier(SelectionKeys(selectAll: { false }, deselect: { false }, delete: { false },
                                          other: { event in
            guard enabled else { return false }
            state.received.append("\(event.characters ?? ""):\(playhead)")
            return true
        }))
    }
}

@main
private struct SelectionKeyChecks {
    static func main() {
        do {
            try check()
            print("PASS selection-key-refresh")
        } catch {
            fputs("FAIL selection-key-refresh: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func check() throws {
        func require(_ condition: Bool, _ message: String) throws {
            if !condition { throw NSError(domain: "SelectionKeyChecks", code: 1,
                                          userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        _ = NSApplication.shared
        let state = KeyState()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: KeyFixture(state: state))
        window.contentView = host
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        func monitor(in view: NSView) -> SelectionKeyMonitor.KeyView? {
            if let found = view as? SelectionKeyMonitor.KeyView { return found }
            return view.subviews.lazy.compactMap { monitor(in: $0) }.first
        }
        func event(_ key: String, code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                             timestamp: 0, windowNumber: window.windowNumber, context: nil,
                             characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                             keyCode: code)!
        }
        settle()
        guard let keys = monitor(in: host) else {
            throw NSError(domain: "SelectionKeyChecks", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Keyboard monitor was not mounted"])
        }
        defer { keys.stop() }
        let input = [event("i", code: 34), event("o", code: 31),
                     event("+", code: 24), event("-", code: 27)]
        try require(keys.handle(input[0]) != nil, "Collapsed Sequencer consumed a shortcut")
        state.sequencing = true
        state.playhead = 12
        settle()
        for key in input {
            try require(keys.handle(key) == nil, "Expanded Sequencer kept stale shortcut state")
        }
        try require(state.received == ["i:12", "o:12", "+:12", "-:12"],
                     "Shortcut actions kept the old playhead")
        state.playhead = 27
        settle()
        try require(keys.handle(input[0]) == nil && state.received.last == "i:27",
                     "Shortcut action was not refreshed after scrubbing")
        let editor = NSTextView(frame: host.bounds)
        host.addSubview(editor)
        try require(window.makeFirstResponder(editor), "Text editor could not take focus")
        try require(keys.handle(input[1]) != nil, "Typing was intercepted by a shortcut")
        window.makeFirstResponder(nil)
        state.sequencing = false
        settle()
        try require(keys.handle(input[2]) != nil, "Collapsed Sequencer retained enabled shortcuts")
    }
}
