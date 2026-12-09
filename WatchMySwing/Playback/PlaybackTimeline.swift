// The shared timeline for one or two clips: where each clip is at any moment, and where the next frame is.
// Times are in clip 1's timeline ("master time"). Steps follow the slower clip's frames, so mixed frame rates stay in step.

struct PlaybackTimeline: Sendable, Equatable {
    struct Clip: Sendable, Equatable {
        let duration: Double
        let frameRate: Double
        /// Seconds to add to master time to get this clip's own time.
        let offset: Double
    }

    let clips: [Clip]
    /// The stretch of master time where every clip has picture.
    let range: ClosedRange<Double>
    private let slowest: Int

    /// Nil when the clips don't overlap at all once lined up.
    init?(clips: [Clip]) {
        guard !clips.isEmpty, clips.allSatisfy({ $0.duration > 0 && $0.frameRate > 0 }) else { return nil }
        let lower = clips.map { -$0.offset }.reduce(-Double.infinity, max)
        let upper = clips.map { $0.duration - $0.offset }.reduce(Double.infinity, min)
        guard lower < upper else { return nil }
        self.clips = clips
        range = lower...upper
        slowest = clips.indices.min { clips[$0].frameRate < clips[$1].frameRate } ?? 0
    }

    var frameDuration: Double { 1 / clips[slowest].frameRate }

    func clipTime(_ index: Int, at master: Double) -> Double { master + clips[index].offset }

    func masterTime(_ index: Int, clipTime: Double) -> Double { clipTime - clips[index].offset }

    func clamped(_ master: Double) -> Double { min(max(master, range.lowerBound), range.upperBound) }

    /// Moves by whole frames of the slower clip. From between two frames, one step lands on the next frame that way.
    func step(from master: Double, frames: Int) -> Double {
        let clip = clips[slowest]
        let position = (master + clip.offset) * clip.frameRate
        let nearlyZero = 1e-6
        let base = frames >= 0 ? (position + nearlyZero).rounded(.down) : (position - nearlyZero).rounded(.up)
        return clamped((base + Double(frames)) / clip.frameRate - clip.offset)
    }
}
