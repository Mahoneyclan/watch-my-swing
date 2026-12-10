// The app's root: the home screen, a filming session over it, and the player for chosen or captured swings.
import SwiftUI

struct ContentView: View {
    @State private var playback: PlaybackModel?
    @State private var session: SessionModel?
    @State private var isFilming = false

    var body: some View {
        NavigationStack {
            if let playback {
                PlaybackView(model: playback) {
                    playback.tearDown()
                    self.playback = nil
                }
            } else {
                HomeView(lastSession: session?.swings ?? [], onStartSession: startSession) { swing in
                    playback = PlaybackModel(swing: swing)
                }
                .navigationTitle("WatchMySwing")
            }
        }
        .fullScreenCover(isPresented: $isFilming) {
            if let session {
                SessionView(model: session) { isFilming = false }
            }
        }
    }

    private func startSession(with club: ClubGroup) {
        session = SessionModel(club: club, camera: CameraRecorder())
        isFilming = true
    }
}
