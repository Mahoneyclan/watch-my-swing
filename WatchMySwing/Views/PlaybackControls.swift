// Play/pause, frame stepping, scrubber, speed, and (with two clips) the nudge buttons.
import SwiftUI

struct PlaybackControls: View {
    @Bindable var model: PlaybackModel

    var body: some View {
        VStack(spacing: 12) {
            Slider(value: Binding(get: { model.currentTime }, set: { model.seek(to: $0) }),
                   in: model.timeline.range) {
                Text("Position")
            }
            .accessibilityValue(Text(Self.seconds(model.currentTime)))

            HStack(spacing: 28) {
                controlButton("Back one frame", systemImage: "backward.frame.fill") { model.step(frames: -1) }
                controlButton(model.isPlaying ? "Pause" : "Play",
                              systemImage: model.isPlaying ? "pause.fill" : "play.fill") { model.togglePlay() }
                controlButton("Forward one frame", systemImage: "forward.frame.fill") { model.step(frames: 1) }
            }
            .font(.title2)

            Picker("Speed", selection: $model.speed) {
                ForEach(PlaybackModel.Speed.allCases) { speed in
                    Text(speed.label).tag(speed)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 300)

            if model.canNudge {
                HStack(spacing: 16) {
                    Button("\(model.swing.clipNames[1]) earlier", systemImage: "chevron.left") { model.nudge(frames: -1) }
                    Text(nudgeText)
                        .font(.footnote.monospacedDigit())
                        .frame(minWidth: 90)
                    Button("\(model.swing.clipNames[1]) later", systemImage: "chevron.right") { model.nudge(frames: 1) }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
            Text(Self.seconds(model.currentTime))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private var nudgeText: String {
        switch model.nudgeFrames {
        case 0: "Not nudged"
        case let n: "Nudged \(n > 0 ? "+" : "")\(n) \(abs(n) == 1 ? "frame" : "frames")"
        }
    }

    private func controlButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(title)
    }

    private static func seconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(3))) + " s"
    }
}
