// The swing measures worked out from one clip's body tracking (research: docs/plans/swing-analysis-research.md).
// Each measure comes only from the view that shows it honestly. If the tracking isn't sure enough, the
// measure says "couldn't measure" instead of guessing.
import Foundation

/// One clip's body tracking, ready to measure.
struct TrackedClip: Sendable {
    let poses: [PoseSample]
    /// Upright picture width ÷ height. Positions are 0–1 on each axis, so angles need the picture's shape.
    let aspect: Double
    let view: SwingView?
}

enum SwingMeasureMaths {
    /// Stored measure names: never rename.
    enum Name {
        static let tempo = "tempo"
        static let spineTiltChange = "spineTiltChange"
        static let hipSwayTop = "hipSwayTop"
        static let hipSwayImpact = "hipSwayImpact"
        static let headSwayImpact = "headSwayImpact"
        static let headHeightImpact = "headHeightImpact"
    }

    /// Joints below this confidence aren't used (research: a confident wrong number is the worst failure).
    static let minConfidence = 0.5
    /// Readings this close to a phase are averaged, so one blurred frame doesn't decide a measure.
    static let phaseWindow = 0.035
    /// The hands must move at least this far sideways by the top to tell which way the target is.
    static let minHandShift = 0.03

    /// Readings outside these can't come from a real swing (a wrong person, or the swing found in the wrong
    /// place), so they're shown as "couldn't measure" rather than as a number.
    static let possible: [String: ClosedRange<Double>] = [
        Name.tempo: 1.0...5.0,
        Name.spineTiltChange: -30...30,
        Name.hipSwayTop: -2...2,
        Name.hipSwayImpact: -2...2,
        Name.headSwayImpact: -2...2,
        Name.headHeightImpact: -0.25...0.25,
    ]
    /// Backswing and downswing times a real full swing falls within, in seconds.
    static let backswingSeconds = 0.4...1.6
    static let downswingSeconds = 0.15...0.6

    static func measures(for clip: TrackedClip, phases: SwingPhases?) -> [SwingAnalysis.Measure] {
        var names = [Name.tempo, Name.headHeightImpact]
        switch clip.view {
        case .downTheLine: names.insert(Name.spineTiltChange, at: 1)
        case .faceOn: names.insert(contentsOf: [Name.hipSwayTop, Name.hipSwayImpact, Name.headSwayImpact], at: 1)
        case nil: break
        }
        guard let phases else {
            return names.map { couldNot($0, view: clip.view, "The swing couldn't be found in this video.") }
        }
        let reader = Reader(clip: clip, phases: phases)
        return names.map { reader.measure($0) }
    }

    static func evidence(for name: String) -> SwingAnalysis.Evidence {
        name == Name.tempo || name == Name.hipSwayTop || name == Name.hipSwayImpact ? .research : .coachingTip
    }

    /// Tempo and head height suit either view; the rest belong to the view they were measured from.
    static func view(for name: String, clipView: SwingView?) -> SwingView? {
        name == Name.tempo || name == Name.headHeightImpact ? nil : clipView
    }

    static func couldNot(_ name: String, view: SwingView?, _ reason: String) -> SwingAnalysis.Measure {
        SwingAnalysis.Measure(name: name, view: Self.view(for: name, clipView: view),
                              result: .couldNotMeasure(reason: reason), confidence: nil, evidence: evidence(for: name))
    }

    /// Reads joint positions at the swing's phases, in picture units (x scaled by the picture's shape).
    private struct Reader {
        let clip: TrackedClip
        let phases: SwingPhases

        struct Point {
            let x: Double
            let y: Double
            let confidence: Double
        }

        func measure(_ name: String) -> SwingAnalysis.Measure {
            let reading: (value: Double, unit: String, confidence: Double)?
            let reason: String
            switch name {
            case Name.tempo:
                reading = tempo()
                reason = "The hands weren't tracked clearly enough to time the swing, or the swing's timing "
                    + "didn't look like a full swing."
            case Name.spineTiltChange:
                reading = spineTiltChange()
                reason = "Shoulders and hips weren't tracked clearly at address and impact."
            case Name.hipSwayTop:
                reading = sway(of: [.leftHip, .rightHip], at: phases.top)
                reason = "Hips weren't tracked clearly, or the camera wasn't side-on enough to tell."
            case Name.hipSwayImpact:
                reading = sway(of: [.leftHip, .rightHip], at: phases.impact)
                reason = "Hips weren't tracked clearly, or the camera wasn't side-on enough to tell."
            case Name.headSwayImpact:
                reading = sway(of: [.nose], at: phases.impact)
                reason = "The head wasn't tracked clearly at address and impact."
            default:
                reading = headHeightChange()
                reason = "The head and feet weren't tracked clearly at address and impact."
            }
            guard let reading else { return couldNot(name, view: clip.view, reason) }
            guard possible[name]?.contains(reading.value) ?? true else {
                return couldNot(name, view: clip.view, "The reading was outside what a real swing does, so it isn't shown.")
            }
            return SwingAnalysis.Measure(name: name, view: SwingMeasureMaths.view(for: name, clipView: clip.view),
                                         result: .value(reading.value, unit: reading.unit), confidence: reading.confidence, evidence: evidence(for: name))
        }

        /// Backswing time ÷ downswing time.
        private func tempo() -> (Double, String, Double)? {
            let back = phases.top - phases.address, down = phases.impact - phases.top
            let hands = [phases.address, phases.top, phases.impact]
                .compactMap { point([.leftWrist, .rightWrist], at: $0, minimum: 0.3) }
            guard backswingSeconds.contains(back), downswingSeconds.contains(down), hands.count == 3 else { return nil }
            return (back / down, "ratio", hands.map(\.confidence).min() ?? 0)
        }

        /// Degrees more upright at impact than at address (positive: stood up).
        private func spineTiltChange() -> (Double, String, Double)? {
            guard let start = spineTilt(at: phases.address), let end = spineTilt(at: phases.impact) else { return nil }
            return (start.degrees - end.degrees, "degrees", min(start.confidence, end.confidence))
        }

        private func spineTilt(at time: Double) -> (degrees: Double, confidence: Double)? {
            guard let hips = point([.leftHip, .rightHip], at: time),
                  let shoulders = point([.leftShoulder, .rightShoulder], at: time),
                  shoulders.y > hips.y else { return nil }
            let degrees = atan2(abs(shoulders.x - hips.x), shoulders.y - hips.y) * 180 / .pi
            return (degrees, min(hips.confidence, shoulders.confidence))
        }

        /// How far the joints moved toward the target since address, in hip-widths (face-on only).
        /// The target side is taken from the hands, which are away from it at the top. That works for
        /// either handedness and for mirrored video.
        private func sway(of joints: [BodyJoint], at time: Double) -> (Double, String, Double)? {
            guard let handsStart = point([.leftWrist, .rightWrist], at: phases.address, minimum: 0.3),
                  let handsTop = point([.leftWrist, .rightWrist], at: phases.top, minimum: 0.3),
                  abs(handsStart.x - handsTop.x) >= minHandShift,
                  let width = hipWidth(at: phases.address),
                  let start = point(joints, at: phases.address), let then = point(joints, at: time)
            else { return nil }
            let towardTarget: Double = handsStart.x > handsTop.x ? 1 : -1
            return ((then.x - start.x) * towardTarget / width.value, "hipWidths",
                    min(start.confidence, then.confidence, width.confidence))
        }

        private func hipWidth(at time: Double) -> (value: Double, confidence: Double)? {
            guard let left = point([.leftHip], at: time), let right = point([.rightHip], at: time),
                  abs(left.x - right.x) > 0.01 else { return nil }
            return (abs(left.x - right.x), min(left.confidence, right.confidence))
        }

        /// The head's rise (positive) or dip at impact, as a share of the golfer's height at address.
        private func headHeightChange() -> (Double, String, Double)? {
            guard let start = point([.nose], at: phases.address), let then = point([.nose], at: phases.impact),
                  let feet = point([.leftAnkle, .rightAnkle], at: phases.address),
                  start.y - feet.y > 0.1 else { return nil }
            return ((then.y - start.y) / (start.y - feet.y), "golferHeights",
                    min(start.confidence, then.confidence, feet.confidence))
        }

        /// The mean position of `joints` over the readings near `time`, using only readings where every
        /// joint is tracked with at least `minimum` confidence.
        private func point(_ joints: [BodyJoint], at time: Double, minimum: Double = minConfidence) -> Point? {
            var xs: [Double] = [], ys: [Double] = [], confidences: [Double] = []
            for sample in clip.poses where abs(sample.time - time) <= phaseWindow {
                let found = joints.compactMap { sample.joints[$0] }.filter { $0.confidence >= minimum }
                guard found.count == joints.count else { continue }
                let count = Double(found.count)
                xs.append(found.map(\.x).reduce(0, +) / count * clip.aspect)
                ys.append(found.map(\.y).reduce(0, +) / count)
                confidences.append(found.map(\.confidence).min() ?? 0)
            }
            guard !xs.isEmpty else { return nil }
            let count = Double(xs.count)
            return Point(x: xs.reduce(0, +) / count, y: ys.reduce(0, +) / count,
                         confidence: confidences.reduce(0, +) / count)
        }
    }
}
