// Speaks the framing advice, because with the back cameras the screen faces away from the golfer (owner,
// 14 Dec 2026). Before the golfer is first framed well, advice is spoken once it has held for a second and
// repeated every few seconds; then "ready". After that it stays quiet unless a framing problem lasts (the
// camera knocked), and never nags about an empty picture: the golfer walks off between shots.
import AVFoundation
import UIKit

struct FramingVoice {
    static let steadySeconds = 1.0
    static let repeatSeconds = 8.0
    /// Once framed: how long a problem must last before it's spoken, and how often it's repeated.
    static let lastingSeconds = 5.0
    static let lastingRepeatSeconds = 20.0

    private var current: FramingAdvice?
    private var since = 0.0
    private var lastSpoken: (advice: FramingAdvice, time: Double)?
    private var wasReady = false

    /// Called with each advice and the time it was seen (seconds); returns what to say now, if anything.
    mutating func heard(_ advice: FramingAdvice, at time: Double) -> String? {
        if advice != current {
            current = advice
            since = time
        }
        let held = time - since
        let sameAsSpoken = lastSpoken?.advice == advice
        let sinceSpoken = lastSpoken.map { time - $0.time } ?? .infinity

        let speak: Bool
        if advice == .ok {
            speak = held >= Self.steadySeconds && !sameAsSpoken
        } else if !wasReady {
            speak = held >= Self.steadySeconds && (!sameAsSpoken || sinceSpoken >= Self.repeatSeconds)
        } else {
            speak = advice != .noGolfer && held >= Self.lastingSeconds
                && (!sameAsSpoken || sinceSpoken >= Self.lastingRepeatSeconds)
        }
        guard speak else { return nil }
        lastSpoken = (advice, time)
        if advice == .ok { wasReady = true }
        return Self.phrase(for: advice)
    }

    static func phrase(for advice: FramingAdvice) -> String {
        switch advice {
        case .ok: "ready"
        case .noGolfer: "can't see you yet"
        case .feetOut: "feet out of the picture"
        case .headOut: "head out of the picture"
        case .nearLeftEdge: "aim the camera a little left"
        case .nearRightEdge: "aim the camera a little right"
        }
    }

    /// About how long a phrase takes to say, generously, so strikes heard meanwhile can be ignored.
    static func seconds(toSay phrase: String) -> Double {
        1.0 + 0.45 * Double(phrase.split(separator: " ").count + 1)   // + the device's name
    }
}

@MainActor
protocol Speaker {
    func say(_ text: String)
}

/// The device's own voice, through the speaker, starting with the device's name ("iPad: step back") so it's
/// clear which camera needs moving. It uses its own audio session, so it doesn't disturb the camera's
/// microphone recording.
@MainActor
final class SystemSpeaker: Speaker {
    private let synthesizer = AVSpeechSynthesizer()
    private let name = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"

    init() {
        synthesizer.usesApplicationAudioSession = false
    }

    func say(_ text: String) {
        synthesizer.speak(AVSpeechUtterance(string: "\(name), \(text)"))
    }
}
