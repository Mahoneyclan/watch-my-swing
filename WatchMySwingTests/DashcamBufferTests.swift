// Checks the dashcam maths: which pieces of recorded video make up a clip, and what's kept as time passes.
import Testing
@testable import WatchMySwing

struct DashcamBufferTests {
    /// 240 frames a second with a key frame every second, from `from` to `to` seconds.
    private func filmed(from: Double, to: Double, keepSeconds: Double = 8) -> DashcamBuffer<Int> {
        var buffer = DashcamBuffer<Int>(keepSeconds: keepSeconds)
        var frame = 0
        while Double(frame) / 240 + from <= to {
            buffer.append(time: from + Double(frame) / 240, canStart: frame % 240 == 0, item: frame)
            frame += 1
        }
        return buffer
    }

    @Test func clipStartsOnTheKeyFrameBeforeTheWindowAndEndsAtItsEnd() throws {
        let buffer = filmed(from: 100, to: 112)
        let clip = buffer.entries(from: 106.4, to: 110.9)
        let first = try #require(clip.first)
        let last = try #require(clip.last)
        #expect(first.time == 106)
        #expect(first.canStart)
        #expect(last.time <= 110.9)
        #expect(last.time > 110.9 - 1.0 / 240)
    }

    @Test func swingJustAfterTheSessionStartsUsesWhatThereIs() throws {
        let buffer = filmed(from: 50, to: 52)
        let clip = buffer.entries(from: 48.5, to: 51.5)
        #expect(try #require(clip.first).time == 50)
    }

    @Test func keepsAboutEightSecondsStartingOnAKeyFrame() throws {
        let buffer = filmed(from: 0, to: 30)
        let oldest = try #require(buffer.entries.first)
        #expect(oldest.canStart)
        #expect(oldest.time <= 30 - 8)
        #expect(oldest.time > 30 - 9)
    }

    @Test func quickDoubleShotsBothGetWholeClips() throws {
        // Both are saved once the second swing is filmed to 1.5 s after its impact.
        let buffer = filmed(from: 0, to: 15.5)
        let firstSwing = buffer.entries(from: 12 - 3, to: 12 + 1.5)
        let secondSwing = buffer.entries(from: 14 - 3, to: 14 + 1.5)
        #expect(try #require(firstSwing.first).time == 9)
        #expect(try #require(secondSwing.first).time == 11)
        #expect(try #require(secondSwing.last).time > 15.4)
    }

    @Test func nothingFilmedGivesAnEmptyClip() {
        let buffer = DashcamBuffer<Int>(keepSeconds: 8)
        #expect(buffer.entries(from: 0, to: 5).isEmpty)
    }
}
