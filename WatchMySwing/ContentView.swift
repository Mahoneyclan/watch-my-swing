// The app's root: the link to the other device, the home screen, a filming session over it, and the player for chosen or captured swings.
import SwiftUI

struct ContentView: View {
    @State private var playback: PlaybackModel?
    @AppStorage(CameraSide.storageKey) private var cameraSide = CameraSide.back
    @State private var coordinator = SessionCoordinator(
        link: LinkModel(role: UIDevice.current.userInterfaceIdiom == .pad ? .host : .joiner,
                        name: UIDevice.current.model, transport: NetworkLink(), store: KeychainPairStore()),
        library: SwingLibrary.onDevice(),
        makeCamera: { CameraRecorder() })
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            if let playback {
                PlaybackView(model: playback) {
                    playback.tearDown()
                    self.playback = nil
                }
            } else {
                HomeView(link: coordinator.link, lastSession: coordinator.lastSession,
                         onStartSession: startSession, swingStorage: coordinator) { swing in
                    playback = PlaybackModel(swing: swing)
                }
                .navigationTitle("WatchMySwing")
            }
        }
        .task {
            await coordinator.library.start()
            coordinator.analysis = Self.analysisQueue(for: coordinator.library)
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { coordinator.link.connect() }
        }
        .fullScreenCover(isPresented: $coordinator.isFilming) {
            if let session = coordinator.session {
                SessionView(model: session, linkNote: coordinator.linkNote) { coordinator.endHere() }
            }
        }
    }

    /// No analyzer yet (slice 5), so nothing is analysed or shown; the results store is opened so slice 5
    /// only has to supply the analyzer. If it can't be opened, analysis is simply off.
    private static func analysisQueue(for library: SwingLibrary) -> AnalysisQueue? {
        guard let container = try? AnalysisStore.container(at: AnalysisStore.onDeviceURL()) else { return nil }
        return AnalysisQueue(analyzer: nil, store: AnalysisStore(container: container)) { name in
            library.sessions.lazy.flatMap(\.swings).first { $0.url.lastPathComponent == name }
        }
    }

    private func startSession(with club: ClubGroup) {
        coordinator.startHere(club: club, side: cameraSide)
    }
}
