// The seam for swing analysis (slice 5), empty for now: what an analyzer is given and what it returns.
// No analyzer is installed yet, so nothing runs and nothing is shown (decision 2026-12-14: no placeholders).
// Plan: docs/plans/analysis-ready.md.
import Foundation

/// One clip of the swing and what was recorded about how it was filmed. The other device's clip has no
/// facts here yet: they stay on the device that filmed it.
struct AnalysisClip: Sendable, Equatable {
    let url: URL
    /// Seconds into the clip, in its picture's timeline; nil if not known.
    let impactInClip: Double?
    /// The shared moment, for lining up two clips; nil if not known.
    let momentInClip: Double?
    let facts: SwingFacts
}

/// One or two clips of the same swing, this device's first.
struct AnalysisInput: Sendable, Equatable {
    let swingFileName: String
    let clips: [AnalysisClip]

    init(swing: CapturedSwing) {
        swingFileName = swing.url.lastPathComponent
        var clips = [AnalysisClip(url: swing.url, impactInClip: swing.impactInClip, momentInClip: swing.momentInClip,
                                  facts: swing.facts)]
        if let other = swing.otherAngle {
            clips.append(AnalysisClip(url: other.url, impactInClip: nil, momentInClip: other.momentInClip,
                                      facts: SwingFacts()))
        }
        self.clips = clips
    }
}

struct SwingAnalysis: Codable, Sendable, Equatable {
    var phases: [Phase]
    var measures: [Measure]

    /// Raw values are stored: never rename.
    enum PhaseName: String, Codable, Sendable {
        case address, top, impact, finish
    }

    struct Phase: Codable, Sendable, Equatable {
        let name: PhaseName
        /// Seconds into the first clip.
        let timeInClip: Double
    }

    struct Measure: Codable, Sendable, Equatable {
        /// e.g. "tempo", "spineTiltChange". Stored: never rename.
        let name: String
        /// The view it belongs to; nil if either view will do (tempo).
        let view: SwingView?
        let result: Result
        /// 0 to 1; nil when nothing was measured.
        let confidence: Double?
        let evidence: Evidence
    }

    enum Result: Codable, Sendable, Equatable {
        case value(Double, unit: String)
        /// Said plainly rather than shown as a guess (research: a confident wrong number is the worst failure).
        case couldNotMeasure(reason: String)
    }

    enum Evidence: String, Codable, Sendable {
        /// Backed by published studies.
        case research
        /// Coaching opinion only; shown as a tip.
        case coachingTip
    }
}

/// Analyses one swing. Runs off the main thread, never while filming.
protocol SwingAnalyzer: Sendable {
    /// Stored with each result: never rename.
    var name: String { get }
    /// Raised whenever the checks change, so swings analysed before are analysed again.
    var version: Int { get }
    func analyse(_ input: AnalysisInput) async throws -> SwingAnalysis
}
