// The app's swing analyzer: body tracking on each clip around impact, the swing's phases from the hands,
// then the measures each view can show honestly (SwingMeasureMaths). Runs on the device, off the main thread.
import AVFoundation

/// The upright picture's width ÷ height. Behind a protocol so tests needn't open a video.
protocol ClipShapeSource: Sendable {
    func aspect(of url: URL) async throws -> Double
}

struct AssetClipShape: ClipShapeSource {
    func aspect(of url: URL) async throws -> Double {
        guard let video = try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first else {
            throw BodyMeasuresError.noVideo
        }
        let (size, turn) = try await video.load(.naturalSize, .preferredTransform)
        let upright = size.applying(turn)
        guard upright.height != 0 else { throw BodyMeasuresError.noVideo }
        return abs(upright.width / upright.height)
    }
}

enum BodyMeasuresError: Error {
    case noVideo
}

struct BodyMeasures: SwingAnalyzer {
    let name = "bodyMeasures"
    let version = 4
    var poses: any BodyPoseSource = VisionBodyPoseReader()
    var shapes: any ClipShapeSource = AssetClipShape()

    /// Body tracking every 1/60 s, enough to time the swing within a frame or two.
    static let interval = 1.0 / 60
    /// Tracked from this long before impact (address and the backswing) to this long after (the
    /// follow-through: clips keep 1.5 s after impact).
    static let secondsBefore = 3.5
    static let secondsAfter = 1.5

    func analyse(_ input: AnalysisInput) async throws -> SwingAnalysis {
        var tracks: [SwingAnalysis.Track] = []
        var measures: [SwingAnalysis.Measure] = []
        for (index, clip) in input.clips.enumerated() {
            try Task.checkCancellation()
            let view = Self.view(of: index, in: input)
            let impact = Self.impact(of: index, in: input)
            let samples = try await poses.poses(in: clip.url, every: Self.interval,
                                                from: impact.map { max(0, $0 - Self.secondsBefore) } ?? 0,
                                                until: impact.map { $0 + Self.secondsAfter })
                .sorted { $0.time < $1.time }
            let aspect = try await shapes.aspect(of: clip.url)
            // A known impact (the sound, or carried across) is surer than the hands' return to address.
            var phases = impact.map { SwingPhaseFinder.find(in: samples, impact: $0) } ?? SwingPhaseFinder.find(in: samples)
            if let found = phases { phases?.finish = SwingPhaseFinder.finish(in: samples, after: found.impact) }
            tracks.append(SwingAnalysis.Track(fileName: clip.url.lastPathComponent, view: view, aspect: aspect,
                                              phases: phases, poses: samples,
                                              handedness: input.clips.first?.facts.handedness))
            measures += SwingMeasureMaths.measures(for: TrackedClip(poses: samples, aspect: aspect, view: view),
                                                   phases: phases)
        }
        return SwingAnalysis(phases: Self.phases(tracks.first?.phases), measures: Self.oncePerSwing(measures),
                             tracks: tracks)
    }

    /// This device's clip has its view recorded. The other device films the other view.
    static func view(of index: Int, in input: AnalysisInput) -> SwingView? {
        guard let own = input.clips.first?.facts.view else { return nil }
        guard index > 0 else { return own }
        return own == .faceOn ? .downTheLine : .faceOn
    }

    /// Impact in this clip's timeline: recorded for this device's clip; for the other, carried across by
    /// the shared moment both clips know. Nil if neither is known (the whole clip is tracked).
    static func impact(of index: Int, in input: AnalysisInput) -> Double? {
        let clip = input.clips[index]
        if let impact = clip.impactInClip { return impact }
        guard let first = input.clips.first, let firstImpact = first.impactInClip,
              let firstMoment = first.momentInClip, let moment = clip.momentInClip else { return nil }
        return moment + (firstImpact - firstMoment)
    }

    /// Tempo and head height can come from either clip: keep the first one measured, so each shows once.
    static func oncePerSwing(_ measures: [SwingAnalysis.Measure]) -> [SwingAnalysis.Measure] {
        var result: [SwingAnalysis.Measure] = []
        for measure in measures {
            guard let index = result.firstIndex(where: { $0.name == measure.name && $0.view == measure.view }) else {
                result.append(measure)
                continue
            }
            if case .couldNotMeasure = result[index].result, case .value = measure.result { result[index] = measure }
        }
        return result
    }

    private static func phases(_ found: SwingPhases?) -> [SwingAnalysis.Phase] {
        guard let found else { return [] }
        return [.init(name: .address, timeInClip: found.address), .init(name: .top, timeInClip: found.top),
                .init(name: .impact, timeInClip: found.impact)]
            + (found.finish.map { [.init(name: .finish, timeInClip: $0)] } ?? [])
    }
}
