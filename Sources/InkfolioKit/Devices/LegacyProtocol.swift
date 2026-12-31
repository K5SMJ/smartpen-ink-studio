import Foundation

enum LegacyUUID {
    static let pen = "18F1"
    static let system = "18F5"
    static let offline = "18F2"
    static let offlineTransfer = "18F3"
    static let password = "18F6"
    static let deviceInfo = "180A"
    static let stroke = "2AA0"
    static let page = "2AA1"
    static let penUpDown = "2AA2"
    static let status = "2AB0"
    static let setStatus = "2AB1"
    static let noteIDList = "2AB2"
    static let ready = "2AB4"
    static let readyRequest = "2AB5"
    static let passwordRequest = "2AB7"
    static let passwordResponse = "2AB8"
    static let firmware = "2A26"
    static let requestOfflineList = "2AC1"
    static let offlineList = "2AC2"
}

enum CharacteristicAction: Equatable {
    case notify, ready, noteIDList, setStatus, requestOfflineList, passwordResponse, readFirmware, ignore
}

enum DiscoveryPolicy {
    static func action(service: String, characteristic: String) -> CharacteristicAction {
        switch (service, characteristic) {
        case (LegacyUUID.pen, LegacyUUID.stroke),
             (LegacyUUID.pen, LegacyUUID.page),
             (LegacyUUID.pen, LegacyUUID.penUpDown),
             (LegacyUUID.system, LegacyUUID.status),
             (LegacyUUID.system, LegacyUUID.readyRequest),
             (LegacyUUID.offline, LegacyUUID.offlineList),
             (LegacyUUID.offlineTransfer, "2AC8"),
             (LegacyUUID.offlineTransfer, "2AC9"),
             (LegacyUUID.offlineTransfer, "2ACA"),
             (LegacyUUID.offlineTransfer, "2ACC"),
             (LegacyUUID.password, LegacyUUID.passwordRequest),
             (LegacyUUID.password, "2ABA"):
            return .notify
        case (LegacyUUID.system, LegacyUUID.ready):
            return .ready
        case (LegacyUUID.system, LegacyUUID.noteIDList):
            return .noteIDList
        case (LegacyUUID.system, LegacyUUID.setStatus):
            return .setStatus
        case (LegacyUUID.offline, LegacyUUID.requestOfflineList):
            return .requestOfflineList
        case (LegacyUUID.password, LegacyUUID.passwordResponse):
            return .passwordResponse
        case (LegacyUUID.deviceInfo, LegacyUUID.firmware):
            return .readFirmware
        default:
            return .ignore
        }
    }

}

enum NoteIDList {
    static func allNotebooks() -> Data {
        Data([3, 0] + Array(repeating: 0, count: 44))
    }
}

struct InitializationGate {
    var discoveryComplete = false
    var pendingSubscriptions = Set<String>()
    private(set) var started = false

    mutating func startIfReady() -> Bool {
        guard discoveryComplete, pendingSubscriptions.isEmpty, !started else { return false }
        started = true
        return true
    }
}

enum DiagnosticFormatting {
    static func payload(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

public struct PenStatus: Equatable {
    public let batteryRaw: UInt8
    public let memoryUsedRaw: UInt8
    private let bytes: [UInt8]
    /// The pen reports whole percent; anything above 100 means it is charging.
    public var batteryPercent: Int? { batteryRaw <= 100 ? Int(batteryRaw) : nil }
    public var batteryText: String { batteryPercent.map { "\($0)%" } ?? "Charging" }
    /// Same 20% and 10% thresholds as the original Neo Notes app.
    public var batteryWarning: String? {
        guard let percent = batteryPercent, percent <= 20 else { return nil }
        return percent <= 10 ? "Pen battery is very low (\(percent)%). Charge it now."
                             : "Pen battery is low (\(percent)%). Charge it soon."
    }
    public var autoPowerRaw: UInt8? { bytes.count > 21 ? bytes[21] : nil }
    public var accelerationRaw: UInt8? { bytes.count > 22 ? bytes[22] : nil }
    public var autoShutdownRaw: UInt16? {
        guard bytes.count >= 27 else { return nil }
        return UInt16(bytes[25]) | (UInt16(bytes[26]) << 8)
    }
    public var sensitivityRaw: UInt16? {
        guard bytes.count >= 29 else { return nil }
        return UInt16(bytes[27]) | (UInt16(bytes[28]) << 8)
    }

    static func decode(_ data: Data) throws -> PenStatus {
        let bytes = [UInt8](data)
        guard bytes.count >= 17 else {
            throw LegacyError.invalidData("Pen status is shorter than 17 bytes")
        }
        return PenStatus(batteryRaw: bytes[15], memoryUsedRaw: bytes[16], bytes: bytes)
    }

    func clockUpdate(nowMilliseconds: UInt64, timezoneMilliseconds: Int32) throws -> Data? {
        guard bytes.count >= 29 else {
            throw LegacyError.invalidData("Pen status lacks the settings needed to synchronize its clock")
        }
        let currentTimezone = Int32(bitPattern: readUInt32(bytes, at: 2))
        let currentTime = readUInt64(bytes, at: 6)
        let difference = currentTime > nowMilliseconds ? currentTime - nowMilliseconds : nowMilliseconds - currentTime
        guard difference > 2_000 || currentTimezone != timezoneMilliseconds else { return nil }

        var result = Data()
        appendLittleEndian(UInt32(bitPattern: timezoneMilliseconds), to: &result)
        appendLittleEndian(nowMilliseconds, to: &result)
        appendLittleEndian((readUInt32(bytes, at: 17) & 0x00FF_FFFF) | 0x0100_0000, to: &result)
        result.append(contentsOf: [bytes[21], bytes[22], 2, bytes[24]])
        result.append(contentsOf: bytes[25..<29])
        result.append(contentsOf: repeatElement(0, count: 16))
        return result
    }
}

public struct OfflineNotebook: Hashable {
    public let section: UInt8
    public let owner: UInt32
    public let noteID: UInt32
}

struct OfflineListPacket {
    let notebooks: [OfflineNotebook]
    let complete: Bool

    static func decode(_ data: Data) throws -> OfflineListPacket {
        let bytes = [UInt8](data)
        guard bytes.count >= 6 else { throw LegacyError.invalidData("Offline notebook list header is incomplete") }
        let count = Int(bytes[5])
        guard count <= 10, bytes.count >= 6 + count * 4 else {
            throw LegacyError.invalidData("Offline notebook list has an invalid count or truncated entries")
        }
        let sectionOwner = readUInt32(bytes, at: 1)
        let notebooks = (0..<count).map { index in
            OfflineNotebook(section: UInt8(sectionOwner >> 24), owner: sectionOwner & 0x00FF_FFFF,
                            noteID: readUInt32(bytes, at: 6 + index * 4))
        }
        return OfflineListPacket(notebooks: notebooks, complete: bytes[0] != 0)
    }
}

private func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    (0..<4).reduce(0) { $0 | (UInt32(bytes[offset + $1]) << (8 * $1)) }
}

private func readUInt64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
    (0..<8).reduce(0) { $0 | (UInt64(bytes[offset + $1]) << (8 * $1)) }
}

private func appendLittleEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
    var littleEndian = value.littleEndian
    withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
}

struct PasswordChallenge {
    let retryCount: UInt8
    let resetCount: UInt8

    static func decode(_ data: Data) throws -> PasswordChallenge {
        guard data.count == 2 else { throw LegacyError.invalidData("Invalid password request") }
        let bytes = [UInt8](data)
        return PasswordChallenge(retryCount: bytes[0], resetCount: bytes[1])
    }

    func response(pin: String) throws -> Data {
        let digits = Array(pin.utf8)
        guard digits.count == 4, digits.allSatisfy({ (48...57).contains($0) }) else {
            throw LegacyError.invalidData("PIN must contain exactly four ASCII digits")
        }
        guard Int(resetCount) - Int(retryCount) > 1 else {
            throw LegacyError.bluetooth("PIN submission blocked: the pen reports at most one attempt before reset")
        }
        return Data(digits + Array(repeating: 0, count: 12))
    }
}

public enum LegacyError: LocalizedError {
    case invalidData(String)
    case bluetooth(String)

    public var errorDescription: String? {
        switch self {
        case .invalidData(let detail), .bluetooth(let detail): return detail
        }
    }
}

protocol ReadyTransport: AnyObject {
    func sendReady() throws
}

final class LegacyHandshake {
    static let requiredLiveCharacteristics: Set<String> = [
        LegacyUUID.stroke, LegacyUUID.page, LegacyUUID.penUpDown,
    ]
    private let transport: ReadyTransport
    private var characteristics = Set<String>()
    private var hasReadyCharacteristic = false
    private var requested = false
    private var sent = false

    init(transport: ReadyTransport) {
        self.transport = transport
    }

    var waitingFor: [String] {
        var waiting: [String] = []
        if !hasReadyCharacteristic { waiting.append("2AB4 characteristic") }
        let missing = Self.requiredLiveCharacteristics.subtracting(characteristics).sorted()
        if !missing.isEmpty { waiting.append("live characteristics: \(missing.joined(separator: ", "))") }
        if !requested { waiting.append("ready request 2AB5=01") }
        return waiting
    }

    func characteristicAvailable(_ uuid: String) throws {
        if uuid == LegacyUUID.ready { hasReadyCharacteristic = true }
        if Self.requiredLiveCharacteristics.contains(uuid) { characteristics.insert(uuid) }
        try advance()
    }

    func receiveReadyRequest(_ data: Data) throws {
        guard data.count == 1, let value = data.first, value <= 1 else {
            throw LegacyError.invalidData("Invalid ready-exchange request")
        }
        requested = value == 1
        if !requested { sent = false }
        try advance()
    }

    private func advance() throws {
        guard !sent, requested, hasReadyCharacteristic,
              Self.requiredLiveCharacteristics.isSubset(of: characteristics) else { return }
        try transport.sendReady()
        sent = true
    }
}
