import SwiftUI

/// Color plus words, so the state does not depend on telling red from green.
struct ConnectionIndicator: View {
    @ObservedObject var model: DiagnosticModel

    private var state: (color: Color, text: String) {
        if model.penReady { return (.green, "Pen connected · Live") }
        if model.neo.state == .ready { return (.green, "Experimental pen · Live") }
        if model.neo.state == .connecting { return (.orange, "Connecting…") }
        if model.canSubmitPIN { return (.orange, "Pen needs PIN") }
        if model.isConnecting || model.isConnected { return (.orange, "Connecting…") }
        return (.red, "Pen disconnected")
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(state.color).frame(width: 12, height: 12)
            Text(state.text).fontWeight(.semibold).lineLimit(1)
        }
        .help(model.neo.state == .ready
              ? "Writing appears here and is saved on this Mac. Pen ▸ Other Neo Pens for details."
              : model.penReady
              ? "Writing appears here and is saved on this Mac, not on the pen."
              : "While disconnected, writing is stored on the pen. Bluetooth: \(model.connection)")
        .accessibilityElement(children: .combine)
    }
}
