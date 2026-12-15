// Plain-words feedback for each measure, written ahead of time from the research
// (docs/plans/swing-analysis-research.md). Apple Intelligence wording comes after the 19 Dec range test.
import Foundation

struct MeasureNote: Equatable, Identifiable {
    let id: String
    let title: String
    /// The number in words, or "Couldn't measure".
    let reading: String
    let tip: String
    /// "Research" or "Coaching tip", so opinion isn't passed off as science.
    let evidence: String
    /// Outside the range the research or coaching suggests: worth working on.
    let worthAWatch: Bool
}

enum SwingTips {
    typealias Name = SwingMeasureMaths.Name

    static func notes(for analysis: SwingAnalysis) -> [MeasureNote] {
        analysis.measures.map(note)
    }

    /// One line for the top of the feedback: the first thing worth a watch, or that nothing stood out.
    static func headline(for analysis: SwingAnalysis) -> String {
        let notes = notes(for: analysis)
        if let first = notes.first(where: \.worthAWatch) { return "\(first.title): \(first.reading)" }
        if notes.allSatisfy({ $0.reading == couldNotMeasure }) { return "Couldn't measure this swing" }
        return "Nothing stood out in what was measured"
    }

    static let couldNotMeasure = "Couldn't measure"

    static func note(for measure: SwingAnalysis.Measure) -> MeasureNote {
        let title = title(for: measure)
        let evidence = measure.evidence == .research ? "Research" : "Coaching tip"
        guard case .value(let value, _) = measure.result else {
            let reason = if case .couldNotMeasure(let reason) = measure.result { reason } else { "" }
            return MeasureNote(id: measure.id, title: title, reading: couldNotMeasure, tip: reason,
                               evidence: evidence, worthAWatch: false)
        }
        let (reading, tip, flagged) = words(for: measure.name, value)
        return MeasureNote(id: measure.id, title: title, reading: reading, tip: tip, evidence: evidence,
                           worthAWatch: flagged)
    }

    private static func title(for measure: SwingAnalysis.Measure) -> String {
        switch measure.name {
        case Name.tempo: "Tempo"
        case Name.spineTiltChange: "Posture through impact (down-the-line)"
        case Name.hipSwayTop: "Hips at the top (face-on)"
        case Name.hipSwayImpact: "Hips at impact (face-on)"
        case Name.headSwayImpact: "Head at impact (face-on)"
        case Name.headHeightImpact: "Head height at impact"
        default: measure.name
        }
    }

    private static func words(for name: String, _ value: Double) -> (String, String, Bool) {
        switch name {
        case Name.tempo:
            let reading = String(format: "%.1f to 1 (backswing to downswing, ±0.2)", value)
            if value < 2.0 {
                return (reading, "Your downswing is quick compared with your backswing. Tour players average about "
                        + "3 to 1. Try a smoother, unhurried backswing.", true)
            }
            if value > 3.5 {
                return (reading, "Your backswing is slow compared with your downswing. Tour players average about "
                        + "3 to 1. Try keeping the backswing moving.", true)
            }
            return (reading, "Within the range tour players swing at (about 2 to 3½ to 1).", false)
        case Name.spineTiltChange:
            let degrees = Int(abs(value).rounded())
            if value > 5 {
                return ("Stood up about \(degrees)°", "Your back was more upright at impact than at address. "
                        + "Try to keep your chest over the ball until after impact.", true)
            }
            if value < -5 {
                return ("Bent over about \(degrees)° more", "You leaned further over the ball by impact. "
                        + "Try to keep the posture you set at address.", true)
            }
            return ("Held within \(max(degrees, 1))°", "Your posture held from address to impact.", false)
        case Name.hipSwayTop:
            let reading = sway(value)
            if value < -0.25 {
                return (reading, "Your hips slid away from the target in the backswing. Tour players' hips are "
                        + "about back where they started by the top. Try turning rather than sliding.", true)
            }
            return (reading, "Tour players' hips are about back where they started by the top, as yours are.", false)
        case Name.hipSwayImpact:
            let reading = sway(value)
            if value < 0.1 {
                return (reading, "Your hips hadn't moved toward the target by impact. Tour players' hips have "
                        + "moved about 4½ inches toward it. Try shifting into your lead side as you start down.", true)
            }
            return (reading, "Your hips moved toward the target by impact, as tour players' do.", false)
        case Name.headSwayImpact:
            let reading = sway(value)
            if value > 0.3 {
                return (reading, "Your head moved toward the target by impact. Try keeping it behind the ball "
                        + "until after impact.", true)
            }
            return (reading, "Your head stayed level with or behind where it started.", false)
        case Name.headHeightImpact:
            let percent = Int((abs(value) * 100).rounded())
            let reading = value >= 0 ? "Rose \(percent)% of your height" : "Dipped \(percent)% of your height"
            if percent > 4 {
                return (reading, "Your head moved a fair way up or down. Try keeping your head height steady "
                        + "through the swing.", true)
            }
            return (reading, "Your head height stayed steady.", false)
        default:
            return (String(format: "%.2f", value), "", false)
        }
    }

    /// Sideways movement in hip-widths, toward (+) or away from the target.
    private static func sway(_ value: Double) -> String {
        let amount = String(format: "%.1f", abs(value))
        if abs(value) < 0.05 { return "About where it started" }
        return "\(amount) hip-widths " + (value > 0 ? "toward the target" : "away from the target")
    }
}

extension SwingAnalysis.Measure {
    /// Unique within one swing: the same measure can come from each view.
    var id: String { name + "|" + (view?.rawValue ?? "either") }
}
