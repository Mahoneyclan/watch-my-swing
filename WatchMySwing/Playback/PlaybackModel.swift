// Plays one or two clips in step: both players start on the same clock tick, and every pause or step
// re-seeks both to exactly matching frames, so any drift during playback never builds up.
import AVFoundation
import Observation

@MainActor
@Observable
final class PlaybackModel {
    enum Speed: Double, CaseIterable, Identifiable {
        case full = 1
        case quarter = 0.25
        case eighth = 0.125

        var id: Double { rawValue }
        var label: String {
            switch self {
            case .full: "1×"
            case .quarter: "¼×"
            case .eighth: "⅛×"
            }
        }
    }

    let swing: LoadedSwing
    let players: [AVPlayer]
    private(set) var timeline: PlaybackTimeline
    private(set) var currentTime: Double
    private(set) var isPlaying = false
    private(set) var nudgeFrames = 0
    /// How to frame the golfer in each view; nil shows the whole picture. Two angles only: they're framed
    /// alike so the golfer is the same size in both.
    private(set) var framings: [GolferFraming?]
    var speed: Speed = .quarter {
        didSet { if isPlaying { pause(); play() } }
    }

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var framingTask: Task<Void, Never>?

    init(swing: LoadedSwing) {
        self.swing = swing
        timeline = swing.timeline
        currentTime = swing.timeline.range.lowerBound
        players = swing.clips.map { clip in
            let player = AVPlayer(url: clip.url)
            player.isMuted = true
            // Needed to start both players at an exact clock time.
            player.automaticallyWaitsToMinimizeStalling = false
            return player
        }
        framings = swing.clips.map { _ in nil }
        seekPlayers(to: currentTime)
        addTimeObserver()
        if swing.clips.count == 2 { readFramings() }
    }

    /// Shows the videos straight away; the framing follows once body tracking has read each clip.
    private func readFramings() {
        let urls = swing.clips.map(\.url)
        framingTask = Task { [weak self] in
            var found: [GolferFraming?] = []
            for url in urls { found.append(await GolferFraming.read(from: url)) }
            // Frame both or neither: one zoomed and one not would show the golfer at different sizes.
            guard !Task.isCancelled, found.allSatisfy({ $0 != nil }) else { return }
            self?.framings = found
        }
    }

    /// When the framing's own body tracking failed (Vision can refuse while other tracking runs), the
    /// swing's analysis has tracked both clips anyway: frame from its readings around address.
    func frame(from analysis: SwingAnalysis) {
        guard players.count == 2, framings.contains(where: { $0 == nil }) else { return }
        let found = swing.clips.map { clip -> GolferFraming? in
            guard let track = analysis.tracks?.first(where: { $0.fileName == clip.url.lastPathComponent }),
                  let first = track.poses.first?.time else { return nil }
            let address = track.phases?.address ?? first
            let still = track.poses.filter { $0.time >= address - 0.5 && $0.time <= address + 0.1 }
            // Only the picture's shape matters: the framing is worked out in proportions.
            return GolferFraming.find(in: still, picture: CGSize(width: track.aspect, height: 1))
        }
        guard found.allSatisfy({ $0 != nil }) else { return }
        framingTask?.cancel()
        framings = found
    }

    var canNudge: Bool { players.count == 2 }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard !isPlaying else { return }
        var start = currentTime
        if start >= timeline.range.upperBound - timeline.frameDuration { start = timeline.range.lowerBound }
        currentTime = start
        isPlaying = true
        let rate = Float(speed.rawValue)
        startTask = Task { [weak self] in
            guard let self else { return }
            for (index, player) in players.enumerated() {
                await Self.seek(player, to: timeline.clipTime(index, at: start))
            }
            for player in players where player.status == .readyToPlay {
                await withCheckedContinuation { done in player.preroll(atRate: rate) { _ in done.resume() } }
            }
            guard !Task.isCancelled, isPlaying else { return }
            let startAt = CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()), CMTime(value: 1, timescale: 10))
            for player in players { player.setRate(rate, time: .invalid, atHostTime: startAt) }
        }
    }

    func pause() {
        startTask?.cancel()
        startTask = nil
        players.forEach { $0.pause() }
        guard isPlaying else { return }
        isPlaying = false
        if let first = players.first {
            currentTime = timeline.clamped(timeline.masterTime(0, clipTime: first.currentTime().seconds))
        }
        seekPlayers(to: currentTime)
    }

    func seek(to master: Double) {
        pause()
        currentTime = timeline.clamped(master)
        seekPlayers(to: currentTime)
    }

    func step(frames: Int) {
        pause()
        seek(to: timeline.step(from: currentTime, frames: frames))
    }

    func nudge(frames: Int) {
        guard canNudge, let moved = swing.timeline(nudgeFrames: nudgeFrames + frames) else { return }
        pause()
        nudgeFrames += frames
        timeline = moved
        seek(to: currentTime)
    }

    /// Call when leaving the screen, so the time observer is removed while the players still exist.
    func tearDown() {
        framingTask?.cancel()
        pause()
        if let timeObserver, let first = players.first { first.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    private func seekPlayers(to master: Double) {
        for (index, player) in players.enumerated() {
            player.seek(to: Self.cmTime(timeline.clipTime(index, at: master)),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func addTimeObserver() {
        guard let first = players.first else { return }
        timeObserver = first.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) {
            [weak self] time in
            MainActor.assumeIsolated { self?.firstPlayerMoved(to: time.seconds) }
        }
    }

    private func firstPlayerMoved(to clipTime: Double) {
        // Ignore ticks from the seeks before playback starts; only follow the picture once it's moving.
        guard isPlaying, (players.first?.rate ?? 0) != 0 else { return }
        currentTime = timeline.clamped(timeline.masterTime(0, clipTime: clipTime))
        if timeline.masterTime(0, clipTime: clipTime) >= timeline.range.upperBound { pause() }
    }

    private static func seek(_ player: AVPlayer, to seconds: Double) async {
        await withCheckedContinuation { done in
            player.seek(to: cmTime(seconds), toleranceBefore: .zero, toleranceAfter: .zero) { _ in done.resume() }
        }
    }

    private static func cmTime(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 60_000)
    }
}
