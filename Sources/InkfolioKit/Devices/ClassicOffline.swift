import Compression
import Foundation

struct OfflineTransfer {
    let name: String
    let identity: PageIdentity
    let size: Int
    let packetCount: Int
    let packetSize: Int
    private(set) var chunks: [Int: Data] = [:]
    var received: Int { chunks.values.reduce(0) { $0 + $1.count } }
    var complete: Bool { chunks.count == packetCount }

    init(_ data: Data, notebook: OfflineNotebook) throws {
        let reader = BinaryReader(data)
        guard data.count == 136 else { throw LegacyError.invalidData("Invalid V1 offline file information") }
        name = String(decoding: reader.bytes.prefix(128).prefix { $0 != 0 }, as: UTF8.self)
        identity = try PageIdentity.usbPath(name)
        guard identity.section == notebook.section, identity.owner == notebook.owner, identity.note == notebook.noteID else {
            throw LegacyError.invalidData("Unexpected notebook in offline transfer")
        }
        size = Int(try reader.number(128, 4))
        packetCount = Int(try reader.number(132, 2))
        packetSize = Int(try reader.number(134, 2))
        guard size > 0, size <= 64 * 1024 * 1024, packetCount > 0, packetSize > 0,
              packetSize <= 8189, (size + packetSize - 1) / packetSize == packetCount else {
            throw LegacyError.invalidData("Invalid offline transfer size or packet count")
        }
    }

    mutating func append(_ payload: Data) throws -> Int {
        let reader = BinaryReader(payload)
        let index = Int(try reader.number(0, 2))
        guard payload.count >= 3, index < packetCount else { throw LegacyError.invalidData("Invalid offline chunk index") }
        let bytes = Data(payload.dropFirst(3))
        let expected = index == packetCount - 1 ? size - index * packetSize : packetSize
        guard bytes.count == expected, bytes.reduce(UInt8(0), &+) == reader.bytes[2] else {
            throw LegacyError.invalidData("Offline chunk size/checksum mismatch")
        }
        if let old = chunks[index], old != bytes { throw LegacyError.invalidData("Conflicting repeated offline chunk") }
        chunks[index] = bytes
        return index
    }

    func assembled() throws -> Data {
        guard complete, received == size else { throw LegacyError.invalidData("Offline file is incomplete") }
        var data = Data()
        for index in 0..<packetCount {
            guard let chunk = chunks[index] else { throw LegacyError.invalidData("Offline chunk missing") }
            data.append(chunk)
        }
        return data
    }
}

public enum PenZIP {
    public static func unpack(_ data: Data) throws -> Data {
        let reader = BinaryReader(data)
        // Use the central directory's authoritative sizes (local headers can use descriptors).
        guard data.count >= 22 else { throw LegacyError.invalidData("Truncated offline ZIP") }
        var end: Int?
        for offset in stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1) {
            if try reader.number(offset, 4) == 0x06054B50 { end = offset; break }
        }
        guard let end, try reader.number(end + 8, 2) == 1, try reader.number(end + 10, 2) == 1,
              try reader.number(end + 4, 4) == 0 else {
            throw LegacyError.invalidData("Only single-entry, non-split offline ZIP files are supported")
        }
        let central = Int(try reader.number(end + 16, 4))
        guard try reader.number(central, 4) == 0x02014B50 else { throw LegacyError.invalidData("Invalid ZIP directory") }
        let flags = try reader.number(central + 8, 2)
        let method = try reader.number(central + 10, 2)
        let crc = UInt32(try reader.number(central + 16, 4))
        let compressed = Int(try reader.number(central + 20, 4))
        let size = Int(try reader.number(central + 24, 4))
        let local = Int(try reader.number(central + 42, 4))
        guard flags & 1 == 0, compressed > 0, size > 0, size <= 64 * 1024 * 1024,
              try reader.number(local, 4) == 0x04034B50 else {
            throw LegacyError.invalidData("Unsupported or oversized offline ZIP")
        }
        let start = local + 30 + Int(try reader.number(local + 26, 2)) + Int(try reader.number(local + 28, 2))
        guard start <= data.count, compressed <= data.count - start else { throw LegacyError.invalidData("Truncated ZIP content") }
        let input = Array(reader.bytes[start..<(start + compressed)])
        var output = [UInt8](repeating: 0, count: size)
        if method == 0 {
            guard compressed == size else { throw LegacyError.invalidData("ZIP size mismatch") }
            output = input
        } else if method == 8 {
            let written = output.withUnsafeMutableBufferPointer { destination in
                input.withUnsafeBufferPointer { source in
                    compression_decode_buffer(destination.baseAddress!, size, source.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard written == size else { throw LegacyError.invalidData("Offline ZIP decompression failed") }
        } else {
            throw LegacyError.invalidData("Unsupported offline ZIP compression method")
        }
        guard checksum(output) == crc else { throw LegacyError.invalidData("Offline ZIP CRC mismatch") }
        return Data(output)
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1 }
        }
        return ~crc
    }
}
