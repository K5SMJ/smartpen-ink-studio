import Foundation
import InkStudioKit

/// The level that ink controls change.
enum InkTarget: Equatable {
    case book, page
    case selection(Set<String>)
}

/// A value to put back when undoing or redoing.
enum InkEdit: Equatable {
    case book(NotebookIdentity, InkStyle)
    case page(PageIdentity, PageInkStyle)
    case palette(NotebookIdentity, [UInt32])
    case correction(PageIdentity, RecognizedWord, String?)
    case deletion(PageIdentity, Set<String>)
    case sequence(PageIdentity, InkSequence)
}

/// The ink that follows the swatch now being edited.
struct SwatchEdit {
    let notebook: NotebookIdentity
    let index: Int
    let group: String
    let book: Bool
    let pages: [PageIdentity: InkColorUse]
}

/// What the controls show for a target; `nil` shape or thickness means the selection is mixed.
struct ShownInkStyle {
    var shape: InkLineStyle?
    var thickness: Double?
}

extension HandwritingModel {
    static let defaultBookStyle = InkStyle(shape: .round, thickness: 2.2)

    func bookStyle(_ notebook: NotebookIdentity) -> InkStyle {
        InkStyle(color: notebookColors[notebook], shape: notebookLineStyles[notebook],
                 thickness: notebookThickness[notebook])
    }

    /// The page without its deleted strokes. Everything shown, played, read or exported starts here.
    func visible(_ page: InkPage) -> InkPage {
        page.excluding(deletions[page.identity] ?? [])
    }

    /// The page as it should be drawn. The archive keeps the recorded colors.
    func inked(_ page: InkPage) -> InkPage { colored(visible(page)) }

    /// Chosen colors, without removing anything.
    func colored(_ page: InkPage) -> InkPage {
        page.colored(inkStyles[page.identity] ?? PageInkStyle(), book: notebookColors[page.identity.notebook])
    }

    func hasInk(_ page: InkPage) -> Bool { !visible(page).strokes.isEmpty }

    /// Recognised text without the words belonging to deleted ink.
    func shownText(_ identity: PageIdentity) -> PageText? {
        guard let text = pageTexts[identity] else { return nil }
        guard let deleted = deletions[identity], !deleted.isEmpty,
              let page = pages.first(where: { $0.identity == identity }) else { return text }
        return text.hiding(deleted, of: page)
    }

    /// Changes sharing a `group` undo in one step.
    func setSequence(page: PageIdentity, group: String? = nil, _ change: (inout InkSequence) -> Void) {
        guard var sequence = sequences[page] else { return }
        change(&sequence)
        perform([.sequence(page, sequence)], group: group)
    }

    func delete(_ keys: Set<String>, page: PageIdentity) {
        if let deleted = deletions[page] { perform([.deletion(page, deleted.union(keys))]) }
    }

    /// Brings back the given strokes, or everything deleted on the page.
    func restoreDeleted(_ keys: Set<String>? = nil, page: PageIdentity) {
        if let deleted = deletions[page] { perform([.deletion(page, keys.map(deleted.subtracting) ?? [])]) }
    }

    func shownStyle(_ target: InkTarget, page: PageIdentity) -> ShownInkStyle {
        let book = bookStyle(page.notebook), styles = inkStyles[page] ?? PageInkStyle()
        var levels: [InkStyle]
        switch target {
        case .book: levels = [book]
        case .page: levels = [styles.page.over(book)]
        case .selection(let keys): levels = keys.map { styles.style(for: $0).over(book) }
        }
        if levels.isEmpty { levels = [styles.page.over(book)] }
        let first = levels[0]
        return ShownInkStyle(shape: levels.allSatisfy { $0.shape == first.shape } ? first.shape : nil,
                             thickness: levels.allSatisfy { $0.thickness == first.thickness } ? first.thickness : nil)
    }

    private func edit(_ target: InkTarget, page: PageIdentity, _ change: (inout InkStyle) -> Void) -> InkEdit? {
        if target == .book {
            var style = bookStyle(page.notebook)
            change(&style)
            return .book(page.notebook, style)
        }
        // Without loaded styles, an unreadable file would be overwritten.
        guard var styles = inkStyles[page] else { return nil }
        if case .selection(let keys) = target { styles.modify(strokes: keys, change) }
        else { change(&styles.page) }
        return .page(page, styles)
    }

    /// Changes sharing a `group` undo in one step.
    func setStyle(_ target: InkTarget, page: PageIdentity, group: String? = nil,
                  _ change: (inout InkStyle) -> Void) {
        if let edit = edit(target, page: page, change) { perform([edit], group: group) }
    }

    /// Returns the target to the level above; a page also loses its stroke choices.
    func resetStyle(_ target: InkTarget, page: PageIdentity) {
        switch target {
        case .book: perform([.book(page.notebook, Self.defaultBookStyle)])
        case .page: if inkStyles[page] != nil { perform([.page(page, PageInkStyle())]) }
        case .selection: setStyle(target, page: page) { $0 = InkStyle() }
        }
    }

    /// Changes a swatch and all the ink in its notebook that has that color, as one undo step.
    func setSwatch(_ color: UInt32, at index: Int, notebook: NotebookIdentity) {
        guard var palette = palettes[notebook], palette.indices.contains(index),
              !InkColors.lockedSwatches.contains(index) else { return }
        // Found once per edit, so dragging across another color does not take its ink along.
        if swatchEdit?.notebook != notebook || swatchEdit?.index != index || swatchEdit?.group != history.lastGroup {
            swatchEdit = startSwatchEdit(palette[index], at: index, notebook: notebook)
        }
        guard let swatchEdit else { return }
        palette[index] = color
        var edits = [InkEdit.palette(notebook, palette)]
        if swatchEdit.book {
            var style = bookStyle(notebook)
            style.color = color
            edits.append(.book(notebook, style))
        }
        for (page, use) in swatchEdit.pages {
            guard var styles = inkStyles[page] else { continue }
            styles.recolor(use, to: color)
            edits.append(.page(page, styles))
        }
        perform(edits, group: swatchEdit.group)
    }

    private func startSwatchEdit(_ old: UInt32, at index: Int, notebook: NotebookIdentity) -> SwatchEdit {
        let book = bookStyle(notebook).color
        var uses: [PageIdentity: InkColorUse] = [:]
        // A swatch made to match a locked one moves no ink, so black and red writing stays put.
        if !InkColors.lockedSwatches.contains(where: { InkColors.defaultPalette[$0] == old }) {
            for page in pages where page.identity.notebook == notebook {
                guard let styles = inkStyles[page.identity] else { continue }
                let use = page.uses(of: old, styles: styles, book: book)
                if !use.isEmpty { uses[page.identity] = use }
            }
        }
        return SwatchEdit(notebook: notebook, index: index, group: UUID().uuidString,
                          book: book == old && !InkColors.lockedSwatches.contains { InkColors.defaultPalette[$0] == old },
                          pages: uses)
    }

    func setCorrection(_ correction: String?, for word: RecognizedWord, page: PageIdentity, group: String? = nil) {
        perform([.correction(page, word, correction == word.recognized ? nil : correction)], group: group)
    }

    func undo() { restore(history.undo()) }
    func redo() { restore(history.redo()) }

    private func restore(_ edits: [InkEdit]?) {
        guard let edits else { return }
        edits.forEach(apply)
        // Shows the page or book that changed. A swatch change spans pages, so only its book is shown.
        let swatch = edits.contains { if case .palette = $0 { return true } else { return false } }
        for edit in edits {
            if swatch, case .page = edit { continue }
            switch edit {
            case .page(let identity, _), .correction(let identity, _, _), .deletion(let identity, _),
                 .sequence(let identity, _):
                if selectedPage != identity { selectedPage = identity }
            case .book(let notebook, _), .palette(let notebook, _):
                if selectedPage?.notebook != notebook {
                    selectedPage = pages.first { $0.identity.notebook == notebook }?.identity
                }
            }
        }
    }

    private func perform(_ edits: [InkEdit], group: String? = nil) {
        let changes = edits.compactMap { edit in current(edit).map { (before: $0, after: edit) } }
        guard changes.contains(where: { $0.before != $0.after }) else { return }
        history.record(before: changes.map(\.before), after: changes.map(\.after), group: group)
        changes.forEach { apply($0.after) }
    }

    /// The present value of whatever `edit` would change.
    private func current(_ edit: InkEdit) -> InkEdit? {
        switch edit {
        case .book(let notebook, _): return .book(notebook, bookStyle(notebook))
        case .page(let identity, _): return inkStyles[identity].map { .page(identity, $0) }
        case .palette(let notebook, _): return palettes[notebook].map { .palette(notebook, $0) }
        case .deletion(let identity, _): return deletions[identity].map { .deletion(identity, $0) }
        case .sequence(let identity, _): return sequences[identity].map { .sequence(identity, $0) }
        case .correction(let identity, let word, _):
            return wordIndex(word, page: identity).map {
                .correction(identity, word, pageTexts[identity]?.words[$0].correction)
            }
        }
    }

    /// Matched by position, because indices change when a page is read again.
    private func wordIndex(_ word: RecognizedWord, page: PageIdentity) -> Int? {
        pageTexts[page]?.words.firstIndex { $0.box == word.box && $0.recognized == word.recognized }
    }

    private func apply(_ edit: InkEdit) {
        switch edit {
        case .book(let notebook, let style): saveBookStyle(style, for: notebook)
        case .page(let identity, let styles): saveStyles(styles, for: identity)
        case .palette(let notebook, let palette): savePalette(palette, for: notebook)
        case .deletion(let identity, let keys): saveDeletions(keys, for: identity)
        case .sequence(let identity, let sequence): saveSequence(sequence, for: identity)
        case .correction(let identity, let word, let correction):
            guard var text = pageTexts[identity], let index = wordIndex(word, page: identity) else { return }
            text.words[index].correction = correction
            saveText(text, for: identity)
        }
    }
}
