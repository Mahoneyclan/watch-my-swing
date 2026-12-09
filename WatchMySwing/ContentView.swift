// The app's root: choose swings first, then play them back.
import SwiftUI

struct ContentView: View {
    @State private var playback: PlaybackModel?

    var body: some View {
        NavigationStack {
            if let playback {
                PlaybackView(model: playback) {
                    playback.tearDown()
                    self.playback = nil
                }
            } else {
                ImportView { swing in
                    playback = PlaybackModel(swing: swing)
                }
            }
        }
    }
}
