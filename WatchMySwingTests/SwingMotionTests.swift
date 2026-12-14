// Tests for telling a real swing from a sound made elsewhere, using hand positions recorded at the range.
import Foundation
import Testing
@testable import WatchMySwing

struct SwingMotionTests {
    struct RecordedClip: Decodable, CustomTestStringConvertible {
        let what: String
        let impact: Double
        let isSwing: Bool
        let sightings: [HandSighting]
        var testDescription: String { what }
    }

    static let clips: [RecordedClip] = {
        guard let url = Bundle(for: Token.self).url(forResource: "hands-range", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let clips = try? JSONDecoder().decode([RecordedClip].self, from: data) else { return [] }
        return clips
    }()
    private final class Token {}

    @Test func recordedClipsAreThere() {
        #expect(Self.clips.count == 5)
    }

    /// Range, 13 Dec 2026: three real swings, and two clips saved from a strike in the next bay while the
    /// golfer stood at address.
    @Test(arguments: clips)
    func tellsARealSwingFromASoundElsewhere(clip: RecordedClip) {
        var motion = SwingMotion()
        for sighting in clip.sightings { motion.add(sighting) }
        #expect(motion.sawSwing(before: clip.impact) == clip.isSwing)
    }

    /// Hands glimpsed only a few times (golfer out of view, too close to the camera) don't make a swing,
    /// even if they moved: the owner's clap test, 14 Dec 2026, saved seven claps nobody swung for.
    @Test func handsHardlySeenAreNotASwing() {
        var motion = SwingMotion()
        for (t, y) in [(9.0, 0.4), (9.5, 0.9), (10.0, 0.4)] { motion.add(HandSighting(time: t, x: 0.5, y: y, bodyHeight: 0.6)) }
        #expect(motion.sawSwing(before: 10.1) == false)
    }

    /// A swing long before the sound doesn't count: only the 2.5 s before it.
    @Test func onlyRecentMovementCounts() {
        var motion = SwingMotion()
        for k in 0..<20 {
            let t = Double(k) * 0.25
            motion.add(HandSighting(time: t, x: 0.5, y: t < 1 ? 0.9 : 0.4, bodyHeight: 0.6))
        }
        #expect(motion.sawSwing(before: 2.0) == true)
        #expect(motion.sawSwing(before: 4.9) == false)
    }
}
