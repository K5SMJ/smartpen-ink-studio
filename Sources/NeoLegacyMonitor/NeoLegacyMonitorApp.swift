import AppKit
import NeoLegacyKit
import SwiftUI

@main
struct NeoLegacyMonitorApp: App {
    var body: some Scene {
        WindowGroup("Neo Legacy Monitor") {
            MonitorView()
                .frame(minWidth: 900, minHeight: 560)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .defaultSize(width: 1400, height: 900)
    }
}

struct MonitorView: View {
    @StateObject private var model = DiagnosticModel()
    @AppStorage(AppTheme.darknessKey) private var darkness = AppTheme.defaultDarkness

    var body: some View {
        let theme = AppTheme(darkness: darkness)
        TabView {
            VStack(spacing: 0) {
                if let warning = model.memoryWarning { warningBanner(warning) }
                if model.penReady, let warning = model.classicStatus?.batteryWarning { warningBanner(warning) }
                HandwritingView(model: model.handwriting,
                                penStatus: model.offlineStatus == "Not requested" ? "" : "Pen import: \(model.offlineStatus)") {
                    ConnectionIndicator(model: model)
                    if model.penReady, let status = model.classicStatus { BatteryIndicator(status: status) }
                    Button(model.canDisconnect ? "Disconnect" : "Connect") {
                        if model.canDisconnect { model.disconnect() } else { model.startConnecting() }
                    }
                    .help(model.canDisconnect ? "Disconnect the pen" : "Connect your pen")
                    // While the import prompt is showing, it already offers this.
                    if model.penHasStoredWriting, model.importPromptDismissed {
                        Button("Import from Pen") { model.refreshAndImportOffline() }
                            .help("Downloads strokes stored on the pen. The pen appears to clear them afterwards; "
                                  + "this Mac keeps the archive and a backup copy.")
                    }
                } guide: { hasContent in
                    PenGuide(model: model, banner: hasContent)
                }
            }
            .sheet(isPresented: $model.showingConnectSheet) { ConnectSheet(model: model) }
            .background(theme.panel)
            .tabItem { Text("Notebooks") }
            LogSplit { width in
                HStack(alignment: .top, spacing: 0) {
                    diagnostic(wide: width - 421 >= 560).frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    settings.frame(width: 420)
                }
            } log: {
                diagnosticLog.padding([.horizontal, .bottom])
            }
            .background(theme.panel)
            .tabItem { Text("Pen & Settings") }
        }
        .preferredColorScheme(theme.scheme)
    }

    private func warningBanner(_ warning: String) -> some View {
        Label(warning, systemImage: "exclamationmark.triangle.fill")
            .font(.callout.bold())
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .padding(6)
            .background(Color.orange)
    }

    private func diagnostic(wide: Bool) -> some View {
        let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                           : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Connection").font(.headline)
                InfoButton("This app sends no delete, reset or firmware commands. The pen itself appears to clear "
                           + "stored strokes after a completed import, so this Mac keeps the copy.")
                Spacer()
                ConnectionIndicator(model: model)
            }
            Text("Bluetooth: \(model.bluetooth)")
            HStack {
                Button("Find Paired") { model.scan() }.disabled(!model.canScan)
                Button("Connect") { model.connect() }.disabled(!model.canConnect)
                Button("Disconnect") { model.disconnect() }.disabled(!model.canDisconnect)
            }
            columns {
                VStack(alignment: .leading) {
                    Text("Devices").font(.headline)
                    devices
                }
                .frame(width: wide ? 210 : nil)
                penDetails.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .onChange(of: model.selectedID) { _ in model.selectedPenChanged() }
    }

    private var devices: some View {
        List(selection: $model.selectedID) {
            ForEach(model.devices) { device in
                VStack(alignment: .leading) {
                    Text(device.name)
                    Text(device.id).font(.caption.monospaced())
                }
                .tag(device.id)
            }
        }
        .frame(height: 64)
        .disabled(model.isConnecting || model.isConnected)
    }

    private var penDetails: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Pen").font(.headline)
            Text("Protocol: \(model.handshake)")
            Text("Authorization: \(model.authorization)")
            if model.canSubmitPIN {
                HStack {
                    SecureField("Pen PIN", text: $model.pin)
                    Button("Send PIN") { model.submitPIN() }
                }
                Text("An incorrect PIN uses an attempt and may risk a reset.").font(.caption)
            }
            HStack {
                Toggle("Remember PIN on this Mac", isOn: $model.rememberPIN)
                    .toggleStyle(.checkbox)
                InfoButton("Saved after the pen accepts it, in a file only your Mac account can read. "
                           + "It is not encrypted by Keychain.")
            }
            HStack {
                Text(model.pinMemoryStatus).font(.caption)
                if model.hasSavedPIN {
                    Button("Forget PIN") { model.forgetPIN() }
                }
            }
            Text("Firmware: \(model.firmware)")
            if model.penReady {
                Text("Battery: \(model.battery)")
                if let warning = model.classicStatus?.batteryWarning { Text(warning).foregroundColor(.orange) }
            }
            Text("Memory: \(model.memory)")
            if let warning = model.memoryWarning { Text(warning).foregroundColor(.orange) }
            Text("Power: \(model.powerSettings)")
            Text("Live: \(model.liveCaptureStatus) · \(model.livePacketCount) packet(s)")
            HStack {
                Text("Offline inventory: \(model.inventoryStatus)")
                Button("Refresh") { model.refreshInventory() }
                    .disabled(!model.isConnected || model.inventoryInProgress || model.offlineInProgress)
                InfoButton("Lists the notebooks with strokes stored on the pen. It does not download them.")
            }
            ForEach(model.notebooks, id: \.self) { notebook in
                Text("Section \(notebook.section), owner \(notebook.owner), notebook \(notebook.noteID)")
                    .font(.caption.monospaced())
            }
            Text("Classic service").font(.headline)
            if model.services.isEmpty { Text("Unavailable") }
            ForEach(model.services.keys.sorted(), id: \.self) { service in
                Text(service).font(.caption.monospaced().bold())
                Text(model.services[service]?.joined(separator: ", ") ?? "None reported")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        }
    }

    private var diagnosticLog: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Diagnostic log").font(.headline)
                Spacer()
                Button("Clear Log") { model.clearLog() }
                Button("Copy") { model.copyLog() }
                Button("Save…") { model.saveLog() }
            }
            TextEditor(text: .constant(model.log))
                .font(.system(.caption, design: .monospaced))
                .border(Color.secondary.opacity(0.4))
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings · Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown")")
                .font(.headline)
            notebookSettings
            penSettings
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notebookSettings: some View {
        GroupBox {
            VStack(alignment: .leading) {
                Picker("Initialization", selection: $model.notebookFilterMode) {
                    ForEach(NotebookFilterMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.radioGroup)
                if model.notebookFilterMode == .specific {
                    HStack {
                        TextField("Section", text: $model.specificSection)
                        TextField("Owner", text: $model.specificOwner)
                        TextField("Note", text: $model.specificNote)
                    }.textFieldStyle(.roundedBorder)
                }
                if model.notebookFilterMode == .legacyCatalog {
                    Text("Uses note_support_list.plist; no DN119 mapping found.").font(.caption)
                }
            }
            .disabled(model.isConnecting || model.isConnected)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Text("Notebook initialization")
                InfoButton("Which notebooks the pen is told to report, applied when connecting. "
                           + "Disconnect to change.")
            }
        }
    }

    private var penSettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                settingRow("Turns the pen on when you take the cap off or start writing.") {
                    Picker("Auto Power", selection: settingBinding(
                        current: binarySetting(model.classicStatus?.autoPowerRaw), setting: ClassicSetting.autoPower
                    )) {
                        Text("On").tag(Optional(true))
                        Text("Off").tag(Optional(false))
                        Text("Unknown").tag(nil as Bool?).disabled(true)
                    }
                }
                settingRow("Minutes of inactivity before the pen switches itself off. The original Neo Notes "
                           + "choices start at 10; shorter F110 intervals have not been verified.") {
                    Picker("Shutdown (min)", selection: settingBinding(
                        current: model.classicStatus?.autoShutdownRaw.flatMap { [10, 20, 40, 60].contains($0) ? $0 : nil },
                        setting: ClassicSetting.shutdownMinutes
                    )) {
                        ForEach([10, 20, 40, 60], id: \.self) {
                            Text("\($0)").tag(Optional(UInt16($0)))
                        }
                        Text("Other").tag(nil as UInt16?).disabled(true)
                    }
                }
                settingRow("The pen's pressure sensitivity level, 0 to 4.") {
                    Picker("Sensitivity", selection: settingBinding(
                        current: model.classicStatus?.sensitivityRaw.flatMap { $0 <= 4 ? $0 : nil },
                        setting: ClassicSetting.sensitivity
                    )) {
                        ForEach(0...4, id: \.self) { Text("\($0)").tag(Optional(UInt16($0))) }
                        Text("Other").tag(nil as UInt16?).disabled(true)
                    }
                }
                settingRow("Reported by the pen; it cannot be changed here.", enabled: false) {
                    Picker("Acceleration (read-only)",
                           selection: .constant(binarySetting(model.classicStatus?.accelerationRaw))) {
                        Text("On").tag(Optional(true))
                        Text("Off").tag(Optional(false))
                        Text("Unknown").tag(nil as Bool?)
                    }
                }
                Text(model.powerSettings).font(.caption)
                Text(model.settingFeedback).font(.caption).textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Text("Pen settings")
                InfoButton("Choosing a value writes it to the pen. The selection changes only after the pen "
                           + "confirms it. Nothing is written automatically.")
            }
        }
    }

    private func settingRow<Content: View>(_ info: String, enabled: Bool = true,
                                           @ViewBuilder picker: () -> Content) -> some View {
        HStack {
            picker()
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                .disabled(!enabled || !model.canWriteClassicSettings)
            Spacer(minLength: 0)
            InfoButton(info)
        }
    }

    private func binarySetting(_ raw: UInt8?) -> Bool? {
        switch raw {
        case 1: return true
        case 2: return false
        default: return nil
        }
    }

    private func settingBinding<Value: Equatable>(current: Value?, setting: @escaping (Value) -> ClassicSetting) -> Binding<Value?> {
        Binding(get: { current }, set: { value in
            guard model.canWriteClassicSettings, let value, value != current else { return }
            model.writeClassicSetting(setting(value))
        })
    }
}
