/// Multi-level undo for changes that are recorded as values to put back.
public struct EditHistory<Edit> {
    private struct Step {
        var before: [Edit]
        var after: [Edit]
        let group: String?
    }

    private var done: [Step] = []
    private var undone: [Step] = []
    public static var limit: Int { 50 }

    public init() {}

    public var canUndo: Bool { !done.isEmpty }
    public var canRedo: Bool { !undone.isEmpty }
    /// The group of the latest change, if it had one.
    public var lastGroup: String? { done.last?.group }

    /// Changes sharing a `group` with the previous one, such as one slider drag, undo together.
    public mutating func record(before: [Edit], after: [Edit], group: String? = nil) {
        undone = []
        if let group, done.last?.group == group {
            done[done.count - 1].after = after
            return
        }
        done.append(Step(before: before, after: after, group: group))
        if done.count > Self.limit { done.removeFirst() }
    }

    /// The values to put back, or nil when there is nothing to undo.
    public mutating func undo() -> [Edit]? {
        guard let step = done.popLast() else { return nil }
        undone.append(step)
        return step.before
    }

    public mutating func redo() -> [Edit]? {
        guard let step = undone.popLast() else { return nil }
        // Ungrouped, so a later change never merges into a redone step.
        done.append(Step(before: step.before, after: step.after, group: nil))
        return step.after
    }
}
