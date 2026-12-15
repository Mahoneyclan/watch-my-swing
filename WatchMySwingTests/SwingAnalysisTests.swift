// Checks the seam for swing analysis (slice 5): existing body tracking and phase finding fit behind it,
// "couldn't measure" is carried through, and results are stored per swing and analyzer version, only
// while not filming. The app has no analyzer yet; this one exists only for the tests.
import Foundation
import Testing
@testable import WatchMySwing

/// Phases from the existing finder, tempo from them, and spine tilt only if the camera's tilt was recorded.
private struct PhaseAnalyzer: SwingAnalyzer {
    let name = "test-phases"
    let version = 3
    let poses: [PoseSample]

    func analyse(_ input: AnalysisInput) async throws -> SwingAnalysis {
        guard let phases = SwingPhaseFinder.find(in: poses) else {
            return SwingAnalysis(phases: [], measures: [])
        }
        let tempo = (phases.top - phases.address) / (phases.impact - phases.top)
        let spine: SwingAnalysis.Result = input.clips[0].facts.gravity == nil
            ? .couldNotMeasure(reason: "The camera's tilt wasn't recorded for this swing.")
            : .value(0, unit: "degrees")
        return SwingAnalysis(
            phases: [.init(name: .address, timeInClip: phases.address), .init(name: .top, timeInClip: phases.top),
                     .init(name: .impact, timeInClip: phases.impact)],
            measures: [.init(name: "tempo", view: nil, result: .value(tempo, unit: "ratio"), confidence: 0.8, evidence: .research),
                       .init(name: "spineTiltChange", view: .downTheLine, result: spine, confidence: nil, evidence: .coachingTip)])
    }
}

/// Body tracking that fails the first time, like Apple's does when the app leaves the screen mid-analysis
/// (Vision: "Unable to setup request"), and works after.
private struct FailsOnce: SwingAnalyzer {
    let name = "test-fails-once"
    let version = 1
    let calls = Calls()
    /// Run just before the first failure: the app leaving the screen, or nothing (a real failure).
    let beforeFailing: @Sendable @MainActor () -> Void

    actor Calls {
        private(set) var count = 0
        func next() -> Int { count += 1; return count }
    }

    struct TrackingFailed: Error {}

    func analyse(_ input: AnalysisInput) async throws -> SwingAnalysis {
        guard await calls.next() > 1 else {
            await beforeFailing()
            throw TrackingFailed()
        }
        return SwingAnalysis(phases: [.init(name: .impact, timeInClip: 3.236)], measures: [])
    }
}

/// Lets the fake analyzer reach the queue made after it.
@MainActor private final class QueueBox {
    var queue: AnalysisQueue?
}

@MainActor
struct SwingAnalysisTests {
    private func swing(_ name: String, gravity: Gravity? = nil) -> CapturedSwing {
        var swing = CapturedSwing(id: 0, number: 1, url: URL(filePath: "/s/\(name).mov"), club: .driver, side: .back,
                                  kept: false, impactInClip: 3.236, bytes: 1, moment: 20, momentInClip: 3.236)
        swing.facts.gravity = gravity
        return swing
    }

    private func store() throws -> AnalysisStore {
        AnalysisStore(container: try AnalysisStore.container(at: nil))
    }

    /// The 13 Dec range driver swing, from behind: phases found, impact where the sound was.
    @Test func theSeamAcceptsTheRangeSwing() async throws {
        let analyzer = PhaseAnalyzer(poses: try TestData.poses("poses-driver-range-behind"))
        let analysis = try await analyzer.analyse(AnalysisInput(swing: swing("a")))

        let impact = try #require(analysis.phases.first { $0.name == .impact })
        #expect(abs(impact.timeInClip - 3.236) < 0.1)
        guard case .value(let tempo, _) = analysis.measures[0].result else { Issue.record("no tempo"); return }
        #expect((1.5...4).contains(tempo))
        #expect(analysis.measures[1].result == .couldNotMeasure(reason: "The camera's tilt wasn't recorded for this swing."))
    }

    @Test func swingsAreAnalysedOnlyOnceFilmingStopsAndKeptPerAnalyzerVersion() async throws {
        let poses = try TestData.poses("poses-driver-range-behind")
        let store = try store()
        let saved = swing("a", gravity: Gravity(x: 0, y: -1, z: 0))
        let queue = AnalysisQueue(analyzer: PhaseAnalyzer(poses: poses), store: store) { _ in saved }

        queue.filmingChanged(true)
        queue.swingSaved(saved)
        await queue.runWaiting()
        #expect(try store.analysis(for: "a.mov", analyzer: "test-phases") == nil)

        queue.filmingChanged(false)
        await queue.runWaiting()
        let stored = try #require(try store.analysis(for: "a.mov", analyzer: "test-phases"))
        #expect(stored.version == 3)
        #expect(stored.analysis == (try await PhaseAnalyzer(poses: poses).analyse(AnalysisInput(swing: saved))))
        #expect(queue.problem == nil)

        queue.swingsDeleted(["a.mov"])
        #expect(try store.analysis(for: "a.mov", analyzer: "test-phases") == nil)
    }

    @Test func withNoAnalyzerNothingIsAnalysed() async throws {
        let store = try store()
        let queue = AnalysisQueue(analyzer: nil, store: store) { _ in nil }
        queue.swingSaved(swing("a"))
        await queue.runWaiting()
        #expect(try store.analysis(for: "a.mov", analyzer: "test-phases") == nil)
    }

    /// Opening a swing on the review screen analyses it and shows the result; a stored result is reused
    /// only if it was made by the current analyzer version; closing lets it go from memory.
    @Test func openingASwingShowsItsAnalysis() async throws {
        let poses = try TestData.poses("poses-driver-range-behind")
        let store = try store()
        let saved = swing("a")
        let queue = AnalysisQueue(analyzer: PhaseAnalyzer(poses: poses), store: store) { $0 == "a.mov" ? saved : nil }

        #expect(!queue.canAnalyse("imported.mov"))
        queue.open("a.mov")
        await queue.runWaiting()
        #expect(queue.results["a.mov"]?.phases.count == 3)

        queue.close("a.mov")
        #expect(queue.results["a.mov"] == nil)
        queue.open("a.mov")
        #expect(queue.results["a.mov"]?.phases.count == 3)   // From the store, without analysing again.
    }

    /// A swing interrupted by the app leaving the screen isn't reported as failed: it's analysed again when
    /// the app comes back. A failure with the app on screen is still reported, so nothing retries forever.
    @Test(arguments: [true, false])
    func aSwingInterruptedByLeavingTheAppIsAnalysedOnReturn(leftTheApp: Bool) async throws {
        let box = QueueBox()
        let analyzer = FailsOnce { if leftTheApp { box.queue?.appActiveChanged(false) } }
        let saved = swing("a")
        let queue = AnalysisQueue(analyzer: analyzer, store: try store()) { $0 == "a.mov" ? saved : nil }
        box.queue = queue

        queue.open("a.mov")
        await queue.runWaiting()
        #expect((queue.failures["a.mov"] != nil) == !leftTheApp)
        #expect((queue.problem != nil) == !leftTheApp)
        #expect(queue.results["a.mov"] == nil)

        queue.appActiveChanged(true)
        await queue.runWaiting()
        #expect((queue.results["a.mov"] != nil) == leftTheApp)
    }
}
