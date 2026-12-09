// Tests for finding the impact crack in real recorded sound.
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
}
