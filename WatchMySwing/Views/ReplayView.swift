// The instant replay after a swing is captured: from just before impact to just after, at quarter speed.
// Done, or a tap anywhere, closes it early. Filming carries on underneath.
import AVFoundation
import SwiftUI

struct ReplayView: View {
    let swing: CapturedSwing
    let onFinish: () -> Void

    @State private var player: AVPlayer

    /// Kept-by-hand swings have no known impact, so they replay their last 3 seconds.
    private var range: (start: Double, end: Double?) {
        guard let impact = swing.impactInClip else { return (SessionFlow.secondsAfter, nil) }
        return (max(0, impact - 2), impact + 0.5)
    }

    init(swing: CapturedSwing, onFinish: @escaping () -> Void) {
        self.swing = swing
        self.onFinish = onFinish
        let player = AVPlayer(url: swing.url)
        player.isMuted = true
        _player = State(initialValue: player)
    }

    var body: some View {
        PlayerLayerView(player: player)
            .background(.black)
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .topLeading) {
                Text("Swing \(swing.number) replay · ¼×")
                    .font(.caption.bold())
                    .padding(6)
                    .background(.thinMaterial, in: .capsule)
                    .padding(8)
            }
            .contentShape(.rect)
            .onTapGesture(perform: onFinish)
            .overlay(alignment: .topTrailing) {
                Button("Done", action: onFinish)
                    .font(.caption.bold())
                    .frame(minWidth: 44, minHeight: 44)
                    .padding(.horizontal, 6)
                    .background(.thinMaterial, in: .capsule)
                    .padding(8)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Swing \(swing.number) replay")
            .task { await play() }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification,
                                                            object: player.currentItem)) { _ in onFinish() }
            .onDisappear { player.pause() }
    }

    private func play() async {
        let range = range
        if let end = range.end {
            player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 600)
        }
        await player.seek(to: CMTime(seconds: range.start, preferredTimescale: 600),
                          toleranceBefore: .zero, toleranceAfter: .zero)
        player.playImmediately(atRate: 0.25)
    }
}
