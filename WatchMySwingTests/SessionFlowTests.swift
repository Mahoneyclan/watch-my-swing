// Checks the session rules: when a heard swing is saved, Keep That, ending mid-swing, and the heat rule.
import Foundation
import Testing
@testable import WatchMySwing

struct SessionFlowTests {
    @Test func swingIsSavedOnceFilmedToHalfASecondAfterImpact() {
        var flow = SessionFlow()
        flow.impactHeard(at: 20)
        #expect(flow.mediaReached(21.4).isEmpty)
        #expect(flow.mediaReached(21.5) == [CaptureRequest(id: 1, start: 17, end: 21.5, impact: 20)])
        #expect(flow.mediaReached(30).isEmpty)
    }

    @Test func quickDoubleShotsAreSavedSeparatelyInOrder() {
        var flow = SessionFlow()
        flow.impactHeard(at: 20)
        flow.impactHeard(at: 21)
        let ready = flow.mediaReached(22.6)
        #expect(ready.map(\.impact) == [20, 21])
        #expect(Set(ready.map(\.id)).count == 2)
    }

    @Test func keepThatSavesTheLastFourAndAHalfSeconds() {
        var flow = SessionFlow()
        #expect(flow.keepThat(now: 40) == CaptureRequest(id: 1, start: 35.5, end: 40, impact: nil))
    }

    /// Both linked devices heard the same strike: the second report, a moment later, is the same swing.
    @Test func theSameStrikeHeardTwiceIsSavedOnce() {
        var flow = SessionFlow()
        let first = flow.impactHeard(at: 20)
        let sameAgain = flow.impactHeard(at: 20.12)
        let nextSwing = flow.impactHeard(at: 20.5)
        #expect(first && !sameAgain && nextSwing)
        #expect(flow.mediaReached(22.1).count == 2)
    }

    @Test func keepThatOnTheOtherDeviceSavesTheSameMomentHereOnceFilmed() {
        var flow = SessionFlow()
        let kept = flow.otherDeviceKept(at: 40)
        let tapHereToo = flow.keepThat(now: 40.4)
        #expect(kept && tapHereToo == nil)
        #expect(flow.mediaReached(39.9).isEmpty)
        #expect(flow.mediaReached(40) == [CaptureRequest(id: 1, start: 35.5, end: 40, impact: nil, byOtherDevice: true)])
    }

    @Test func endingMidSwingKeepsWhatWasFilmed() {
        var flow = SessionFlow()
        flow.impactHeard(at: 20)
        #expect(flow.end(latestMedia: 20.8) == [CaptureRequest(id: 1, start: 17, end: 20.8, impact: 20)])
        flow.impactHeard(at: 25)
        #expect(flow.mediaReached(30).isEmpty)
        #expect(flow.keepThat(now: 30) == nil)
    }

    @Test(arguments: [
        (ProcessInfo.ThermalState.nominal, 120.0, 240.0),
        (.fair, 240, 240),
        (.fair, 120, 120),
        (.serious, 240, 120),
        (.critical, 240, 120),
    ] as [(ProcessInfo.ThermalState, Double, Double)])
    func dropsTo120WhenHotAndRecoversWhenCool(state: ProcessInfo.ThermalState, current: Double, expected: Double) {
        #expect(FrameRateRule.frameRate(for: state, current: current) == expected)
    }
}
