import CoreGraphics
import Foundation
import Vision

/// One recognised word, boxed in Ncode dot units so it is independent of zoom.
public struct RecognizedWord: Codable, Equatable, Sendable {
    public var line: Int
    public let recognized: String
    /// The user's replacement; an empty string hides a false detection.
    public var correction: String?
    public let minX: Double
    public let minY: Double
    public let maxX: Double
    public let maxY: Double

    public var text: String { correction ?? recognized }
    public var box: CGRect { CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY) }

    public init(line: Int, recognized: String, correction: String? = nil, box: CGRect) {
        self.line = line
        self.recognized = recognized
        self.correction = correction
        (minX, minY, maxX, maxY) = (box.minX, box.minY, box.maxX, box.maxY)
    }
}

/// Recognised text for a page, stored beside the archive; the ink is never altered.
public struct PageText: Codable, Equatable, Sendable {
    public let strokeCount: Int
    public let pointCount: Int
    /// In reading order; words sharing `line` are consecutive.
    public var words: [RecognizedWord]

    public init(page: InkPage, words: [RecognizedWord]) {
        strokeCount = page.strokes.count
        pointCount = page.strokes.reduce(0) { $0 + $1.points.count }
        self.words = words
    }

    public func isCurrent(for page: InkPage) -> Bool {
        strokeCount == page.strokes.count && pointCount == page.strokes.reduce(0) { $0 + $1.points.count }
    }

    public func string(for indices: Set<Int>) -> String {
        var lines: [(line: Int, words: [String])] = []
        for index in indices.sorted() where words.indices.contains(index) && !words[index].text.isEmpty {
            let word = words[index]
            if lines.last?.line == word.line { lines[lines.count - 1].words.append(word.text) }
            else { lines.append((word.line, [word.text])) }
        }
        return lines.map { $0.words.joined(separator: " ") }.joined(separator: "\n")
    }

    /// Carries corrections from an earlier recognition into this one without ever dropping them.
    public func keepingCorrections(from previous: PageText) -> PageText {
        var merged = words
        for old in previous.words where old.correction != nil {
            func shared(_ word: RecognizedWord) -> Double {
                let overlap = word.box.intersection(old.box)
                guard !overlap.isNull else { return 0 }
                return overlap.width * overlap.height
                    / max(0.0001, min(word.box.width * word.box.height, old.box.width * old.box.height))
            }
            let covered = merged.indices.filter { merged[$0].correction == nil && shared(merged[$0]) > 0.5 }
            let position = covered.first
                ?? merged.firstIndex { $0.minY > old.maxY } ?? merged.endIndex
            var kept = old
            // A replaced word's line keeps the correction in place; otherwise it gets a line of its own.
            kept.line = covered.first.map { merged[$0].line } ?? (merged.map(\.line).max() ?? -1) + 1
            for index in covered.reversed() { merged.remove(at: index) }
            merged.insert(kept, at: position)
        }
        var result = self
        result.words = merged
        return result
    }

    /// Applies a new reading to this saved one. With an `area`, words outside it are left as they are.
    public func merging(_ fresh: PageText, area: CGRect?) -> PageText {
        guard let area else { return fresh.keepingCorrections(from: self) }
        func inside(_ word: RecognizedWord) -> Bool { area.contains(CGPoint(x: word.box.midX, y: word.box.midY)) }
        var replaced = self
        replaced.words = words.filter(inside)
        var lines: [[RecognizedWord]] = []
        for list in [words.filter { !inside($0) }, fresh.keepingCorrections(from: replaced).words] {
            var previous: Int?
            for word in list {
                if word.line == previous { lines[lines.count - 1].append(word) } else { lines.append([word]) }
                previous = word.line
            }
        }
        func middle(_ line: [RecognizedWord]) -> Double { line.map { Double($0.box.midY) }.reduce(0, +) / Double(line.count) }
        var ordered: [[RecognizedWord]] = []
        for line in lines.sorted(by: { middle($0) < middle($1) }) {
            // Parts of one written line are rejoined from left to right.
            if let last = ordered.last,
               middle(line) - middle(last) < Double((last + line).map(\.box.height).min() ?? 0) / 2 {
                ordered[ordered.count - 1] = (last + line).sorted { $0.minX < $1.minX }
            } else {
                ordered.append(line)
            }
        }
        var result = self
        result.words = ordered.enumerated().flatMap { number, line in
            line.map { word in
                var word = word
                word.line = number
                return word
            }
        }
        return result
    }
}

public enum InkTextRecognizer {
    /// Strokes with at least half their points inside `area`, or all of them without one.
    public static func strokes(of page: InkPage, in area: CGRect?) -> [InkStroke] {
        guard let area else { return page.strokes }
        return page.strokes.filter { stroke in
            stroke.points.filter { area.contains(CGPoint(x: $0.coordinateX, y: $0.coordinateY)) }.count * 2
                >= max(1, stroke.points.count)
        }
    }

    /// Draws only the ink on white and runs Apple's on-device text recognition.
    public static func recognize(_ page: InkPage, area: CGRect? = nil) throws -> PageText {
        let strokes = strokes(of: page, in: area)
        let points = strokes.flatMap(\.points)
        guard let minX = points.map(\.coordinateX).min(), let maxX = points.map(\.coordinateX).max(),
              let minY = points.map(\.coordinateY).min(), let maxY = points.map(\.coordinateY).max() else {
            return PageText(page: page, words: [])
        }
        let margin = 40.0
        let scale = min(20, 4000 / max(1, maxX - minX, maxY - minY))
        let width = Int((maxX - minX) * scale + margin * 2)
        let height = Int((maxY - minY) * scale + margin * 2)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw LegacyError.invalidData("Could not create the text recognition image")
        }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.setLineWidth(scale / 4)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            let path = stroke.points.map {
                CGPoint(x: ($0.coordinateX - minX) * scale + margin,
                        y: Double(height) - (($0.coordinateY - minY) * scale + margin))
            }
            guard let first = path.first else { continue }
            context.move(to: first)
            for point in path { context.addLine(to: point) }
            context.strokePath()
        }
        guard let image = context.makeImage() else {
            throw LegacyError.invalidData("Could not create the text recognition image")
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: image).perform([request])

        var words: [RecognizedWord] = []
        for (line, observation) in (request.results ?? []).enumerated() {
            guard let best = observation.topCandidates(1).first else { continue }
            let string = best.string
            for part in string.split(whereSeparator: \.isWhitespace) {
                guard let normalized = try best.boundingBox(for: part.startIndex..<part.endIndex)?.boundingBox else {
                    continue
                }
                // Vision boxes are normalised with a bottom-left origin.
                let box = CGRect(x: (normalized.minX * Double(width) - margin) / scale + minX,
                                 y: ((1 - normalized.maxY) * Double(height) - margin) / scale + minY,
                                 width: normalized.width * Double(width) / scale,
                                 height: normalized.height * Double(height) / scale)
                words.append(RecognizedWord(line: line, recognized: String(part), box: box))
            }
        }
        return PageText(page: page, words: words)
    }
}

extension InkArchive {
    private func textURL(_ identity: PageIdentity) -> URL {
        root.appendingPathComponent("text/\(identity.key).json")
    }

    public func text(for identity: PageIdentity) throws -> PageText? {
        let url = textURL(identity)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(PageText.self, from: Data(contentsOf: url))
    }

    public func saveText(_ text: PageText, for identity: PageIdentity) throws {
        let url = textURL(identity)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(text).write(to: url, options: .atomic)
    }
}
