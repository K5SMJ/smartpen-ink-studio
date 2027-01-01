import AppKit
import Combine
import Foundation
import InkStudioKit
import InkStudioNeo

struct DiscoveredPen: Identifiable {
    let id: String
    var name: String
    var rssi: Int?
}

enum NotebookFilterMode: String, CaseIterable {
    case originalNeoNotes = "Original Neo Notes"
    case all = "All notebooks"
    case legacyCatalog = "Original legacy SDK catalog"
    case specific = "Specific section/owner/note IDs"
}

final class DiagnosticModel: ObservableObject {
    let handwriting = HandwritingModel()
    let neo = NeoPenSession()
    private var neoChanges: AnyCancellable?
    private var link = PenLink()
    private var retryTimer: Timer?
    @Published private(set) var roster = PenRoster()
    /// The connect window is showing the pen list, even if a pen is connected.
    @Published var choosingPen = false
    /// The pen picked in the Pen Settings list, which Connect there opens.
    @Published var highlightedID: String?
    @Published var showingPenSettings = false
    @Published private(set) var offlineInProgress = false
    @Published private(set) var offlineStatus = "Not requested"
    private var offlineQueue: [OfflineNotebook] = []
    private var importAfterInventory = false
    private enum PreferenceKey {
        static let notebookFilterMode = "neoLegacyInitializationMode"
        static let section = "neoLegacyNotebookSection"
        static let owner = "neoLegacyNotebookOwner"
        static let note = "neoLegacyNotebookNote"
        static let pens = "inkStudioPens"
    }

    @Published var notebookFilterMode: NotebookFilterMode = .originalNeoNotes {
        didSet { UserDefaults.standard.set(notebookFilterMode.rawValue, forKey: PreferenceKey.notebookFilterMode) }
    }
    @Published var specificSection = "" {
        didSet { UserDefaults.standard.set(specificSection, forKey: PreferenceKey.section) }
    }
    @Published var specificOwner = "" {
        didSet { UserDefaults.standard.set(specificOwner, forKey: PreferenceKey.owner) }
    }
    @Published var specificNote = "" {
        didSet { UserDefaults.standard.set(specificNote, forKey: PreferenceKey.note) }
    }
    @Published private(set) var bluetooth = "Not checked (scan not started)"
    @Published private(set) var devices: [DiscoveredPen] = []
    @Published var selectedID: String?
    @Published private(set) var connection = "Disconnected"
    @Published private(set) var handshake = "Unavailable"
    @Published private(set) var authorization = "Unverified"
    @Published var pin = ""
    @Published var rememberPIN = true
    @Published private(set) var hasSavedPIN = false
    @Published private(set) var pinMemoryStatus = "No PIN saved"
    @Published private(set) var canSubmitPIN = false
    @Published private(set) var pinAttemptsLeft = 0
    @Published private(set) var factoryPINRejected = false
    @Published var showingConnectSheet = false
    @Published var importPromptDismissed = false
    @Published private(set) var firmware = "Unavailable"
    @Published private(set) var battery = "Unavailable"
    @Published private(set) var memory = "Unavailable"
    @Published private(set) var powerSettings = "Unavailable"
    @Published private(set) var classicStatus: PenStatus?
    @Published private(set) var settingWriteInProgress = false
    @Published private(set) var settingFeedback = "Connect to read current pen settings"
    @Published private(set) var liveCaptureStatus = "No live packets observed"
    @Published private(set) var livePacketCount = 0
    @Published private(set) var inventoryStatus = "Unavailable"
    @Published private(set) var notebooks: [OfflineNotebook] = []
    @Published private(set) var inventoryInProgress = false
    @Published private(set) var services: [String: [String]] = [:]
    @Published private(set) var log = ""
    @Published private(set) var isConnecting = false
    @Published private(set) var isConnected = false

    private var classicClient: ClassicPenClient?
    private var timeout: Timer?
    private var lastClassicRetry: UInt8?
    private var autoPINAttempted = false
    private var autoPINWasFactory = false
    private var pendingPINToSave: String?
    private let pinStore = PenPINStore()
    private var closing = false
    private let timestamp = ISO8601DateFormatter()
    private lazy var logFile = Self.openLogFile(in: handwriting.archiveURL.deletingLastPathComponent())

    init() {
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let rawValue = UserDefaults.standard.string(forKey: PreferenceKey.notebookFilterMode),
           let savedMode = NotebookFilterMode(rawValue: rawValue) {
            notebookFilterMode = savedMode
        }
        specificSection = UserDefaults.standard.string(forKey: PreferenceKey.section) ?? ""
        specificOwner = UserDefaults.standard.string(forKey: PreferenceKey.owner) ?? ""
        specificNote = UserDefaults.standard.string(forKey: PreferenceKey.note) ?? ""
        append("Ready. Bluetooth has not been started; readings are unverified.")
        AppMigration.messages.forEach(append)
        handwriting.onLog = { [weak self] in self?.append($0) }
        if let data = UserDefaults.standard.data(forKey: PreferenceKey.pens),
           let saved = try? JSONDecoder().decode(PenRoster.self, from: data) {
            roster = saved
        }
        connectExperimentalPens()
        handwriting.start()
        scan()
        // Selected only; nothing connects until the user asks.
        selectedID = roster.automaticChoice(pens)?.id
        highlightedID = selectedID
        updatePINMemoryStatus()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            self?.reconnect(presenting: false)
        }
    }

    /// Experimental pens feed the same notebooks, presentation and envelope icon as the F110.
    private func connectExperimentalPens() {
        neo.onLog = { [weak self] in self?.append($0) }
        neo.onDrawing = { [weak self] in self?.handwriting.receiveExternalDrawing($0) }
        neo.onStroke = { [weak self] in self?.handwriting.finishExternalStroke($0, packets: $1) }
        neo.onStored = { [weak self] page, packets in
            guard let self else { throw LegacyError.invalidData("Handwriting archive unavailable") }
            try self.handwriting.archiveExternal(page, packets: packets)
        }
        neo.onImportFinished = { [weak self] in self?.handwriting.showNewestImport() }
        neo.onState = { [weak self] in self?.experimentalPenChanged($0) }
        neoChanges = neo.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    private func experimentalPenChanged(_ state: NeoPenSession.State) {
        switch state {
        case .ready:
            link.ready()
            if let pen = link.current { roster.identify(pen.id, model: neo.model); saveRoster() }
            if !choosingPen { showingConnectSheet = false }
        case .idle:
            openAfterClosing(link.ended(.ble))
        case .searching, .connecting:
            break
        }
    }

    // MARK: Pen selection

    /// Paired F110s, remembered pens and pens found by searching, last used first.
    var pens: [PenRecord] {
        roster.choices(paired: devices.map { PenRecord(id: $0.id, name: $0.name, link: .classic) },
                       found: neo.devices.map { PenRecord(id: $0.id.uuidString, name: $0.name, link: .ble) })
    }

    var selectedPen: PenRecord? { pens.first { $0.id == selectedID } }
    var activePen: PenRecord? { link.current }
    var isBusy: Bool { isConnecting || isConnected || neo.isActive || neo.seeking != nil }
    /// Pen Settings shows the experimental pen instead of the F110.
    var showsExperimentalPen: Bool { (link.current ?? selectedPen)?.link == .ble }

    /// Opens a pen the user picked, closing the current one first.
    func choose(_ pen: PenRecord) {
        if !isBusy { link = PenLink() }
        if let current = link.current, current.id != pen.id, !confirmLeavingImport() { return }
        choosingPen = false
        roster.select(pen)
        saveRoster()
        highlightedID = pen.id
        switch link.choose(pen) {
        case .open(let pen): open(pen)
        case .close: closeActive()
        case .none:
            if penReady || neo.state == .ready { showingConnectSheet = false }
        }
    }

    func forget(_ pen: PenRecord) {
        guard pen.id != link.current?.id else { return }
        roster.forget(pen.id)
        saveRoster()
    }

    /// Opens the pen list, for changing pens.
    func choosePen() {
        if canScan, !neo.isActive { scan() }
        choosingPen = true
        showingConnectSheet = true
    }

    func reconnect(presenting: Bool) {
        guard !isBusy, !closing, presenting || !showingConnectSheet else { return }
        let last = pens.first { $0.id == roster.lastID } ?? selectedPen
        if let pen = link.retry(last: last, presenting: presenting) { open(pen) }
    }

    private func open(_ pen: PenRecord) {
        guard !isBusy, !closing else { return }
        selectedID = pen.id
        updatePINMemoryStatus()
        link.opening(pen)
        switch pen.link {
        case .classic:
            connectClassic()
            if !isConnecting { _ = link.ended(.classic) }
        case .ble:
            guard let id = UUID(uuidString: pen.id) else { _ = link.ended(.ble); return }
            canSubmitPIN = false
            handwriting.resetLive()
            neo.connect(id: id)
        }
    }

    private func openAfterClosing(_ next: PenRecord?) {
        guard let next else { return }
        DispatchQueue.main.async { [weak self] in self?.open(next) }
    }

    private func confirmLeavingImport() -> Bool {
        let message: String
        if neo.importing {
            message = "The import will stop. The writing stays on the pen."
        } else if offlineInProgress || penHasStoredWriting {
            message = "This pen still has writing to import, and it may not keep it after disconnecting."
        } else {
            return true
        }
        let alert = NSAlert()
        alert.messageText = "Switch pens now?"
        alert.informativeText = message
        alert.addButton(withTitle: "Stay Connected")
        alert.addButton(withTitle: "Switch")
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func saveRoster() {
        UserDefaults.standard.set(try? JSONEncoder().encode(roster), forKey: PreferenceKey.pens)
    }

    func forgetPIN() {
        guard let selectedID else { return }
        do {
            try pinStore.remove(for: selectedID)
            hasSavedPIN = false
            pinMemoryStatus = "No PIN saved"
            append("Saved PIN removed.")
        } catch {
            append("Could not remove the saved PIN: \(error.localizedDescription)")
            pinMemoryStatus = "PIN storage error"
        }
    }

    var canScan: Bool { !isConnecting && !isConnected && !closing }
    var canDisconnect: Bool { isBusy }
    var canWriteClassicSettings: Bool { isConnected && authorization.hasPrefix("Authenticated") && !offlineInProgress && !settingWriteInProgress }

    var canImportOffline: Bool { canWriteClassicSettings && !inventoryInProgress }
    var penReady: Bool { isConnected && authorization.hasPrefix("Authenticated") }
    var penHasStoredWriting: Bool { canImportOffline && !notebooks.isEmpty }

    /// The one Connect action: opens the last pen or the only F110, otherwise lists pens.
    func startConnecting() {
        choosingPen = false
        showingConnectSheet = true
        guard !isBusy else { return }
        scan()
        if let pen = roster.automaticChoice(pens) {
            choose(pen)
        } else if pens.isEmpty {
            neo.search()
        }
    }

    func cancelConnecting() {
        showingConnectSheet = false
        choosingPen = false
        // Closing the window leaves a working connection alone.
        if !penReady, neo.state != .ready { disconnect() }
    }

    // The V1 status byte is assumed to be a percentage; that is not verified on this pen.
    var memoryWarning: String? {
        guard let used = classicStatus?.memoryUsedRaw, used >= 80 else { return nil }
        return "Pen memory is \(used)% used. Import from the pen soon."
    }

    func refreshAndImportOffline() {
        guard canImportOffline else { return }
        importAfterInventory = true
        offlineInProgress = true
        offlineQueue = []
        offlineStatus = "Refreshing offline inventory..."
        do {
            guard let classicClient else { throw LegacyError.bluetooth("Classic client unavailable") }
            try classicClient.requestOfflineInventory()
        } catch {
            stopOfflineImport("Incomplete: \(error.localizedDescription)")
        }
    }

    private func stopOfflineImport(_ message: String) {
        importAfterInventory = false
        offlineInProgress = false
        offlineQueue = []
        offlineStatus = message
        append(message)
        handwriting.showNewestImport()
    }

    private func nextOfflineNotebook() {
        guard !offlineQueue.isEmpty else {
            offlineInProgress = false
            offlineStatus = "Complete; saved on this Mac"
            handwriting.showNewestImport()
            importPromptDismissed = true
            // Re-list so the Import button goes away once the pen has nothing left.
            refreshInventory()
            return
        }
        let notebook = offlineQueue.removeFirst()
        do {
            guard let classicClient else { throw LegacyError.bluetooth("Classic client unavailable") }
            offlineStatus = "Requesting notebook \(notebook.noteID)"
            try classicClient.requestOfflineData(notebook)
        } catch {
            stopOfflineImport("Incomplete: \(error.localizedDescription)")
        }
    }

    func writeClassicSetting(_ setting: ClassicSetting) {
        guard let classicClient else {
            append("Setting not sent: Classic client is unavailable.")
            return
        }
        do {
            try classicClient.writeSetting(setting)
        } catch {
            settingFeedback = "Setting not sent: \(error.localizedDescription)"
            append("Setting not sent: \(error.localizedDescription)")
        }
    }

    func scan() {
        guard canScan else { return }
        devices = []
        services = [:]
        firmware = "Unavailable"
        battery = "Unavailable"
        memory = "Unavailable"
        inventoryStatus = "Unavailable"
        notebooks = []
        inventoryInProgress = false
        handshake = "Unavailable"
        authorization = "Unverified"
        pin = ""
        canSubmitPIN = false
        connection = "Disconnected"
        classicStatus = nil
        lastClassicRetry = nil
        do {
            devices = try ClassicPenClient.pairedPens().map {
                DiscoveredPen(id: $0.address, name: $0.name, rssi: nil)
            }
            bluetooth = "Classic paired devices"
            append("Found \(devices.count) paired F110 device(s). Pair in macOS Bluetooth settings if none appear.")
        } catch {
            bluetooth = "Unavailable"
            append("Classic device listing failed: \(error.localizedDescription)")
        }
    }

    private func connectClassic() {
        guard let id = selectedID else { return }
        let classicFilter: ClassicNotebookFilter
        do {
            classicFilter = try selectedClassicNotebookFilter()
        } catch {
            inventoryStatus = "Invalid notebook filter"
            append("Notebook filter not sent: \(error.localizedDescription)")
            return
        }
        services = [:]
        firmware = "Unavailable"
        battery = "Unavailable"
        memory = "Unavailable"
        powerSettings = "Unavailable"
        classicStatus = nil
        settingWriteInProgress = false
        settingFeedback = "Waiting for pen status"
        inventoryStatus = "Waiting for initialization"
        notebooks = []
        inventoryInProgress = false
        handshake = "Waiting for pen"
        authorization = "Unverified"
        pin = ""
        canSubmitPIN = false
        lastClassicRetry = nil
        autoPINAttempted = false
        autoPINWasFactory = false
        factoryPINRejected = false
        importPromptDismissed = false
        pendingPINToSave = nil
        liveCaptureStatus = "No live packets observed"
        livePacketCount = 0
        handwriting.resetLive()
        isConnecting = true
        connection = "Connecting"
        updatePINMemoryStatus()
        append("Connecting to \(id).")
        do {
            if classicClient == nil {
                let newClient = ClassicPenClient()
                newClient.onEvent = { [weak self] event in self?.handleClassic(event) }
                newClient.archiveOfflineFile = { [weak self] data, source, identity in
                    guard let self else { throw LegacyError.invalidData("Handwriting archive unavailable") }
                    try self.handwriting.archiveOffline(data, source: source, identity: identity)
                }
                classicClient = newClient
            }
            guard let classicClient else { throw LegacyError.bluetooth("Classic client is unavailable") }
            classicClient.notebookFilter = classicFilter
            try classicClient.connect(address: id)
            scheduleTimeout(seconds: 30) { [weak self] in
                guard let self, self.isConnecting || self.isConnected else { return }
                if self.isConnected {
                    self.append("Still waiting for authentication/status; RFCOMM remains connected.")
                } else {
                    self.connection = "Timed out"
                    self.closing = true
                    self.classicClient?.disconnect()
                    self.isConnecting = false
                }
            }
        } catch {
            isConnecting = false
            connection = "Failed"
            append("Connection failed: \(error.localizedDescription)")
        }
    }

    func disconnect() {
        link.userDisconnected()
        guard canDisconnect else { return }
        closeActive()
    }

    private func closeActive() {
        if neo.isActive || neo.seeking != nil { return neo.disconnect() }
        timeout?.invalidate()
        pendingPINToSave = nil
        closing = true
        connection = "Disconnecting"
        append("Disconnect requested.")
        classicClient?.disconnect()
    }

    func submitPIN() {
        guard canSubmitPIN else { return }
        defer { pin = "" }
        do {
            let submittedPIN = pin
            guard let classicClient else { throw LegacyError.bluetooth("Classic client is unavailable") }
            try classicClient.submitPIN(pin)
            pendingPINToSave = rememberPIN ? submittedPIN : nil
            canSubmitPIN = false
            authorization = "PIN sent; awaiting response"
            append("PIN submitted; authorization is unverified.")
        } catch {
            append("PIN not sent: \(error.localizedDescription)")
            authorization = error.localizedDescription
        }
    }

    func refreshInventory() {
        guard isConnected, !inventoryInProgress, !offlineInProgress else { return }
        do {
            guard let classicClient else { throw LegacyError.bluetooth("Classic client is unavailable") }
            try classicClient.requestOfflineInventory()
        } catch {
            inventoryStatus = "Unavailable: \(error.localizedDescription)"
            append("Offline inventory: \(error.localizedDescription)")
        }
    }

    func copyLog() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(log, forType: .string) {
            append("Log copied to clipboard.")
        } else {
            append("Could not copy log to clipboard.")
        }
    }

    func clearLog() {
        log = ""
    }

    func saveLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ink-studio-diagnostic.log"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try log.write(to: url, atomically: true, encoding: .utf8)
            append("Log saved to \(url.path).")
        } catch {
            append("Could not save log: \(error.localizedDescription)")
        }
    }

    private func scheduleTimeout(seconds: TimeInterval, action: @escaping () -> Void) {
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in action() }
    }

    private func append(_ message: String) {
        // Redacted as written, so the window, the file, Copy and Save are all safe to share.
        let line = "[\(timestamp.string(from: Date()))] \(DiagnosticPrivacy.redact(message))\n"
        log += line
        logFile?.seekToEndOfFile()
        logFile?.write(Data(line.utf8))
    }

    /// Keeps the log across quits. The previous file is replaced once the current one passes 5 MB.
    private static func openLogFile(in folder: URL) -> FileHandle? {
        let manager = FileManager.default
        let url = folder.appendingPathComponent("diagnostic.log")
        let previous = folder.appendingPathComponent("diagnostic.previous.log")
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        if let size = try? manager.attributesOfItem(atPath: url.path)[.size] as? Int, size > 5_000_000 {
            try? manager.removeItem(at: previous)
            try? manager.moveItem(at: url, to: previous)
        }
        if !manager.fileExists(atPath: url.path) { manager.createFile(atPath: url.path, contents: nil) }
        return try? FileHandle(forWritingTo: url)
    }

    private func handleClassic(_ event: ClassicPenEvent) {
        switch event {
        case .connected(let address):
            isConnecting = false
            isConnected = true
            connection = "RFCOMM connected"
            handshake = "Waiting for pen-on and status"
            services = ["1101": ["Serial Port RFCOMM (not GATT)"]]
            append("Classic RFCOMM connected: \(address).")
        case .firmware(let value):
            firmware = value
            append("Firmware: \(value).")
        case .passwordRequested(let retry, let reset):
            let attempts = Int(reset) - Int(retry)
            canSubmitPIN = attempts > 1
            pinAttemptsLeft = attempts
            let rejected = lastClassicRetry.map { retry > $0 } ?? false
            authorization = attempts > 1
                ? "PIN requested (\(attempts) attempts before reset)"
                : "PIN blocked: reset risk"
            if rejected { authorization = "PIN rejected; " + authorization }
            lastClassicRetry = retry
            append("PIN requested: retry \(retry), reset threshold \(reset).")
            if rejected { pendingPINToSave = nil }
            if rejected, autoPINWasFactory {
                autoPINWasFactory = false
                factoryPINRejected = true
            } else if rejected, autoPINAttempted, let selectedID {
                do {
                    try pinStore.remove(for: selectedID)
                    hasSavedPIN = false
                    pinMemoryStatus = "No PIN saved"
                    append("Saved PIN was rejected and removed to avoid another automatic attempt.")
                } catch {
                    append("Saved PIN was rejected; could not remove it: \(error.localizedDescription)")
                    pinMemoryStatus = "PIN storage error"
                }
            }
            if canSubmitPIN, !rejected, !autoPINAttempted {
                submitAutomaticPIN(retry: retry, reset: reset)
            }
        case .status(let status):
            timeout?.invalidate()
            classicStatus = status
            if !settingWriteInProgress { settingFeedback = "Selections show confirmed status readback" }
            canSubmitPIN = false
            authorization = "Authenticated (V1 status received)"
            handshake = "Ready"
            battery = status.batteryText
            memory = "\(status.memoryUsedRaw)% used"
            if let autoPower = status.autoPowerRaw, let shutdown = status.autoShutdownRaw,
               let acceleration = status.accelerationRaw, let sensitivity = status.sensitivityRaw {
                let power = autoPower == 1 ? "enabled" : (autoPower == 2 ? "disabled" : "unknown (\(autoPower))")
                let accel = acceleration == 1 ? "enabled" : (acceleration == 2 ? "disabled" : "unknown (\(acceleration))")
                powerSettings = "Auto-on \(power); auto-off \(shutdown) min; sensitivity \(sensitivity); acceleration \(accel)"
                append("Power settings: \(powerSettings).")
            } else {
                powerSettings = "Not included in status"
            }
            append("Classic status: battery \(status.batteryRaw), memory used \(status.memoryUsedRaw) (raw).")
            link.ready()
            if !choosingPen { showingConnectSheet = false }
            if let selectedID { UserDefaults.standard.removeObject(forKey: factoryTriedKey(selectedID)) }
            savePendingPINAfterAuthentication()
        case .pageIdentification(let section, let owner, let note, let page, let payload):
            handwriting.receiveLive(command: 0x15, payload: payload)
            livePacketCount += 1
            liveCaptureStatus = "Page \(section)/\(owner)/\(note), page \(page)"
            append("Live page-ID V1 15: section \(section), owner \(owner), note \(note), page \(page); raw \(formatPayload(payload)).")
        case .liveDataPacket(let command, let payload):
            handwriting.receiveLive(command: command, payload: payload)
            livePacketCount += 1
            if command == 0x11 {
                liveCaptureStatus = "Live dot data: \(payload.count) bytes"
                if livePacketCount <= 5 || livePacketCount.isMultiple(of: 25) {
                    append("Live dot-data V1 11 packet \(livePacketCount): \(payload.count) bytes.")
                }
            } else {
                let state = payload.count > 8 ? payload[8] : 0xFF
                let stateText = state == 0 ? "pen down" : (state == 1 ? "pen up" : "state unavailable")
                liveCaptureStatus = "\(stateText.capitalized) packet V1 \(String(format: "%02X", command))"
                append("Live \(stateText) V1 \(String(format: "%02X", command)) (\(payload.count) bytes): \(formatPayload(payload)).")
            }
        case .inventoryStarted:
            inventoryInProgress = true
            notebooks = []
            inventoryStatus = "Request sent; waiting for response"
            append("Classic offline notebook inventory requested.")
        case .inventory(let values, let complete):
            notebooks = values
            inventoryInProgress = !complete
            inventoryStatus = complete ? "Complete: \(values.count) notebook(s)" : "Receiving: \(values.count) notebook(s)"
            append("Classic inventory \(complete ? "complete" : "partial"): \(values.count) notebook(s).")
            for notebook in values {
                append("  Section \(notebook.section), owner \(notebook.owner), notebook \(notebook.noteID)")
            }
            if complete, importAfterInventory {
                importAfterInventory = false
                if values.isEmpty {
                    stopOfflineImport("No stored offline notebooks reported by the pen")
                } else {
                    offlineQueue = values
                    nextOfflineNotebook()
                }
            }
        case .inventoryFailed(let message):
            inventoryInProgress = false
            inventoryStatus = "Incomplete: \(message)"
            append("Classic inventory incomplete: \(message)")
            if importAfterInventory { stopOfflineImport("Offline import incomplete: \(message)") }
        case .offlineProgress(let name, let received, let total):
            offlineStatus = "\(name): \(received)/\(total) bytes"
        case .offlineCompleted:
            nextOfflineNotebook()
        case .offlineFailed(let message):
            // A preceding .failed already reported the cause; do not replace it with "disconnected".
            if offlineInProgress { stopOfflineImport("Incomplete: \(message)") }
        case .diagnostic(let message):
            let pending = classicClient?.isSettingInProgress == true
            if pending || settingWriteInProgress || message.hasPrefix("ERROR:") || message.hasPrefix("Status confirms") {
                settingFeedback = message
            }
            settingWriteInProgress = pending
            append(message)
        case .failed(let message):
            timeout?.invalidate()
            connection = "Failed"
            handshake = "Failed; see log"
            isConnecting = false
            isConnected = false
            canSubmitPIN = false
            if offlineInProgress { stopOfflineImport("Offline import interrupted: \(message). Reconnect and refresh to retry.") }
            append("Classic error: \(message)")
        case .disconnected:
            handwriting.resetLive()
            classicStatus = nil
            settingWriteInProgress = false
            settingFeedback = "Disconnected; reconnect to read current pen settings"
            timeout?.invalidate()
            isConnecting = false
            isConnected = false
            canSubmitPIN = false
            pin = ""
            inventoryInProgress = false
            if offlineInProgress {
                stopOfflineImport("Offline import interrupted. Reconnect and refresh to retry; local copies retained.")
            }
            authorization = "Unverified"
            notebooks = []
            closing = false
            if connection != "Failed" && connection != "Timed out" { connection = "Disconnected" }
            handshake = "Unavailable (disconnected)"
            append("Classic RFCOMM disconnected.")
            openAfterClosing(link.ended(.classic))
        }
    }

    private func updatePINMemoryStatus() {
        guard let selectedID else {
            hasSavedPIN = false
            pinMemoryStatus = "No PIN saved"
            return
        }
        do {
            hasSavedPIN = try pinStore.hasPIN(for: selectedID)
            pinMemoryStatus = hasSavedPIN ? "PIN saved for this pen" : "No PIN saved"
        } catch {
            hasSavedPIN = false
            pinMemoryStatus = "PIN storage error"
            append("Could not check for a saved PIN: \(error.localizedDescription)")
        }
    }

    private func factoryTriedKey(_ pen: String) -> String { "neoLegacyFactoryPINTried-\(pen.lowercased())" }

    private func submitAutomaticPIN(retry: UInt8, reset: UInt8) {
        guard let selectedID, let classicClient, rememberPIN || !hasSavedPIN else { return }
        do {
            let pin: String
            switch AutoPIN.choose(savedPIN: try pinStore.pin(for: selectedID), retry: retry, reset: reset,
                                  factoryTried: UserDefaults.standard.bool(forKey: factoryTriedKey(selectedID))) {
            case .ask: return
            case .saved(let saved): pin = saved
            case .factory:
                pin = AutoPIN.factoryPIN
                // Recorded before sending; cleared only when the pen accepts us.
                UserDefaults.standard.set(true, forKey: factoryTriedKey(selectedID))
                autoPINWasFactory = true
                if rememberPIN { pendingPINToSave = pin }
            }
            autoPINAttempted = true
            try classicClient.submitPIN(pin)
            canSubmitPIN = false
            authorization = "PIN sent; awaiting authentication"
            append("Submitted the \(autoPINWasFactory ? "factory" : "saved") PIN; awaiting authentication.")
        } catch {
            append("Could not submit a PIN automatically: \(error.localizedDescription)")
        }
    }

    private func savePendingPINAfterAuthentication() {
        guard let pendingPINToSave, let selectedID else { return }
        self.pendingPINToSave = nil
        do {
            try pinStore.save(pendingPINToSave, for: selectedID)
            hasSavedPIN = true
            pinMemoryStatus = "PIN saved for this pen"
            append("Successfully authenticated PIN saved on this Mac.")
        } catch {
            pinMemoryStatus = "PIN storage error"
            append("Authentication succeeded, but the PIN could not be saved: \(error.localizedDescription)")
        }
    }

    private func selectedClassicNotebookFilter() throws -> ClassicNotebookFilter {
        switch notebookFilterMode {
        case .originalNeoNotes:
            return .originalNeoNotes
        case .all:
            return .allNotebooks
        case .legacyCatalog:
            return .legacySDKCatalog
        case .specific:
            guard let section = UInt8(specificSection),
                  let owner = UInt32(specificOwner), owner <= 0x00FF_FFFF,
                  let note = UInt32(specificNote) else {
                throw LegacyError.invalidData("Enter decimal section (0-255), owner (0-16777215), and note (0-4294967295) IDs")
            }
            return .specific(section: section, owner: owner, note: note)
        }
    }

    private func formatPayload(_ payload: Data) -> String {
        payload.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
