import Foundation
import IOBluetooth

public struct ClassicDevice {
    public let name: String
    public let address: String
}

public enum ClassicPenEvent {
    case connected(String)
    case firmware(String)
    case passwordRequested(retry: UInt8, reset: UInt8)
    case status(PenStatus)
    case pageIdentification(section: UInt8, owner: UInt32, note: UInt32, page: UInt32, payload: Data)
    case liveDataPacket(command: UInt8, payload: Data)
    case inventoryStarted
    case inventory([OfflineNotebook], complete: Bool)
    case inventoryFailed(String)
    case offlineProgress(String, received: Int, total: Int)
    case offlineCompleted
    case offlineFailed(String)
    case diagnostic(String)
    case failed(String)
    case disconnected
}

/// Use from the main thread, where IOBluetooth delivers its callbacks.
public final class ClassicPenClient: NSObject, IOBluetoothRFCOMMChannelDelegate {
    public var onEvent: ((ClassicPenEvent) -> Void)?
    public var notebookFilter: ClassicNotebookFilter = .originalNeoNotes
    public var archiveOfflineFile: ((Data, String, PageIdentity) throws -> Void)?
    public var isSettingInProgress: Bool { pendingSetting != nil }

    private var channel: IOBluetoothRFCOMMChannel?
    private var device: IOBluetoothDevice?
    private var decoder = ClassicFrameDecoder()
    private var challenge: PasswordChallenge?
    private var authenticated = false
    private var initialized = false
    private var inventoryActive = false
    private var inventory = Set<OfflineNotebook>()
    private var inventoryTimer: Timer?
    private var statusTimer: Timer?
    private var settingTimer: Timer?
    private var pendingSetting: ClassicSetting?
    private var awaitingSettingReadback = false
    private var settingConfirmationLost = false
    private var offlineNotebook: OfflineNotebook?
    private var offlineTransfer: OfflineTransfer?
    private var completedTransfer: OfflineTransfer?
    private var offlineTimer: Timer?
    private var offlineFiles = 0

    public static func pairedPens() throws -> [ClassicDevice] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
            throw LegacyError.bluetooth("Unable to read paired Classic Bluetooth devices")
        }
        return paired.compactMap { device in
            guard let name = device.name, name.localizedCaseInsensitiveContains("NWP-F110"),
                  let address = device.addressString else { return nil }
            return ClassicDevice(name: name, address: address)
        }
    }

    public func connect(address: String) throws {
        guard device == nil else { throw LegacyError.bluetooth("A Classic connection is already active") }
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice],
              let candidate = paired.first(where: { $0.addressString?.caseInsensitiveCompare(address) == .orderedSame }),
              let uuid = IOBluetoothSDPUUID.uuid16(0x1101),
              let record = candidate.getServiceRecord(for: uuid) else {
            throw LegacyError.bluetooth("Paired pen or cached Serial Port service is unavailable")
        }
        var channelID: BluetoothRFCOMMChannelID = 0
        let serviceResult = record.getRFCOMMChannelID(&channelID)
        guard serviceResult == 0, channelID != 0 else {
            throw LegacyError.bluetooth("Cached Serial Port channel is unavailable (\(serviceResult))")
        }
        decoder = ClassicFrameDecoder()
        challenge = nil
        authenticated = false
        initialized = false
        settingConfirmationLost = false
        inventoryActive = false
        inventory.removeAll()
        device = candidate
        onEvent?(.diagnostic("Opening cached Serial Port RFCOMM channel \(channelID)."))
        let result = candidate.openRFCOMMChannelAsync(&channel, withChannelID: channelID, delegate: self)
        guard result == 0 else {
            device = nil
            channel = nil
            throw LegacyError.bluetooth("RFCOMM open failed (\(result))")
        }
    }

    public func disconnect() {
        inventoryTimer?.invalidate()
        statusTimer?.invalidate()
        if inventoryActive {
            inventoryActive = false
            onEvent?(.inventoryFailed("Disconnected before inventory completed"))
        }
        challenge = nil
        authenticated = false
        if let channel {
            let result = channel.close()
            // Closing a channel that never opened may fail; that must not block the next attempt.
            if result != 0, channel.isOpen() {
                onEvent?(.failed("RFCOMM close failed (\(result))"))
                return
            }
        }
        finishDisconnect()
    }

    public func submitPIN(_ pin: String) throws {
        guard let challenge else { throw LegacyError.bluetooth("No PIN request is pending") }
        let payload = try challenge.response(pin: pin)
        try send(0x0E, payload)
        self.challenge = nil
    }

    public func requestOfflineInventory() throws {
        guard authenticated else { throw LegacyError.bluetooth("Pen is not authenticated") }
        guard offlineNotebook == nil else { throw LegacyError.bluetooth("Offline retrieval is in progress") }
        guard !inventoryActive else { throw LegacyError.bluetooth("Inventory is already in progress") }
        inventory.removeAll()
        inventoryActive = true
        do {
            try send(0x45, Data([0]))
        } catch {
            inventoryActive = false
            throw error
        }

        onEvent?(.inventoryStarted)
        inventoryTimer?.invalidate()
        inventoryTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            guard let self, self.inventoryActive else { return }
            self.inventoryActive = false
            self.onEvent?(.inventoryFailed("No complete Classic inventory received within 15 seconds"))
        }
    }

    public func requestOfflineData(_ notebook: OfflineNotebook) throws {
        guard authenticated, offlineNotebook == nil, !inventoryActive, archiveOfflineFile != nil else {
            throw LegacyError.bluetooth("Offline retrieval requires authentication, a local archive, and no active inventory or transfer")
        }
        var payload = littleEndian(notebook.owner | UInt32(notebook.section) << 24)
        payload.append(1)
        payload.append(littleEndian(notebook.noteID))
        payload.append(Data(repeating: 0, count: 36))
        offlineNotebook = notebook
        offlineFiles = 0
        completedTransfer = nil
        do {
            try send(0x47, payload)
            resetOfflineTimeout()
        } catch {
            offlineNotebook = nil
            throw error
        }
    }

    public func writeSetting(_ setting: ClassicSetting) throws {
        guard authenticated else { throw LegacyError.bluetooth("Pen is not authenticated") }
        guard offlineNotebook == nil else { throw LegacyError.bluetooth("Offline retrieval is in progress") }
        guard pendingSetting == nil else { throw LegacyError.bluetooth("Another setting is awaiting confirmation") }
        guard !settingConfirmationLost else {
            throw LegacyError.bluetooth("Setting confirmation timed out; reconnect before changing another setting")
        }
        let frame = try setting.frame()
        try send(frame.command, frame.payload)
        pendingSetting = setting
        awaitingSettingReadback = false
        onEvent?(.diagnostic("Requested \(setting.description); awaiting pen response and status readback."))
        settingTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            guard let self, let setting = self.pendingSetting else { return }
            self.clearPendingSetting()
            self.settingConfirmationLost = true
            self.onEvent?(.diagnostic("ERROR: No complete acknowledgment and readback for \(setting.description) within 15 seconds; outcome unknown. Reconnect before changing another setting."))
        }
    }

    public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status: IOReturn) {
        guard channel === rfcommChannel, device != nil else { return }
        guard status == 0, let address = device?.addressString else {
            fail("RFCOMM connection failed (\(status))")
            return
        }
        onEvent?(.connected(address))
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        guard channel === rfcommChannel else { return }
        finishDisconnect()
    }

    private func finishDisconnect() {
        guard device != nil || channel != nil else { return }
        inventoryTimer?.invalidate()
        statusTimer?.invalidate()
        offlineTimer?.invalidate()
        if offlineNotebook != nil { onEvent?(.offlineFailed("Disconnected before offline retrieval completed; archived files retained")) }
        offlineNotebook = nil
        offlineTransfer = nil
        completedTransfer = nil
        if let setting = pendingSetting {
            onEvent?(.diagnostic("Disconnected before \(setting.description) was confirmed; outcome unknown."))
        }
        clearPendingSetting()
        if inventoryActive { onEvent?(.inventoryFailed("RFCOMM closed before inventory completed")) }
        inventoryActive = false
        authenticated = false
        challenge = nil
        channel = nil
        device = nil
        onEvent?(.disconnected)
    }

    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                                  data: UnsafeMutableRawPointer!, length: Int) {
        guard let data, length > 0 else { return }
        do {
            let incoming = Data(bytes: data, count: length)
            for frame in try decoder.append(incoming) { try process(frame) }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func process(_ frame: ClassicFrame) throws {
        let payload = [UInt8](frame.payload)
        onEvent?(.diagnostic(String(format: "Received V1 %02X (%d bytes).", frame.command, payload.count)))
        switch frame.command {
        case 0x01:
            guard payload.count >= 9, payload[8] <= 1 else {
                throw LegacyError.invalidData("Invalid pen-on/off packet")
            }
            if payload[8] == 0 {
                onEvent?(.diagnostic("Pen powered off normally."))
                disconnect()
                return
            }
            guard payload.count >= 15 else { throw LegacyError.invalidData("Truncated pen-on packet") }
            guard !initialized else { return }
            initialized = true
            let firmware = String(decoding: payload[10..<15].prefix { $0 != 0 }, as: UTF8.self)
            onEvent?(.firmware(firmware + " (Classic short version)"))
            let now = Date()
            let milliseconds = UInt64(now.timeIntervalSince1970 * 1000)
            let timezone = Int32(TimeZone.current.secondsFromGMT(for: now) * 1000)
            try send(0x02, littleEndian(milliseconds) + Data([0]))
            try send(0x03, littleEndian(milliseconds) + littleEndian(timezone))
            onEvent?(.diagnostic("Sent pen-on response and clock synchronization."))
        case 0x0D:
            let request = try PasswordChallenge.decode(frame.payload)
            challenge = request
            onEvent?(.passwordRequested(retry: request.retryCount, reset: request.resetCount))
        case 0x0C:
            guard payload.count == 1 else { throw LegacyError.invalidData("Invalid notebook filter response") }
            onEvent?(.diagnostic("Notebook filter response: \(DiagnosticFormatting.payload(frame.payload)) (\(payload[0] == 1 ? "accepted by pen" : "not accepted"))."))
        case 0x29:
            guard payload.count == 1 else { throw LegacyError.invalidData("Invalid pen-tip color response") }
            onEvent?(.diagnostic("Pen-tip color response: \(DiagnosticFormatting.payload(frame.payload)) (\(payload[0] == 1 ? "accepted" : "not accepted"))."))
        case 0x0A, 0x2B, 0x2D:
            guard payload.count == 1 else { throw LegacyError.invalidData("Invalid setting response") }
            guard let setting = pendingSetting, frame.command == setting.responseCommand, !awaitingSettingReadback else {
                onEvent?(.diagnostic("Unexpected setting response V1 \(String(format: "%02X", frame.command)): \(DiagnosticFormatting.payload(frame.payload))."))
                break
            }
            guard payload[0] == 1 else {
                clearPendingSetting()
                onEvent?(.diagnostic("ERROR: Pen rejected \(setting.description): \(DiagnosticFormatting.payload(frame.payload))."))
                break
            }
            awaitingSettingReadback = true
            onEvent?(.diagnostic("Pen accepted \(setting.description); requesting status readback."))
            try send(0x21, Data())
        case 0x15:
            let page = try ClassicPage.decode(frame.payload)
            onEvent?(.pageIdentification(section: page.section, owner: page.owner, note: page.note,
                                         page: page.page, payload: frame.payload))
        case 0x11, 0x13, 0x16:
            onEvent?(.liveDataPacket(command: frame.command, payload: frame.payload))
        case 0x25:
            let status = try PenStatus.decode(frame.payload)
            let firstStatus = !authenticated
            authenticated = true
            challenge = nil
            onEvent?(.status(status))
            if awaitingSettingReadback, let setting = pendingSetting {
                let result = setting.matches(status)
                clearPendingSetting()
                if let result {
                    onEvent?(.diagnostic(result ? "Status confirms \(setting.description)." : "ERROR: Status does not match requested \(setting.description)."))
                } else {
                    onEvent?(.diagnostic("ERROR: Status cannot confirm \(setting.description): field missing or unrecognized."))
                }
            }
            if firstStatus {
                try initializePen()
            }
        case 0x46:
            guard inventoryActive else {
                onEvent?(.diagnostic("Ignoring unsolicited inventory response."))
                return
            }
            guard let status = payload.first, status <= 1 else {
                throw LegacyError.invalidData("Invalid Classic inventory completion status")
            }
            let packet = try OfflineListPacket.decode(frame.payload)
            inventory.formUnion(packet.notebooks)
            let notes = inventory.sorted {
                ($0.section, $0.owner, $0.noteID) < ($1.section, $1.owner, $1.noteID)
            }
            if packet.complete {
                inventoryActive = false
                inventoryTimer?.invalidate()
            }
            onEvent?(.inventory(notes, complete: packet.complete))
        case 0x49:
            guard offlineNotebook != nil else { throw LegacyError.invalidData("Unsolicited offline total") }
            let total = Int(try BinaryReader(frame.payload).number(4, 4))
            onEvent?(.offlineProgress("Offline inventory transfer", received: 0, total: total))
            resetOfflineTimeout()
        case 0x41:
            guard let notebook = offlineNotebook, offlineTransfer == nil else {
                throw LegacyError.invalidData("Unexpected offline file header")
            }
            offlineTransfer = try OfflineTransfer(frame.payload, notebook: notebook)
            completedTransfer = nil
            try send(0x42, Data([1, 0]))
            resetOfflineTimeout()
        case 0x43:
            if offlineNotebook != nil, offlineTransfer == nil, var completed = completedTransfer {
                let index = try completed.append(frame.payload)
                try send(0x44, littleEndian(UInt16(index)))
                resetOfflineTimeout()
                return
            }
            guard var transfer = offlineTransfer else { throw LegacyError.invalidData("Offline chunk without a file header") }
            let index = try transfer.append(frame.payload)
            offlineTransfer = transfer
            onEvent?(.offlineProgress(transfer.name, received: transfer.received, total: transfer.size))
            if transfer.complete {
                let data = try transfer.assembled()
                guard let archiveOfflineFile else { throw LegacyError.invalidData("No offline archival handler") }
                try archiveOfflineFile(data, transfer.name, transfer.identity)
                offlineFiles += 1
                completedTransfer = transfer
                // The final ACK is withheld until verified durable archival and decoding succeed.
                try send(0x44, littleEndian(UInt16(index)))
                offlineTransfer = nil
            } else {
                try send(0x44, littleEndian(UInt16(index)))
            }
            resetOfflineTimeout()
        case 0x48:
            guard offlineNotebook != nil, payload.count == 1, payload[0] != 0, offlineTransfer == nil else {
                throw LegacyError.invalidData("Offline retrieval failed or ended with incomplete data")
            }
            offlineTimer?.invalidate()
            offlineNotebook = nil
            onEvent?(.diagnostic("Offline retrieval completed: \(offlineFiles) file(s) saved on this Mac. "
                                 + "The pen appears to clear strokes after a completed transfer."))
            onEvent?(.offlineCompleted)
        default:
            break
        }

    }

    private func resetOfflineTimeout() {
        offlineTimer?.invalidate()
        offlineTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            self?.fail("Offline retrieval timed out; partial data is not reported as a completed import")
        }
    }

    private func send(_ command: UInt8, _ payload: Data) throws {
        guard let channel, channel.isOpen() else { throw LegacyError.bluetooth("RFCOMM channel is not open") }
        let bytes = try ClassicFrame(command: command, payload: payload).encoded()
        let result = bytes.withUnsafeBytes { buffer in
            channel.writeSync(UnsafeMutableRawPointer(mutating: buffer.baseAddress!), length: UInt16(buffer.count))
        }
        guard result == 0 else { throw LegacyError.bluetooth("RFCOMM write failed (\(result))") }
        onEvent?(.diagnostic(String(format: "Sent V1 %02X (%d bytes).", command, payload.count)))
        if command == 0x0B {
            onEvent?(.diagnostic("V1 0B filter payload: \(DiagnosticFormatting.payload(payload))."))
        }
    }

    private func initializePen() throws {
        onEvent?(.diagnostic("Applying \(notebookFilter.description) notebook filter."))
        for frame in try notebookFilter.initializationFrames() {
            if frame.command == 0x45 {
                try requestOfflineInventory()
            } else {
                try send(frame.command, frame.payload)
            }
        }
        if case .originalNeoNotes = notebookFilter {
            onEvent?(.diagnostic("Neo Notes default black pen-tip color requested; power settings unchanged."))
        }
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, self.authenticated else { return }
            do {
                try self.send(0x21, Data())
            } catch {
                self.fail("Status polling failed: \(error.localizedDescription)")
            }
        }
    }

    private func littleEndian<T: FixedWidthInteger>(_ value: T) -> Data {
        var value = value.littleEndian
        return withUnsafeBytes(of: &value) { Data($0) }
    }

    private func clearPendingSetting() {
        settingTimer?.invalidate()
        settingTimer = nil
        pendingSetting = nil
        awaitingSettingReadback = false
    }

    private func fail(_ message: String) {
        onEvent?(.failed(message))
        disconnect()
    }
}
