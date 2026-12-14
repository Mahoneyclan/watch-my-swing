// Shared helpers for tests: finding recorded samples in the test bundle and loading them.
import Foundation
import Testing
@testable import WatchMySwing

private final class TestBundleToken {}

enum TestData {
    static func url(_ name: String, _ fileExtension: String) throws -> URL {
        try #require(Bundle(for: TestBundleToken.self).url(forResource: name, withExtension: fileExtension),
                     "Missing test file \(name).\(fileExtension)")
    }

    /// Real sound read with the app's own reader, so the reader is exercised too.
    static func sound(_ name: String) async throws -> AudioSamples {
        try #require(try await AssetAudioSampleReader().monoSamples(from: url(name, "wav")))
    }

    static func poses(_ name: String) throws -> [PoseSample] {
        try JSONDecoder().decode([PoseSample].self, from: Data(contentsOf: url(name, "json")))
    }

    /// The same recording, starting `seconds` later: what a second camera that started late would hear.
    static func trimmed(_ audio: AudioSamples, seconds: Double) -> AudioSamples {
        let drop = Int((seconds * audio.sampleRate).rounded())
        return AudioSamples(sampleRate: audio.sampleRate, startTime: audio.startTime,
                            samples: Array(audio.samples.dropFirst(drop)))
    }

    // Recorded from the owner's driver swing on grass (see TestData/README.md).
    static let impactInSoundSample = 1.4985
    static let impactInSourceVideo = 11.4985
}

extension SessionModel {
    /// A swing as the camera reports it: the hands seen moving for 2.5 s, then the strike heard.
    func handleSwing(at impact: Double) async {
        for k in 0..<10 {
            let t = impact - 2.5 + Double(k) * 0.25
            await handle(.hands(HandSighting(time: t, x: 0.5, y: k == 7 ? 0.8 : 0.4, bodyHeight: 0.6)))
        }
        await handle(.impact(impact))
    }
}
