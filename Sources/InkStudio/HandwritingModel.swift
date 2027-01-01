import AppKit
import Combine
import Foundation
import InkStudioKit
import UniformTypeIdentifiers

/// Writing as it arrives. Kept apart from the model so that each pen packet redraws only its viewers.
final class LiveInk: ObservableObject {
    /// The stroke under the pen.
    @Published var drawing: InkPage?
    /// Finished strokes on their way into the archive.
    @Published var finished: [InkPage] = []
    /// Color and thickness given to new strokes while presenting.
    var style = InkStyle()
    /// Set while a presentation uses the envelope icon; taps on it then run this instead of inking.
    var envelopeTapped: (() -> Void)?
    /// Pen time the last tap ended, so a bouncing nib counts once.
    var lastTap: UInt64 = 0
}

final class HandwritingModel: ObservableObject {
    let live = LiveInk()
    @Published var usbEnabled = UserDefaults.standard.bool(forKey: "neoLegacyUSBEnabled") {
        didSet {
            UserDefaults.standard.set(usbEnabled, forKey: "neoLegacyUSBEnabled")
            updateUSBMonitoring()
        }
    }
    @Published private(set) var usbStatus = "Disabled (optional)"
    @Published private(set) var importStatus = "Ready"
    @Published private(set) var pages: [InkPage] = []
    @Published var selectedPage: PageIdentity? {
        didSet {
            if let selectedPage {
                UserDefaults.standard.set(Int(selectedPage.page), forKey: Self.lastPageKey(selectedPage.notebook))
                UserDefaults.standard.set(selectedPage.notebook.key, forKey: Self.lastNotebookKey)
            }
        }
    }
    private static let lastNotebookKey = "inkStudioLastNotebook"
    private static func lastPageKey(_ notebook: NotebookIdentity) -> String { "inkStudioLastPage.\(notebook.key)" }

    /// Returns to the page last shown in a notebook, or its first imported page.
    func open(_ notebook: NotebookIdentity) {
        guard selectedPage?.notebook != notebook,
              let first = pages.first(where: { $0.identity.notebook == notebook })?.identity else { return }
        let last = UInt32(exactly: UserDefaults.standard.integer(forKey: Self.lastPageKey(notebook))).map {
            PageIdentity(section: first.section, owner: first.owner, note: first.note, page: $0)
        }
        selectedPage = last.flatMap { page in
            paperDefinitions[page] != nil || pages.contains { $0.identity == page } ? page : nil
        } ?? first
    }
    @Published private(set) var importing = false
    @Published private(set) var comparison: [String] = []
    @Published private(set) var notebookCovers: [String: NSImage] = [:]
    @Published private(set) var paperDefinitions: [PageIdentity: PaperPageDefinition] = [:]
    @Published var notebookPaper: [NotebookIdentity: PaperSettings] = [:]
    @Published private(set) var paperBackgrounds: [String: NSImage] = [:]
    @Published private(set) var notebookLineStyles: [NotebookIdentity: InkLineStyle] = [:]
    @Published private(set) var notebookThickness: [NotebookIdentity: Double] = [:]
    @Published private(set) var pageTexts: [PageIdentity: PageText] = [:]
    @Published private(set) var reading: (current: Int, total: Int)?
    /// Pages selected together in the thumbnail list for reading and exporting.
    @Published var chosenPages: Set<PageIdentity> = []
    /// Whether the page list, rather than the page itself, was clicked last.
    @Published var pageListFocused = false
    @Published private(set) var inkStyles: [PageIdentity: PageInkStyle] = [:]
    /// Strokes left out of each page, by `InkStroke.contentKey`.
    @Published private(set) var deletions: [PageIdentity: Set<String>] = [:]
    /// Set by the menu; the window opens the export sheet and clears it.
    @Published var exportRequested = false
    @Published var videoProgress: Double?
    @Published var videoMessage = ""
    let videoCancellation = Cancellation()
    @Published private(set) var sequences: [PageIdentity: InkSequence] = [:]
    @Published private(set) var notebookColors: [NotebookIdentity: UInt32] = [:]
    @Published private(set) var palettes: [NotebookIdentity: [UInt32]] = [:]
    /// Lasts until the app quits.
    @Published var history = EditHistory<InkEdit>()
    var swatchEdit: SwatchEdit?
    private var readTask: Task<Void, Never>?
    var lineStylePreferences: NotebookLineStylePreferences?
    var onLog: ((String) -> Void)?
    private let queue = DispatchQueue(label: "com.k5smj.smartpen-ink-studio.archive", qos: .userInitiated)
    private var archive: InkArchive?
    /// Only touched on `queue`.
    private var newestImport: (page: PageIdentity, written: UInt64)?
    private var monitor: USBPenMonitor?
    private var activeMount: URL?
    private var liveDecoder = LiveInkDecoder()
    private var livePackets = Data()
    let archiveURL = AppFolders.support.appendingPathComponent("Handwriting")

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
            for (offset, target) in targets.enumerated() {
                guard let self, !Task.isCancelled else { break }
                let page = self.visible(target)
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
                if !read.isEmpty, let words = self.shownText(page.identity)?.words {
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

    func saveText(_ text: PageText, for identity: PageIdentity) {
        pageTexts[identity] = text
        do { try archive?.saveText(text, for: identity) }
        catch { report(error) }
    }

    func saveBookStyle(_ style: InkStyle, for notebook: NotebookIdentity) {
        guard let lineStylePreferences else {
            report(LegacyError.invalidData("Notebook style preferences unavailable"))
            return
        }
        lineStylePreferences.setColor(style.color, for: notebook)
        notebookColors[notebook] = style.color
        if let shape = style.shape {
            lineStylePreferences.setStyle(shape, for: notebook)
            notebookLineStyles[notebook] = shape
        }
        if let thickness = style.thickness {
            lineStylePreferences.setThickness(thickness, for: notebook)
            notebookThickness[notebook] = thickness
        }
    }

    private func loadLineStyles(for pages: [InkPage]) {
        guard let lineStylePreferences else {
            report(LegacyError.invalidData("Notebook style preferences unavailable"))
            return
        }
        for notebook in Set(pages.map { $0.identity.notebook }) where notebookLineStyles[notebook] == nil {
            notebookThickness[notebook] = lineStylePreferences.thickness(for: notebook)
            notebookColors[notebook] = lineStylePreferences.color(for: notebook)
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
        let folder = AppFolders.support.appendingPathComponent("NotebookPaper")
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

    // MARK: Backup

    func saveBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "SmartPen Ink Studio Backup \(Self.stamp("yyyy-MM-dd")).zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try writeBackup(to: url)
            importStatus = "Backup saved: \(url.lastPathComponent)"
        } catch { report(error) }
    }

    /// Adds a backup's notebooks and edits. Nothing here is replaced without being asked.
    func openBackup() {
        guard !importing, reading == nil else {
            importStatus = "Try Open Backup again when importing or reading has finished."
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let opened = try NotebookBackup.Opened(url)
            let books = opened.books.map { (saved: $0, current: bookChoice($0.notebook)) }
                .filter { $0.saved.style != $0.current }
            let conflicts = try opened.conflicts(with: archiveURL).count
                + books.filter { $0.current != Self.defaultBookStyle }.count
            var replacing = false
            if conflicts > 0 {
                let alert = NSAlert()
                alert.messageText = "Some edits on this Mac differ from the backup"
                alert.informativeText = "Writing in the backup is added either way. For the \(conflicts) edit(s) "
                    + "that differ, such as colors, sequences or deleted ink, which should be used? Using the "
                    + "backup first saves your current notebooks to the backups folder."
                alert.addButton(withTitle: "Keep Mine")
                alert.addButton(withTitle: "Use Backup")
                alert.addButton(withTitle: "Cancel")
                switch alert.runModal() {
                case .alertFirstButtonReturn: break
                case .alertSecondButtonReturn: replacing = true
                default: return
                }
            }
            if replacing {
                try FileManager.default.createDirectory(at: PenBackup.defaultRoot, withIntermediateDirectories: true)
                try writeBackup(to: PenBackup.defaultRoot
                    .appendingPathComponent("Before opening backup \(Self.stamp("yyyy-MM-dd HHmmss")).zip"))
            }
            let restored: [InkPage] = try queue.sync {
                guard let archive else { throw LegacyError.invalidData("Local archive unavailable") }
                try opened.restore(into: archive, replacingEdits: replacing)
                return try archive.pages()
            }
            for book in books where replacing || book.current == Self.defaultBookStyle {
                saveBookStyle(book.saved.style, for: book.saved.notebook)
            }
            for book in opened.books where replacing || paper(for: book.notebook) == PaperSettings() {
                if let saved = book.paper { setPaper(saved, for: book.notebook) }
            }
            // Everything read earlier is read again.
            inkStyles = [:]
            deletions = [:]
            sequences = [:]
            palettes = [:]
            pageTexts = [:]
            notebookLineStyles = [:]
            history = EditHistory()
            swatchEdit = nil
            loadLineStyles(for: restored)
            loadColors(for: restored)
            pages = restored
            restored.forEach { loadSavedText($0.identity) }
            if selectedPage == nil { selectedPage = restored.first?.identity }
            importStatus = "Opened backup: \(url.lastPathComponent)"
        } catch {
            reload()
            report(error)
        }
    }

    private func writeBackup(to url: URL) throws {
        let books = Set(pages.map(\.identity.notebook)).sorted()
            .map { NotebookBackup.Book($0, style: bookChoice($0), paper: paper(for: $0)) }
        try queue.sync { try NotebookBackup.save(archive: archiveURL, books: books, to: url) }
    }

    private func bookChoice(_ notebook: NotebookIdentity) -> InkStyle {
        guard let lineStylePreferences else { return Self.defaultBookStyle }
        return InkStyle(color: lineStylePreferences.color(for: notebook),
                        shape: (try? lineStylePreferences.style(for: notebook)) ?? .round,
                        thickness: lineStylePreferences.thickness(for: notebook))
    }

    private static func stamp(_ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: Date())
    }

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
        live.drawing = nil
    }

    func receiveLive(command: UInt8, payload: Data) {
        do {
            livePackets.append(command)
            var length = UInt16(payload.count).littleEndian
            withUnsafeBytes(of: &length) { livePackets.append(contentsOf: $0) }
            livePackets.append(payload)
            let finished = try liveDecoder.receive(command: command, payload: payload)
            if let page = finished {
                let bytes = livePackets
                livePackets = Data()
                finish(page, packets: bytes)
            }
            show(liveDecoder.current)
        } catch {
            report(error)
            resetLive()
        }
    }

    // Writing from experimental pens, already decoded, is treated like the F110's.

    func receiveExternalDrawing(_ page: InkPage?) { show(page) }

    func finishExternalStroke(_ page: InkPage, packets: Data) { finish(page, packets: packets) }

    /// Returns only once stored writing from an experimental pen is durably saved.
    func archiveExternal(_ page: InkPage, packets: Data) throws {
        try queue.sync {
            guard let archive else { throw LegacyError.invalidData("Local archive unavailable") }
            try archive.importLive(page, packets: packets)
            if let written = page.strokes.map(\.startMilliseconds).max(), written >= newestImport?.written ?? 0 {
                newestImport = (page.identity, written)
            }
        }
        reload()
    }

    private func show(_ current: InkPage?) {
        // A possible envelope tap is not drawn until it turns out to be writing.
        live.drawing = live.envelopeTapped != nil && current.map(EnvelopeTap.matches) == true ? nil : current
        // Every window turns to the page under the pen.
        if let page = current?.identity, selectedPage != page { selectedPage = page }
    }

    private func finish(_ page: InkPage, packets bytes: Data) {
        if live.envelopeTapped != nil, EnvelopeTap.matches(page), let stroke = page.strokes.first {
            // Not ink, but the packets are kept like all others.
            queue.async { [weak self] in
                do { try self?.archive?.preserveRaw(bytes) }
                catch { DispatchQueue.main.async { self?.report(error) } }
            }
            // A pen clock that stepped back is not a bounce.
            let bounced = stroke.startMilliseconds >= live.lastTap && stroke.startMilliseconds - live.lastTap < 250
            live.lastTap = stroke.endMilliseconds
            if !bounced { live.envelopeTapped?() }
            return
        }
        keep(live.style, for: page)
        live.finished.append(page)
        queue.async { [weak self] in
            guard let self else { return }
            do {
                guard let archive = self.archive else { throw LegacyError.invalidData("Local archive unavailable") }
                try archive.importLive(page, packets: bytes)
                self.reload()
                // Queued behind the reload, so the stroke never drops off the screen.
                self.queue.async {
                    DispatchQueue.main.async { self.live.finished.removeAll { $0 == page } }
                }
            } catch { DispatchQueue.main.async { self.report(error) } }
        }
    }

    /// Saves the presentation's pen choice for a stroke just written. The recorded color is kept.
    private func keep(_ style: InkStyle, for page: InkPage) {
        guard !style.isEmpty, let stroke = page.strokes.first else { return }
        do {
            guard var styles = try inkStyles[page.identity] ?? archive?.styles(for: page.identity) else { return }
            styles.strokes[stroke.contentKey] = style
            saveStyles(styles, for: page.identity)
        } catch { report(error) }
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
                    // Reopens where the app was last closed.
                    if self.selectedPage == nil {
                        let last = UserDefaults.standard.string(forKey: Self.lastNotebookKey)
                        if let notebook = pages.map(\.identity.notebook).first(where: { $0.key == last }) {
                            self.open(notebook)
                        }
                    }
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
                if inkStyles[page.identity] == nil { inkStyles[page.identity] = try archive.styles(for: page.identity) }
                if deletions[page.identity] == nil {
                    deletions[page.identity] = try archive.deletions(for: page.identity)
                }
                if sequences[page.identity] == nil {
                    sequences[page.identity] = try archive.sequence(for: page.identity)
                }
                let notebook = page.identity.notebook
                if palettes[notebook] == nil { palettes[notebook] = try archive.palette(for: notebook) }
            }
        } catch { report(error) }
    }

    func saveStyles(_ styles: PageInkStyle, for page: PageIdentity) {
        inkStyles[page] = styles
        do { try archive?.saveStyles(styles, for: page) }
        catch { report(error) }
    }

    func saveDeletions(_ keys: Set<String>, for page: PageIdentity) {
        deletions[page] = keys
        do { try archive?.saveDeletions(keys, for: page) }
        catch { report(error) }
    }

    func saveSequence(_ sequence: InkSequence, for page: PageIdentity) {
        sequences[page] = sequence
        do { try archive?.saveSequence(sequence, for: page) }
        catch { report(error) }
    }

    func savePalette(_ palette: [UInt32], for notebook: NotebookIdentity) {
        palettes[notebook] = palette
        do { try archive?.savePalette(palette, for: notebook) }
        catch { report(error) }
    }

    private func report(_ error: Error) {
        importStatus = "Incomplete: \(error.localizedDescription)"
        onLog?("Handwriting import error: \(error.localizedDescription)")
    }
}
