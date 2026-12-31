import AppKit
import Combine
import Foundation
import InkfolioKit

final class HandwritingModel: ObservableObject {
    @Published var usbEnabled = UserDefaults.standard.bool(forKey: "neoLegacyUSBEnabled") {
        didSet {
            UserDefaults.standard.set(usbEnabled, forKey: "neoLegacyUSBEnabled")
            updateUSBMonitoring()
        }
    }
    @Published private(set) var usbStatus = "Disabled (optional)"
    @Published private(set) var importStatus = "Ready"
    @Published private(set) var pages: [InkPage] = []
    @Published var selectedPage: PageIdentity?
    @Published private(set) var importing = false
    @Published private(set) var comparison: [String] = []
    @Published private(set) var notebookCovers: [String: NSImage] = [:]
    @Published private(set) var paperDefinitions: [PageIdentity: PaperPageDefinition] = [:]
    @Published private(set) var paperBackgrounds: [String: NSImage] = [:]
    @Published private(set) var notebookLineStyles: [NotebookIdentity: InkLineStyle] = [:]
    @Published private(set) var notebookThickness: [NotebookIdentity: Double] = [:]
    @Published private(set) var pageTexts: [PageIdentity: PageText] = [:]
    @Published private(set) var reading: (current: Int, total: Int)?
    /// Pages selected together in the thumbnail list for reading and exporting.
    @Published var chosenPages: Set<PageIdentity> = []
    /// Whether the page list, rather than the page itself, was clicked last.
    @Published var pageListFocused = false
    @Published private(set) var inkColors: [PageIdentity: [String: UInt32]] = [:]
    @Published private(set) var palettes: [NotebookIdentity: [UInt32]] = [:]
    private var readTask: Task<Void, Never>?
    private var lineStylePreferences: NotebookLineStylePreferences?
    var onLog: ((String) -> Void)?
    private let queue = DispatchQueue(label: "com.k5smj.smartpen-inkfolio.archive", qos: .userInitiated)
    private var archive: InkArchive?
    /// Only touched on `queue`.
    private var newestImport: (page: PageIdentity, written: UInt64)?
    private var monitor: USBPenMonitor?
    private var activeMount: URL?
    private var liveDecoder = LiveInkDecoder()
    private var livePackets = Data()
    let archiveURL = AppMigration.supportFolder.appendingPathComponent("Handwriting")

    func start() {
        loadNotebookCovers()
        loadPaperDefinitions()
        do { lineStylePreferences = try NotebookLineStylePreferences() }
        catch { report(error) }
        do {
            archive = try InkArchive(root: archiveURL)
            updateUSBMonitoring()
            reload()
        } catch { report(error) }
    }

    /// Loads saved text without reading anything. False means a saved file exists but cannot be used.
    @discardableResult
    func loadSavedText(_ identity: PageIdentity) -> Bool {
        guard pageTexts[identity] == nil else { return true }
        guard let archive else { return false }
        do {
            if let saved = try archive.text(for: identity) { pageTexts[identity] = saved }
            return true
        } catch {
            // Leave an unreadable file alone so that its corrections can still be recovered.
            report(error)
            return false
        }
    }

    /// Reads pages one at a time, only when asked. With `newOnly`, a page read before has just the lines
    /// holding unread writing read again. `completion` receives the words found in the areas read.
    func read(_ targets: [InkPage], area: CGRect? = nil, newOnly: Bool = false,
              completion: @escaping (Set<Int>) -> Void = { _ in }) {
        guard reading == nil, !targets.isEmpty else { return }
        reading = (1, targets.count)
        readTask = Task { @MainActor [weak self] in
            for (offset, page) in targets.enumerated() {
                guard let self, !Task.isCancelled else { break }
                self.reading = (offset + 1, targets.count)
                guard self.loadSavedText(page.identity) else { continue }
                var areas = [area]
                if newOnly, let saved = self.pageTexts[page.identity] {
                    areas = saved.newWritingAreas(of: page)
                }
                var read: [CGRect] = []
                for area in areas {
                    do {
                        let fresh = try await Task.detached(priority: .userInitiated) {
                            try InkTextRecognizer.recognize(page, area: area)
                        }.value
                        // Merge with the text as it is now, so corrections made while reading survive.
                        let text = self.pageTexts[page.identity]?.tracking(page).merging(fresh, area: area) ?? fresh
                        self.saveText(text, for: page.identity)
                        if let area { read.append(area) }
                    } catch { self.report(error) }
                }
                if !read.isEmpty, let words = self.pageTexts[page.identity]?.words {
                    completion(Set(words.indices.filter { index in
                        read.contains { $0.contains(CGPoint(x: words[index].box.midX, y: words[index].box.midY)) }
                    }))
                }
            }
            self?.reading = nil
        }
    }

    /// Stops after the page currently being read.
    func stopReading() { readTask?.cancel() }

    func setCorrection(_ correction: String?, for word: RecognizedWord, page: PageIdentity) {
        // Matched by position, because indices change when a page is read again.
        guard var text = pageTexts[page], let index = text.words.firstIndex(where: {
            $0.box == word.box && $0.recognized == word.recognized
        }) else { return }
        text.words[index].correction = correction == word.recognized ? nil : correction
        saveText(text, for: page)
    }

    private func saveText(_ text: PageText, for identity: PageIdentity) {
        pageTexts[identity] = text
        do { try archive?.saveText(text, for: identity) }
        catch { report(error) }
    }

    func setLineStyle(_ style: InkLineStyle, for notebook: NotebookIdentity) {
        guard let lineStylePreferences else {
            report(LegacyError.invalidData("Notebook style preferences unavailable"))
            return
        }
        lineStylePreferences.setStyle(style, for: notebook)
        notebookLineStyles[notebook] = style
    }

    func setThickness(_ thickness: Double, for notebook: NotebookIdentity) {
        lineStylePreferences?.setThickness(thickness, for: notebook)
        notebookThickness[notebook] = thickness
    }

    private func loadLineStyles(for pages: [InkPage]) {
        guard let lineStylePreferences else {
            report(LegacyError.invalidData("Notebook style preferences unavailable"))
            return
        }
        for notebook in Set(pages.map { $0.identity.notebook }) where notebookLineStyles[notebook] == nil {
            notebookThickness[notebook] = lineStylePreferences.thickness(for: notebook)
            do { notebookLineStyles[notebook] = try lineStylePreferences.style(for: notebook) }
            catch { report(error) }
        }
    }

    private func loadNotebookCovers() {
        for note: UInt32 in [601, 617] {
            let notebook = NotebookIdentity(section: 3, owner: 27, note: note)
            notebookCovers[notebook.key] = NotebookCoverArt.svg(for: notebook).flatMap { NSImage(data: Data($0.utf8)) }
        }
    }

    private func loadPaperDefinitions() {
        let folder = AppMigration.supportFolder.appendingPathComponent("NotebookPaper")
        var catalog = PaperCatalog.generic
        do {
            if let imported = try PaperCatalog.imported(from: folder) {
                catalog.merge(imported) { _, new in new }
            }
        } catch {
            onLog?("ERROR: Imported paper ignored, using plain pages: \(error.localizedDescription)")
        }
        for (key, definitions) in catalog {
            let fields = key.split(separator: "-")
            guard fields.count == 3, let section = UInt8(fields[0]), let owner = UInt32(fields[1]),
                  owner <= 0xFFFFFF, let note = UInt32(fields[2]) else {
                onLog?("ERROR: Invalid notebook identity in paper catalog: \(key)")
                continue
            }
            for definition in definitions {
                paperDefinitions[PageIdentity(section: section, owner: owner, note: note, page: definition.page)] = definition
                if let name = definition.backgroundFileName, paperBackgrounds[name] == nil {
                    paperBackgrounds[name] = NSImage(contentsOf: folder.appendingPathComponent(name))
                }
            }
        }
        onLog?("Loaded \(paperDefinitions.count) paper definitions and \(paperBackgrounds.count) backgrounds.")
    }

    private func updateUSBMonitoring() {
        guard usbEnabled else {
            monitor = nil
            activeMount = nil
            usbStatus = "Disabled (optional)"
            return
        }
        guard monitor == nil else { return }
        do {
            let monitor = try USBPenMonitor()
            monitor.onEvent = { [weak self] event in self?.usb(event) }
            self.monitor = monitor
            usbStatus = "Waiting for NWP-F110 USB"
            monitor.start()
        } catch {
            usbStatus = "Unavailable: \(error.localizedDescription)"
            report(error)
        }
    }

    func revealArchive() { NSWorkspace.shared.open(archiveURL) }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { importUSB(url) }
    }

    func retryUSB() {
        if let activeMount { importUSB(activeMount) }
    }

    func archiveOffline(_ data: Data, source: String, identity: PageIdentity) throws {
        try queue.sync {
            guard let archive else { throw LegacyError.invalidData("Local archive unavailable") }
            try archive.preserveRaw(data)
            let pen = source.hasSuffix(".zip") ? try PenZIP.unpack(data) : data
            let page = try archive.importPen(pen, source: "Classic:\(source)", expected: identity,
                                             container: source.hasSuffix(".zip") ? data : nil)
            if let written = page.strokes.map(\.startMilliseconds).max(), written >= newestImport?.written ?? 0 {
                newestImport = (page.identity, written)
            }
            // The archive is already durable, so a failed extra copy is reported without stopping the import.
            do { try PenBackup.write(pen, page: page.identity, root: PenBackup.defaultRoot) }
            catch {
                DispatchQueue.main.async { [weak self] in
                    self?.onLog?("Saved to the archive, but the extra backup copy failed: \(error.localizedDescription)")
                }
            }
        }
        reload()
    }

    /// Turns to the page holding the most recent writing of the import that just ended.
    func showNewestImport() {
        // Queued behind the reloads, so the page is listed before it is selected.
        queue.async { [weak self] in
            guard let self, let newest = self.newestImport else { return }
            self.newestImport = nil
            DispatchQueue.main.async { self.selectedPage = newest.page }
        }
    }

    func revealBackups() {
        let root = PenBackup.defaultRoot
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            NSWorkspace.shared.open(root)
        } catch { report(error) }
    }

    func resetLive() {
        if !livePackets.isEmpty {
            let bytes = livePackets
            queue.async { [weak self] in
                do { try self?.archive?.preserveRaw(bytes) }
                catch { DispatchQueue.main.async { self?.report(error) } }
            }
            onLog?("Incomplete live packet stream retained; not treated as a completed stroke.")
        }
        livePackets = Data()
        liveDecoder = LiveInkDecoder()
    }

    func receiveLive(command: UInt8, payload: Data) {
        do {
            livePackets.append(command)
            var length = UInt16(payload.count).littleEndian
            withUnsafeBytes(of: &length) { livePackets.append(contentsOf: $0) }
            livePackets.append(payload)
            if let page = try liveDecoder.receive(command: command, payload: payload) {
                let bytes = livePackets
                livePackets = Data()
                queue.async { [weak self] in
                    guard let self else { return }
                    do {
                        guard let archive = self.archive else { throw LegacyError.invalidData("Local archive unavailable") }
                        try archive.importLive(page, packets: bytes)
                        self.reload()
                    } catch { DispatchQueue.main.async { self.report(error) } }
                }
            }
        } catch {
            report(error)
            resetLive()
        }
    }

    private func usb(_ event: USBPenEvent) {
        guard usbEnabled else { return }
        switch event {
        case .available(let device, let mount):
            usbStatus = mount.map { "\(device) · \($0.path)" } ?? "\(device) · block device present, unmounted"
            onLog?("USB Disk Arbitration: \(usbStatus)")
            activeMount = mount
            if let mount { importUSB(mount) }
        case .disappeared(let device):
            usbStatus = "\(device) removed from block-device tree"
            activeMount = nil
            onLog?("USB Disk Arbitration: \(usbStatus). Verified local copies retained.")
        }
    }

    private func importUSB(_ root: URL) {
        guard !importing else { return }
        importing = true
        importStatus = "Reading accessible USB page files…"
        queue.async { [weak self] in
            guard let self else { return }
            do {
                guard let archive = self.archive else { throw LegacyError.invalidData("Local archive unavailable") }
                let dataRoot = root.lastPathComponent == "Data" ? root : root.appendingPathComponent("Data")
                var enumerationError: Error?
                guard let enumerator = FileManager.default.enumerator(
                    at: dataRoot, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                    options: [.skipsHiddenFiles], errorHandler: { _, error in enumerationError = error; return false }
                ) else { throw LegacyError.invalidData("Could not enumerate N2 Data directory") }
                var imported = 0
                for case let url as URL in enumerator where url.pathExtension == "pen" {
                    let before = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
                    guard before.isRegularFile == true, let size = before.fileSize, size <= 64 * 1024 * 1024 else {
                        throw LegacyError.invalidData("Invalid or oversized USB page file")
                    }
                    let bytes = try Data(contentsOf: url)
                    try archive.preserveRaw(bytes)
                    let check = try Data(contentsOf: url)
                    let after = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    guard bytes == check, bytes.count == size, before.fileSize == after.fileSize,
                          before.contentModificationDate == after.contentModificationDate else {
                        throw LegacyError.invalidData("USB file changed or disconnected while copying; raw snapshot retained, retry required")
                    }
                    let identity = try PageIdentity.usbPath(url.path)
                    try archive.importPen(bytes, source: "USB:\(url.path)", expected: identity)
                    imported += 1
                    let completed = imported
                    DispatchQueue.main.async { self.importStatus = "Verified \(completed) USB file(s)" }
                }
                if let enumerationError { throw enumerationError }
                self.reload()
                DispatchQueue.main.async {
                    self.importing = false
                    self.importStatus = "Complete: \(imported) verified file(s); originals unchanged"
                    self.onLog?(self.importStatus)
                }
            } catch {
                self.reload()
                DispatchQueue.main.async { self.importing = false; self.report(error) }
            }
        }
    }

    private func reload() {
        queue.async { [weak self] in
            guard let self else { return }
            do {
                guard let archive = self.archive else { throw LegacyError.invalidData("Local archive unavailable") }
                let pages = try archive.pages()
                let comparison = try archive.compareTransports()
                DispatchQueue.main.async {
                    self.loadLineStyles(for: pages)
                    self.loadColors(for: pages)
                    self.pages = pages
                    self.comparison = comparison
                    if self.selectedPage == nil { self.selectedPage = pages.first?.identity }
                }
            } catch { DispatchQueue.main.async { self.report(error) } }
        }
    }

    /// Read on the main thread, like saved text, so a reload cannot undo a choice just made.
    private func loadColors(for pages: [InkPage]) {
        guard let archive else { return }
        do {
            for page in pages {
                if inkColors[page.identity] == nil { inkColors[page.identity] = try archive.colors(for: page.identity) }
                let notebook = page.identity.notebook
                if palettes[notebook] == nil { palettes[notebook] = try archive.palette(for: notebook) }
            }
        } catch { report(error) }
    }

    /// The page as it should be drawn. The archive keeps the recorded colours.
    func inked(_ page: InkPage) -> InkPage { page.colored(inkColors[page.identity] ?? [:]) }

    /// `nil` returns the strokes to their recorded colour.
    func setColor(_ color: UInt32?, for strokes: Set<String>, page: PageIdentity) {
        // Without loaded colours, an unreadable file would be overwritten.
        guard !strokes.isEmpty, var colors = inkColors[page] else { return }
        for key in strokes { colors[key] = color }
        inkColors[page] = colors
        do { try archive?.saveColors(colors, for: page) }
        catch { report(error) }
    }

    func setSwatch(_ color: UInt32, at index: Int, notebook: NotebookIdentity) {
        guard var palette = palettes[notebook], palette.indices.contains(index) else { return }
        palette[index] = color
        palettes[notebook] = palette
        do { try archive?.savePalette(palette, for: notebook) }
        catch { report(error) }
    }

    private func report(_ error: Error) {
        importStatus = "Incomplete: \(error.localizedDescription)"
        onLog?("Handwriting import error: \(error.localizedDescription)")
    }
}
