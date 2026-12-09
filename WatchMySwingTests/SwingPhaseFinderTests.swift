// Tests for finding address, top and impact from recorded body-joint positions of a real swing.
import Testing
@testable import WatchMySwing

struct SwingPhaseFinderTests {
    @Test func findsThePhasesOfARealSwingInOrder() throws {
        let phases = try #require(SwingPhaseFinder.find(in: TestData.poses("poses-driver-grass")))
        #expect(phases.address < phases.top)
        #expect(phases.top < phases.impact)
        // By eye on the video: takeaway starts about 10.3 s, top about 11.1–11.25 s.
        #expect(phases.address < 10.45)
        #expect((11.05...11.30).contains(phases.top))
    }

    /// The backup line-up must agree with the impact sound to within two frames of this 30 fps video.
    @Test func impactAgreesWithTheSoundOfImpact() throws {
        let phases = try #require(SwingPhaseFinder.find(in: TestData.poses("poses-driver-grass")))
        #expect(abs(phases.impact - TestData.impactInSourceVideo) <= 2.0 / 30)
    }

    @Test func givesUpWhenThereIsNoSwing() throws {
        let still = try TestData.poses("poses-driver-grass").filter { $0.time < 10.2 }
        #expect(SwingPhaseFinder.find(in: still) == nil)
        #expect(SwingPhaseFinder.find(in: []) == nil)
    }
}
