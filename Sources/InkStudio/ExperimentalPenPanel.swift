import AppKit
import InkStudioKit
import InkStudioNeo
import SwiftUI

/// PIN entry for an experimental pen. Nothing is stored or sent without the user.
struct ExperimentalPINField: View {
    @ObservedObject var neo: NeoPenSession
    @State private var pin = ""

    var body: some View {
        if let tries = neo.pinTriesLeft, tries > 1 {
            HStack {
                SecureField("4-digit PIN", text: $pin).textFieldStyle(.roundedBorder).frame(width: 110)
                Button("Unlock") {
                    neo.submitPIN(pin)
                    pin = ""
                }
                .disabled(pin.count != 4 || !pin.allSatisfy { "0123456789".contains($0) })
            }
        }
    }
}

/// Details and settings of a Bluetooth LE pen, showing only what that pen reports.
struct ExperimentalPenPanel: View {
    @ObservedObject var neo: NeoPenSession
    /// The remembered model, shown before the pen is connected.
    let model: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pen (Experimental)").font(.headline)
            note("Built on Neo's own SDK but not yet tested here with this pen. "
                 + "The app never asks it to delete writing, update firmware or change its PIN.")
            ExperimentalPINField(neo: neo)
            if neo.state == .ready {
                Text("\(neo.model) · firmware \(neo.firmware) · protocol \(neo.protocolVersion)")
                    .textSelection(.enabled)
                if let status = neo.penStatus {
                    Text("Battery \(status.battery)%\(status.charging ? ", charging" : "") · "
                         + "memory \(status.memoryUsed)% used")
                    settings(status)
                }
                HStack {
                    Button("Import Stored Writing") { neo.importStored() }.disabled(neo.importing)
                    if neo.importing { ProgressView().controlSize(.small) }
                }
            } else if let model {
                Text("\(model) · not connected")
            }
            if !neo.status.isEmpty { Text(neo.status).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Report Compatibility…") { report() }
                    .help("Opens a GitHub form with the pen model filled in. Sends nothing by itself.")
                Button("Save Diagnostics…") { save() }
            }
        }
    }

    @ViewBuilder
    private func settings(_ status: NeoPenStatus) -> some View {
        Picker("Turn off after", selection: Binding(get: { status.autoPowerOffMinutes }, set: {
            neo.write(.autoPowerOffMinutes($0))
        })) {
            ForEach(Set([10, 20, 40, 60, status.autoPowerOffMinutes]).sorted(), id: \.self) {
                Text("\($0) minutes").tag($0)
            }
        }
        .frame(width: 240)
        .disabled(neo.importing)
        HStack {
            toggle("Turn on by writing", status.powerOnByTip) { .powerOnByTip($0) }
            toggle("Beep", status.beep) { .beep($0) }
            toggle("Store writing offline", status.offlineSave) { .offlineSave($0) }
        }
        .disabled(neo.importing)
    }

    @ViewBuilder
    private func toggle(_ title: String, _ value: Bool?, _ change: @escaping (Bool) -> NeoSetting) -> some View {
        if let value {
            Toggle(title, isOn: Binding(get: { value }, set: { neo.write(change($0)) })).toggleStyle(.checkbox)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") "
            + "(build \(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    private func report() {
        var link = URLComponents(string: "https://github.com/K5SMJ/smartpen-ink-studio/issues/new")!
        link.queryItems = [
            URLQueryItem(name: "template", value: "compatibility.yml"),
            URLQueryItem(name: "model", value: neo.model.isEmpty ? model ?? "" : neo.model),
            URLQueryItem(name: "firmware", value: neo.firmware),
            URLQueryItem(name: "protocol", value: neo.protocolVersion),
            URLQueryItem(name: "app", value: appVersion),
            URLQueryItem(name: "macos", value: ProcessInfo.processInfo.operatingSystemVersionString)
        ]
        if let url = link.url { NSWorkspace.shared.open(url) }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "experimental-pen-diagnostics.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = (["SmartPen Ink Studio \(appVersion)",
                     "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
                     "Model \(neo.model), firmware \(neo.firmware), protocol \(neo.protocolVersion)"]
                    + neo.history).joined(separator: "\n")
        do { try DiagnosticPrivacy.redact(text).write(to: url, atomically: true, encoding: .utf8) }
        catch { NSAlert(error: error).runModal() }
    }
}
