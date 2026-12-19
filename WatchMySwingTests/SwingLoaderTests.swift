// Tests for lining up two clips: sound first, the swing as backup, and what happens when neither works.
// The video files are faked; the sound and body positions are real recordings.
import Foundation
import Testing
@testable import WatchMySwing

private let clipA = URL(filePath: "/fake/a.mov")
private let clipB = URL(filePath: "/fake/b.mov")

private struct FakeClipInfo: ClipInfoSource {
    func info(for url: URL) async throws -> ClipInfo { ClipInfo(duration: 16, frameRate: 240) }
}

private struct FakeAudio: AudioSampleSource {
    let sounds: [URL: AudioSamples]
    func monoSamples(from url: URL) async throws -> AudioSamples? { sounds[url] }
}

private actor FakePoses: BodyPoseSource {
    let recorded: [URL: [PoseSample]]
    private(set) var calls = 0
    init(_ recorded: [URL: [PoseSample]]) { self.recorded = recorded }
    func poses(in url: URL, every interval: Double) async throws -> [PoseSample] {
        calls += 1
        return recorded[url] ?? []
    }
}

/// The same swing seen by a camera whose clock runs `seconds` behind.
private func shifted(_ poses: [PoseSample], by seconds: Double) -> [PoseSample] {
    poses.map { PoseSample(time: $0.time - seconds, joints: $0.joints) }
}

@MainActor
struct SwingLoaderTests {
    private func load(_ urls: [URL], sounds: [URL: AudioSamples], poses: FakePoses) async throws -> LoadedSwing {
        let loader = SwingLoader(clipInfo: FakeClipInfo(), audio: FakeAudio(sounds: sounds), poses: poses)
        return try await loader.load(urls) { _ in }
    }

    @Test func linesUpOnTheImpactSoundWithoutBodyTracking() async throws {
        let sound = try await TestData.sound("impact-driver-grass")
        let poses = FakePoses([:])
        let swing = try await load([clipA, clipB],
                                   sounds: [clipA: sound, clipB: TestData.trimmed(sound, seconds: 0.3137)],
                                   poses: poses)
        #expect(swing.alignment.source == .impactSound)
        #expect(abs(swing.alignment.offset - -0.3137) < 0.001)
        #expect(await poses.calls == 0)
    }

    @Test func fallsBackToTheSwingWhenOneClipHasNoClearCrack() async throws {
        let quiet = try await TestData.sound("voices-no-impact")
        let impact = try await TestData.sound("impact-driver-grass")
        let recorded = try TestData.poses("poses-driver-grass")
        let poses = FakePoses([clipA: recorded, clipB: shifted(recorded, by: 0.25)])
        let swing = try await load([clipA, clipB], sounds: [clipA: impact, clipB: quiet], poses: poses)
        #expect(swing.alignment.source == .swingPhase)
        #expect(abs(swing.alignment.offset - -0.25) < 0.001)
    }

    @Test func saysSoWhenNeitherMethodFindsImpact() async throws {
        let quiet = try await TestData.sound("voices-no-impact")
        let swing = try await load([clipA, clipB], sounds: [clipA: quiet, clipB: quiet], poses: FakePoses([:]))
        #expect(swing.alignment == ClipAlignment(offset: 0, source: .notFound))
    }

    @Test func oneClipNeedsNoLiningUp() async throws {
        let poses = FakePoses([:])
        let swing = try await load([clipA], sounds: [:], poses: poses)
        #expect(swing.alignment.source == .singleClip)
        #expect(swing.timeline.range == 0...16)
        #expect(await poses.calls == 0)
    }

    @Test func nudgingMovesClipTwoByOneFrameOfTheSlowerClip() async throws {
        let swing = try await load([clipA], sounds: [:], poses: FakePoses([:]))
        let two = LoadedSwing(clips: [swing.clips[0], LoadedClip(url: clipB, info: ClipInfo(duration: 16, frameRate: 120))],
                              alignment: ClipAlignment(offset: 0.5, source: .impactSound), timeline: swing.timeline)
        let nudged = try #require(two.timeline(nudgeFrames: 3))
        #expect(abs(nudged.clips[1].offset - (0.5 + 3.0 / 120)) < 1e-9)
    }

    /// Clips are named by their view when both are known; otherwise "Angle 1", "Angle 2", never half and half.
    @Test(arguments: [([SwingView?.some(.downTheLine), .faceOn], ["Down-the-line", "Face-on"]),
                      ([nil, nil], ["Angle 1", "Angle 2"]),
                      ([.downTheLine], ["Angle 1", "Angle 2"])])
    func clipsAreNamedByTheirView(views: [SwingView?], names: [String]) async throws {
        let swing = try await load([clipA], sounds: [:], poses: FakePoses([:]))
        var two = LoadedSwing(clips: [swing.clips[0], swing.clips[0]], alignment: swing.alignment, timeline: swing.timeline)
        two.views = views
        #expect(two.clipNames == names)
    }
}
