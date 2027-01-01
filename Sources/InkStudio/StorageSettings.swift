import SwiftUI

/// Where files are kept, and the optional USB route, away from everyday notebook controls.
struct StorageSettings: View {
    @ObservedObject var model: HandwritingModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Show Notebooks Folder") { model.revealArchive() }
                    Button("Show Backups Folder") { model.revealBackups() }
                }
                Button("Import Pen Files…") { model.chooseFolder() }
                    .disabled(model.importing)
                    .help("Read .pen files from a pen's storage or from the backups folder")
                Toggle("Import over USB (optional)", isOn: $model.usbEnabled)
                    .toggleStyle(.checkbox)
                    .disabled(model.importing)
                if model.usbEnabled {
                    HStack {
                        Text("USB: \(model.usbStatus)").font(.caption)
                        Button("Retry") { model.retryUSB() }.disabled(model.importing)
                    }
                }
                if !model.comparison.isEmpty {
                    DisclosureGroup("USB/Bluetooth comparison") {
                        ForEach(model.comparison, id: \.self) {
                            Text($0).font(.caption).textSelection(.enabled)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("Storage")
        }
    }
}
