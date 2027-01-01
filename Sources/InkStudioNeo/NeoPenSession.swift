import CoreBluetooth
import Foundation
import InkStudioKit
import NISDK3

public struct NeoDevice: Identifiable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    fileprivate let peripheral: CBPeripheral
}

/// What the pen reports. A nil switch means the pen does not have that setting.
public struct NeoPenStatus {
    public let battery: Int
    public let charging: Bool
    public let memoryUsed: Int
    public let autoPowerOffMinutes: Int
    public let powerOnByTip, beep, offlineSave: Bool?

    init(_ setting: PenSettingStruct) {
        func flag(_ value: OnOff) -> Bool? { value == .Ignore ? nil : value == .On }
        battery = Int(setting.battLevel)
        charging = setting.charging == .On
        memoryUsed = Int(setting.memoryUsed)
        autoPowerOffMinutes = Int(setting.autoPwrOffTime)
        powerOnByTip = flag(setting.usePenTipOnOff)
        beep = flag(setting.beepOnOff)
        offlineSave = flag(setting.offlineOnOff)
    }
}

/// A setting the app may change. Only the ones a pen reports are offered.
public enum NeoSetting {
    case autoPowerOffMinutes(Int), powerOnByTip(Bool), beep(Bool), offlineSave(Bool)
}

/// Experimental support for other Neo smartpens over Bluetooth LE, through Neo's own SDK.
/// It never deletes from the pen, updates firmware or changes a PIN.
public final class NeoPenSession: ObservableObject {
    public enum State: Equatable { case idle, searching, connecting, ready }

    @Published public private(set) var state = State.idle {
        didSet { if state != oldValue { onState?(state) } }
    }
    /// The remembered pen being looked for before connecting to it.
    @Published public private(set) var seeking: UUID?
    @Published public private(set) var devices: [NeoDevice] = []
    @Published public private(set) var status = ""
    @Published public private(set) var model = ""
    @Published public private(set) var firmware = ""
    @Published public private(set) var protocolVersion = ""
    @Published public private(set) var penStatus: NeoPenStatus?
    /// Connection events for a compatibility report: no PIN, address or handwriting.
    public private(set) var history: [String] = []
    /// Set while the pen waits for its PIN: wrong tries left before it resets itself.
    @Published public private(set) var pinTriesLeft: Int?
    @Published public private(set) var importing = false

    public var onLog: ((String) -> Void)?
    public var onState: ((State) -> Void)?
    public var onDrawing: ((InkPage?) -> Void)?
    public var onStroke: ((InkPage, Data) -> Void)?
    /// Must save durably before returning.
    public var onStored: ((InkPage, Data) throws -> Void)?
    public var onImportFinished: (() -> Void)?

    public var isActive: Bool { state == .connecting || state == .ready }

    private var finder: PenFinder { PenFinder.shared }
    private var pen: PenController?
    private var peripheral: CBPeripheral?
    private var stream: NeoStream?
    private var finderProxy: FinderProxy?
    private var timer: Timer?
    private var settingTimer: Timer?
    private var queue: [OfflineNoteList.Note] = []
    private var importedStrokes = 0

    public init() {}

    public func search() {
        guard !isActive else { return }
        if finderProxy == nil {
            let proxy = FinderProxy(self)
            finderProxy = proxy
            finder.delegate = proxy
        }
        devices = []
        state = .searching
        status = "Searching… turn the pen on and keep it close."
        scanWhenBluetoothIsOn(attempts: 20)
    }

    /// The SDK ignores a scan asked for before Bluetooth is ready.
    private func scanWhenBluetoothIsOn(attempts: Int) {
        guard state == .searching else { return }
        if finder.bluetoothOn {
            finder.scan(15)
        } else if attempts > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.scanWhenBluetoothIsOn(attempts: attempts - 1)
            }
        } else {
            seeking = nil
            state = .idle
            report("Bluetooth is off, or this app is not allowed to use it (System Settings, Privacy & Security).")
        }
    }

    /// Connects to a remembered pen, searching for it first. No other pen is accepted.
    public func connect(id: UUID) {
        guard !isActive else { return }
        if let device = devices.first(where: { $0.id == id }) { return connect(device) }
        search()
        seeking = id
    }

    public func connect(_ device: NeoDevice) {
        guard !isActive else { return }
        seeking = nil
        finder.scanStop()
        peripheral = device.peripheral
        state = .connecting
        report("Connecting to \(device.name)…")
        finder.connectPeripheral(device.peripheral)
        arm(30) { [weak self] in
            guard let self, self.state == .connecting, self.pinTriesLeft == nil else { return }
            self.disconnect()
            self.report("Could not connect. Check that the pen is on and not connected to a phone or another app.")
        }
    }

    public func disconnect() {
        if seeking != nil {
            seeking = nil
            finder.scanStop()
            state = .idle
            return
        }
        guard isActive, let peripheral else { return }
        if let pen { pen.disConnect() } else { finder.disConnect(peripheral) }
        ended("Disconnected")
    }

    /// Only ever on the user's request, and never with the last try before a reset.
    public func submitPIN(_ pin: String) {
        guard let pen, let tries = pinTriesLeft, tries > 1, pin.count == 4,
              pin.allSatisfy({ "0123456789".contains($0) }) else { return }
        pinTriesLeft = nil
        report("PIN sent.")
        pen.requestComparePassword(pin)
    }

    public func importStored() {
        guard state == .ready, !importing, let pen else { return }
        importing = true
        importedStrokes = 0
        queue = []
        report("Asking the pen for stored writing…")
        watchImport()
        pen.requestOfflineNoteList()
    }

    public func write(_ change: NeoSetting) {
        guard state == .ready, !importing, let pen else { return }
        switch change {
        case .autoPowerOffMinutes(let minutes): pen.requestSetPenAutoPowerOffTime(UInt16(minutes))
        case .powerOnByTip(let on): pen.requestSetPenAutoPowerOn(on ? .On : .Off)
        case .beep(let on): pen.requestSetPenBeep(on ? .On : .Off)
        case .offlineSave(let on): pen.requestSetPenOfflineSave(on ? .On : .Off)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.pen?.requestPenSettingInfo() }
    }

    // MARK: finder callbacks

    fileprivate func discovered(_ device: NeoDevice) {
        guard state == .searching, !devices.contains(where: { $0.id == device.id }) else { return }
        devices.append(device)
        if device.id == seeking { connect(device) }
    }

    fileprivate func searchEnded() {
        guard state == .searching else { return }
        let missed = seeking != nil
        seeking = nil
        status = missed ? "Your pen was not found. Turn it on and try again."
            : devices.isEmpty ? "No pen found. Turn it on, close other pen apps and search again."
            : "Choose your pen."
        state = .idle
    }

    fileprivate func connected(_ controller: PenController, stream: NeoStream) {
        guard state == .connecting else { return controller.disConnect() }
        pen = controller
        self.stream = stream
        stream.onEvent = { [weak self] in self?.handle($0) }
    }

    fileprivate func disconnected(_ lost: CBPeripheral?) {
        guard isActive, lost == nil || lost == peripheral else { return }
        ended("The pen disconnected")
    }

    private func ended(_ message: String) {
        timer?.invalidate()
        settingTimer?.invalidate()
        onDrawing?(nil)
        pen = nil
        stream = nil
        peripheral = nil
        devices = []
        penStatus = nil
        pinTriesLeft = nil
        queue = []
        state = .idle
        if importing {
            importing = false
            report("\(message). Import stopped; connect and import again.")
        } else {
            report(message + ".")
        }
    }

    // MARK: pen callbacks

    private func handle(_ event: NeoEvent) {
        switch event {
        case .drawing(let page): onDrawing?(page)
        case .stroke(let page, let packets): onStroke?(page, packets)
        case .stored(let pages, let packets):
            guard importing else { return }
            do {
                for page in pages {
                    try onStored?(page, packets)
                    importedStrokes += page.strokes.count
                }
                watchImport()
            } catch {
                finishImport("Import stopped, could not save: \(error.localizedDescription). The writing is still on the pen.")
            }
        case .message(let message): handle(message)
        }
    }

    private func handle(_ message: PenMessage) {
        switch message {
        case .PEN_AUTHORIZED: authorized()
        case .PEN_PASSWORD_REQUEST(let request):
            guard request.status == .NeedPassword else { return }
            timer?.invalidate()
            let tries = max(Int(request.resetCount) - Int(request.retryCount), 0)
            pinTriesLeft = tries
            report(tries > 1 ? "This pen is locked with a PIN. \(tries) wrong tries will reset it."
                   : "The pen allows only one more PIN try before it resets, so this app will not send one.")
        case .PEN_SETTING_INFO(let value): penStatus = NeoPenStatus(value)
        case .PEN_SETUP_SUCCESS(let type): log("Pen accepted setting \(type).")
        case .PEN_SETUP_FAILURE(let code): report("The pen refused that setting (\(code)).")
        case .EVENT_LOW_BATTERY(let level): report("Pen battery is at \(level)%.")
        case .EVENT_POWER_OFF(let reason): log("Pen powered off: \(reason).")
        case .PEN_CONNECTION_FAILURE_BTDUPLICATE: report("The pen is already connected to another device.")
        case .EVENT_DOT_ERROR(let error): log("Pen could not read the paper (code \(error.code)).")
        case .PEN_PACKET_ERROR(let error): log("Packet error: \(error).")
        case .OFFLINE_DATA_NOTE_LIST(let list):
            guard importing else { return }
            queue = list.notes
            log("Stored notebooks: " + queue.map { "\($0.section)/\($0.owner)/\($0.note)" }.joined(separator: ", "))
            importNext()
        case .OFFLINE_DATA_SEND_START: watchImport()
        case .OFFLINE_DATA_SEND_STATUS(let percent):
            guard importing else { return }
            watchImport()
            if percent >= 100 { importNext() }
        case .OFFLINE_DATA_SEND_FAILURE:
            guard importing else { return }
            finishImport("The pen reported a failed transfer. The writing is still on the pen.")
        default: log("Pen message: \(message)")
        }
    }

    private func authorized() {
        guard state == .connecting, let pen else { return }
        timer?.invalidate()
        pinTriesLeft = nil
        let version = pen.requestPenVersionInfo()
        model = version?.deviceName ?? ""
        firmware = version?.firmwareVersion ?? ""
        protocolVersion = version?.protocolVer ?? ""
        penStatus = pen.penSetting.map(NeoPenStatus.init)
        state = .ready
        report("Connected (experimental). Write on Ncode paper, or import stored writing.")
        log("Model \(model), firmware \(firmware), protocol \(protocolVersion).")
        pen.requestSetPenTime()
        pen.requestPenSettingInfo()
        pen.requestUsingAllNote()
        settingTimer?.invalidate()
        settingTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, !self.importing else { return }
            self.pen?.requestPenSettingInfo()
        }
    }

    private func importNext() {
        guard !queue.isEmpty else {
            return finishImport(importedStrokes == 0 ? "The pen sent no stored writing."
                                : "Imported \(importedStrokes) strokes. They also remain on the pen.")
        }
        let note = queue.removeFirst()
        report("Importing notebook \(note.note)…")
        watchImport()
        // false: keep the writing on the pen.
        pen?.requestOfflineData(note.section, note.owner, note.note, false)
    }

    private func watchImport() {
        guard importing else { return }
        arm(30) { [weak self] in
            self?.finishImport("The pen stopped responding during import. The writing is still on the pen.")
        }
    }

    private func finishImport(_ message: String) {
        timer?.invalidate()
        queue = []
        importing = false
        report(message)
        onImportFinished?()
    }

    private func arm(_ seconds: TimeInterval, _ action: @escaping () -> Void) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in action() }
    }

    private func report(_ message: String) {
        status = message
        log(message)
    }

    private func log(_ message: String) {
        history = (history + [message]).suffix(200)
        onLog?("Experimental pen: \(message)")
    }
}

/// The SDK calls these on its own Bluetooth queue.
private final class FinderProxy: PenFinderDelegate {
    weak var session: NeoPenSession?
    init(_ session: NeoPenSession) { self.session = session }

    func discoverPen(_ peripheral: CBPeripheral, _ pen: PenAdvertisementStruct, _ rssi: Int) {
        let name = pen.subName.isEmpty ? "Neo smartpen" : pen.subName
        let device = NeoDevice(id: peripheral.identifier, name: name, rssi: rssi, peripheral: peripheral)
        DispatchQueue.main.async { self.session?.discovered(device) }
    }

    func scanStop() { DispatchQueue.main.async { self.session?.searchEnded() } }

    func didConnect(_ controller: PenController) {
        // Attached here, before the SDK asks the pen for its version.
        let stream = NeoStream()
        stream.attach(controller)
        DispatchQueue.main.async { self.session?.connected(controller, stream: stream) }
    }

    func didFailToConnect(_ peripheral: CBPeripheral, _ error: Error?) {
        DispatchQueue.main.async { self.session?.disconnected(peripheral) }
    }

    func didDisconnect(_ central: CBCentralManager, _ peripheral: CBPeripheral?, _ error: Error?) {
        DispatchQueue.main.async { self.session?.disconnected(peripheral) }
    }
}
