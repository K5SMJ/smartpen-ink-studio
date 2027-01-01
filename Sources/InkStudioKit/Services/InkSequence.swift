import Foundation

/// How one page is cut up for playback and export. It only refers to the handwriting by time,
/// so nothing here changes the notebook.
public struct InkSequence: Codable, Equatable, Sendable {
    /// Writing from `start` until the next part's start.
    public struct Part: Codable, Equatable, Sendable {
        public var start: UInt64
        public var name: String
        public var included: Bool
        /// Strokes of this part starting before `inPoint` or after `outPoint` are trimmed.
        public var inPoint: UInt64?
        public var outPoint: UInt64?

        public init(start: UInt64, name: String = "", included: Bool = true,
                    inPoint: UInt64? = nil, outPoint: UInt64? = nil) {
            self.start = start
            self.name = name
            self.included = included
            self.inPoint = inPoint
            self.outPoint = outPoint
        }
    }

    /// A part as it applies to a page: its number, settings and strokes.
    public struct Segment: Equatable, Sendable {
        public let part: Int
        /// Its place among the segments that hold ink, counting from one.
        public let number: Int
        public let start: UInt64
        public let name: String
        public let included: Bool
        public let inPoint: UInt64?
        public let outPoint: UInt64?
        public let strokes: [InkStroke]
        public var trimmed: Bool { inPoint != nil || outPoint != nil }
        /// The first and last strokes left after trimming.
        public var kept: [InkStroke] {
            strokes.filter {
                $0.startMilliseconds >= (inPoint ?? 0) && $0.startMilliseconds <= (outPoint ?? .max)
            }
        }
        public var title: String { name.isEmpty ? "Segment \(number)" : name }
    }

    /// In time order; the first starts at zero.
    public private(set) var parts: [Part] = [Part(start: 0)]
    public var output = InkExportSettings()

    public init() {}

    private func part(at time: UInt64) -> Int { parts.lastIndex { $0.start <= time } ?? 0 }

    public func trims(_ stroke: InkStroke) -> Bool {
        let part = parts[part(at: stroke.startMilliseconds)]
        return stroke.startMilliseconds < (part.inPoint ?? 0) || stroke.startMilliseconds > (part.outPoint ?? .max)
    }

    public func includes(_ stroke: InkStroke) -> Bool {
        !trims(stroke) && parts[part(at: stroke.startMilliseconds)].included
    }

    /// The parts that hold ink on this page.
    public func segments(of page: InkPage) -> [Segment] {
        let grouped = Dictionary(grouping: page.strokes) { part(at: $0.startMilliseconds) }
        return grouped.keys.sorted().enumerated().map { number, index in
            Segment(part: index, number: number + 1, start: parts[index].start, name: parts[index].name,
                    included: parts[index].included, inPoint: parts[index].inPoint,
                    outPoint: parts[index].outPoint,
                    strokes: grouped[index]!.sorted { $0.startMilliseconds < $1.startMilliseconds })
        }
    }

    /// Starts a new part at `time`; both halves keep the inclusion of the one split.
    public mutating func split(at time: UInt64) {
        let index = part(at: time)
        guard parts[index].start != time else { return }
        let whole = parts[index]
        parts.insert(Part(start: time, included: whole.included,
                          inPoint: whole.inPoint.flatMap { $0 > time ? $0 : nil }, outPoint: whole.outPoint),
                     at: index + 1)
        if let out = whole.outPoint, out >= time { parts[index].outPoint = nil }
    }

    /// Joins the parts from the first to the last given into the first.
    public mutating func merge(_ indices: ClosedRange<Int>) {
        guard indices.lowerBound >= 0, indices.upperBound < parts.count, indices.count > 1 else { return }
        parts[indices.lowerBound].outPoint = parts[indices.upperBound].outPoint
        parts.removeSubrange(indices.lowerBound + 1...indices.upperBound)
    }

    /// Sets a segment's in or out point; `nil` removes it. Keeps the in point at or before the out point.
    public mutating func trim(part index: Int, inPoint: UInt64?) {
        guard parts.indices.contains(index) else { return }
        parts[index].inPoint = inPoint
        if let inPoint, let out = parts[index].outPoint, out < inPoint { parts[index].outPoint = inPoint }
    }

    public mutating func trim(part index: Int, outPoint: UInt64?) {
        guard parts.indices.contains(index) else { return }
        parts[index].outPoint = outPoint
        if let outPoint, let start = parts[index].inPoint, start > outPoint { parts[index].inPoint = outPoint }
    }

    /// Moves an end of a segment to the stroke boundary nearest `seconds` on the timeline.
    public mutating func trim(_ segment: Segment, on timeline: InkPlaybackTimeline, inEnd: Bool,
                              near seconds: Double) {
        let times = Dictionary(timeline.strokes.map {
            ($0.stroke.contentKey, inEnd ? $0.startSeconds : $0.endSeconds)
        }, uniquingKeysWith: min)
        func distance(_ stroke: InkStroke) -> Double { abs((times[stroke.contentKey] ?? 0) - seconds) }
        guard let nearest = segment.strokes.min(by: { distance($0) < distance($1) }) else { return }
        // The outermost stroke means nothing is trimmed at that end.
        let outermost = inEnd ? segment.strokes.first : segment.strokes.last
        let point = nearest.startMilliseconds == outermost?.startMilliseconds ? nil : nearest.startMilliseconds
        if inEnd { trim(part: segment.part, inPoint: point) } else { trim(part: segment.part, outPoint: point) }
    }

    /// Makes one segment of the writing from the first to the last of `strokes`, without a name or trim.
    /// The writing before and after keeps its own settings.
    public mutating func isolate(_ strokes: [InkStroke], in page: InkPage) {
        let times = strokes.map(\.startMilliseconds)
        guard let first = times.min(), let last = times.max() else { return }
        let next = page.strokes.map(\.startMilliseconds).filter { $0 > last }.min()
        if let next { split(at: next) }
        parts.removeAll { $0.start > first && $0.start < (next ?? .max) }
        // With no earlier writing there is nothing to cut off.
        if page.strokes.contains(where: { $0.startMilliseconds < first }) { split(at: first) }
        let index = part(at: first)
        parts[index].name = ""
        parts[index].included = true
        parts[index].inPoint = nil
        parts[index].outPoint = nil
    }

    /// Removes a segment; its writing joins the segment before it, or after it for the first.
    public mutating func remove(part index: Int, of page: InkPage) {
        let others = segments(of: page).map(\.part)
        if let previous = others.last(where: { $0 < index }) {
            merge(previous...index)
        } else if let next = others.first(where: { $0 > index }) {
            var joined = parts[next]
            joined.start = 0
            parts.replaceSubrange(0...next, with: [joined])
        } else {
            parts = [Part(start: 0)]
        }
    }

    public mutating func set(part index: Int, name: String? = nil, included: Bool? = nil) {
        guard parts.indices.contains(index) else { return }
        if let name { parts[index].name = name }
        if let included { parts[index].included = included }
    }

    /// The page as it will be exported.
    public func apply(to page: InkPage) -> InkPage {
        InkPage(identity: page.identity, strokes: page.strokes.filter(includes))
    }
}

extension InkArchive {
    private func sequenceURL(_ identity: PageIdentity) -> URL {
        root.appendingPathComponent("sequences/\(identity.key).json")
    }

    public func sequence(for identity: PageIdentity) throws -> InkSequence {
        let url = sequenceURL(identity)
        guard FileManager.default.fileExists(atPath: url.path) else { return InkSequence() }
        let sequence = try JSONDecoder().decode(InkSequence.self, from: Data(contentsOf: url))
        guard !sequence.parts.isEmpty else { throw LegacyError.invalidData("Sequence without segments") }
        return sequence
    }

    public func saveSequence(_ sequence: InkSequence, for identity: PageIdentity) throws {
        let url = sequenceURL(identity)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(sequence).write(to: url, options: .atomic)
    }
}
