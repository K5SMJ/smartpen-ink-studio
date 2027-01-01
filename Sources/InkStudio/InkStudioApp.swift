import AppKit
import InkStudioKit
import SwiftUI

@main
struct InkStudioApp: App {
    @StateObject private var model: DiagnosticModel
    @AppStorage("neoLegacyShowLibraryPanel") private var showLibrary = true
    @AppStorage("neoLegacyShowInspectorPanel") private var showInspector = true
    @AppStorage("neoLegacyShowPlaybackBar") private var showPlaybackBar = true
    @AppStorage("neoLegacyTextMode") private var textMode = false
    @AppStorage("inkStudioSequencing") private var sequencing = false

    init() {
        // Before anything reads preferences or opens the archive.
        AppMigration.run()
        _model = StateObject(wrappedValue: DiagnosticModel())
    }

    var body: some Scene {
        // One window: a second one would compete for the same pen.
        Window("SmartPen Ink Studio", id: "main") {
            MainView(model: model)
                .frame(minWidth: 900, minHeight: 560)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .defaultSize(width: 1400, height: 900)
        .commands {
            CommandGroup(after: .appSettings) {
                Button("Uninstall SmartPen Ink Studio…") { Uninstall.confirmAndRun() }
            }
            CommandGroup(replacing: .importExport) {
                Button("Save Backup…") { model.handwriting.saveBackup() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Open Backup…") { model.handwriting.openBackup() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                Button("Export…") { model.handwriting.exportRequested = true }
                    .keyboardShortcut("e")
            }
            CommandGroup(replacing: .undoRedo) {
                // Text fields keep their own undo while being edited.
                Button("Undo") {
                    if let editor = NSApp.keyWindow?.firstResponder as? NSTextView { editor.undoManager?.undo() }
                    else { model.handwriting.undo() }
                }
                .keyboardShortcut("z")
                Button("Redo") {
                    if let editor = NSApp.keyWindow?.firstResponder as? NSTextView { editor.undoManager?.redo() }
                    else { model.handwriting.redo() }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(after: .sidebar) {
                Toggle("Notebooks and Pages", isOn: $showLibrary)
                    .keyboardShortcut("s", modifiers: [.command, .control])
                Toggle("Display and Ink Controls", isOn: $showInspector)
                    .keyboardShortcut("i", modifiers: [.command, .option])
                Toggle("Playback Bar", isOn: $showPlaybackBar)
                    .keyboardShortcut("b", modifiers: [.command, .option])
                Toggle("Sequencing Timeline", isOn: Binding(get: { sequencing && showPlaybackBar }, set: {
                    sequencing = $0
                    if $0 { showPlaybackBar = true }
                }))
                .keyboardShortcut("t", modifiers: [.command, .option])
                Toggle("Recognized Text", isOn: $textMode)
                    .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}

struct MainView: View {
    @ObservedObject var model: DiagnosticModel
    @AppStorage(AppTheme.darknessKey) private var darkness = AppTheme.defaultDarkness

    var body: some View {
        let theme = AppTheme(darkness: darkness)
        TabView(selection: $model.tab) {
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
                    .help(model.canDisconnect ? "Disconnect the pen (⌘K)" : "Connect your pen (⌘K)")
                    PresentButton(pen: model)
                    // While the import prompt is showing, it already offers this.
                    if model.penHasStoredWriting, model.importPromptDismissed {
                        Button("Import from Pen") { model.refreshAndImportOffline() }
                            .help("Download the writing stored on the pen (⇧⌘I). The pen clears its storage when it "
                                  + "connects and syncs; this Mac keeps the archive and a backup copy.")
                    }
                } guide: { hasContent in
                    PenGuide(model: model, banner: hasContent)
                }
            }
            .background(theme.panel)
            .tabItem { Text("Notebooks") }
            .tag(0)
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
            .tag(1)
        }
        .sheet(isPresented: $model.showingConnectSheet) { ConnectSheet(model: model) }
        .background(penShortcuts)
        .preferredColorScheme(theme.scheme)
    }

    /// Keys for the pen actions, which have no menu bar menu of their own.
    private var penShortcuts: some View {
        Group {
            Button("Connect or Disconnect") {
                if model.canDisconnect { model.disconnect() } else { model.startConnecting() }
            }
            .keyboardShortcut("k")
            Button("Start Presentation") { PresentationWindow.show(pen: model) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Import Stored Writing") { model.refreshAndImportOffline() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(!model.penHasStoredWriting)
            Button("Check for Stored Writing") { model.refreshInventory() }
                .keyboardShortcut("r")
                .disabled(!model.penReady || model.inventoryInProgress || model.offlineInProgress)
        }
        .opacity(0)
        .accessibilityHidden(true)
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
                InfoButton("This app sends no delete, reset or firmware commands. The F110 itself clears stored "
                           + "writing when it connects and syncs, which is normal, so this Mac keeps the copy.")
                Spacer()
                ConnectionIndicator(model: model)
            }
            Text("Bluetooth: \(model.bluetooth)")
            HStack {
                Button("Find Pens") {
                    model.scan()
                    model.neo.search()
                }
                .disabled(!model.canScan || model.neo.isActive)
                Button("Connect") {
                    if let pen = highlightedPen { model.choose(pen) }
                }
                .disabled(highlightedPen == nil || highlightedPen?.id == model.activePen?.id)
                Button("Disconnect") { model.disconnect() }.disabled(!model.canDisconnect)
            }
            columns {
                VStack(alignment: .leading) {
                    Text("Pens").font(.headline)
                    penList
                }
                .frame(width: wide ? 210 : nil)
                Group {
                    if model.showsExperimentalPen {
                        ScrollView {
                            ExperimentalPenPanel(neo: model.neo,
                                                 model: (model.activePen ?? model.selectedPen)?.model)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        penDetails
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
    }

    private var highlightedPen: PenRecord? { model.pens.first { $0.id == model.highlightedID } }

    private var penList: some View {
        List(selection: $model.highlightedID) {
            ForEach(model.pens) { pen in
                VStack(alignment: .leading) {
                    Text(pen.model ?? pen.name)
                    Text(pen.detail).font(.caption)
                    if pen.link == .classic { Text(pen.id).font(.caption.monospaced()) }
                }
                .tag(pen.id)
                .contextMenu {
                    Button("Forget Pen") { model.forget(pen) }.disabled(pen.id == model.activePen?.id)
                }
            }
        }
        .frame(height: 110)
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
                InfoButton("Saved on this Mac, in a file only your user account can read, "
                           + "after the pen accepts it.")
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
            Text("Bluetooth service").font(.headline)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Settings · Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") "
                     + "(build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    .font(.headline)
                // Experimental pens' settings are in their own panel, as each pen reports them.
                if !model.showsExperimentalPen {
                    notebookSettings
                    penSettings
                }
                StorageSettings(model: model.handwriting)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var notebookSettings: some View {
        GroupBox {
            VStack(alignment: .leading) {
                Picker("Notebooks to report", selection: $model.notebookFilterMode) {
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
                    Text("The notebook list from the original Neo SDK.").font(.caption)
                }
            }
            .disabled(model.isConnecting || model.isConnected)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Text("Notebook detection")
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
