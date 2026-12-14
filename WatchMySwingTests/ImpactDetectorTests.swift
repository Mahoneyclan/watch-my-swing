// Tests for finding the impact crack in real recorded sound.
import Foundation
import Testing
@testable import WatchMySwing

struct ImpactDetectorTests {
    @Test func findsTheCrackInARealDriverSwing() async throws {
        let sound = try await TestData.sound("impact-driver-grass")
        let impact = try #require(ImpactDetector.strongestImpact(in: sound))
        #expect(abs(impact.time - TestData.impactInSoundSample) < 0.002)
    }

    @Test func doesNotGuessWhenThereIsOnlyTalkingAndFootsteps() async throws {
        let sound = try await TestData.sound("voices-no-impact")
        #expect(ImpactDetector.strongestImpact(in: sound) == nil)
    }

    /// Live listening delivers sound in small, uneven chunks; the answer must not depend on chunk size.
    @Test(arguments: [100, 441, 4096, 100_000])
    func chunkSizeDoesNotChangeTheAnswer(chunkSize: Int) async throws {
        let sound = try await TestData.sound("impact-driver-grass")
        let impact = try #require(ImpactDetector.strongestImpact(in: sound, chunkSize: chunkSize))
        #expect(abs(impact.time - TestData.impactInSoundSample) < 0.002)
    }

    @Test func reportsOneImpactPerCrackWhenListening() async throws {
        let sound = try await TestData.sound("impact-driver-grass")
        var detector = ImpactDetector(sampleRate: sound.sampleRate)
        var found: [ImpactCandidate] = []
        for start in stride(from: 0, to: sound.samples.count, by: 512) {
            found += detector.process(Array(sound.samples[start..<min(start + 512, sound.samples.count)]))
        }
        #expect(found.count == 1)
    }

    /// Seen on the owner's iPad (11 Dec 2026): a faint sound just after listening started was taken for a
    /// swing, because there was no background yet to compare it with.
    @Test func faintSoundRightAfterListeningStartsIsNotASwing() {
        let rate = 48_000.0
        var sound = (0..<Int(rate)).map { Float(($0 * 7919) % 200 - 100) / 100 * 0.0002 }   // Near-silent room.
        for k in 0..<240 { sound[Int(0.15 * rate) + k] = (k % 2 == 0 ? 1 : -1) * 0.009 }      // Faint tick at 0.15 s.
        var detector = ImpactDetector(sampleRate: rate)
        #expect(detector.process(sound).isEmpty)
    }

    /// Seen on both devices at home (14 Dec 2026): in a very quiet room (about -64 dBFS) small knocks at
    /// -20 to -32 dBFS were 60–80 times the background and saved as swings. Every real strike measured so far
    /// peaked at -4 to -8 dBFS, so a sound this quiet is never a strike, however silent the room.
    @Test func quietKnockInASilentRoomIsNotASwing() {
        let rate = 48_000.0
        var sound = (0..<Int(2 * rate)).map { Float(($0 * 7919) % 200 - 100) / 100 * 0.0006 }   // Silent room.
        for k in 0..<240 { sound[Int(1.5 * rate) + k] = (k % 2 == 0 ? 1 : -1) * 0.1 }           // -20 dBFS knock.
        var detector = ImpactDetector(sampleRate: rate)
        #expect(detector.process(sound).isEmpty)
    }

    /// Recorded on the owner's iPad at an indoor range (13 Dec 2026): a wedge strike over loud low rumble.
    /// Without the rumble filter it scored about 13 against the needed 30, so the iPad saved no swings.
    @Test func hearsAStrikeOverIndoorRangeRumble() async throws {
        let sound = try await TestData.sound("impact-wedge-range-ipad")
        let impact = try #require(ImpactDetector.strongestImpact(in: sound))
        #expect(abs(impact.time - 1.0) < 0.05)
    }

    /// The filter keeps its memory between chunks, so splitting the sound doesn't change what it hears.
    @Test(arguments: [64, 441, 4096])
    func rumbleFilterGivesTheSameAnswerInAnyChunkSize(chunkSize: Int) {
        let rate = 48_000.0
        let sound = (0..<4800).map { Float(sin(Double($0) * 0.37) + 0.5 * sin(Double($0) * 2.1)) }
        var whole = HighPassFilter(cutoff: 2000, sampleRate: rate)
        let expected = whole.process(sound)
        var split = HighPassFilter(cutoff: 2000, sampleRate: rate)
        var result: [Float] = []
        for start in stride(from: 0, to: sound.count, by: chunkSize) {
            result += split.process(Array(sound[start..<min(start + chunkSize, sound.count)]))
        }
        #expect(result == expected)
    }
}
