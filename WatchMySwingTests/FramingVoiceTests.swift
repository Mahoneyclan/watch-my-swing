// Checks when framing advice is spoken: steady advice while setting up, "ready" once, then quiet unless a
// problem lasts. Advice arrives four times a second, as from the live camera.
import Testing
@testable import WatchMySwing

struct FramingVoiceTests {
    /// Feeds each advice for its stretch of seconds, four times a second; returns what was said, and when.
    private func spoken(_ script: [(FramingAdvice, seconds: Double)]) -> [(time: Double, phrase: String)] {
        var voice = FramingVoice()
        var said: [(Double, String)] = []
        var time = 0.0
        for (advice, seconds) in script {
            let end = time + seconds
            while time < end - 1e-9 {
                if let phrase = voice.heard(advice, at: time) { said.append((time, phrase)) }
                time += 0.25
            }
        }
        return said
    }

    @Test func settingUpSpeaksSteadyAdviceRepeatsItThenSaysReadyOnce() {
        let said = spoken([(.noGolfer, 10), (.feetOut, 2), (.ok, 10)])
        #expect(said.map(\.phrase) == ["can't see you yet", "can't see you yet", "feet out of the picture", "ready"])
        #expect(said.map(\.time) == [1, 9, 11, 13])
    }

    @Test func adviceThatKeepsChangingIsNotSpoken() {
        let said = spoken(Array(repeating: [(FramingAdvice.feetOut, 0.5), (.headOut, 0.5)], count: 10).flatMap { $0 })
        #expect(said.isEmpty)
    }

    /// Between shots the golfer walks off, and mid-swing the advice flickers: neither is spoken once framed.
    @Test func onceReadyOnlyALastingProblemIsSpoken() {
        let said = spoken([(.ok, 2), (.noGolfer, 30), (.headOut, 4.5), (.ok, 2), (.feetOut, 26)])
        #expect(said.map(\.phrase) == ["ready", "feet out of the picture", "feet out of the picture"])
        #expect(said.map(\.time) == [1, 43.5, 63.5])
    }
}
