import AppKit
import InkStudioKit

/// Removes the app and what macOS saved for it. The notebooks folder is never touched.
@MainActor
enum Uninstall {
    static func confirmAndRun() {
        let alert = NSAlert()
        alert.messageText = "Uninstall SmartPen Ink Studio?"
        alert.informativeText = "The app, its settings, caches and Bluetooth permission are removed, and "
            + "the app quits. Your notebooks, backups and PIN stay in \(AppFolders.support.path). "
            + "Delete that folder yourself if you no longer want them."
        alert.addButton(withTitle: "Uninstall").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        // Return must not uninstall.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        guard alert.runModal() == .alertFirstButtonReturn, let id = Bundle.main.bundleIdentifier else { return }

        let app = Bundle.main.bundleURL
        NSWorkspace.shared.recycle([app]) { _, error in
            DispatchQueue.main.async { finish(id: id, app: app, trashed: error == nil) }
        }
    }

    private static func finish(id: String, app: URL, trashed: Bool) {
        if !trashed {
            // An installed app belongs to the system, so Finder has to ask for the password.
            NSWorkspace.shared.activateFileViewerSelecting([app])
            let alert = NSAlert()
            alert.messageText = "Drag the app to the Trash"
            alert.informativeText = "macOS needs you to move it yourself. It is selected in Finder. "
                + "Its settings are removed when you click OK."
            alert.runModal()
        }
        // Runs after the app has quit, so that quitting does not write the settings again.
        let cleanup = Process()
        cleanup.executableURL = URL(fileURLWithPath: "/bin/sh")
        cleanup.arguments = ["-c", """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            /usr/bin/defaults delete "$2"
            /usr/bin/tccutil reset BluetoothAlways "$2"
            cd "$HOME/Library" || exit
            rm -rf "Preferences/$2.plist" "Caches/$2" "HTTPStorages/$2" "Saved Application State/$2.savedState"
            """, "sh", String(ProcessInfo.processInfo.processIdentifier), id]
        try? cleanup.run()
        NSApp.terminate(nil)
    }
}
