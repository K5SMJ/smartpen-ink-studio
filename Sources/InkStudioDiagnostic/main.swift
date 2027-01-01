import Foundation
import InkStudioKit

let timestamp = ISO8601DateFormatter()
timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
func log(_ message: String) {
    print("[\(timestamp.string(from: Date()))] \(message)")
    fflush(stdout)
}

let arguments = Array(CommandLine.arguments.dropFirst())
let target: UUID?
if arguments.isEmpty || arguments == ["--scan"] {
    target = nil
} else if (arguments.count == 2 || (arguments.count == 3 && arguments[2] == "--all-notebooks")),
          arguments[0] == "--connect", let id = UUID(uuidString: arguments[1]) {
    target = id
} else {
    fputs("Usage: ink-studio-diagnostic [--scan | --connect <peripheral-uuid> [--all-notebooks]]\n", stderr)
    exit(2)
}

let client = LegacyPenClient()
var found = false
var gotStatus = false
var gotReadyAcknowledgement = false
var gotFilterAcknowledgement = false
var gotInventory = false
var failed = false
var finished = false
client.onEvent = { event in
    switch event {
    case let .bluetoothState(state): log("Bluetooth: \(state)")
    case .scanning: log("Scanning for legacy Neo services...")
    case let .discovered(id, name, rssi):
        log("Found \(name)  \(id.uuidString)  RSSI \(rssi)")
        if id == target && !found {
            found = true
            do { try client.connect(to: id) }
            catch { log("Connection: \(error.localizedDescription)"); failed = true; finished = true }
        }
    case let .connected(id): log("Bluetooth connected: \(id)")
    case let .services(uuids): log("Services: \(uuids.joined(separator: ", "))")
    case let .characteristics(service, uuids): log("Service \(service) characteristics: \(uuids.joined(separator: ", "))")
    case .discoveryCompleted: break
    case .noteFilterWriteCompleted:
        gotFilterAcknowledgement = true
        log("All-notebooks filter write acknowledged; device behavior is unverified.")
        if gotStatus && gotReadyAcknowledgement && gotInventory { finished = true }
    case .offlineInventoryStarted: log("Requesting offline notebook inventory.")
    case let .offlineInventory(notebooks, complete):
        for notebook in notebooks {
            log("Notebook: section \(notebook.section), owner \(notebook.owner), note \(notebook.noteID)")
        }
        log("Offline inventory \(complete ? "complete" : "partial"): \(notebooks.count) notebook(s).")
        if complete {
            gotInventory = true
            if gotStatus && gotReadyAcknowledgement && gotFilterAcknowledgement { finished = true }
        }
    case let .offlineInventoryFailed(message): log("Offline inventory incomplete: \(message)"); failed = true; finished = true
    case let .diagnostic(message): log(message)
    case let .passwordRequested(retry, reset): log("Password requested (retry \(retry), reset \(reset)); CLI does not send a PIN.")
    case .passwordWriteCompleted: log("PIN write acknowledged; authorization is unverified.")
    case .readyWriteCompleted:
        gotReadyAcknowledgement = true
        log("Ready-exchange write acknowledged; pen authorization is not yet verified.")
        if gotStatus && gotInventory && gotFilterAcknowledgement { finished = true }
    case let .firmware(version): log("Firmware: \(version)")
    case let .status(status):
        gotStatus = true
        log("Battery raw: \(status.batteryRaw); memory-used raw: \(status.memoryUsedRaw)")
        if gotReadyAcknowledgement && gotInventory && gotFilterAcknowledgement { finished = true }
    case let .failed(message): log("Error: \(message)"); failed = true; finished = true
    case .disconnected: log("Disconnected."); finished = true
    }
}
client.startScanning()
let deadline = Date().addingTimeInterval(target == nil ? 15 : 30)
while !finished && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
client.disconnect()
if target != nil && !failed && (!gotStatus || !gotReadyAcknowledgement || !gotFilterAcknowledgement || !gotInventory) {
    log("Connection ended or timed out before all requested responses; authorization remains unverified.")
    failed = true
}
exit(failed ? 1 : 0)
