// The app's root: the link to the other device, the home screen, a filming session over it, and the player for chosen or captured swings.
import SwiftUI

struct ContentView: View {
    @State private var playback: PlaybackModel?
    @State private var analysisQueue: AnalysisQueue?
    @AppStorage(CameraSide.storageKey) private var cameraSide = CameraSide.back
    @State private var coordinator = SessionCoordinator(
        // A Mac counts as an iPad here (.pad), so it starts the link and films face-on.
        link: LinkModel(role: UIDevice.current.userInterfaceIdiom == .pad ? .host : .joiner,
                        name: ProcessInfo.processInfo.isMacCatalystApp ? "Mac" : UIDevice.current.model, transport: NetworkLink(), store: KeychainPairStore()),
        library: SwingLibrary.onDevice(),
        makeCamera: { CameraRecorder() })
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            HomeView(link: coordinator.link, lastSession: coordinator.lastSession,
                     onStartSession: startSession, swingStorage: coordinator) { swing in
                playback = PlaybackModel(swing: swing)
            }
            .navigationTitle("WatchMySwing")
        }
        // A swing opens as a card with Done, the same as from All Swings and the filming screen.
        .sheet(isPresented: Binding(get: { playback != nil }, set: { if !$0 { closePlayback() } })) {
            if let playback {
                NavigationStack { PlaybackView(model: playback, onClose: closePlayback) }
            }
        }
        .task {
            await coordinator.library.start()
            analysisQueue = Self.analysisQueue(for: coordinator.library)
            coordinator.analysis = analysisQueue
        }
        .environment(\.analysisQueue, analysisQueue)
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { coordinator.link.connect() }
            analysisQueue?.appActiveChanged(scenePhase == .active)
        }
        .fullScreenCover(isPresented: $coordinator.isFilming) {
            if let session = coordinator.session {
                SessionView(model: session, linkNote: coordinator.linkNote, linkDown: coordinator.linkDown) { coordinator.endHere() }
                    .environment(\.analysisQueue, analysisQueue)
            }
        }
    }

    /// Body measures (slice 5). If the results store can't be opened, analysis is off and the review screen
    /// says so.
    private static func analysisQueue(for library: SwingLibrary) -> AnalysisQueue? {
        guard let container = try? AnalysisStore.container(at: AnalysisStore.onDeviceURL()) else { return nil }
        return AnalysisQueue(analyzer: BodyMeasures(), store: AnalysisStore(container: container)) { name in
            library.sessions.lazy.flatMap(\.swings).first { $0.url.lastPathComponent == name }
        }
    }

    private func closePlayback() {
        playback?.tearDown()
        playback = nil
    }

    private func startSession(with club: ClubGroup) {
        coordinator.startHere(club: club, side: cameraSide)
    }
}
