import Foundation

public enum ClassicNotebookFilter {
    case originalNeoNotes
    case allNotebooks
    case legacySDKCatalog
    case specific(section: UInt8, owner: UInt32, note: UInt32)

    var description: String {
        switch self {
        case .originalNeoNotes: return "Original Neo Notes"
        case .allNotebooks: return "all notebooks"
        case .legacySDKCatalog: return "original legacy SDK catalog"
        case .specific(let section, let owner, let note):
            return "section \(section), owner \(owner), note \(note)"
        }
    }

    func payloads() throws -> [Data] {
        switch self {
        case .originalNeoNotes:
            let selections: [(UInt8, UInt32)] = [
                (3, 27), (0, 27), (14, 27), (4, 601), (4, 602), (4, 603), (4, 605),
            ]
            return selections.map { section, owner in
                var data = Data([2, 1, UInt8(owner & 0xFF), UInt8((owner >> 8) & 0xFF),
                                 UInt8((owner >> 16) & 0xFF), section])
                data.append(Data(repeating: 0, count: 36))
                return data
            }
        case .allNotebooks:
            return [Data([3, 0] + Array(repeating: 0, count: 40))]
        case .legacySDKCatalog:
            return try [
                // The original sample adds note 610 in its “Transferable Note ID” action.
                catalogPayload(section: 3, owner: 27, notes: [601, 602, 610]),
                catalogPayload(section: 0, owner: 27, notes: [605, 606, 608]),
                catalogPayload(section: 3, owner: 109, notes: [501, 502]),
                catalogPayload(section: 5, owner: 6, notes: [80]),
            ]
        case .specific(let section, let owner, let note):
            return [try Self.notePayload(section: section, owner: owner, notes: [note])]
        }
    }

    func initializationFrames() throws -> [ClassicFrame] {
        var frames = try payloads().map { ClassicFrame(command: 0x0B, payload: $0) }
        frames.append(ClassicFrame(command: 0x45, payload: Data([0])))
        switch self {
        case .originalNeoNotes:
            frames.append(ClassicFrame(command: 0x28, payload: Data([0, 0, 0, 1])))
        default:
            frames.append(ClassicFrame(command: 0x21, payload: Data()))
        }
        return frames
    }

    private func catalogPayload(section: UInt8, owner: UInt32, notes: [UInt32]) throws -> Data {
        try Self.notePayload(section: section, owner: owner, notes: notes)
    }

    private static func notePayload(section: UInt8, owner: UInt32, notes: [UInt32]) throws -> Data {
        guard owner <= 0x00FF_FFFF, !notes.isEmpty, notes.count <= Int(UInt8.max) else {
            throw LegacyError.invalidData("Notebook filter IDs are outside the V1 protocol range")
        }
        var payload = Data([1, UInt8(notes.count),
                            UInt8(owner & 0xFF), UInt8((owner >> 8) & 0xFF),
                            UInt8((owner >> 16) & 0xFF), section])
        for note in notes {
            var littleEndian = note.littleEndian
            withUnsafeBytes(of: &littleEndian) { payload.append(contentsOf: $0) }
        }
        return payload
    }
}

public enum ClassicSetting {
    case autoPower(Bool)
    case shutdownMinutes(UInt16)
    case sensitivity(UInt16)

    var description: String {
        switch self {
        case .autoPower(let enabled): return "Auto Power \(enabled ? "on" : "off")"
        case .shutdownMinutes(let minutes): return "shutdown \(minutes) minutes"
        case .sensitivity(let level): return "sensitivity \(level)"
        }
    }

    func frame() throws -> ClassicFrame {
        switch self {
        case .autoPower(let enabled):
            return ClassicFrame(command: 0x2A, payload: Data([enabled ? 1 : 0]))
        case .shutdownMinutes(let minutes):
            guard [10, 20, 40, 60].contains(minutes) else {
                throw LegacyError.invalidData("Shutdown time must be 10, 20, 40, or 60 minutes")
            }
            return ClassicFrame(command: 0x09, payload: Data([UInt8(minutes & 0xFF), UInt8(minutes >> 8)]))
        case .sensitivity(let level):
            guard level <= 4 else { throw LegacyError.invalidData("Sensitivity must be between 0 and 4") }
            return ClassicFrame(command: 0x2C, payload: Data([UInt8(level), 0]))
        }
    }

    var responseCommand: UInt8 {
        switch self {
        case .autoPower: return 0x2B
        case .shutdownMinutes: return 0x0A
        case .sensitivity: return 0x2D
        }
    }

    func matches(_ status: PenStatus) -> Bool? {
        switch self {
        case .autoPower(let enabled):
            guard let raw = status.autoPowerRaw, raw == 1 || raw == 2 else { return nil }
            return (raw == 1) == enabled
        case .shutdownMinutes(let value):
            return status.autoShutdownRaw.map { $0 == value }
        case .sensitivity(let value):
            return status.sensitivityRaw.map { $0 == value }
        }
    }
}

struct ClassicFrame: Equatable {
    let command: UInt8
    let payload: Data

    func encoded() throws -> Data {
        guard payload.count <= 8192 else {
            throw LegacyError.invalidData("Classic packet is too large")
        }
        let length = UInt16(payload.count)
        return Data([0xC0, command, UInt8(length & 0xFF), UInt8(length >> 8)])
            + payload + Data([0xC1])
    }
}

struct ClassicFrameDecoder {
    private var buffer = Data()

    mutating func append(_ data: Data) throws -> [ClassicFrame] {
        buffer.append(data)
        var frames: [ClassicFrame] = []
        while buffer.count >= 4 {
            let bytes = [UInt8](buffer)
            guard bytes[0] == 0xC0 else {
                throw LegacyError.invalidData("Invalid Classic frame start")
            }

            let length = Int(bytes[2]) | (Int(bytes[3]) << 8)
            guard length <= 8192 else {
                throw LegacyError.invalidData("Classic frame is too large")
            }
            let total = length + 5
            guard bytes.count >= total else { break }
            guard bytes[total - 1] == 0xC1 else {
                throw LegacyError.invalidData("Invalid Classic frame end")
            }
            frames.append(ClassicFrame(command: bytes[1], payload: Data(bytes[4..<(4 + length)])))
            buffer.removeFirst(total)
        }
        return frames
    }
}

struct ClassicPage: Equatable {
    let section: UInt8
    let owner: UInt32
    let note: UInt32
    let page: UInt32

    static func decode(_ data: Data) throws -> ClassicPage {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else {
            throw LegacyError.invalidData("Classic page identification is incomplete")
        }
        func number(_ offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | (UInt32(bytes[offset + $1]) << (8 * $1)) }
        }
        let sectionOwner = number(0)
        return ClassicPage(section: UInt8(sectionOwner >> 24), owner: sectionOwner & 0x00FF_FFFF,
                           note: number(4), page: number(8))
    }
}
