import AppKit
import SwiftUI

/// The connection state, model, battery and any warning. Color plus words, so the state does not
/// depend on telling red from green.
struct PenStatusLabel: View {
    @ObservedObject var model: DiagnosticModel

    private var state: (color: NSColor, text: String) {
        if model.penReady {
            var parts = ["Neo N2"]
            if let status = model.classicStatus {
                parts.append(status.batteryText)
                if let percent = status.batteryPercent, percent <= 20 {
                    parts.append(percent <= 10 ? "Battery very low" : "Low battery")
                }
                if model.memoryWarning != nil { parts.append("Memory \(status.memoryUsedRaw)% full") }
            }
            let warning = model.memoryWarning != nil || model.classicStatus?.batteryWarning != nil
            return (warning ? .systemOrange : .systemGreen, parts.joined(separator: " · "))
        }
        if model.neo.state == .ready {
            let pen = model.pens.first { $0.id == model.activePen?.id }
            var parts = [pen?.model ?? pen?.name ?? "Neo pen"]
            if let status = model.neo.penStatus {
                parts.append(status.charging ? "Charging" : "\(status.battery)%")
            }
            parts.append("Experimental")
            return (.systemGreen, parts.joined(separator: " · "))
        }
        if model.neo.pinTriesLeft != nil { return (.systemOrange, "Pen needs PIN") }
        if model.neo.state == .connecting || model.neo.seeking != nil { return (.systemOrange, "Connecting…") }
        if model.canSubmitPIN { return (.systemOrange, "Pen needs PIN") }
        if model.isConnecting || model.isConnected { return (.systemOrange, "Connecting…") }
        return (.systemRed, "Pen disconnected")
    }

    var body: some View {
        // Menus repaint symbols in the text color, so the dot is a plain image.
        Label {
            Text(state.text).fontWeight(.semibold).monospacedDigit()
        } icon: {
            Image(nsImage: Self.dot(state.color))
        }
        .labelStyle(.titleAndIcon)
    }

    private static func dot(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) {
            color.setFill()
            NSBezierPath(ovalIn: $0).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// The toolbar's pen status, and the menu of pen actions.
struct ConnectionIndicator: View {
    @ObservedObject var model: DiagnosticModel

    var body: some View {
        Menu {
            if model.penReady {
                let warnings = [model.classicStatus?.batteryWarning, model.memoryWarning].compactMap { $0 }
                if !warnings.isEmpty {
                    ForEach(warnings, id: \.self) { Text($0) }
                    Divider()
                }
            }
            Button(model.canDisconnect ? "Disconnect" : "Connect") {
                if model.canDisconnect { model.disconnect() } else { model.startConnecting() }
            }
            Button("Choose Pen…") { model.choosePen() }
            Divider()
            Button("Import Stored Writing") { model.refreshAndImportOffline() }
                .disabled(!model.penHasStoredWriting)
            Divider()
            Button("Pen Settings…") { model.showingPenSettings = true }
        } label: {
            PenStatusLabel(model: model)
        }
        .fixedSize()
        .help(model.neo.state == .ready
              ? "Writing appears here and is saved on this Mac. Details are in Pen Settings."
              : model.penReady
              ? "Writing appears here and is saved on this Mac, not on the pen."
              : "While disconnected, writing is stored on the pen. Bluetooth: \(model.connection)")
    }
}
