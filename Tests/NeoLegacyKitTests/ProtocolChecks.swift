import Foundation
#if SWIFT_PACKAGE
@testable import NeoLegacyKit
#endif

private enum CheckFailure: Error {
    case expectation(String)
    case transport
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw CheckFailure.expectation(message) }
}

private final class MockTransport: ReadyTransport {
    var readyWrites = 0
    var fail = false
    func sendReady() throws {
        if fail { throw CheckFailure.transport }
        readyWrites += 1
    }
}

enum ProtocolChecks {
    static func classicFraming() throws {
        let frame = ClassicFrame(command: 0x46, payload: Data([1, 0xC0, 0xC1]))
        let encoded = try frame.encoded()
        var decoder = ClassicFrameDecoder()
        let header = try decoder.append(encoded.prefix(3))
        let partial = try decoder.append(encoded.dropFirst(3).dropLast())
        let completed = try decoder.append(encoded.suffix(1))
        try expect(header.isEmpty, "partial header produced a frame")
        try expect(partial.isEmpty, "partial payload produced a frame")
        try expect(completed == [frame], "fragmented frame was not recovered")
        let second = ClassicFrame(command: 0x25, payload: Data())
        let combined = try decoder.append(encoded + second.encoded())
        try expect(combined == [frame, second], "coalesced frames were lost")
        for invalid in [Data([0, 1, 0, 0, 0xC1]), Data([0xC0, 1, 0, 0, 0])] {
            var badDecoder = ClassicFrameDecoder()
            do {
                _ = try badDecoder.append(invalid)
                throw CheckFailure.expectation("invalid Classic frame accepted")
            } catch LegacyError.invalidData { }
        }
    }

    static func classicPageIdentification() throws {
        let page = try ClassicPage.decode(Data([27, 0, 0, 3, 0x71, 2, 0, 0, 7, 0, 0, 0]))
        try expect(page == ClassicPage(section: 3, owner: 27, note: 625, page: 7),
                   "Classic page identification lost notebook metadata")
        do {
            _ = try ClassicPage.decode(Data(repeating: 0, count: 11))
            throw CheckFailure.expectation("short Classic page packet accepted")
        } catch LegacyError.invalidData { }
    }

    static func characteristicAllowlist() throws {
        try expect(DiscoveryPolicy.action(service: "18F5", characteristic: "2AB5") == .notify,
                   "ready request is not subscribed")
        try expect(DiscoveryPolicy.action(service: "18F5", characteristic: "2AB4") == .ready,
                   "ready exchange is not allowed")
        try expect(DiscoveryPolicy.action(service: "180A", characteristic: "2A26") == .readFirmware,
                   "firmware read is not allowed")
        try expect(DiscoveryPolicy.action(service: "18F6", characteristic: "2AB8") == .passwordResponse,
                   "password response characteristic is not identified")
        try expect(DiscoveryPolicy.action(service: "18F5", characteristic: "2AB2") == .noteIDList,
                   "notebook filter characteristic is not identified")
        try expect(DiscoveryPolicy.action(service: "18F5", characteristic: "2AB1") == .setStatus,
                   "pen state characteristic is not identified")
        try expect(DiscoveryPolicy.action(service: "18F2", characteristic: "2AC1") == .requestOfflineList,
                   "offline list request is not identified")
        try expect(DiscoveryPolicy.action(service: "18F2", characteristic: "2AC2") == .notify,
                   "offline list notification is not identified")
        for uuid in ["2AC8", "2AC9", "2ACA", "2ACC"] {
            try expect(DiscoveryPolicy.action(service: "18F3", characteristic: uuid) == .notify,
                       "SDK offline notification \(uuid) is not subscribed")
        }
        try expect(DiscoveryPolicy.action(service: "18F6", characteristic: "2ABA") == .notify,
                   "SDK password-change response notification is not subscribed")
        for (service, characteristic) in [("18F2", "2AC3"), ("18F3", "2AC7"),
                                          ("18F4", "2AD1"), ("18F6", "2AB9"),
                                          ("18F2", "2AB5"), ("18F2", "2AB2")] {
            try expect(DiscoveryPolicy.action(service: service, characteristic: characteristic) == .ignore,
                       "unexpected characteristic action for \(service)/\(characteristic)")
        }
    }

    static func allNotebooksCommand() throws {
        let data = NoteIDList.allNotebooks()
        try expect(data.count == 46, "notebook filter command has the wrong size")
        try expect(data == Data([3, 0] + Array(repeating: 0, count: 44)),
                   "notebook filter command does not match SDK all-notebooks layout")
    }

    static func classicNotebookFilterPayloads() throws {
        let original = try ClassicNotebookFilter.originalNeoNotes.initializationFrames()
        let ownerPrefixes: [[UInt8]] = [
            [2, 1, 27, 0, 0, 3], [2, 1, 27, 0, 0, 0], [2, 1, 27, 0, 0, 14],
            [2, 1, 0x59, 2, 0, 4], [2, 1, 0x5A, 2, 0, 4],
            [2, 1, 0x5B, 2, 0, 4], [2, 1, 0x5D, 2, 0, 4],
        ]
        let expected = ownerPrefixes.map {
            ClassicFrame(command: 0x0B, payload: Data($0 + Array(repeating: 0, count: 36)))
        } + [
            ClassicFrame(command: 0x45, payload: Data([0])),
            ClassicFrame(command: 0x28, payload: Data([0, 0, 0, 1])),
        ]
        try expect(original == expected, "Neo Notes initialization commands or order differ")
        for frame in original.prefix(7) {
            let encoded = try frame.encoded()
            try expect(encoded.count == 47 && encoded[2] == 42 && encoded[3] == 0,
                       "Neo Notes notebook frame must declare a 42-byte payload")
        }
        let all = try ClassicNotebookFilter.allNotebooks.payloads()
        try expect(all == [Data([3, 0] + Array(repeating: 0, count: 40))],
                   "Classic all-notebooks payload differs from Android V1")
        let allFrame = try ClassicNotebookFilter.allNotebooks.initializationFrames()[0].encoded()
        try expect(allFrame.count == 47 && allFrame[2] == 42 && allFrame[3] == 0,
                   "Classic all-notebooks frame does not declare 42 bytes")
        let catalog = try ClassicNotebookFilter.legacySDKCatalog.payloads()
        try expect(catalog == [
            Data([1, 3, 27, 0, 0, 3, 0x59, 2, 0, 0, 0x5A, 2, 0, 0, 0x62, 2, 0, 0]),
            Data([1, 3, 27, 0, 0, 0, 0x5D, 2, 0, 0, 0x5E, 2, 0, 0, 0x60, 2, 0, 0]),
            Data([1, 2, 109, 0, 0, 3, 0xF5, 1, 0, 0, 0xF6, 1, 0, 0]),
            Data([1, 1, 6, 0, 0, 5, 80, 0, 0, 0]),
        ], "legacy SDK catalog payloads do not match note_support_list.plist")
        let specific = try ClassicNotebookFilter.specific(section: 3, owner: 27, note: 625).payloads()
        try expect(specific == [Data([1, 1, 27, 0, 0, 3, 0x71, 2, 0, 0])],
                   "specific notebook filter payload is incorrect")
        do {
            _ = try ClassicNotebookFilter.specific(section: 3, owner: 0x0100_0000, note: 625).payloads()
            throw CheckFailure.expectation("out-of-range owner ID accepted")
        } catch LegacyError.invalidData { }
    }

    static func initializationWaitsForSubscriptions() throws {
        var gate = InitializationGate()
        gate.pendingSubscriptions = ["18F5/2AB5", "18F6/2AB7"]
        try expect(!gate.startIfReady(), "initialized before discovery")
        gate.discoveryComplete = true
        gate.pendingSubscriptions.remove("18F5/2AB5")
        try expect(!gate.startIfReady(), "initialized before all notifications were subscribed")
        gate.pendingSubscriptions.remove("18F6/2AB7")
        try expect(gate.startIfReady(), "did not initialize after notification confirmation")
        try expect(!gate.startIfReady(), "initialized twice")
    }

    static func readyFollowsLegacyDiscovery() throws {
        let transport = MockTransport()
        let handshake = LegacyHandshake(transport: transport)
        try handshake.receiveReadyRequest(Data([1]))
        try handshake.characteristicAvailable(LegacyUUID.ready)
        try handshake.characteristicAvailable(LegacyUUID.stroke)
        try handshake.characteristicAvailable(LegacyUUID.page)
        try expect(transport.readyWrites == 0, "wrote before all live characteristics")
        try handshake.characteristicAvailable(LegacyUUID.penUpDown)
        try expect(transport.readyWrites == 1, "did not write ready when legacy prerequisites were met")
        try handshake.receiveReadyRequest(Data([1]))
        try expect(transport.readyWrites == 1, "wrote ready twice")
        try handshake.receiveReadyRequest(Data([0]))
        try handshake.receiveReadyRequest(Data([1]))
        try expect(transport.readyWrites == 2, "did not respond to a new ready cycle")
    }

    static func passwordResponseSafety() throws {
        let challenge = try PasswordChallenge.decode(Data([1, 5]))
        let response = try challenge.response(pin: "1234")
        try expect(response == Data([49, 50, 51, 52] + Array(repeating: 0, count: 12)),
                   "wrong PIN response encoding")
        for pin in ["123", "12345", "12a4", "１２３４"] {
            do {
                _ = try challenge.response(pin: pin)
                throw CheckFailure.expectation("invalid PIN accepted")
            } catch LegacyError.invalidData { }
        }
        for request in [Data([4, 5]), Data([5, 5]), Data([6, 5]), Data([0, 0])] {
            do {
                _ = try PasswordChallenge.decode(request).response(pin: "1234")
                throw CheckFailure.expectation("PIN accepted with insufficient reset margin")
            } catch LegacyError.bluetooth { }
        }
        do {
            _ = try PasswordChallenge.decode(Data([1]))
            throw CheckFailure.expectation("malformed password request accepted")
        } catch LegacyError.invalidData { }
    }

    static func lateReadyAndWaitingDiagnostics() throws {
        let transport = MockTransport()
        let handshake = LegacyHandshake(transport: transport)
        try handshake.characteristicAvailable(LegacyUUID.ready)
        for uuid in LegacyHandshake.requiredLiveCharacteristics.sorted() {
            try handshake.characteristicAvailable(uuid)
        }
        try expect(transport.readyWrites == 0, "wrote without a ready request")
        try expect(handshake.waitingFor == ["ready request 2AB5=01"], "missing ready request was not reported")
        try handshake.receiveReadyRequest(Data([1]))
        try expect(transport.readyWrites == 1, "late ready request did not trigger a write")
        try expect(handshake.waitingFor.isEmpty, "reported missing prerequisites after ready")
    }

    static func notificationPayloadFormatting() throws {
        try expect(DiagnosticFormatting.payload(Data([0, 1, 0xAF, 0xFF])) == "00 01 AF FF",
                   "notification payload was not formatted accurately")
        try expect(DiagnosticFormatting.payload(Data()).isEmpty, "empty payload format was incorrect")
    }

    static func malformedAndNotReadyRequests() throws {
        let transport = MockTransport()
        let handshake = LegacyHandshake(transport: transport)
        try handshake.characteristicAvailable(LegacyUUID.ready)
        for uuid in LegacyHandshake.requiredLiveCharacteristics { try handshake.characteristicAvailable(uuid) }
        try handshake.receiveReadyRequest(Data([0]))
        for value in [Data(), Data([2]), Data([1, 0])] {
            do {
                try handshake.receiveReadyRequest(value)
                throw CheckFailure.expectation("invalid request accepted")
            } catch LegacyError.invalidData { }
        }
        try expect(transport.readyWrites == 0, "wrote on invalid or not-ready request")
    }

    static func statusFields() throws {
        do {
            _ = try PenStatus.decode(Data(repeating: 0, count: 16))
            throw CheckFailure.expectation("short status accepted")
        } catch LegacyError.invalidData { }
        var data = Data(repeating: 0, count: 17)
        data[15] = 87
        data[16] = 42
        let status = try PenStatus.decode(data)
        try expect(status.batteryRaw == 87 && status.memoryUsedRaw == 42, "wrong status values")
        data[15] = 128
        let charging = try PenStatus.decode(data)
        try expect(status.batteryPercent == 87 && charging.batteryPercent == nil &&
                   charging.batteryText == "Charging", "battery level or charging misread")
        let warnings = try [21, 20, 10, 128].map { level -> String? in
            data[15] = UInt8(level)
            return try PenStatus.decode(data).batteryWarning
        }
        try expect(warnings[0] == nil && warnings[1]?.contains("is low") == true &&
                   warnings[2]?.contains("very low") == true && warnings[3] == nil, "wrong battery warning")
        try expect(status.autoPowerRaw == nil && status.autoShutdownRaw == nil, "missing settings should be unavailable")
        data.append(contentsOf: Array(repeating: 0, count: 10))
        data[21] = 2
        data[25] = 0x34
        data[26] = 0x12
        let settings = try PenStatus.decode(data)
        try expect(settings.autoPowerRaw == 2 && settings.autoShutdownRaw == 0x1234,
                   "power settings decoded incorrectly")
    }

    static func classicSettings() throws {
        let settings: [(ClassicSetting, ClassicFrame, UInt8)] = [
            (.autoPower(true), ClassicFrame(command: 0x2A, payload: Data([1])), 0x2B),
            (.autoPower(false), ClassicFrame(command: 0x2A, payload: Data([0])), 0x2B),
            (.shutdownMinutes(20), ClassicFrame(command: 0x09, payload: Data([20, 0])), 0x0A),
            (.sensitivity(4), ClassicFrame(command: 0x2C, payload: Data([4, 0])), 0x2D),
        ]
        for (setting, frame, response) in settings {
            let actual = try setting.frame()
            try expect(actual == frame && setting.responseCommand == response, "incorrect setting command")
        }
        for setting in [ClassicSetting.shutdownMinutes(0), .shutdownMinutes(21), .sensitivity(5)] {
            do {
                _ = try setting.frame()
                throw CheckFailure.expectation("unsupported setting value accepted")
            } catch LegacyError.invalidData { }
        }
        var bytes = [UInt8](repeating: 0, count: 29)
        bytes[21] = 1
        bytes[22] = 2
        bytes[25] = 20
        bytes[27] = 4
        let status = try PenStatus.decode(Data(bytes))
        try expect(status.accelerationRaw == 2 && status.sensitivityRaw == 4, "incorrect status settings")
        try expect(ClassicSetting.autoPower(true).matches(status) == true &&
                   ClassicSetting.autoPower(false).matches(status) == false &&
                   ClassicSetting.shutdownMinutes(20).matches(status) == true &&
                   ClassicSetting.sensitivity(3).matches(status) == false, "incorrect setting readback")
        bytes[21] = 0
        let unknown = try PenStatus.decode(Data(bytes))
        try expect(ClassicSetting.autoPower(true).matches(unknown) == nil, "unknown power state accepted")
        let short = try PenStatus.decode(Data(repeating: 0, count: 17))
        try expect(ClassicSetting.sensitivity(0).matches(short) == nil, "missing readback accepted")
    }

    static func clockSynchronization() throws {
        var bytes = [UInt8](repeating: 0, count: 29)
        bytes.replaceSubrange(17..<29, with: [0x12, 0x34, 0x56, 0xAB, 1, 2, 1, 2, 0x34, 0x12, 0x78, 0x56])
        let status = try PenStatus.decode(Data(bytes))
        let time: UInt64 = 0x0102030405060708
        let packet = try status.clockUpdate(nowMilliseconds: time, timezoneMilliseconds: -3_600_000)
        let expected = Data([0x80, 0x11, 0xC9, 0xFF, 8, 7, 6, 5, 4, 3, 2, 1,
                             0x12, 0x34, 0x56, 1, 1, 2, 2, 2, 0x34, 0x12, 0x78, 0x56]
                            + Array(repeating: 0, count: 16))
        try expect(packet == expected, "clock/settings packet does not match SDK layout")
        bytes.replaceSubrange(2..<6, with: [0x80, 0x11, 0xC9, 0xFF])
        bytes.replaceSubrange(6..<14, with: [8, 7, 6, 5, 4, 3, 2, 1])
        let matching = try PenStatus.decode(Data(bytes))
        let withinTolerance = try matching.clockUpdate(nowMilliseconds: time + 2_000, timezoneMilliseconds: -3_600_000)
        let changedTimezone = try matching.clockUpdate(nowMilliseconds: time, timezoneMilliseconds: 0)
        try expect(withinTolerance == nil,
                   "clock updated inside the SDK tolerance")
        try expect(changedTimezone != nil,
                   "timezone change did not trigger a clock update")
        do {
            _ = try PenStatus.decode(Data(repeating: 0, count: 17)).clockUpdate(nowMilliseconds: time, timezoneMilliseconds: 0)
            throw CheckFailure.expectation("incomplete settings accepted for clock synchronization")
        } catch LegacyError.invalidData { }
    }

    static func offlineListPackets() throws {
        let packet = try OfflineListPacket.decode(Data([1, 27, 0, 0, 4, 2, 0x71, 2, 0, 0, 0x34, 0x12, 0, 0]))
        try expect(packet.complete && packet.notebooks == [
            OfflineNotebook(section: 4, owner: 27, noteID: 625),
            OfflineNotebook(section: 4, owner: 27, noteID: 0x1234),
        ], "offline inventory lost section, owner, or notebook ID")
        let empty = try OfflineListPacket.decode(Data([1, 0, 0, 0, 0, 0]))
        try expect(empty.complete && empty.notebooks.isEmpty, "empty complete inventory was not recognized")
        let partial = try OfflineListPacket.decode(Data([0, 0, 0, 0, 0, 0]))
        try expect(!partial.complete, "partial inventory was marked complete")
        for data in [Data(), Data([1, 0, 0, 0, 0]), Data([1, 0, 0, 0, 0, 11]),
                     Data([1, 0, 0, 0, 0, 1, 1, 2, 3])] {
            do {
                _ = try OfflineListPacket.decode(data)
                throw CheckFailure.expectation("malformed inventory packet accepted")
            } catch LegacyError.invalidData { }
        }
    }

    static func transportError() throws {
        let transport = MockTransport()
        transport.fail = true
        let handshake = LegacyHandshake(transport: transport)
        try handshake.characteristicAvailable(LegacyUUID.ready)
        for uuid in LegacyHandshake.requiredLiveCharacteristics { try handshake.characteristicAvailable(uuid) }
        do {
            try handshake.receiveReadyRequest(Data([1]))
            throw CheckFailure.expectation("transport error swallowed")
        } catch CheckFailure.transport { }
    }
}
