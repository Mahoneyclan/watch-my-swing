// Tests for the shared timeline: overlap, mapping between clips, and frame stepping with mixed frame rates.
import Testing
@testable import WatchMySwing

struct PlaybackTimelineTests {
    private func clip(_ duration: Double, fps: Double, offset: Double = 0) -> PlaybackTimeline.Clip {
        PlaybackTimeline.Clip(duration: duration, frameRate: fps, offset: offset)
    }

    @Test(arguments: [
        (0.5, 0.0...2.5),   // clip 2's impact is later: clip 2 runs out first
        (-1.0, 1.0...4.0),  // clip 2 started later: nothing to show before 1 s of clip 1
    ] as [(Double, ClosedRange<Double>)])
    func rangeIsWhereBothClipsHavePicture(offset: Double, expected: ClosedRange<Double>) throws {
        let timeline = try #require(PlaybackTimeline(clips: [clip(4, fps: 240), clip(3, fps: 240, offset: offset)]))
        #expect(abs(timeline.range.lowerBound - expected.lowerBound) < 1e-9)
        #expect(abs(timeline.range.upperBound - expected.upperBound) < 1e-9)
    }

    @Test func clipsThatNeverOverlapAreRejected() {
        #expect(PlaybackTimeline(clips: [clip(4, fps: 240), clip(3, fps: 240, offset: 5)]) == nil)
        #expect(PlaybackTimeline(clips: []) == nil)
    }

    @Test func mapsTheSameMomentIntoEachClip() throws {
        let timeline = try #require(PlaybackTimeline(clips: [clip(4, fps: 240), clip(4, fps: 240, offset: -0.3)]))
        #expect(abs(timeline.clipTime(1, at: 2.0) - 1.7) < 1e-9)
        #expect(abs(timeline.masterTime(1, clipTime: 1.7) - 2.0) < 1e-9)
    }

    @Test(arguments: [
        // (from, frames, expected) with two 240 fps clips
        (0.0, 1, 1.0 / 240),
        (10.0 / 240, -1, 9.0 / 240),
        (10.5 / 240, 1, 11.0 / 240),   // between frames: forward lands on the next frame
        (10.5 / 240, -1, 10.0 / 240),  // between frames: back lands on the one before
        (0.0, -1, 0.0),                // can't step before the start
        (4.0, 1, 4.0),                 // or past the end
    ] as [(Double, Int, Double)])
    func stepsWholeFrames(from: Double, frames: Int, expected: Double) throws {
        let timeline = try #require(PlaybackTimeline(clips: [clip(4, fps: 240), clip(4, fps: 240)]))
        #expect(abs(timeline.step(from: from, frames: frames) - expected) < 1e-9)
    }

    /// With a 240 fps and a 30 fps clip, steps follow the 30 fps clip's frames, wherever they fall.
    @Test func stepsFollowTheSlowerClip() throws {
        let timeline = try #require(PlaybackTimeline(clips: [clip(4, fps: 240), clip(4, fps: 30, offset: 0.01)]))
        #expect(abs(timeline.frameDuration - 1.0 / 30) < 1e-12)
        let first = timeline.step(from: 0.1, frames: 1)
        #expect(abs(first - (4.0 / 30 - 0.01)) < 1e-9)
        #expect(abs(timeline.step(from: first, frames: 1) - (5.0 / 30 - 0.01)) < 1e-9)
        #expect(abs(timeline.step(from: first, frames: -1) - (3.0 / 30 - 0.01)) < 1e-9)
    }
}
