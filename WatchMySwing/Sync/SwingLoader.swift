// Gets one or two imported clips ready to play: reads their timing, then lines them up on impact
// (by sound first; by the swing itself only if the sound doesn't give a clear crack in both).
import AVFoundation

struct ClipInfo: Sendable, Equatable {
    let duration: Double
    let frameRate: Double
}

protocol ClipInfoSource: Sendable {
    func info(for url: URL) async throws -> ClipInfo
}

enum SwingLoadError: Error {
    case wrongClipCount
    case noVideo
    case unreadableTiming
}

struct AssetClipInfoSource: ClipInfoSource {
    func info(for url: URL) async throws -> ClipInfo {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw SwingLoadError.noVideo }
        let duration = try await asset.load(.duration).seconds
        let frameRate = Double(try await video.load(.nominalFrameRate))
        guard duration > 0, frameRate > 0 else { throw SwingLoadError.unreadableTiming }
        return ClipInfo(duration: duration, frameRate: frameRate)
    }
}

enum LoadStep: Sendable {
    case readingClips
    case listeningForImpact
    case lookingForSwing
}

struct LoadedClip: Sendable {
    let url: URL
    let info: ClipInfo
}

struct LoadedSwing: Sendable {
    let clips: [LoadedClip]
    let alignment: ClipAlignment
    let timeline: PlaybackTimeline
    /// Which way each clip looks at the golfer; nil where it isn't known (imported clips, older swings).
    var views: [SwingView?] = []

    /// What each clip is called on screen: its view, or "Clip 1", "Clip 2" when the views aren't known.
    var clipNames: [String] {
        let known = clips.indices.map { $0 < views.count ? views[$0] : nil }
        guard known.allSatisfy({ $0 != nil }) else { return clips.indices.map { "Angle \($0 + 1)" } }
        return known.compactMap { $0?.label }
    }

    /// One nudge moves the second clip by one frame of the slower clip.
    func timeline(nudgeFrames: Int) -> PlaybackTimeline? {
        Self.timeline(clips: clips, offset: alignment.offset + Double(nudgeFrames) * nudgeStep)
    }

    var nudgeStep: Double { 1 / clips.map(\.info.frameRate).reduce(Double.infinity, min) }

    static func timeline(clips: [LoadedClip], offset: Double) -> PlaybackTimeline? {
        PlaybackTimeline(clips: zip(clips, [0, offset]).map {
            PlaybackTimeline.Clip(duration: $0.info.duration, frameRate: $0.info.frameRate, offset: $1)
        })
    }
}

struct SwingLoader: Sendable {
    var clipInfo: any ClipInfoSource = AssetClipInfoSource()
    var audio: any AudioSampleSource = AssetAudioSampleReader()
    var poses: any BodyPoseSource = VisionBodyPoseReader()
    /// Body tracking every 1/30 s is enough to find the swing; the nudge buttons fine-tune.
    var poseInterval = 1.0 / 30

    /// `knownOffset`: how far apart the clips are, when that's already known (clips from linked devices).
    func load(_ urls: [URL], knownOffset: Double? = nil,
              progress: @escaping @MainActor @Sendable (LoadStep) -> Void) async throws -> LoadedSwing {
        guard (1...2).contains(urls.count) else { throw SwingLoadError.wrongClipCount }
        await progress(.readingClips)
        var clips: [LoadedClip] = []
        for url in urls { clips.append(LoadedClip(url: url, info: try await clipInfo.info(for: url))) }

        var alignment = ClipAlignment(offset: 0, source: .singleClip)
        if clips.count == 2 {
            if let knownOffset {
                alignment = ClipAlignment(offset: knownOffset, source: .sharedClock)
            } else {
                alignment = try await align(urls, progress: progress)
            }
        }
        if let timeline = LoadedSwing.timeline(clips: clips, offset: alignment.offset) {
            return LoadedSwing(clips: clips, alignment: alignment, timeline: timeline)
        }
        // Lined up, the clips wouldn't overlap at all, so the line-up must be wrong: show them unaligned.
        guard let timeline = LoadedSwing.timeline(clips: clips, offset: 0) else { throw SwingLoadError.unreadableTiming }
        return LoadedSwing(clips: clips, alignment: ClipAlignment(offset: 0, source: .notFound), timeline: timeline)
    }

    private func align(_ urls: [URL], progress: @escaping @MainActor @Sendable (LoadStep) -> Void) async throws
        -> ClipAlignment {
        await progress(.listeningForImpact)
        var moments = [ImpactMoments(), ImpactMoments()]
        for i in moments.indices {
            if let sound = try await audio.monoSamples(from: urls[i]) {
                moments[i].sound = ImpactDetector.strongestImpact(in: sound)?.time
            }
        }
        if moments.contains(where: { $0.sound == nil }) {
            await progress(.lookingForSwing)
            for i in moments.indices {
                moments[i].swing = SwingPhaseFinder.find(in: try await poses.poses(in: urls[i], every: poseInterval))?.impact
            }
        }
        return ClipAligner.align(moments[0], moments[1])
    }
}
