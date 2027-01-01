import CoreBluetooth
import Foundation

public enum PenEvent {
    case bluetoothState(String)
    case scanning
    case discovered(id: UUID, name: String, rssi: Int)
    case connected(id: UUID)
    case services([String])
    case characteristics(service: String, uuids: [String])
    case discoveryCompleted
    case noteFilterWriteCompleted
    case offlineInventoryStarted
    case offlineInventory(notebooks: [OfflineNotebook], complete: Bool)
    case offlineInventoryFailed(String)
    case diagnostic(String)
    case passwordRequested(retry: UInt8, reset: UInt8)
    case passwordWriteCompleted
    case readyWriteCompleted
    case firmware(String)
    case status(PenStatus)
    case failed(String)
    case disconnected
}

/// All operations and callbacks must be used on the main queue.
public final class LegacyPenClient: NSObject {
    public var onEvent: ((PenEvent) -> Void)?

    private var central: CBCentralManager!
    private var discovered: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var readyCharacteristic: CBCharacteristic?
    private var noteIDListCharacteristic: CBCharacteristic?
    private var setStatusCharacteristic: CBCharacteristic?
    private var offlineListRequestCharacteristic: CBCharacteristic?
    private var passwordCharacteristic: CBCharacteristic?
    private var passwordChallenge: PasswordChallenge?
    private lazy var handshake = LegacyHandshake(transport: self)
    private var scanningRequested = false
    private var failed = false
    private var pendingServices = Set<ObjectIdentifier>()
    private var stopping = false
    private var noteFilterAcknowledged = false
    private var offlineListNotifying = false
    private var offlineListFound = false
    private var inventoryActive = false
    private var inventoryComplete = false
    private var inventoryTimer: Timer?
    private var inventory = Set<OfflineNotebook>()
    private var latestStatus: PenStatus?
    private var clockHandled = false
    private var initializationGate = InitializationGate()

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public func startScanning() {
        guard peripheral == nil else {
            onEvent?(.failed("Disconnect the current pen before scanning"))
            return
        }
        failed = false
        discovered.removeAll()
        scanningRequested = true
        switch central.state {
        case .poweredOn: scan()
        case .unknown, .resetting: break
        default: centralManagerDidUpdateState(central)
        }
    }

    public func stopScanning() {
        scanningRequested = false
        central.stopScan()
    }

    public func connect(to id: UUID) throws {
        guard peripheral == nil, let candidate = discovered[id] else {
            throw LegacyError.bluetooth("The selected peripheral has not been discovered or a connection is already active")
        }
        central.stopScan()
        scanningRequested = false
        readyCharacteristic = nil
        noteIDListCharacteristic = nil
        setStatusCharacteristic = nil
        offlineListRequestCharacteristic = nil
        passwordCharacteristic = nil
        passwordChallenge = nil
        noteFilterAcknowledged = false
        offlineListNotifying = false
        offlineListFound = false
        inventoryActive = false
        inventoryComplete = false
        inventoryTimer?.invalidate()
        inventory.removeAll()
        latestStatus = nil
        clockHandled = false
        initializationGate = InitializationGate()
        handshake = LegacyHandshake(transport: self)
        stopping = false
        peripheral = candidate
        candidate.delegate = self
        central.connect(candidate, options: nil)
    }

    public func disconnect() {
        stopScanning()
        inventoryTimer?.invalidate()
        if inventoryActive {
            inventoryActive = false
            onEvent?(.offlineInventoryFailed("Disconnected before the notebook inventory completed"))
        }
        if let peripheral {
            stopping = true
            central.cancelPeripheralConnection(peripheral)
        }
    }

    public func submitPIN(_ pin: String) throws {
        guard !failed, !stopping, let peripheral, let characteristic = passwordCharacteristic,
              characteristic.properties.contains(.write), let challenge = passwordChallenge else {
            throw LegacyError.bluetooth("No writable password request is pending")
        }
        let response = try challenge.response(pin: pin)
        passwordChallenge = nil
        peripheral.writeValue(response, for: characteristic, type: .withResponse)
    }

    public func enableAllNotebooks() throws {
        guard !failed, !stopping, let peripheral, let characteristic = noteIDListCharacteristic,
              characteristic.properties.contains(.write) else {
            throw LegacyError.bluetooth("Notebook filter characteristic is not available for writing")
        }
        let data = NoteIDList.allNotebooks()
        guard data.count <= peripheral.maximumWriteValueLength(for: .withResponse) else {
            throw LegacyError.bluetooth("Notebook filter command exceeds the maximum write length")
        }
        onEvent?(.diagnostic("Writing SDK all-notebooks filter to 18F5/2AB2."))
        guard !failed, !stopping, peripheral === self.peripheral else {
            throw LegacyError.bluetooth("Notebook filter write cancelled")
        }
        peripheral.writeValue(data, for: characteristic, type: .withResponse)
    }

    public func requestOfflineInventory() throws {
        guard !failed, !stopping, let peripheral, let characteristic = offlineListRequestCharacteristic,
              characteristic.properties.contains(.write), offlineListNotifying else {
            throw LegacyError.bluetooth("Offline inventory request or notification is unavailable")
        }
        guard !inventoryActive else { throw LegacyError.bluetooth("Offline inventory is already in progress") }
        inventory.removeAll()
        inventoryComplete = false
        inventoryActive = true
        onEvent?(.offlineInventoryStarted)
        guard !failed, !stopping, peripheral === self.peripheral else {
            inventoryActive = false
            throw LegacyError.bluetooth("Offline inventory request cancelled")
        }
        onEvent?(.diagnostic("Writing offline notebook list request 00 to 18F2/2AC1."))
        guard !failed, !stopping, peripheral === self.peripheral else {
            inventoryActive = false
            throw LegacyError.bluetooth("Offline inventory request cancelled")
        }
        peripheral.writeValue(Data([0]), for: characteristic, type: .withResponse)
        inventoryTimer?.invalidate()
        inventoryTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            guard let self, self.inventoryActive else { return }
            self.inventoryActive = false
            self.onEvent?(.offlineInventoryFailed("No complete offline notebook list received within 15 seconds"))
        }
    }

    private func startInventoryIfPossible() {
        guard noteFilterAcknowledged, offlineListNotifying, offlineListRequestCharacteristic != nil,
              !inventoryActive, !inventoryComplete else { return }
        do {
            try requestOfflineInventory()
        } catch {
            onEvent?(.offlineInventoryFailed(error.localizedDescription))
        }
    }

    private func initializeIfPossible() {
        guard !failed, !stopping, noteIDListCharacteristic != nil,
              initializationGate.startIfReady() else { return }
        run { try enableAllNotebooks() }
    }

    private func synchronizeClockIfPossible() {
        guard !clockHandled, let status = latestStatus, let peripheral, let characteristic = setStatusCharacteristic,
              !failed, !stopping else { return }
        do {
            let now = Date()
            let milliseconds = UInt64(now.timeIntervalSince1970 * 1_000)
            let offset = Int32(TimeZone.current.secondsFromGMT(for: now) * 1_000)
            guard let data = try status.clockUpdate(nowMilliseconds: milliseconds, timezoneMilliseconds: offset) else {
                clockHandled = true
                onEvent?(.diagnostic("Pen clock is within the SDK's two-second tolerance."))
                return
            }
            guard characteristic.properties.contains(.write),
                  data.count <= peripheral.maximumWriteValueLength(for: .withResponse) else {
                throw LegacyError.bluetooth("Pen state characteristic cannot accept the clock/settings packet")
            }
            clockHandled = true
            onEvent?(.diagnostic("Synchronizing pen clock and timezone using the SDK's current-settings packet."))
            guard !failed, !stopping, peripheral === self.peripheral else { return }
            peripheral.writeValue(data, for: characteristic, type: .withResponse)
        } catch {
            onEvent?(.diagnostic("Clock synchronization unavailable: \(error.localizedDescription)"))
        }
    }

    private func scan() {
        central.scanForPeripherals(
            withServices: [CBUUID(string: LegacyUUID.pen), CBUUID(string: LegacyUUID.system)],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        onEvent?(.scanning)
    }

    private func fail(_ error: Error) {
        guard !failed else { return }
        failed = true
        onEvent?(.failed(error.localizedDescription))
        disconnect()
    }

    private func run(_ operation: () throws -> Void) {
        guard !failed else { return }
        do { try operation() } catch { fail(error) }
    }

    private func logHandshakeWait() {
        let waiting = handshake.waitingFor
        if !waiting.isEmpty {
            onEvent?(.diagnostic("Ready exchange waiting for: \(waiting.joined(separator: "; "))"))
        }
    }

    private func propertiesDescription(_ properties: CBCharacteristicProperties) -> String {
        let flags: [(CBCharacteristicProperties, String)] = [
            (.broadcast, "broadcast"), (.read, "read"), (.writeWithoutResponse, "writeWithoutResponse"),
            (.write, "write"), (.notify, "notify"), (.indicate, "indicate"),
            (.authenticatedSignedWrites, "authenticatedSignedWrites"),
            (.extendedProperties, "extendedProperties"), (.notifyEncryptionRequired, "notifyEncryptionRequired"),
            (.indicateEncryptionRequired, "indicateEncryptionRequired"),
        ]
        let names = flags.compactMap { properties.contains($0.0) ? $0.1 : nil }
        return "\(names.isEmpty ? "none" : names.joined(separator: ", ")) (0x\(String(properties.rawValue, radix: 16)))"
    }
}

extension LegacyPenClient: ReadyTransport {
    func sendReady() throws {
        guard !failed, !stopping, let peripheral, let characteristic = readyCharacteristic,
              characteristic.properties.contains(.write) else {
            throw LegacyError.bluetooth("Ready-exchange characteristic is unavailable or not writable with response")
        }
        onEvent?(.diagnostic("Writing ready response 01 to 18F5/2AB4 with response."))
        guard !failed, !stopping, peripheral === self.peripheral else {
            throw LegacyError.bluetooth("Ready exchange cancelled before write")
        }
        peripheral.writeValue(Data([1]), for: characteristic, type: .withResponse)
    }
}

extension LegacyPenClient: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state: String
        switch central.state {
        case .poweredOn: state = "Powered on"
        case .unknown: state = "Unknown"
        case .resetting: state = "Resetting"
        case .poweredOff: state = "Powered off"
        case .unauthorized: state = "Unauthorized"
        case .unsupported: state = "Unsupported"
        @unknown default: state = "Unknown state"
        }
        onEvent?(.bluetoothState(state))
        switch central.state {
        case .poweredOn: if scanningRequested { scan() }
        case .unknown, .resetting: break
        case .poweredOff: fail(LegacyError.bluetooth("Bluetooth is powered off"))
        case .unauthorized: fail(LegacyError.bluetooth("Bluetooth access is not authorized"))
        case .unsupported: fail(LegacyError.bluetooth("Bluetooth LE is unsupported"))
        @unknown default: fail(LegacyError.bluetooth("Unknown Bluetooth state"))
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard !failed else { return }
        discovered[peripheral.identifier] = peripheral
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Unknown"
        onEvent?(.discovered(id: peripheral.identifier, name: name, rssi: RSSI.intValue))
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        onEvent?(.connected(id: peripheral.identifier))
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        peripheral.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        if !stopping { fail(error ?? LegacyError.bluetooth("Connection failed")) }
        self.peripheral = nil
        stopping = false
        onEvent?(.disconnected)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        self.peripheral = nil
        inventoryTimer?.invalidate()
        if inventoryActive {
            inventoryActive = false
            onEvent?(.offlineInventoryFailed("Disconnected before the notebook inventory completed"))
        }
        if let error, !failed, !stopping { fail(error) }
        stopping = false
        onEvent?(.disconnected)
    }
}

extension LegacyPenClient: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        if let error { fail(error); return }
        guard let services = peripheral.services else {
            fail(LegacyError.bluetooth("No Bluetooth services were returned"))
            return
        }
        onEvent?(.services(services.map { $0.uuid.uuidString }.sorted()))
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        guard
              services.contains(where: { $0.uuid == CBUUID(string: LegacyUUID.pen) }),
              services.contains(where: { $0.uuid == CBUUID(string: LegacyUUID.system) }) else {
            fail(LegacyError.bluetooth("Required legacy pen or system service is missing"))
            return
        }
        pendingServices = Set(services.map(ObjectIdentifier.init))
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        if let error { fail(error); return }
        let characteristics = service.characteristics ?? []
        let serviceUUID = service.uuid.uuidString
        onEvent?(.characteristics(service: serviceUUID, uuids: characteristics.map { $0.uuid.uuidString }.sorted()))
        for characteristic in characteristics {
            guard !failed, !stopping else { return }
            let uuid = characteristic.uuid.uuidString
            onEvent?(.diagnostic("Characteristic \(serviceUUID)/\(uuid) properties: \(propertiesDescription(characteristic.properties))."))
            switch DiscoveryPolicy.action(service: serviceUUID, characteristic: uuid) {
            case .notify:
                guard characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) else {
                    fail(LegacyError.bluetooth("Characteristic \(uuid) does not support notifications"))
                    return
                }
                onEvent?(.diagnostic("Requesting notification subscription for \(serviceUUID)/\(uuid)."))
                guard !failed, !stopping, peripheral === self.peripheral else { return }
                initializationGate.pendingSubscriptions.insert("\(serviceUUID)/\(uuid)")
                if serviceUUID == LegacyUUID.offline && uuid == LegacyUUID.offlineList {
                    offlineListFound = true
                }
                peripheral.setNotifyValue(true, for: characteristic)
                if serviceUUID == LegacyUUID.pen {
                    run { try handshake.characteristicAvailable(uuid) }
                }
            case .ready:
                guard characteristic.properties.contains(.write) else {
                    fail(LegacyError.bluetooth("Ready characteristic \(serviceUUID)/\(uuid) is not writable with response"))
                    return
                }
                readyCharacteristic = characteristic
                run { try handshake.characteristicAvailable(uuid) }
            case .passwordResponse:
                passwordCharacteristic = characteristic
            case .noteIDList:
                noteIDListCharacteristic = characteristic
            case .setStatus:
                setStatusCharacteristic = characteristic
                synchronizeClockIfPossible()
            case .requestOfflineList:
                offlineListRequestCharacteristic = characteristic
                startInventoryIfPossible()
            case .readFirmware:
                guard characteristic.properties.contains(.read) else {
                    fail(LegacyError.bluetooth("Firmware characteristic is not readable"))
                    return
                }
                onEvent?(.diagnostic("Reading firmware from \(serviceUUID)/\(uuid)."))
                guard !failed, !stopping, peripheral === self.peripheral else { return }
                peripheral.readValue(for: characteristic)
            case .ignore: break
            }
        }
        guard !failed, !stopping else { return }
        pendingServices.remove(ObjectIdentifier(service))
        if pendingServices.isEmpty {
            initializationGate.discoveryComplete = true
            onEvent?(.diagnostic("Characteristic discovery complete."))
            onEvent?(.discoveryCompleted)
            if offlineListRequestCharacteristic == nil || !offlineListFound {
                onEvent?(.offlineInventoryFailed("The pen did not expose the offline inventory characteristics"))
            } else if noteIDListCharacteristic == nil {
                onEvent?(.offlineInventoryFailed("The pen did not expose the notebook filter characteristic"))
            }
            initializeIfPossible()
        }
        if !failed { logHandshakeWait() }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        guard let service = characteristic.service else {
            fail(LegacyError.bluetooth("Notification characteristic has no service"))
            return
        }
        guard DiscoveryPolicy.action(service: service.uuid.uuidString,
                                     characteristic: characteristic.uuid.uuidString) == .notify else { return }
        if let error {
            fail(LegacyError.bluetooth("Notification subscription failed for \(service.uuid.uuidString)/\(characteristic.uuid.uuidString): \(error.localizedDescription)"))
            return
        }
        guard characteristic.isNotifying else {
            fail(LegacyError.bluetooth("Notification subscription failed for \(characteristic.uuid.uuidString)"))
            return
        }
        onEvent?(.diagnostic("Notification subscription confirmed for \(service.uuid.uuidString)/\(characteristic.uuid.uuidString)."))
        initializationGate.pendingSubscriptions.remove("\(service.uuid.uuidString)/\(characteristic.uuid.uuidString)")
        if service.uuid.uuidString == LegacyUUID.offline && characteristic.uuid.uuidString == LegacyUUID.offlineList {
            offlineListNotifying = true
            startInventoryIfPossible()
        }
        initializeIfPossible()
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        guard let service = characteristic.service else {
            fail(LegacyError.bluetooth("Value characteristic has no service"))
            return
        }
        let action = DiscoveryPolicy.action(service: service.uuid.uuidString,
                                            characteristic: characteristic.uuid.uuidString)
        guard action == .notify || action == .readFirmware else { return }
        if let error { fail(error); return }
        guard let data = characteristic.value else {
            fail(LegacyError.invalidData("Empty value from \(characteristic.uuid.uuidString)"))
            return
        }
        let kind = action == .notify ? "Notification" : "Read response"
        onEvent?(.diagnostic("\(kind) \(service.uuid.uuidString)/\(characteristic.uuid.uuidString), \(data.count) bytes: \(DiagnosticFormatting.payload(data))"))
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        run {
            switch characteristic.uuid.uuidString {
            case LegacyUUID.readyRequest: try handshake.receiveReadyRequest(data)
            case LegacyUUID.passwordRequest:
                let challenge = try PasswordChallenge.decode(data)
                passwordChallenge = challenge
                onEvent?(.passwordRequested(retry: challenge.retryCount, reset: challenge.resetCount))
            case LegacyUUID.status:
                let status = try PenStatus.decode(data)
                latestStatus = status
                onEvent?(.status(status))
                synchronizeClockIfPossible()
            case LegacyUUID.offlineList:
                guard inventoryActive else {
                    onEvent?(.diagnostic("Ignoring an unsolicited offline notebook list packet."))
                    break
                }
                let packet = try OfflineListPacket.decode(data)
                inventory.formUnion(packet.notebooks)
                let notebooks = inventory.sorted {
                    ($0.section, $0.owner, $0.noteID) < ($1.section, $1.owner, $1.noteID)
                }
                if packet.complete {
                    inventoryActive = false
                    inventoryComplete = true
                    inventoryTimer?.invalidate()
                }
                onEvent?(.offlineInventory(notebooks: notebooks, complete: packet.complete))
            case LegacyUUID.firmware:
                guard let raw = String(data: data, encoding: .utf8) else {
                    throw LegacyError.invalidData("Firmware version is not valid UTF-8")
                }
                let version = raw.trimmingCharacters(in: .controlCharacters)
                guard !version.isEmpty else { throw LegacyError.invalidData("Firmware version is empty") }
                onEvent?(.firmware(version))
            default: break
            }
        }
        if !failed && characteristic.uuid.uuidString == LegacyUUID.readyRequest { logHandshakeWait() }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !failed, !stopping, peripheral === self.peripheral else { return }
        guard let service = characteristic.service else {
            fail(LegacyError.bluetooth("Write characteristic has no service"))
            return
        }
        let action = DiscoveryPolicy.action(service: service.uuid.uuidString,
                                            characteristic: characteristic.uuid.uuidString)
        guard action == .ready || action == .passwordResponse || action == .noteIDList ||
                action == .setStatus || action == .requestOfflineList else { return }
        if let error { fail(error); return }
        if action == .ready { onEvent?(.readyWriteCompleted) }
        if action == .passwordResponse { onEvent?(.passwordWriteCompleted) }
        if action == .noteIDList {
            noteFilterAcknowledged = true
            onEvent?(.noteFilterWriteCompleted)
            startInventoryIfPossible()
        }
        if action == .setStatus {
            onEvent?(.diagnostic("Clock/settings write acknowledged; pen state has not been independently verified."))
        }
        if action == .requestOfflineList {
            onEvent?(.diagnostic("Offline notebook list request acknowledged; awaiting list packets."))
        }
    }
}
