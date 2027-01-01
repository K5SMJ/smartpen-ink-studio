import AppKit
import SwiftUI

/// The connection state, and the menu of pen actions. Color plus words, so the state does not
/// depend on telling red from green.
struct ConnectionIndicator: View {
    @ObservedObject var model: DiagnosticModel

    private var state: (color: NSColor, text: String) {
        if model.penReady { return (.systemGreen, "Pen connected · Live") }
        if model.neo.state == .ready { return (.systemGreen, "Experimental pen · Live") }
        if model.neo.pinTriesLeft != nil { return (.systemOrange, "Pen needs PIN") }
        if model.neo.state == .connecting || model.neo.seeking != nil { return (.systemOrange, "Connecting…") }
        if model.canSubmitPIN { return (.systemOrange, "Pen needs PIN") }
        if model.isConnecting || model.isConnected { return (.systemOrange, "Connecting…") }
        return (.systemRed, "Pen disconnected")
    }

    var body: some View {
        Menu {
            Button(model.canDisconnect ? "Disconnect" : "Connect") {
                if model.canDisconnect { model.disconnect() } else { model.startConnecting() }
            }
            Button("Choose Pen…") { model.choosePen() }
            Divider()
            Button("Import Stored Writing") { model.refreshAndImportOffline() }
                .disabled(!model.penHasStoredWriting)
            Button("Check for Stored Writing") { model.refreshInventory() }
                .disabled(!model.penReady || model.inventoryInProgress || model.offlineInProgress)
            Divider()
            Button("Pen Settings") { model.tab = 1 }
        } label: {
            // Menus repaint symbols in the text color, so the dot is a plain image.
            Image(nsImage: Self.dot(state.color))
            Text(state.text).fontWeight(.semibold)
        }
        .labelStyle(.titleAndIcon)
        .fixedSize()
        .help(model.neo.state == .ready
              ? "Writing appears here and is saved on this Mac. Details are in Pen & Settings."
              : model.penReady
              ? "Writing appears here and is saved on this Mac, not on the pen."
              : "While disconnected, writing is stored on the pen. Bluetooth: \(model.connection)")
    }

    private static func dot(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) {
            color.setFill()
            NSBezierPath(ovalIn: $0).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
