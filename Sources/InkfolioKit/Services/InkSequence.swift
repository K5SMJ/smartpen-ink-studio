import Foundation

/// How one page is cut up for playback and export. It only refers to the handwriting by time,
/// so nothing here changes the notebook.
public struct InkSequence: Codable, Equatable, Sendable {
    /// Writing from `start` until the next part's start.
    public struct Part: Codable, Equatable, Sendable {
        public var start: UInt64
        public var name: String
        public var included: Bool

        public init(start: UInt64, name: String = "", included: Bool = true) {
            self.start = start
            self.name = name
            self.included = included
        }
    }

    /// A part as it applies to a page: its number, settings and strokes.
    public struct Segment: Equatable, Sendable {
        public let part: Int
        public let start: UInt64
        public let name: String
        public let included: Bool
        public let strokes: [InkStroke]
        public var title: String { name.isEmpty ? "Segment \(part + 1)" : name }
    }

    /// In time order; the first starts at zero.
    public private(set) var parts: [Part] = [Part(start: 0)]
    /// Strokes starting before the in point or after the out point are trimmed.
    public var inPoint: UInt64?
    public var outPoint: UInt64?
    public var output = InkExportSettings()

    public init() {}

    private func part(at time: UInt64) -> Int { parts.lastIndex { $0.start <= time } ?? 0 }

    public func trims(_ stroke: InkStroke) -> Bool {
        stroke.startMilliseconds < (inPoint ?? 0) || stroke.startMilliseconds > (outPoint ?? .max)
    }

    public func includes(_ stroke: InkStroke) -> Bool {
        !trims(stroke) && parts[part(at: stroke.startMilliseconds)].included
    }

    /// The parts that hold ink on this page.
    public func segments(of page: InkPage) -> [Segment] {
        let grouped = Dictionary(grouping: page.strokes) { part(at: $0.startMilliseconds) }
        return grouped.keys.sorted().map { index in
            Segment(part: index, start: parts[index].start, name: parts[index].name,
                    included: parts[index].included,
                    strokes: grouped[index]!.sorted { $0.startMilliseconds < $1.startMilliseconds })
        }
    }

    /// Starts a new part at `time`; both halves keep the inclusion of the one split.
    public mutating func split(at time: UInt64) {
        let index = part(at: time)
        guard parts[index].start != time else { return }
        parts.insert(Part(start: time, included: parts[index].included), at: index + 1)
    }

    /// Joins the parts from the first to the last given into the first.
    public mutating func merge(_ indices: ClosedRange<Int>) {
        guard indices.lowerBound >= 0, indices.upperBound < parts.count, indices.count > 1 else { return }
        parts.removeSubrange(indices.lowerBound + 1...indices.upperBound)
    }

    /// Replaces the cuts with one at every pause longer than `pause`. Names and exclusions are reset.
    public mutating func segment(_ page: InkPage, pauseMilliseconds pause: UInt64) {
        let bursts = InkBursts.split(page.strokes, pauseMilliseconds: pause)
        parts = [Part(start: 0)] + bursts.dropFirst().compactMap { $0.first.map { Part(start: $0.startMilliseconds) } }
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
