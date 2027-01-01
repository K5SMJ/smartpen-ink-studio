/// Writing grouped by time: a new burst starts after the pen rests for longer than `pause`.
public enum InkBursts {
    public static func split(_ strokes: [InkStroke], pauseMilliseconds pause: UInt64) -> [[InkStroke]] {
        var bursts: [[InkStroke]] = []
        var end: UInt64 = 0
        for stroke in strokes.sorted(by: { $0.startMilliseconds < $1.startMilliseconds }) {
            if bursts.isEmpty || (stroke.startMilliseconds > end && stroke.startMilliseconds - end > pause) {
                bursts.append([stroke])
            } else {
                bursts[bursts.count - 1].append(stroke)
            }
            end = max(end, stroke.endMilliseconds)
        }
        return bursts
    }
}
