import Foundation

let checks: [(String, () throws -> Void)] = [
    ("Classic RFCOMM framing", ProtocolChecks.classicFraming),
    ("Classic page identification", ProtocolChecks.classicPageIdentification),
    ("characteristic allowlist", ProtocolChecks.characteristicAllowlist),
    ("all-notebooks command", ProtocolChecks.allNotebooksCommand),
    ("Classic notebook filter payloads", ProtocolChecks.classicNotebookFilterPayloads),
    ("initialization subscription ordering", ProtocolChecks.initializationWaitsForSubscriptions),
    ("legacy ready sequence", ProtocolChecks.readyFollowsLegacyDiscovery),
    ("password response safety", ProtocolChecks.passwordResponseSafety),
    ("late ready and waiting diagnostics", ProtocolChecks.lateReadyAndWaitingDiagnostics),
    ("notification payload formatting", ProtocolChecks.notificationPayloadFormatting),
    ("invalid ready packets", ProtocolChecks.malformedAndNotReadyRequests),
    ("status fields", ProtocolChecks.statusFields),
    ("Classic setting writes and readback", ProtocolChecks.classicSettings),
    ("clock synchronization", ProtocolChecks.clockSynchronization),
    ("offline inventory packets", ProtocolChecks.offlineListPackets),
    ("transport error", ProtocolChecks.transportError),
    ("lossless page decoding and corruption handling", HandwritingChecks.decoder),
    ("durable incremental archival and deduplication", HandwritingChecks.archival),
    ("offline chunk ordering and ZIP decoding", HandwritingChecks.transferAndZIP),
    ("live stroke timing and pressure", HandwritingChecks.live),
    ("portable page fixture", HandwritingChecks.portableFixture),
    ("canvas zoom and pan", HandwritingChecks.canvasZoomAndPan),
    ("page multiple selection", HandwritingChecks.pageSelection),
    ("ink selection and colors", HandwritingChecks.inkColorsAndSelection),
    ("non-destructive deletion, lasso and bursts", HandwritingChecks.inkDeletion),
    ("segments, trimming and sequence timing", HandwritingChecks.inkSequence),
    ("SVG, PNG, PDF, MP4 and ProRes export", HandwritingChecks.export),
    ("extra pen backup copy", HandwritingChecks.penBackup),
    ("PIN storage and earlier-file import", HandwritingChecks.pinStorage),
    ("earlier data copied once, source unchanged", HandwritingChecks.folderMigration),
    ("generic and imported paper definitions", HandwritingChecks.paperCatalog),
    ("archive format version", HandwritingChecks.archiveVersion),
    ("portable backup round trip without overwriting", HandwritingChecks.backup),
    ("automatic PIN never risks a reset", HandwritingChecks.automaticPIN),
    ("playback pause limits preserve writing timing", HandwritingChecks.playback),
    ("line thickness and pressure-scaled chisel geometry", HandwritingChecks.rendering),
    ("notebook identity and page-tab grouping", HandwritingChecks.notebookGrouping),
    ("full-paper physical geometry, origin and zoom", HandwritingChecks.paperGeometry),
    ("per-notebook paper size and settings", HandwritingChecks.paperSettings),
    ("envelope tap recognition and shortcut cycle", HandwritingChecks.envelopeTap),
    ("notebook-scoped line styles and persistence", HandwritingChecks.notebookLineStyles),
    ("catalog spread pairing and book position", HandwritingChecks.bookSpreads),
    ("presentation orientation across page faces", HandwritingChecks.presentationHold),
    ("notebook framing geometry and spiral rings", HandwritingChecks.bookFrames),
    ("recognised text corrections, selection and storage", HandwritingChecks.recognizedText),
    ("pen selector: remembered, automatic and forgotten pens", PenSelectionChecks.selection),
    ("one pen at a time when switching", PenSelectionChecks.switching),
    ("reconnect only the last pen, only after a drop or while presenting", PenSelectionChecks.reconnection),
    ("diagnostics carry no addresses, packets or account names", PenSelectionChecks.privacy),
]
for (name, check) in checks {
    do {
        try check()
        print("PASS \(name)")
    } catch {
        fputs("FAIL \(name): \(error)\n", stderr)
        exit(1)
    }

}

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--import-usb" {
    do {
        let source = URL(fileURLWithPath: CommandLine.arguments[2])
        let archive = try InkArchive(root: URL(fileURLWithPath: CommandLine.arguments[3]))
        guard let files = FileManager.default.enumerator(at: source, includingPropertiesForKeys: nil) else {
            throw LegacyError.invalidData("Cannot enumerate backup")
        }
        for case let url as URL in files where url.pathExtension == "pen" {
            let data = try Data(contentsOf: url)
            let page = try archive.importPen(data, source: "USB-backup:\(url.path)", expected: PageIdentity.usbPath(url.path))
            print("IMPORTED \(page.identity.key): \(page.strokes.count) strokes, \(page.strokes.reduce(0) { $0 + $1.points.count }) points, SHA256 \(InkArchive.digest(data))")
        }
    } catch {
        fputs("IMPORT FAILED: \(error)\n", stderr); exit(1)
    }
}
