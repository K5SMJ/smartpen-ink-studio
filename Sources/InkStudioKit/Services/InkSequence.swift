import Foundation

/// How one page is cut up for playback and export. It only refers to the handwriting by time,
/// so nothing here changes the notebook.
public struct InkSequence: Codable, Equatable, Sendable {
    /// Writing from `start` until the next part's start: a segment, or writing assigned to none.
    public struct Part: Codable, Equatable, Sendable {
        public var start: UInt64
        public var name: String
        public var included: Bool
        public var assigned: Bool

        public init(start: UInt64, name: String = "", included: Bool = true, assigned: Bool = true) {
            self.start = start
            self.name = name
            self.included = included
            self.assigned = assigned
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
        public let strokes: [InkStroke]
        public var title: String { name.isEmpty ? "Sequence \(number)" : name }
    }

    /// In time order; the first starts at zero.
    public private(set) var parts: [Part] = [Part(start: 0)]
    public var output = InkExportSettings()

    public init() {}

    private enum CodingKeys: String, CodingKey { case parts, output }

    /// Also reads the in and out points of earlier builds, turning what they trimmed into unassigned parts.
    public init(from decoder: Decoder) throws {
        struct Stored: Decodable {
            let start: UInt64
            let name: String
            let included: Bool
            let assigned: Bool?
            let inPoint: UInt64?
            let outPoint: UInt64?
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        output = try values.decode(InkExportSettings.self, forKey: .output)
        let stored = try values.decode([Stored].self, forKey: .parts)
        parts = stored.enumerated().flatMap { index, old -> [Part] in
            let next = index + 1 < stored.count ? stored[index + 1].start : .max
            let begin = max(old.start, old.inPoint ?? 0)
            var part = Part(start: begin, name: old.name, included: old.included, assigned: old.assigned ?? true)
            // An out point before the segment was left behind by a split; none of that writing was kept.
            guard begin < next, old.outPoint.map({ $0 >= begin }) ?? true else {
                part.start = old.start
                part.assigned = false
                return [part]
            }
            var result = [part]
            if begin > old.start { result.insert(Part(start: old.start, assigned: false), at: 0) }
            if let out = old.outPoint, out < next - 1 { result.append(Part(start: out + 1, assigned: false)) }
            return result
        }
    }

    private func part(at time: UInt64) -> Int { parts.lastIndex { $0.start <= time } ?? 0 }

    public func includes(_ stroke: InkStroke) -> Bool {
        let part = parts[part(at: stroke.startMilliseconds)]
        return part.assigned && part.included
    }

    /// The segments that hold ink on this page.
    public func segments(of page: InkPage) -> [Segment] {
        let grouped = Dictionary(grouping: page.strokes) { part(at: $0.startMilliseconds) }
        return grouped.keys.sorted().filter { parts[$0].assigned }.enumerated().map { number, index in
            Segment(part: index, number: number + 1, start: parts[index].start, name: parts[index].name,
                    included: parts[index].included,
                    strokes: grouped[index]!.sorted { $0.startMilliseconds < $1.startMilliseconds })
        }
    }

    private mutating func split(at time: UInt64) {
        let index = part(at: time)
        guard parts[index].start != time else { return }
        var tail = parts[index]
        tail.start = time
        parts.insert(tail, at: index + 1)
    }

    /// Gives `segment` the writing from its start to `last`. Another segment keeps what lies outside;
    /// what is left over after it in the same part becomes unassigned.
    private mutating func claim(_ segment: Part, through last: UInt64, of page: InkPage) {
        let first = segment.start
        let earlier = page.strokes.contains { $0.startMilliseconds < first }
        if let next = page.strokes.map(\.startMilliseconds).filter({ $0 > last }).min() {
            let leftOver = part(at: first) == part(at: next)
            split(at: next)
            if leftOver { parts[part(at: next)].assigned = false }
            if earlier { split(at: first) }
            parts.removeAll { $0.start > first && $0.start < next }
        } else {
            if earlier { split(at: first) }
            parts.removeAll { $0.start > first }
        }
        let index = part(at: first)
        var claimed = segment
        // With no earlier writing there is nothing to cut off.
        claimed.start = parts[index].start
        parts[index] = claimed
    }

    /// Makes one segment of the writing from the first to the last of `strokes`. Segments already made
    /// keep their other writing.
    public mutating func isolate(_ strokes: [InkStroke], in page: InkPage) {
        let times = strokes.map(\.startMilliseconds)
        guard let first = times.min(), let last = times.max() else { return }
        // A page not yet cut up counts as one segment only until the first is made.
        if parts == [Part(start: 0)] { parts[0].assigned = false }
        claim(Part(start: first), through: last, of: page)
    }

    /// Moves a segment's in or out bracket to the stroke nearest `time`, taking in writing or leaving it
    /// unassigned. A neighbor keeps at least one stroke; moving past the other bracket takes it along.
    public mutating func move(_ segment: Segment, inEnd: Bool, to time: UInt64, of page: InkPage) {
        let all = segments(of: page)
        guard let position = all.firstIndex(where: { $0.part == segment.part }),
              let first = segment.strokes.first?.startMilliseconds,
              let last = segment.strokes.last?.startMilliseconds else { return }
        let floor = position > 0 ? all[position - 1].strokes.first?.startMilliseconds : nil
        let ceiling = position + 1 < all.count ? all[position + 1].strokes.last?.startMilliseconds : nil
        let allowed = page.strokes.map(\.startMilliseconds).filter { stroke in
            floor.map { stroke > $0 } ?? true && ceiling.map { stroke < $0 } ?? true
        }
        func distance(_ stroke: UInt64) -> UInt64 { stroke > time ? stroke - time : time - stroke }
        guard let target = allowed.min(by: { distance($0) < distance($1) }) else { return }
        var moved = parts[segment.part]
        moved.start = inEnd ? target : min(first, target)
        parts[segment.part].assigned = false
        claim(moved, through: inEnd ? max(last, target) : target, of: page)
    }

    /// Moves a bracket to the stroke boundary nearest `seconds` on the timeline.
    public mutating func trim(_ segment: Segment, on timeline: InkPlaybackTimeline, inEnd: Bool,
                              near seconds: Double, of page: InkPage) {
        func distance(_ entry: InkPlaybackStroke) -> Double {
            abs((inEnd ? entry.startSeconds : entry.endSeconds) - seconds)
        }
        guard let nearest = timeline.strokes.min(by: { distance($0) < distance($1) }) else { return }
        move(segment, inEnd: inEnd, to: nearest.stroke.startMilliseconds, of: page)
    }

    /// The writing a segment can take in: its own and the unassigned writing beside it.
    private func room(around segment: Segment, of page: InkPage) -> [UInt64] {
        let all = segments(of: page)
        guard let position = all.firstIndex(where: { $0.part == segment.part }) else { return [] }
        let floor = position > 0 ? all[position - 1].strokes.last?.startMilliseconds : nil
        let ceiling = position + 1 < all.count ? all[position + 1].strokes.first?.startMilliseconds : nil
        return page.strokes.map(\.startMilliseconds).filter { stroke in
            floor.map { stroke > $0 } ?? true && ceiling.map { stroke < $0 } ?? true
        }.sorted()
    }

    public func canExtend(_ segment: Segment, of page: InkPage) -> Bool {
        room(around: segment, of: page).count > segment.strokes.count
    }

    /// Takes in all the unassigned writing beside a segment.
    public mutating func extend(_ segment: Segment, of page: InkPage) {
        let times = room(around: segment, of: page)
        guard let first = times.first, let last = times.last else { return }
        var extended = parts[segment.part]
        extended.start = first
        claim(extended, through: last, of: page)
    }

    /// Removes a segment, leaving its writing unassigned; removing the only one starts the page afresh.
    public mutating func remove(part index: Int, of page: InkPage) {
        guard parts.indices.contains(index) else { return }
        parts[index] = Part(start: parts[index].start, assigned: false)
        if segments(of: page).isEmpty { parts = [Part(start: 0)] }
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
