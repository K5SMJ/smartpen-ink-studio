import AVFoundation
import AppKit
import Foundation
import PDFKit
#if SWIFT_PACKAGE
@testable import InkStudioKit
#endif

enum HandwritingChecks {
    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw LegacyError.invalidData(message) }
    }

    private static func put<T: FixedWidthInteger>(_ value: T, at offset: Int, in data: inout Data) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { data.replaceSubrange(offset..<(offset + $0.count), with: $0) }
    }

    static func fixture(second: Bool = false, single: Bool = false) -> Data {
        func stroke(_ start: UInt64) -> Data {
            let points = single ? Data([7, 19, 0, 18, 0, 46, 33, 254])
                : Data([7, 19, 0, 18, 0, 46, 33, 254, 9, 20, 0, 18, 0, 50, 21, 128])
            var data = Data(repeating: 0, count: 28)
            data[0] = 0x4C; data[1] = 0x4E
            put(start, at: 2, in: &data)
            put(start + 30, at: 10, in: &data)
            put(UInt32(single ? 1 : 2), at: 18, in: &data)
            put(UInt32(0x00010203), at: 23, in: &data)
            data[27] = points.reduce(0, &+)
            return data + points
        }
        var body = stroke(1000)
        if second { body += stroke(2000) }
        var footer = Data(repeating: 0, count: 64)
        footer.replaceSubrange(0..<4, with: Data("1.01".utf8))
        put(UInt32(50331675), at: 6, in: &footer)
        put(UInt32(601), at: 10, in: &footer)
        put(UInt32(14), at: 14, in: &footer)
        put(UInt32(second ? 2 : 1), at: 22, in: &footer)
        put(UInt32(body.count), at: 26, in: &footer)
        return body + footer
    }

    static func decoder() throws {
        let page = try PenFileDecoder.decode(fixture())
        try require(page.identity == PageIdentity(section: 3, owner: 27, note: 601, page: 14), "Wrong page identity")
        let stroke = page.strokes[0]
        try require(stroke.points[0].coordinateX == 19.46 && stroke.points[0].pressure == 254, "Coordinates or pressure changed")
        try require(stroke.points[0].timestampMilliseconds == 1007, "First delta lost")
        try require(stroke.points[1].timestampMilliseconds == 1030 &&
                    stroke.points[1].cumulativeTimestampMilliseconds == 1016 &&
                    stroke.points[1].deltaMilliseconds == 9, "Final timing distinction lost")
        let single = try PenFileDecoder.decode(fixture(single: true))
        try require(single.strokes[0].points.count == 1 && single.strokes[0].points[0].timestampMilliseconds == 1007,
                    "Single-point stroke lost")
        var early = fixture(); put(UInt64(10), at: 10, in: &early)
        let repaired = try PenFileDecoder.decode(early).strokes[0]
        try require(repaired.endMilliseconds == 1016 && repaired.points[1].timestampMilliseconds == 1016,
                    "Pen clock step rejected or mistimed")
        var corrupt = fixture(); corrupt[35] ^= 1
        var count = fixture(); put(UInt32(2), at: count.count - 64 + 22, in: &count)
        for bytes in [corrupt, count, Data(fixture().dropLast()), Data(fixture().prefix(20))] {
            do {
                _ = try PenFileDecoder.decode(bytes)
                throw NSError(domain: "Accepted invalid file", code: 1)
            } catch is LegacyError {}
        }
        do {
            _ = try PenFileDecoder.decode(fixture(), expected: PageIdentity(section: 3, owner: 27, note: 601, page: 15))
            throw NSError(domain: "Accepted wrong page path", code: 1)
        } catch is LegacyError {}
    }

    static func archival() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("neo-archive-check-\(UUID().uuidString)")
        defer {
            do { try FileManager.default.removeItem(at: root) }
            catch { fputs("Test cleanup failed: \(error)\n", stderr) }
        }
        let archive = try InkArchive(root: root)
        try archive.importPen(fixture(), source: "USB:test")
        try archive.importPen(fixture(), source: "Classic:test")
        let comparison = try archive.compareTransports()
        try require(comparison.first?.contains("identical") == true, "Cross-transport comparison failed")
        try archive.importPen(fixture(second: true), source: "USB:test")
        let reopened = try InkArchive(root: root)
        let pages = try reopened.pages()
        try require(pages.count == 1 && pages[0].strokes.count == 2, "Duplicate or incremental import failed")
        let repeated = InkPage(identity: pages[0].identity, strokes: [pages[0].strokes[0], pages[0].strokes[0]])
        try archive.importLive(repeated, packets: Data([0x13]))
        try archive.importLive(repeated, packets: Data([0x13]))
        try require(try archive.pages()[0].strokes.count == 3, "Identical-stroke multiplicity was lost or duplicated on reimport")
        let raw = root.appendingPathComponent("raw/\(InkArchive.digest(fixture())).bin")
        try require(Data(contentsOf: raw) == fixture(), "Original binary changed")
        try Data([1]).write(to: raw)
        do {
            try reopened.importPen(fixture(), source: "USB:test")
            throw NSError(domain: "Accepted corrupt archive", code: 1)
        } catch is LegacyError {}
    }

    static func transferAndZIP() throws {
        let source = fixture()
        let name = "S:\\Data\\50331675\\601\\14\\0.pen"
        var header = Data(repeating: 0, count: 136)
        header.replaceSubrange(0..<name.utf8.count, with: Data(name.utf8))
        put(UInt32(source.count), at: 128, in: &header)
        put(UInt16(2), at: 132, in: &header)
        put(UInt16(64), at: 134, in: &header)
        var transfer = try OfflineTransfer(header, notebook: OfflineNotebook(section: 3, owner: 27, noteID: 601))
        func chunk(_ index: UInt16, _ bytes: Data) -> Data {
            var result = Data(repeating: 0, count: 3)
            put(index, at: 0, in: &result); result[2] = bytes.reduce(0, &+)
            return result + bytes
        }
        let tail = chunk(1, Data(source.dropFirst(64)))
        _ = try transfer.append(tail)
        _ = try transfer.append(tail)
        try require(!transfer.complete, "Repeated chunk completed file")
        _ = try transfer.append(chunk(0, source.prefix(64)))
        try require(try transfer.assembled() == source, "Out-of-order chunks changed bytes")
        var corrupt = tail; corrupt[2] ^= 1
        do {
            _ = try transfer.append(corrupt)
            throw NSError(domain: "Accepted bad checksum", code: 1)
        } catch is LegacyError {}
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("neo-zip-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            do { try FileManager.default.removeItem(at: folder) }
            catch { fputs("ZIP test cleanup failed: \(error)\n", stderr) }
        }
        try source.write(to: folder.appendingPathComponent("0.pen"))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = folder
        process.arguments = ["-q", "file.zip", "0.pen"]
        try process.run(); process.waitUntilExit()
        try require(process.terminationStatus == 0, "ZIP fixture generation failed")
        let zip = try Data(contentsOf: folder.appendingPathComponent("file.zip"))
        try require(try PenZIP.unpack(zip) == source, "Deflated ZIP failed")
    }

    static func recognizedText() throws {
        let page = InkPage(identity: PageIdentity(section: 3, owner: 27, note: 617, page: 1), strokes: [])
        func word(_ line: Int, _ text: String, x: Double, y: Double, correction: String? = nil) -> RecognizedWord {
            RecognizedWord(line: line, recognized: text, correction: correction,
                           box: CGRect(x: x, y: y, width: 10, height: 4))
        }
        let edited = PageText(page: page, words: [
            word(0, "Tilank-you", x: 0, y: 0, correction: "Thank-you"),
            word(1, "v..9", x: 0, y: 10, correction: ""),
            word(2, "Orphan", x: 0, y: 20, correction: "Kept"),
        ])
        let rerun = PageText(page: page, words: [
            word(0, "Thank", x: 0.5, y: 0), word(0, "again", x: 20, y: 0),
            word(1, "v..g", x: 0, y: 10), word(2, "New", x: 0, y: 30),
        ]).keepingCorrections(from: edited)
        let all = Set(rerun.words.indices)
        try require(rerun.string(for: all) == "Thank-you again\nKept\nNew",
                    "Corrections were lost, duplicated or reordered: \(rerun.string(for: all))")
        try require(rerun.string(for: [1]) == "again", "Partial selection exported other words")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try InkArchive(root: folder)
        try archive.saveText(rerun, for: page.identity)
        try require(try archive.text(for: page.identity) == rerun, "Saved text did not round-trip")

        // Reading a drawn area replaces only the words inside it.
        let saved = PageText(page: page, words: [
            word(0, "left", x: 0, y: 0, correction: "Left"), word(0, "rigth", x: 20, y: 0),
            word(1, "below", x: 0, y: 20),
        ])
        let area = CGRect(x: 15, y: -2, width: 20, height: 8)
        let patched = saved.merging(PageText(page: page, words: [word(0, "right", x: 20, y: 0.5)]), area: area)
        try require(patched.string(for: Set(patched.words.indices)) == "Left right\nbelow",
                    "Area reading disturbed text outside the area: \(patched.words.map(\.text))")

        func stroke(at x: UInt16) -> InkStroke {
            InkStroke(startMilliseconds: 0, endMilliseconds: 1, color: 0, points: [
                InkPoint(x: x, y: 1, fractionX: 0, fractionY: 0, pressure: 128, deltaMilliseconds: 1,
                         timestampMilliseconds: 1, cumulativeTimestampMilliseconds: 1)
            ])
        }
        let drawn = InkPage(identity: page.identity, strokes: [stroke(at: 20), stroke(at: 2)])
        try require(InkTextRecognizer.strokes(of: drawn, in: area) == [drawn.strokes[0]], "Area picked up outside ink")

        // Writing added after a reading: its line is read again, words on other lines are left alone.
        func line(_ x: UInt16, _ y: UInt16, at time: UInt64) -> InkStroke {
            InkStroke(startMilliseconds: time, endMilliseconds: time + 1, color: 0, points: [y, y + 3].map {
                InkPoint(x: x, y: $0, fractionX: 0, fractionY: 0, pressure: 128, deltaMilliseconds: 1,
                         timestampMilliseconds: time, cumulativeTimestampMilliseconds: time)
            })
        }
        let before = InkPage(identity: page.identity, strokes: [line(5, 0, at: 1), line(5, 20, at: 2)])
        var old = PageText(page: before, words: [word(0, "first", x: 0, y: 0), word(1, "second", x: 0, y: 20)])
        let after = InkPage(identity: page.identity, strokes: before.strokes + [line(40, 21, at: 3), line(5, 40, at: 4)])
        try require(old.unreadStrokes(of: after) == Array(after.strokes.suffix(2)) && !old.isCurrent(for: after),
                    "New writing was not detected")
        let areas = old.newWritingAreas(of: after)
        try require(areas.count == 2 && areas[0].contains(old.words[1].box) && !areas[0].intersects(old.words[0].box),
                    "New writing areas are wrong: \(areas)")
        for area in areas {
            old = old.merging(PageText(page: after, words: [],
                                       read: InkTextRecognizer.strokes(of: after, in: area)), area: area)
        }
        try require(old.isCurrent(for: after), "Writing stayed unread after reading it")

        // Text saved without a stroke record uses the stored counts, or admits it cannot tell.
        var legacy = PageText(page: before, words: [])
        legacy = try JSONDecoder().decode(PageText.self, from: Data(
            #"{"strokeCount":\#(legacy.strokeCount),"pointCount":\#(legacy.pointCount),"words":[]}"#.utf8))
        try require(legacy.unreadStrokes(of: after) == Array(after.strokes.suffix(2))
                        && legacy.tracking(after).isCurrent(for: before), "Older saved text lost its progress")
        let inserted = InkPage(identity: page.identity, strokes: [
            InkStroke(startMilliseconds: 0, endMilliseconds: 1, color: 0, points: [after.strokes[0].points[0]])
        ] + before.strokes)
        try require(legacy.unreadStrokes(of: inserted) == nil, "Guessed which strokes were new")
    }

    static func pageSelection() throws {
        func page(_ number: UInt32) -> PageIdentity { PageIdentity(section: 3, owner: 27, note: 601, page: number) }
        let inked = [page(2), page(3), page(5), page(9)]
        func click(_ number: UInt32, _ selection: Set<PageIdentity>, extend: Bool = false,
                   toggle: Bool = false) -> Set<PageIdentity> {
            PageSelection.clicked(page(number), in: selection, anchor: page(3), available: inked,
                                  extend: extend, toggle: toggle)
        }
        try require(click(9, [page(2)], extend: true) == [page(3), page(5), page(9)], "Shift did not select a range")
        try require(click(2, [page(9)], extend: true, toggle: true) == [page(2), page(3), page(9)],
                    "⌘-Shift did not add a range")
        try require(click(9, [], toggle: true) == [page(3), page(9)], "First ⌘-click dropped the open page")
        try require(click(5, [page(3), page(5)], toggle: true) == [page(3)], "⌘-click did not remove a page")
        try require(click(4, [page(3)], extend: true) == [page(3)], "A blank page changed the selection")
    }

    static func canvasZoomAndPan() throws {
        let viewport = CGSize(width: 400, height: 300)
        let page = CGSize(width: 200, height: 100)
        var view = ViewportTransform(scale: 1).clamped(content: page, viewport: viewport)
        try require(view.offset == CGPoint(x: 100, y: 100), "Fitting content was not centred")

        view = ViewportTransform(scale: 4, offset: CGPoint(x: -100, y: -40))
        let pointer = CGPoint(x: 120, y: 90)
        let under = CGPoint(x: (pointer.x - view.offset.x) / view.scale, y: (pointer.y - view.offset.y) / view.scale)
        view.zoom(to: 5, at: pointer)
        try require(abs(under.x * view.scale + view.offset.x - pointer.x) < 0.001
                    && abs(under.y * view.scale + view.offset.y - pointer.y) < 0.001,
                    "Zooming moved the content under the pointer")

        view.offset = CGPoint(x: 500, y: -5000)
        view = view.clamped(content: page, viewport: viewport)
        try require(view.offset == CGPoint(x: 20, y: -220), "Panning left the content behind")

        let column = ViewportTransform(scale: 1).clamped(content: page, viewport: viewport, topAligned: true)
        try require(column.offset.y == 20, "A short column did not start at the top")
    }

    static func inkDeletion() throws {
        func stroke(x: UInt16, at time: UInt64) -> InkStroke {
            InkStroke(startMilliseconds: time, endMilliseconds: time + 1, color: 0xFF000000, points: [x, x + 1].map {
                InkPoint(x: $0, y: 10, fractionX: 0, fractionY: 0, pressure: 128, deltaMilliseconds: 1,
                         timestampMilliseconds: time, cumulativeTimestampMilliseconds: time)
            })
        }
        let strokes = [stroke(x: 10, at: 100), stroke(x: 30, at: 200), stroke(x: 50, at: 9000)]
        let page = InkPage(identity: PageIdentity(section: 3, owner: 27, note: 601, page: 1), strokes: strokes)
        let keys = strokes.map(\.contentKey)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try InkArchive(root: folder).saveDeletions([keys[1]], for: page.identity)
        let deleted = try InkArchive(root: folder).deletions(for: page.identity)
        try require(page.excluding(deleted).strokes == [strokes[0], strokes[2]], "Deletion did not persist")

        let words = [10, 30].map {
            RecognizedWord(line: 0, recognized: "w\($0)", box: CGRect(x: $0, y: 9, width: 1, height: 2))
        }
        try require(PageText(page: page, words: words).hiding(deleted, of: page).words == [words[0]],
                    "Text of deleted ink was still shown")

        let lasso = [CGPoint(x: 28, y: 5), CGPoint(x: 55, y: 5), CGPoint(x: 55, y: 15), CGPoint(x: 28, y: 15)]
        try require(InkSelection.strokes(of: page, inside: lasso) == [strokes[1], strokes[2]],
                    "Lasso picked the wrong strokes")
        try require(InkBursts.split(strokes, pauseMilliseconds: 2000) == [Array(strokes.prefix(2)), [strokes[2]]],
                    "Bursts were not divided at the long pause")
    }

    static func inkSequence() throws {
        let strokes = [1000, 1200, 9000, 20000].map { (time: UInt64) in
            InkStroke(startMilliseconds: time, endMilliseconds: time + 100, color: 0xFF000000, points: [
                InkPoint(x: 10, y: 10, fractionX: 0, fractionY: 0, pressure: 128, deltaMilliseconds: 0,
                         timestampMilliseconds: time, cumulativeTimestampMilliseconds: time),
                InkPoint(x: 20, y: 20, fractionX: 0, fractionY: 0, pressure: 128, deltaMilliseconds: 100,
                         timestampMilliseconds: time + 100, cumulativeTimestampMilliseconds: time + 100),
            ])
        }
        let page = InkPage(identity: PageIdentity(section: 3, owner: 27, note: 601, page: 1), strokes: strokes)

        func counts(_ sequence: InkSequence) -> [Int] { sequence.segments(of: page).map(\.strokes.count) }

        var sequence = InkSequence()
        sequence.isolate([strokes[1]], in: page)
        try require(counts(sequence) == [1], "The first segment spawned others")
        sequence.isolate([strokes[2]], in: page)
        try require(counts(sequence) == [1, 1], "A second segment spawned others")

        // Brackets move out over unassigned writing and into a neighbor, which keeps a stroke.
        let all = InkPlaybackTimeline(page: page)
        sequence.set(part: sequence.segments(of: page)[1].part, name: "Second")
        sequence.trim(sequence.segments(of: page)[1], on: all, inEnd: false, near: 19, of: page)
        try require(counts(sequence) == [1, 2], "Out bracket did not extend")
        sequence.trim(sequence.segments(of: page)[1], on: all, inEnd: false, near: 8, of: page)
        try require(counts(sequence) == [1, 1], "Out bracket did not pull back")
        sequence.trim(sequence.segments(of: page)[1], on: all, inEnd: false, near: 19, of: page)
        sequence.trim(sequence.segments(of: page)[0], on: all, inEnd: false, near: 19, of: page)
        try require(counts(sequence) == [2, 1], "Neighbor was emptied")
        sequence.trim(sequence.segments(of: page)[1], on: all, inEnd: true, near: 0, of: page)
        try require(counts(sequence) == [1, 2]
                    && sequence.segments(of: page).map(\.title) == ["Sequence 1", "Second"], "In bracket lost a name")

        sequence.remove(part: sequence.segments(of: page)[0].part, of: page)
        try require(counts(sequence) == [2] && sequence.apply(to: page).strokes == [strokes[2], strokes[3]],
                    "Removed writing stayed assigned")
        sequence.extend(sequence.segments(of: page)[0], of: page)
        try require(counts(sequence) == [4], "Clear did not take in unassigned writing")

        // Earlier builds' trim becomes unassigned writing, including an out point a split left behind.
        let old = """
        {"parts":[{"start":0,"name":"open","included":true,"inPoint":1200,"outPoint":1200},
        {"start":9000,"name":"","included":true},{"start":20000,"name":"","included":true,"outPoint":1200}],
        "output":\(String(decoding: try JSONEncoder().encode(InkSequence().output), as: UTF8.self))}
        """
        sequence = try JSONDecoder().decode(InkSequence.self, from: Data(old.utf8))
        try require(sequence.segments(of: page).map(\.strokes) == [[strokes[1]], [strokes[2]]],
                    "Old trim was not converted")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try InkArchive(root: folder)
        try archive.saveSequence(sequence, for: page.identity)
        try require(try InkArchive(root: folder).sequence(for: page.identity) == sequence, "Sequence did not persist")

        // Left-out writing does not leave its pause behind; pen-down timing is unchanged.
        let kept = [strokes[0], strokes[3]]
        let timeline = InkPlaybackTimeline(page: InkPage(identity: page.identity, strokes: kept),
                                           omitted: [strokes[2]])
        try require(timeline.durationSeconds == 0.7, "Omitted writing left a long pause")
        try require(InkPlaybackTimeline(page: page).keeping { $0 == strokes[3] }.strokes.first?.startSeconds == 19,
                    "Filtering moved a stroke")
    }

    static func export() throws {
        let time: UInt64 = 1000
        let stroke = InkStroke(startMilliseconds: time, endMilliseconds: time + 200, color: 0xFFFF0000,
                               points: [(10, time), (20, time + 100), (30, time + 200)].map {
            InkPoint(x: UInt16($0.0), y: 10, fractionX: 0, fractionY: 0, pressure: 255, deltaMilliseconds: 100,
                     timestampMilliseconds: $0.1, cumulativeTimestampMilliseconds: $0.1)
        })
        let page = InkPage(identity: PageIdentity(section: 3, owner: 27, note: 601, page: 1), strokes: [stroke])
        let geometry = PaperGeometry(widthPoints: 200, heightPoints: 100, originDotX: 0, originDotY: 0)
        func renderer(_ change: (inout InkExportSettings) -> Void) -> InkRenderer {
            var settings = InkExportSettings()
            settings.longEdge = 200
            settings.background = .clear
            change(&settings)
            return InkRenderer(page: page, geometry: geometry, style: PageInkStyle(), thickness: 4,
                               lineStyle: .round, settings: settings)
        }
        func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 4)
            let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: -x, y: y + 1 - image.height, width: image.width, height: image.height))
            return bytes
        }

        let still = renderer { _ in }
        let image = try still.image()
        // The ink is at y = 10 dots from the top: 67.2 points.
        try require(image.width == 200 && image.height == 100, "Wrong output size")
        try require(pixel(image, 134, 67)[0] > 200 && pixel(image, 134, 67)[3] == 255, "Ink missing or upside down")
        try require(pixel(image, 134, 10)[3] == 0, "Background was not transparent")
        try require(try still.png().starts(with: [0x89, 0x50, 0x4E, 0x47]), "Not a PNG")
        try require(try InkRenderer.pdf([still]).starts(with: Array("%PDF".utf8)), "Not a PDF")

        let cropped = renderer { $0.format = .svg; $0.bounds = .content; $0.background = .clean }
        try require(cropped.crop.width < 160 && cropped.crop.minY > 50, "Did not crop to the ink")
        let svg = cropped.svg()
        try require(svg.components(separatedBy: "<line ").count == 3 && svg.contains("#FF0000")
                        && svg.contains("fill=\"#FFFFFF\""), "SVG is missing ink or background")
        try require(renderer { $0.aspect = 1 }.size == CGSize(width: 200, height: 200), "Aspect ignored")

        // Turned so the page top is to the right: the ink near the top is now near the right edge.
        let turned = try InkRenderer(page: page, geometry: geometry, style: PageInkStyle(), thickness: 4,
                                     lineStyle: .round, settings: still.settings, turn: .topRight).image()
        try require(turned.width == 100 && turned.height == 200, "Page did not turn")
        try require(pixel(turned, 32, 134)[3] == 255, "Ink did not turn with the page")

        // Recognized words are searchable in a PDF and sit over their ink, turned or not.
        for turn in [PageTurn.portrait, .topRight] {
            var searchable = InkRenderer(page: page, geometry: geometry, style: PageInkStyle(), thickness: 4,
                                         lineStyle: .round, settings: still.settings, turn: turn)
            searchable.words = [RecognizedWord(line: 0, recognized: "hollo", correction: "hello",
                                               box: CGRect(x: 10, y: 8, width: 20, height: 4))]
            let document = PDFDocument(data: try InkRenderer.pdf([searchable]))
            let found = document?.findString("hello", withOptions: []).first
            guard let found, let first = document?.page(at: 0) else { throw LegacyError.invalidData("Word not found") }
            let box = found.bounds(for: first)
            // PDF space starts at the bottom left. The word spans x 67...201, y 54...81 on the upright page.
            let expected = turn == .portrait ? CGPoint(x: 134, y: 100 - 67) : CGPoint(x: 100 - 67, y: 200 - 134)
            try require(box.insetBy(dx: -8, dy: -8).contains(expected), "Word is not over its ink: \(box)")
        }

        let rtf = TextExport.rtf([("Page 1", "a{b}\\c é 😀\nsecond"), (nil, "next")])
        let read = NSAttributedString(rtf: rtf, documentAttributes: nil)?.string ?? ""
        try require(read.hasPrefix("Page 1\n\na{b}\\c é 😀\nsecond\n") && read.contains("\u{0C}next"),
                    "RTF text or page break lost: \(read.debugDescription)")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for format in [InkExportSettings.Format.mp4, .proRes] {
            let video = renderer {
                $0.format = format; $0.framesPerSecond = 10; $0.initialHold = 0.5; $0.finalHold = 0.5
            }
            let url = folder.appendingPathComponent("page." + format.fileExtension)
            try video.writeVideo(to: url) { _ in true }
            let asset = AVURLAsset(url: url)
            try require(abs(asset.duration.seconds - 1.2) < 0.11, "Wrong video length \(asset.duration.seconds)")
            let generator = AVAssetImageGenerator(asset: asset)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let start = try generator.copyCGImage(at: .zero, actualTime: nil)
            let end = try generator.copyCGImage(at: CMTime(value: 11, timescale: 10), actualTime: nil)
            try require(start.width == 200 && start.height == 100, "Wrong video size")
            try require(pixel(end, 134, 67)[0] > 180 && pixel(end, 134, 67)[1] < 90, "Video has no ink")
            if format == .proRes {
                try require(pixel(start, 134, 67)[3] == 0, "ProRes lost transparency")
            } else {
                try require(pixel(start, 134, 67)[1] > 230, "Initial hold shows ink")
            }
        }
    }

    static func inkColorsAndSelection() throws {
        func stroke(x: UInt16, at time: UInt64) -> InkStroke {
            InkStroke(startMilliseconds: time, endMilliseconds: time + 1, color: 0xFF000000, points: [x, x + 1].map {
                InkPoint(x: $0, y: 10, fractionX: 0, fractionY: 0, pressure: 128, deltaMilliseconds: 1,
                         timestampMilliseconds: time, cumulativeTimestampMilliseconds: time)
            })
        }
        // Two strokes of one word, then a separate stroke further along the line.
        let strokes = [stroke(x: 10, at: 1), stroke(x: 11, at: 2), stroke(x: 30, at: 3)]
        let page = InkPage(identity: PageIdentity(section: 3, owner: 27, note: 601, page: 1), strokes: strokes)
        try require(InkSelection.stroke(at: CGPoint(x: 30.5, y: 10.2), in: page, tolerance: 0.5) == strokes[2]
                        && InkSelection.stroke(at: CGPoint(x: 20, y: 10), in: page, tolerance: 0.5) == nil,
                    "Click picked the wrong stroke")
        try require(InkSelection.group(around: strokes[0], in: page) == Array(strokes.prefix(2)),
                    "Word grouping joined or split strokes")
        let keys = strokes.map(\.contentKey)
        try require(InkSelection.selecting([strokes[2]], in: page, selection: [keys[0]], anchor: keys[0],
                                           extend: true, toggle: false) == Set(keys)
                        && InkSelection.selecting([strokes[0]], in: page, selection: Set(keys), anchor: nil,
                                                  extend: false, toggle: true) == [keys[1], keys[2]],
                    "Shift or Command selection differs from the page list")
        try require(InkSelection.selecting([strokes[1]], in: page, selection: Set(keys), anchor: keys[0],
                                           extend: true, toggle: false) == Set(keys.prefix(2)),
                    "Shift-click did not shrink the range to the clicked stroke")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try InkArchive(root: folder)
        try archive.saveStyles(PageInkStyle(page: InkStyle(thickness: 4),
                                            strokes: [keys[1]: InkStyle(color: 0xFFC62828)]), for: page.identity)
        let styles = try archive.styles(for: page.identity)
        let drawn = page.colored(styles, book: 0xFF1565C0)
        try require(drawn.strokes.map(\.color) == [0xFF1565C0, 0xFFC62828, 0xFF1565C0]
                        && drawn.strokes[1].points == strokes[1].points
                        && drawn.strokes[1].contentKey == keys[1], "Stroke color did not override the book color")

        var layered = styles
        layered.modify(strokes: [keys[1]]) { $0.shape = .calligraphy }
        let book = InkStyle(shape: .round, thickness: 2)
        try require(layered.style(for: keys[1]).over(book)
                        == InkStyle(color: 0xFFC62828, shape: .calligraphy, thickness: 4)
                        && layered.style(for: keys[0]).over(book) == InkStyle(shape: .round, thickness: 4),
                    "Selection, page and book did not override in that order")
        layered.modify(strokes: [keys[1]]) { $0 = InkStyle() }
        try require(layered.strokes.isEmpty, "A reset stroke kept an entry")

        // Colors saved before page styles existed still apply.
        let old = PageIdentity(section: 3, owner: 27, note: 601, page: 2)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("colors"),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode([keys[0]: UInt32(7)])
            .write(to: folder.appendingPathComponent("colors/\(old.key).json"))
        try require(try archive.styles(for: old).strokes == [keys[0]: InkStyle(color: 7)],
                    "Earlier color file was not read")

        var history = EditHistory<Int>()
        history.record(before: [0], after: [1], group: "drag")
        history.record(before: [1], after: [2], group: "drag")
        history.record(before: [2], after: [3])
        try require(history.undo() == [2] && history.undo() == [0] && history.undo() == nil
                        && history.redo() == [2], "A grouped change did not undo as one step")
        history.record(before: [2], after: [9])
        try require(!history.canRedo, "A new change kept the redo steps")
        for value in 0...EditHistory<Int>.limit { history.record(before: [value], after: [value + 1]) }
        var steps = 0
        while history.undo() != nil { steps += 1 }
        try require(steps == 50, "Undo did not keep 50 steps")
        try require(try archive.palette(for: page.identity.notebook) == InkColors.defaultPalette,
                    "Missing palette did not use the default")

        // A one-row palette keeps its colors, except that black and red stay fixed.
        let notebook = page.identity.notebook
        try archive.savePalette([1, 2, 3, 4, 5, 6, 7, 8], for: notebook)
        try require(try archive.palette(for: notebook)
                        == Array(InkColors.defaultPalette[0...1]) + [2, 4, 5, 6, 7, 8]
                        + Array(InkColors.defaultPalette[8...]),
                    "Earlier palette was not carried over")

        // A swatch change finds its own color: chosen on strokes or the page, or never replaced.
        let recorded = page.strokes[0].color
        var chosen = PageInkStyle(strokes: [keys[1]: InkStyle(color: 5)])
        try require(page.uses(of: recorded, styles: chosen, book: nil)
                        == InkColorUse(page: false, strokes: [keys[0], keys[2]])
                        && page.uses(of: recorded, styles: chosen, book: 9).isEmpty,
                    "Pen color was matched wrongly")
        chosen.page.color = 5
        let use = page.uses(of: 5, styles: chosen, book: nil)
        chosen.recolor(use, to: 6)
        try require(use == InkColorUse(page: true, strokes: [keys[1]])
                        && page.colored(chosen).strokes.map(\.color) == [6, 6, 6],
                    "Ink did not follow its color")
    }

    static func bookFrames() throws {
        let college = BookBinding(notebook: NotebookIdentity(section: 3, owner: 27, note: 617))
        let pocket = BookBinding(notebook: NotebookIdentity(section: 3, owner: 27, note: 601))
        try require(college == .spiral && pocket == .sewn, "Notebook binding mapped incorrectly")
        let spiral = BookFrame(binding: college, pageWidth: 600, pageHeight: 800, isSpread: true)
        let sewn = BookFrame(binding: pocket, pageWidth: 235, pageHeight: 420, isSpread: true)
        func rings(_ frame: BookFrame) -> Int { frame.bindingSVG.components(separatedBy: "class=\"ring\"").count - 1 }
        try require(rings(spiral) == 30 && rings(sewn) == 0, "Spiral needs 30 rings and the pocket book none")
        try require(spiral.rightPageX + 600 + spiral.margin == spiral.width &&
                    sewn.rightPageX == sewn.leftPageX + 235, "Facing pages do not fit their cover")
        let right = BookFrame(binding: college, pageWidth: 600, pageHeight: 800, isSpread: false, bindsLeft: true)
        let left = BookFrame(binding: college, pageWidth: 600, pageHeight: 800, isSpread: false, bindsLeft: false)
        try require(right.leftPageX > left.leftPageX && right.width == left.width &&
                    rings(right) == 30 && rings(left) == 30, "Single page rings are on the wrong edge")
    }

    static func presentationHold() throws {
        // Physical pages 10 (back face) and 11 (front face): same turn, the pictured binding switches.
        let expected: [PresentationHold: (turn: Double, back: PresentationHold)] = [
            .bindingLeft: (0, .bindingRight), .bindingRight: (180, .bindingLeft),
            .bindingTop: (90, .bindingBottom), .bindingBottom: (-90, .bindingTop)]
        for (hold, wanted) in expected {
            try require(hold.degrees == wanted.turn, "\(hold.title) turns the wrong way")
            try require(hold.pictured(onPage: 10, spread: false) == wanted.back
                           && hold.pictured(onPage: 11, spread: false) == hold,
                        "\(hold.title) did not switch binding sides between page faces")
            try require(wanted.back.pictured(onPage: 10, spread: false) == hold,
                        "\(hold.title) picked on a back page was not stored for the front")
            try require(hold.pictured(onPage: 10, spread: true) == hold,
                        "\(hold.title) switched sides in an open book")
        }
    }

    static func bookSpreads() throws {
        let layout = BookPageLayout(catalogPages: Array(1...64))
        try require(layout.spread(containing: 1) == BookSpread(left: nil, right: 1),
                    "Opening page was paired with an invented page zero")
        try require(layout.spread(containing: 2) == BookSpread(left: 2, right: 3) &&
                    layout.spread(containing: 3) == layout.spread(containing: 2), "Facing-page parity changed")
        try require(layout.spread(containing: 64) == BookSpread(left: 64, right: nil) &&
                    layout.spreads.count == 33, "Last page created an out-of-range neighbor")
        let college = BookPageLayout(catalogPages: Array(1...200))
        try require(college.spread(containing: 9) == BookSpread(left: 8, right: 9) &&
                    college.position(of: 100) == 0.5 && college.position(of: 201) == nil,
                    "Catalog position or College Note spread is incorrect")
        let sparse = BookPageLayout(catalogPages: [5, 2, 2])
        try require(sparse.pages == [2, 5] && sparse.spreads == [BookSpread(left: 2, right: nil), BookSpread(left: nil, right: 5)],
                    "Sparse catalog invented pages or duplicated tabs")
        try require(BookPageLayout(catalogPages: []).spreads.isEmpty, "Empty catalog generated a spread")
    }

    static func notebookLineStyles() throws {
        let suite = "neo-notebook-style-check-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw LegacyError.invalidData("Cannot create isolated style preferences")
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(InkLineStyle.calligraphy.rawValue, forKey: "neoLegacyInkStyle")
        let preferences = try NotebookLineStylePreferences(defaults: defaults)
        let pocket = PageIdentity(section: 3, owner: 27, note: 601, page: 14).notebook
        let sameBook = PageIdentity(section: 3, owner: 27, note: 601, page: 15).notebook
        let college = PageIdentity(section: 3, owner: 27, note: 617, page: 9).notebook
        let otherOwner = PageIdentity(section: 3, owner: 28, note: 601, page: 14).notebook
        try require(try preferences.style(for: pocket) == .calligraphy, "Legacy appearance was not preserved")
        defaults.set(1.3, forKey: "neoLegacyInkThickness")
        preferences.setThickness(4, for: pocket)
        try require(preferences.thickness(for: sameBook) == 4 && preferences.thickness(for: college) == 1.3,
                    "Thickness leaked to a different notebook or lost the earlier value")
        preferences.setStyle(.round, for: pocket)
        try require(try preferences.style(for: sameBook) == .round &&
                    preferences.style(for: college) == .calligraphy &&
                    preferences.style(for: otherOwner) == .calligraphy, "Style leaked to a different notebook")
        preferences.setStyle(.round, for: college)
        preferences.setStyle(.calligraphy, for: pocket)
        let reopened = try NotebookLineStylePreferences(defaults: defaults)
        try require(try reopened.style(for: pocket) == .calligraphy && reopened.style(for: college) == .round,
                    "Notebook styles did not survive preference reload")
        defaults.set("invalid", forKey: "neoLegacyNotebookInkStyle.\(pocket.key)")
        do {
            _ = try reopened.style(for: pocket)
            throw NSError(domain: "Accepted invalid style", code: 1)
        } catch is LegacyError {}
    }

    static func envelopeTap() throws {
        func stroke(note: UInt32, at points: [(Double, Double)], lasting: UInt64 = 200) -> InkPage {
            InkPage(identity: PageIdentity(section: 3, owner: 27, note: note, page: 2), strokes: [
                InkStroke(startMilliseconds: 1_000, endMilliseconds: 1_000 + lasting, color: 0, points: points.map {
                    InkPoint(x: UInt16($0.0), y: UInt16($0.1), fractionX: UInt8(($0.0 * 100).rounded().truncatingRemainder(dividingBy: 100)),
                             fractionY: UInt8(($0.1 * 100).rounded().truncatingRemainder(dividingBy: 100)), pressure: 200,
                             deltaMilliseconds: 1, timestampMilliseconds: 1_000, cumulativeTimestampMilliseconds: 1_000)
                })
            ])
        }
        // Positions measured from taps on the printed envelopes.
        try require(EnvelopeTap.matches(stroke(note: 601, at: [(36.5, 9.5), (36.55, 9.52)])) &&
                    EnvelopeTap.matches(stroke(note: 617, at: [(87.5, 13.9)])), "Envelope tap missed")
        try require(!EnvelopeTap.matches(stroke(note: 617, at: [(90.0, 11.3)])) &&
                    !EnvelopeTap.matches(stroke(note: 617, at: [(84.9, 15.4)])) &&
                    !EnvelopeTap.matches(stroke(note: 601, at: [(87.5, 12.5)])) &&
                    !EnvelopeTap.matches(stroke(note: 999, at: [(36.5, 9.5)])), "Tap outside the envelope accepted")
        try require(!EnvelopeTap.matches(stroke(note: 601, at: [(35.5, 9.5), (37.5, 9.5)])) &&
                    !EnvelopeTap.matches(stroke(note: 601, at: [(36.5, 9.5)], lasting: 700)),
                    "Writing over the envelope taken for a tap")
        var saved = stroke(note: 601, at: [(36.5, 9.5)])
        saved.strokes += stroke(note: 601, at: [(20, 30), (25, 30)]).strokes
        try require(EnvelopeTap.removing(from: saved).strokes == [saved.strokes[1]],
                    "Saved taps not hidden from writing")
        try require(PaperShortcut.next([1, 2, 3], after: 3) == 1 && PaperShortcut.next([1, 2], after: 9) == 1 &&
                    PaperShortcut.next([Int](), after: 1) == nil, "Shortcut cycle does not wrap")
    }

    static func paperSettings() throws {
        let verified = PaperGeometry(widthPoints: 235.2742, heightPoints: 419.5262, originDotX: 5, originDotY: 6)
        var paper = PaperSettings()
        try require(paper.geometry(verified: verified) == verified, "Automatic changed a verified sheet")
        paper.size = .a5
        let a5 = paper.geometry(verified: verified)
        try require(abs(a5.widthMM - 148) < 0.01 && abs(a5.heightMM - 210) < 0.01 && a5.originDotX == 5,
                    "Chosen size lost its dimensions or verified origin")
        let college = PaperGeometry(widthPoints: 612.283, heightPoints: 793.7, originDotX: 5, originDotY: 6)
        let trimmed = PaperSettings().geometry(verified: college)
        try require(trimmed.widthPoints == 612 && trimmed.heightPoints == 792 && trimmed.originDotX == 5,
                    "College Note 1 is not US Letter with its verified origin")
        try require(PaperSize.own(notebook: NotebookIdentity(section: 3, owner: 27, note: 617), verified: nil) == .letter
                    && PaperSize.own(notebook: NotebookIdentity(section: 3, owner: 27, note: 1), verified: college) == .letter
                    && PaperSize.own(notebook: NotebookIdentity(section: 3, owner: 27, note: 1), verified:
                        PaperGeometry(widthPoints: 300, heightPoints: 300, originDotX: 0, originDotY: 0)) == nil,
                    "Notebook's own size is not recognized")
        let earlier = try JSONDecoder().decode([PaperSize].self, from: Data(#"["college","a5"]"#.utf8))
        try require(earlier == [.letter, .a5], "An earlier saved size was lost")
        paper.size = .custom; paper.customWidthMM = -4
        try require(abs(paper.geometry(verified: nil).widthMM - 20) < 0.01, "Custom size not limited")

        let suite = "paper-check-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "neoLegacyCleanPage")
        let preferences = try NotebookLineStylePreferences(defaults: defaults)
        let book = NotebookIdentity(section: 3, owner: 27, note: 601)
        let other = NotebookIdentity(section: 3, owner: 27, note: 617)
        try require(preferences.paper(for: book).binding == .none, "Earlier Clean page choice lost")
        paper.turn = .topLeft
        preferences.setPaper(paper, for: book)
        try require(preferences.paper(for: book) == paper && preferences.paper(for: other).turn == .portrait,
                    "Paper settings are not kept per notebook")
    }

    static func paperGeometry() throws {
        let scale = 600.0 / 72 / 56
        let pocket = PaperGeometry(widthPoints: 308.975 - 36.8504 * 2,
                                   heightPoints: 493.227 - 36.8504 * 2,
                                   originDotX: 36.8504 * scale, originDotY: 36.8504 * scale)
        let college = PaperGeometry(widthPoints: 612.283, heightPoints: 793.7,
                                    originDotX: 36.8503 * scale, originDotY: 36.8503 * scale)
        try pocket.validate(); try college.validate()
        try require(abs(pocket.widthMM - 83) < 0.01 && abs(pocket.heightMM - 148) < 0.01 &&
                    abs(college.widthMM - 216) < 0.01 && abs(college.heightMM - 280) < 0.01,
                    "Paper crop geometry does not match the verified dimensions")
        let origin = college.location(dotX: college.originDotX, dotY: college.originDotY, zoom: 1)
        let mark = college.location(dotX: college.originDotX + 10, dotY: college.originDotY + 20, zoom: 1)
        let zoomed = college.location(dotX: college.originDotX + 10, dotY: college.originDotY + 20, zoom: 2)
        try require(abs(origin.x) < 0.000001 && abs(origin.y) < 0.000001 &&
                    abs(mark.x - 67.2) < 0.000001 && abs(mark.y - 134.4) < 0.000001 &&
                    abs(zoomed.x - mark.x * 2) < 0.000001 && abs(zoomed.y - mark.y * 2) < 0.000001,
                    "Full-paper positioning or zoom changed coordinate scale")
        let viewport = CGSize(width: 400, height: 600)
        let fit = college.fitZoom(in: viewport)
        try require(abs(college.widthPoints * fit - 400) < 0.000001 && college.heightPoints * fit <= 600,
                    "Fit page did not fit the complete paper")
        let invalid = PaperGeometry(widthPoints: 0, heightPoints: 100, originDotX: 0, originDotY: 0)
        do {
            try invalid.validate()
            throw NSError(domain: "Accepted invalid paper", code: 1)
        } catch is LegacyError {}
    }

    static func notebookGrouping() throws {
        let first = PageIdentity(section: 3, owner: 27, note: 601, page: 14)
        let second = PageIdentity(section: 3, owner: 27, note: 601, page: 15)
        let otherOwner = PageIdentity(section: 3, owner: 28, note: 601, page: 14)
        let college = PageIdentity(section: 3, owner: 27, note: 617, page: 6)
        try require(first.notebook == second.notebook && first.notebook != otherOwner.notebook,
                    "Notebook grouping lost owner or merged unrelated products")
        try require(first.notebook.title == "Pocket Note" && college.notebook.title == "College Note 1" &&
                    otherOwner.notebook.title == "Notebook 601", "Artwork mapping ignored section/owner identity")
        let suite = "name-check-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        college.notebook.rename("  Lecture Notes ", in: defaults)
        try require(college.notebook.title(in: defaults) == "Lecture Notes"
                    && first.notebook.title(in: defaults) == "Pocket Note", "Notebook name is not kept per notebook")
        college.notebook.rename(" ", in: defaults)
        try require(college.notebook.title(in: defaults) == "College Note 1", "A blank name did not restore the original")
        let groups = Dictionary(grouping: [second, college, first, otherOwner], by: \.notebook)
        try require(groups.count == 3 && groups[first.notebook]?.sorted().map(\.page) == [14, 15],
                    "Page tabs lost pages or numeric ordering")
    }

    static func rendering() throws {
        let oldWidth = 0.8 + Double(128) / 255 * 1.4
        try require(abs(InkRendering.width(thickness: 2.2, pressure: 128) - oldWidth) < 0.000001,
                    "Default thickness changed the existing pressure rule")
        try require(abs(InkRendering.width(thickness: 4.4, pressure: 128) - oldWidth * 2) < 0.000001 &&
                    abs(InkRendering.width(thickness: 4, pressure: 255) - 4) < 0.000001,
                    "Thickness does not scale consistently")
        let width = InkRendering.width(thickness: 4, pressure: 255)
        let origin = CGPoint(x: 0, y: 0)
        let parallel = InkRendering.calligraphyOutline(from: origin, to: CGPoint(x: 20, y: 20),
                                                       startWidth: width, endWidth: width)
        let perpendicular = InkRendering.calligraphyOutline(from: origin, to: CGPoint(x: 20, y: -20),
                                                            startWidth: width, endWidth: width)
        func span(_ outline: [CGPoint], normal: CGPoint) -> Double {
            let projections = outline.map { $0.x * normal.x + $0.y * normal.y }
            return projections.max()! - projections.min()!
        }
        let unit = 1 / sqrt(2.0)
        let thin = span(parallel, normal: CGPoint(x: unit, y: -unit))
        let thick = span(perpendicular, normal: CGPoint(x: unit, y: unit))
        try require(abs(thin - width * 0.12) < 0.000001 && abs(thick - width) < 0.000001,
                    "Chisel nib does not produce direction-dependent thin and thick lines")
        let dot = InkRendering.calligraphyOutline(from: origin, to: origin, startWidth: width, endWidth: width)
        try require(dot.count == 4 && abs(span(dot, normal: CGPoint(x: unit, y: unit)) - width) < 0.000001,
                    "Single-point or repeated-coordinate calligraphy footprint failed")
        let smallWidth = InkRendering.width(thickness: 4, pressure: 0)
        let tapered = InkRendering.calligraphyOutline(from: origin, to: CGPoint(x: 20, y: -20),
                                                      startWidth: smallWidth, endWidth: width)
        let startCrossSection = tapered.filter { abs($0.x - $0.y) < 1 }
        let endCrossSection = tapered.filter { abs(($0.x - $0.y) - 40) < 1 }
        try require(abs(span(startCrossSection, normal: CGPoint(x: unit, y: unit)) - smallWidth) < 0.000001 &&
                    abs(span(endCrossSection, normal: CGPoint(x: unit, y: unit)) - width) < 0.000001,
                    "Calligraphy endpoints do not follow the shared pressure thickness rule")
    }

    static func playback() throws {
        let identity = PageIdentity(section: 3, owner: 27, note: 601, page: 14)
        func stroke(_ start: UInt64, _ end: UInt64) -> InkStroke {
            InkStroke(startMilliseconds: start, endMilliseconds: end, color: 0, points: [
                InkPoint(x: 1, y: 2, fractionX: 0, fractionY: 0, pressure: 128,
                         deltaMilliseconds: 100, timestampMilliseconds: start + 100,
                         cumulativeTimestampMilliseconds: start + 100)
            ])
        }
        let page = InkPage(identity: identity, strokes: [
            stroke(1000, 2000), stroke(2200, 3200), stroke(13200, 14200), stroke(14700, 15700)
        ])
        let original = InkPlaybackTimeline(page: page)
        try require(original.durationSeconds == 14.7 && original.strokes[2].startSeconds == 12.2,
                    "Original playback changed")
        let capped = InkPlaybackTimeline(page: page, maximumGapMilliseconds: 500)
        try require(abs(capped.durationSeconds - 5.2) < 0.000001 &&
                    abs(capped.originalDurationSeconds - capped.durationSeconds - 9.5) < 0.000001,
                    "Long pause was not capped to 500ms")
        try require(capped.strokes[1].startSeconds == 1.2 && capped.strokes[2].startSeconds == 2.7 &&
                    capped.strokes[3].startSeconds == 4.2, "Short or threshold-equal gap changed")
        try require(abs(capped.strokes[2].timeSeconds(for: page.strokes[2].points[0]) - 2.8) < 0.000001 &&
                    abs(capped.strokes[2].endSeconds - capped.strokes[2].startSeconds - 1) < 0.000001,
                    "Within-stroke point timing or duration changed")
        try require(capped.strokes.map(\.stroke) == page.strokes, "Original records mutated")
        let noGaps = InkPlaybackTimeline(page: page, maximumGapMilliseconds: 0)
        try require(noGaps.durationSeconds == 4 && noGaps.strokes[3].startSeconds == 3, "Zero cap did not remove all gaps")
        let overlapping = InkPage(identity: identity, strokes: [
            stroke(1000, 5000), stroke(2000, 3000), stroke(5200, 6200)
        ])
        let overlap = InkPlaybackTimeline(page: overlapping, maximumGapMilliseconds: 500)
        try require(overlap.durationSeconds == 5.2 && overlap.strokes[2].startSeconds == 4.2,
                    "Overlapping strokes created a false pause")
        let empty = InkPlaybackTimeline(page: InkPage(identity: identity, strokes: []), maximumGapMilliseconds: 0)
        try require(empty.durationSeconds == 0 && empty.strokes.isEmpty, "Empty playback failed")
    }

    static func live() throws {
        var decoder = LiveInkDecoder()
        var down = Data(repeating: 0, count: 13)
        put(UInt64(1000), at: 0, in: &down)
        put(UInt32(0x010203), at: 9, in: &down)
        _ = try decoder.receive(command: 0x13, payload: down)
        var page = Data(repeating: 0, count: 12)
        put(UInt32(50331675), at: 0, in: &page)
        put(UInt32(601), at: 4, in: &page)
        put(UInt32(14), at: 8, in: &page)
        _ = try decoder.receive(command: 0x15, payload: page)
        _ = try decoder.receive(command: 0x11, payload: Data([7, 19, 0, 18, 0, 46, 33, 254]))
        try require(decoder.current?.strokes.first?.points.first?.pressure == 254 &&
                    decoder.current?.identity.page == 14, "Stroke not visible before pen-up")
        var up = Data(repeating: 0, count: 9)
        put(UInt64(1030), at: 0, in: &up); up[8] = 1
        let result = try decoder.receive(command: 0x13, payload: up)
        try require(decoder.current == nil, "Finished stroke still in progress")
        try require(result?.strokes.first?.points.first?.pressure == 254 &&
                    result?.strokes.first?.points.first?.timestampMilliseconds == 1007, "Live data changed")
        _ = try decoder.receive(command: 0x13, payload: down)
        _ = try decoder.receive(command: 0x15, payload: page)
        _ = try decoder.receive(command: 0x11, payload: Data([7, 19, 0, 18, 0, 46, 33, 254]))
        put(UInt64(10), at: 0, in: &up)
        let early = try decoder.receive(command: 0x13, payload: up)
        try require(early?.strokes.first?.endMilliseconds == 1007, "Live pen clock step rejected")
    }

    /// The same files can test any other implementation of the format (docs/archive-format.md).
    static func portableFixture() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../Fixtures").standardized
        let page = try PenFileDecoder.decode(Data(contentsOf: folder.appendingPathComponent("synthetic-page.pen")))
        let expected = try JSONDecoder().decode(
            InkPage.self, from: Data(contentsOf: folder.appendingPathComponent("synthetic-page.json")))
        try require(page == expected, "Fixture decoded differently")
    }

    static func penBackup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let page = PageIdentity(section: 3, owner: 27, note: 601, page: 14)
        let data = Data([1, 2, 3])
        let file = try PenBackup.write(data, page: page, root: root)
        try require(try Data(contentsOf: file) == data, "Backup bytes changed")
        try require(try PageIdentity.usbPath(file.path) == page, "Backup folder cannot be imported")
        let other = try PenBackup.write(Data([4]), page: page, root: root)
        try require(other != file && (try Data(contentsOf: file)) == data, "Earlier backup replaced")
    }

    static func automaticPIN() throws {
        func choose(_ saved: String?, retry: UInt8, tried: Bool = false) -> AutoPIN {
            AutoPIN.choose(savedPIN: saved, retry: retry, reset: 11, factoryTried: tried)
        }
        try require(choose(nil, retry: 0) == .factory, "Factory PIN not tried on a fresh counter")
        try require(choose(nil, retry: 1) == .ask, "Factory PIN spent a try on a used counter")
        try require(choose(nil, retry: 0, tried: true) == .ask, "Factory PIN tried twice")
        try require(choose("1234", retry: 2, tried: true) == .saved("1234"), "Saved PIN not preferred")
        try require(choose("1234", retry: 10) == .ask, "PIN sent on the last try")
    }

    static func pinStorage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("saved/pen-pins.json")
        let store = PenPINStore(file: file)
        try store.save("1234", for: "AA-BB")
        try store.save("5678", for: "aa-bb")
        try require(try PenPINStore(file: file).pin(for: "Aa-Bb") == "5678", "Saved PIN not reloaded")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        try require(mode == 0o600, "PIN file readable by others")
        let old = folder.appendingPathComponent("pen-pins.json")
        try Data(#"{"aa-bb":"1111","cc-dd":"2222"}"#.utf8).write(to: old)
        try require(try store.importPINs(from: old) == 1, "Wrong number of earlier PINs imported")
        try require(try store.pin(for: "aa-bb") == "5678", "Earlier file replaced a newer PIN")
        try require(try store.pin(for: "cc-dd") == "2222", "Earlier PIN not imported")
        try store.remove(for: "AA-BB")
        try require(try !store.hasPIN(for: "aa-bb"), "PIN not removed")
    }

    static func folderMigration() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        let old = root.appendingPathComponent("old"), new = root.appendingPathComponent("new")
        try manager.createDirectory(at: old.appendingPathComponent("Handwriting"), withIntermediateDirectories: true)
        try Data([1]).write(to: old.appendingPathComponent("Handwriting/page"))
        try Data([2]).write(to: old.appendingPathComponent("pen-pins.json"))
        try require(try AppFolders.copyOnce(from: old, to: new, excluding: ["pen-pins.json"]), "Nothing migrated")
        try require(try Data(contentsOf: new.appendingPathComponent("Handwriting/page")) == Data([1]), "Data changed")
        try require(!manager.fileExists(atPath: new.appendingPathComponent("pen-pins.json").path), "Plaintext PINs copied")
        try require(manager.fileExists(atPath: old.appendingPathComponent("pen-pins.json").path), "Source changed")
        try Data([3]).write(to: old.appendingPathComponent("Handwriting/page"))
        try require(try !AppFolders.copyOnce(from: old, to: new), "Migrated twice")
        try require(try Data(contentsOf: new.appendingPathComponent("Handwriting/page")) == Data([1]), "Newer data replaced")
    }

    static func paperCatalog() throws {
        let generic = PaperCatalog.generic
        try require(generic["3-27-601"]?.count == 64 && generic["3-27-617"]?.count == 200, "Wrong page counts")
        for definition in generic.values.flatMap({ $0 }) { try definition.geometry.validate() }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try require(try PaperCatalog.imported(from: folder) == nil, "Missing catalog reported as present")
        let entry = #"{"page":1,"geometry":{"widthPoints":10,"heightPoints":20,"originDotX":0,"originDotY":0},"backgroundFileName":"../x.jpg"}"#
        try Data(#"{"3-27-601":[\#(entry)]}"#.utf8).write(to: folder.appendingPathComponent("catalog.json"))
        do {
            _ = try PaperCatalog.imported(from: folder)
            try require(false, "Unsafe background path accepted")
        } catch is LegacyError {}
    }

    static func backup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let identity = PageIdentity(section: 3, owner: 27, note: 601, page: 1)
        func page(_ time: UInt64) -> InkPage {
            InkPage(identity: identity, strokes: [InkStroke(
                startMilliseconds: time, endMilliseconds: time + 10, color: 0xFF000000,
                points: [InkPoint(x: 1, y: 1, fractionX: 0, fractionY: 0, pressure: 100, deltaMilliseconds: 0,
                                  timestampMilliseconds: time, cumulativeTimestampMilliseconds: time)])])
        }
        let source = try InkArchive(root: folder.appendingPathComponent("source"))
        try source.importLive(page(1000), packets: Data([1]))
        try source.saveDeletions(["a"], for: identity)
        try source.saveStyles(PageInkStyle(page: InkStyle(thickness: 3)), for: identity)
        let file = folder.appendingPathComponent("backup.zip")
        let book = NotebookBackup.Book(identity.notebook, style: InkStyle(thickness: 4))
        try NotebookBackup.save(archive: source.root, books: [book], to: file)
        // Saving over an earlier backup replaces it.
        try NotebookBackup.save(archive: source.root, books: [book], to: file)

        let opened = try NotebookBackup.Opened(file)
        try require(opened.books == [book], "Book style lost")
        let empty = try InkArchive(root: folder.appendingPathComponent("empty"))
        try require(try opened.conflicts(with: empty.root).isEmpty, "Conflict with nothing")
        try opened.restore(into: empty, replacingEdits: false)
        try require(try empty.pages() == source.pages(), "Pages not restored")
        try require(try empty.deletions(for: identity) == ["a"], "Deletions not restored")
        try require(try empty.styles(for: identity) == source.styles(for: identity), "Styles not restored")
        try require(FileManager.default.fileExists(
            atPath: empty.root.appendingPathComponent("live/\(InkArchive.digest(Data([1]))).bin").path),
            "Original bytes not restored")

        let used = try InkArchive(root: folder.appendingPathComponent("used"))
        try used.importLive(page(2000), packets: Data([2]))
        try used.saveDeletions(["b"], for: identity)
        try require(try opened.conflicts(with: used.root) == ["deleted/\(identity.key).json"], "Wrong conflicts")
        try opened.restore(into: used, replacingEdits: false)
        try require(try used.pages()[0].strokes.count == 2, "Writing was not merged")
        try require(try used.deletions(for: identity) == ["b"], "Kept edits were replaced")
        try opened.restore(into: used, replacingEdits: true)
        try require(try used.deletions(for: identity) == ["a"], "Edits not replaced")

        let other = folder.appendingPathComponent("other.zip")
        try Data("no".utf8).write(to: other)
        do {
            _ = try NotebookBackup.Opened(other)
            try require(false, "Opened a file that is not a backup")
        } catch is LegacyError {}
    }

    static func archiveVersion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try InkArchive(root: root)
        let file = root.appendingPathComponent("format.json")
        try require(String(decoding: try Data(contentsOf: file), as: UTF8.self)
                        .contains("\"version\":1"), "Archive version not recorded")
        _ = try InkArchive(root: root)
        try Data(#"{"format":"smartpen-ink-studio-archive","version":2}"#.utf8).write(to: file)
        do {
            _ = try InkArchive(root: root)
            try require(false, "Newer archive opened")
        } catch is LegacyError {}
    }
}
