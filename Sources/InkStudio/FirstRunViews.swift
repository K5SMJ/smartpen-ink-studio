import AppKit
import InkStudioKit
import SwiftUI

private func openBluetoothSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
        NSWorkspace.shared.open(url)
    }
}

private struct PairingSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Turn the pen on (take off the cap).", systemImage: "1.circle")
            Label("First time only: pair “NWP-F110” in Bluetooth settings.", systemImage: "2.circle")
            Label("Click Connect.", systemImage: "3.circle")
            Button("Open Bluetooth Settings") { openBluetoothSettings() }
                .buttonStyle(.link)
        }
    }
}

/// What to do next, shown only while there is something to do. With notebooks on screen
/// it shrinks to a banner; before that it is the whole page area.
struct PenGuide: View {
    @ObservedObject var model: DiagnosticModel
    let banner: Bool

    private var inventoryFailed: Bool { model.penReady && model.inventoryStatus.hasPrefix("Incomplete") }
    private var offerImport: Bool { model.penHasStoredWriting && !model.importPromptDismissed }
    private var storedNotebooks: [NotebookIdentity] {
        model.notebooks.map { NotebookIdentity(section: $0.section, owner: $0.owner, note: $0.noteID) }
    }
    private var storedSummary: String {
        "Your pen has new writing in " + ListFormatter.localizedString(byJoining: storedNotebooks.map(\.title))
    }

    var body: some View {
        if banner {
            if offerImport || inventoryFailed {
                HStack(spacing: 10) {
                    if offerImport {
                        ForEach(storedNotebooks, id: \.self) {
                            NotebookCover(image: model.handwriting.notebookCovers[$0.key])
                        }
                        Text(storedSummary)
                        Button("Import") { model.refreshAndImportOffline() }.buttonStyle(.borderedProminent)
                        Button("Not now") { model.importPromptDismissed = true }
                            .help("The pen may not keep this writing. Import before disconnecting.")
                    } else {
                        Label("Couldn't check the pen for stored writing", systemImage: "exclamationmark.triangle")
                        Button("Try again") { model.refreshInventory() }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(Color.accentColor.opacity(0.15))
            }
        } else {
            VStack(spacing: 16) { card }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
                .padding(32)
        }
    }

    @ViewBuilder
    private var card: some View {
        if model.neo.state == .ready {
            heading("Start writing", icon: "pencil.line")
            Text("Your writing appears here as you go.")
            Button("Pen Details…") { model.showingPenSettings = true }
        } else if !model.penReady {
            heading("Connect your pen", icon: "pencil.and.scribble")
            PairingSteps()
            Button("Connect") { model.startConnecting() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!model.canScan)
            note("Anything you write while the pen is disconnected is stored on the pen. "
                 + "Import it as soon as you connect: the F110 clears its storage when it syncs.")
        } else if model.offlineInProgress {
            heading("Importing from your pen…", icon: "tray.and.arrow.down")
            ProgressView()
            note(model.offlineStatus)
        } else if model.inventoryInProgress {
            heading("Checking your pen for stored writing…", icon: "magnifyingglass")
            ProgressView()
        } else if offerImport {
            HStack(spacing: 16) {
                ForEach(storedNotebooks, id: \.self) {
                    NotebookCover(image: model.handwriting.notebookCovers[$0.key])
                }
            }
            Text(storedSummary).font(.title2.bold())
            Text("Import it to add it to your notebooks on this Mac.")
            HStack {
                Button("Import") { model.refreshAndImportOffline() }.buttonStyle(.borderedProminent)
                Button("Not now") { model.importPromptDismissed = true }
            }.controlSize(.large)
            if model.offlineStatus.hasPrefix("Incomplete") { note(model.offlineStatus) }
            warning("Import now. The F110 clears its storage when it connects and syncs, so do not rely on "
                    + "the pen keeping this writing. This Mac saves it, with a second copy.")
        } else if inventoryFailed {
            heading("Couldn't check the pen for stored writing", icon: "exclamationmark.triangle")
            Button("Try again") { model.refreshInventory() }
        } else {
            heading("Start writing", icon: "pencil.line")
            Text("Your writing appears here as you go.")
            note("While connected, writing goes straight to this Mac and is not stored on the pen. "
                 + "To write without the Mac, disconnect first.")
            if model.penHasStoredWriting {
                warning("The pen still lists stored writing. Import it now; it may not be kept.")
            }
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func heading(_ title: String, icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 40)).foregroundColor(.accentColor)
        Text(title).font(.title2.bold())
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Temporary window that follows one connection attempt and closes once the pen is ready.
struct ConnectSheet: View {
    @ObservedObject var model: DiagnosticModel

    private var pinReady: Bool { model.pin.count == 4 && model.pin.allSatisfy { "0123456789".contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect your pen").font(.title2.bold())
            content
            HStack {
                Spacer()
                Button("Cancel") { model.cancelConnecting() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    @ViewBuilder
    private var content: some View {
        if model.choosingPen {
            selector
        } else if let tries = model.neo.pinTriesLeft {
            Text("This pen is locked with a 4-digit PIN.").font(.headline)
            if tries > 1 {
                ExperimentalPINField(neo: model.neo)
                Label("\(tries) wrong tries will reset the pen and may erase what is stored on it.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("The pen allows only one more PIN try before it resets, so this app will not send one.",
                      systemImage: "exclamationmark.octagon")
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if model.canSubmitPIN {
            Text("This pen is locked with a 4-digit PIN.").font(.headline)
            Text("Enter the PIN that was set for this pen, for example in the Neo Notes app."
                 + (model.factoryPINRejected ? " It is not the factory PIN 0000." : ""))
                .fixedSize(horizontal: false, vertical: true)
            if model.authorization.hasPrefix("PIN rejected") {
                Text("That PIN was not accepted.").foregroundColor(.red)
            }
            HStack {
                SecureField("PIN", text: $model.pin)
                    .textFieldStyle(.roundedBorder).frame(width: 110)
                    .onSubmit { if pinReady { model.submitPIN() } }
                Button("Unlock") { model.submitPIN() }.disabled(!pinReady)
            }
            Toggle("Remember on this Mac", isOn: $model.rememberPIN).toggleStyle(.checkbox)
            Label("\(model.pinAttemptsLeft) wrong tries will reset the pen and may erase what is stored on it.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
        } else if model.authorization.contains("blocked") {
            Label("The pen allows only one more PIN try before it resets, so this app will not send one.",
                  systemImage: "exclamationmark.octagon")
                .fixedSize(horizontal: false, vertical: true)
        } else if model.isBusy {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Connecting to \(model.activePen?.name ?? "your pen")…")
            }
            Button("Choose another pen") { model.choosingPen = true }.buttonStyle(.link)
        } else {
            if model.activePen == nil, model.selectedPen != nil {
                Text("Couldn't connect. Check that the pen is on and not connected to a phone or another app.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { model.startConnecting() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canScan)
            }
            selector
        }
    }

    @ViewBuilder
    private var selector: some View {
        if model.pens.isEmpty {
            Text("No paired pen found.").font(.headline)
            PairingSteps()
            Button("Look again") { model.startConnecting() }.buttonStyle(.borderedProminent)
        } else {
            Text("Choose your pen:")
            ForEach(model.pens) { pen in
                Button { model.choose(pen) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(pen.model ?? pen.name)
                            Text(pen.detail).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if pen.id == model.activePen?.id { Image(systemName: "checkmark") }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        HStack {
            Button(model.neo.state == .searching ? "Searching…" : "Search for Other Neo Pens") { model.neo.search() }
                .disabled(model.neo.state == .searching || model.neo.isActive)
        }
        if model.neo.isActive {
            Text("Disconnect the experimental pen to search for another.")
                .font(.caption).foregroundColor(.secondary)
        } else if !model.neo.status.isEmpty {
            Text(model.neo.status).font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
