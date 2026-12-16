// What's known about how a swing was filmed, recorded at the time because swing analysis needs it later and
// it can't be worked out afterwards (plan: docs/plans/analysis-ready.md). Nil means not known.
import Foundation

/// Which way the camera looks at the golfer. Not the same as front/back camera: every swing measure belongs
/// to one view. Raw values are stored: never rename.
enum SwingView: String, CaseIterable, Identifiable, Sendable, Codable {
    case faceOn
    case downTheLine

    static let storageKey = "swingView"
    var id: Self { self }

    var opposite: SwingView { self == .faceOn ? .downTheLine : .faceOn }

    /// Until the golfer picks one: the iPhone films from behind and the iPad from the side (owner, 15 Dec 2026).
    static func usual(isPad: Bool) -> SwingView { isPad ? .faceOn : .downTheLine }
    var label: String {
        switch self {
        case .faceOn: "Face-on"
        case .downTheLine: "Down-the-line"
        }
    }
}

/// "Toward the target" depends on it. Raw values are stored: never rename.
enum Handedness: String, CaseIterable, Identifiable, Sendable, Codable {
    case right
    case left

    static let storageKey = "handedness"
    var id: Self { self }
    var label: String {
        switch self {
        case .right: "Right-handed"
        case .left: "Left-handed"
        }
    }
}

/// How the impact was found. Raw values are stored: never rename.
enum ImpactSource: String, Sendable, Codable {
    case heardHere
    /// Heard by the other device; its time came across the link's clock gap.
    case heardByOther
    case keptHere
    case keptByOther
}

struct Gravity: Sendable, Equatable, Codable {
    let x: Double
    let y: Double
    let z: Double
}

struct SwingFacts: Sendable, Equatable {
    var view: SwingView?
    var handedness: Handedness?
    var deviceModel: String?
    var cameraLens: String?
    var zoomFactor: Double?
    var gravity: Gravity?
    var framing: FramingAdvice?
    var golferHeightInFrame: Double?
    var impactSource: ImpactSource?
    var clockRoundTrip: Double?
    var appBuild: String?
}

/// What the camera knows about a clip it saved.
struct CameraFacts: Sendable, Equatable {
    var cameraLens: String?
    var zoomFactor: Double?
    var gravity: Gravity?
}

enum DeviceFacts {
    /// e.g. "iPhone18,3"; on the simulator, the Mac's ("arm64").
    static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// e.g. "1.0 (5)"; nil if the app's Info.plist doesn't say.
    static var appBuild: String? {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String,
              let build = info?["CFBundleVersion"] as? String else { return nil }
        return "\(version) (\(build))"
    }
}
