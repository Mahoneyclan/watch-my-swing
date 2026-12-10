// Runs one capture session: starts the camera, saves each swing the microphone hears (or the golfer keeps),
// shows a replay, and drops to 120 fps when the device gets hot.
import Foundation
import Observation

struct CapturedSwing: Identifiable, Sendable, Equatable {
    let id: Int
    let number: Int
    let url: URL
    let club: ClubGroup
    /// Seconds into the clip where the crack was heard; nil if kept by hand.
    let impactInClip: Double?
    let bytes: Int64

    func load() async throws -> LoadedSwing {
        try await SwingLoader().load([url]) { _ in }
    }
}

@MainActor
@Observable
final class SessionModel {
    enum Status: Equatable {
        case starting
        case listening
        case heard
        case captured(number: Int)
        case interrupted
        case ending
        case ended
    }

    struct Failure: Equatable {
        let message: String
        let details: String
        /// True when the fix is to allow the camera or microphone in Settings.
        var opensSettings = false
    }

    private(set) var status = Status.starting
    private(set) var swings: [CapturedSwing] = []
    private(set) var replay: CapturedSwing?
    private(set) var frameRate: Double?
    private(set) var failure: Failure?
    var club: ClubGroup

    let camera: any SwingCamera
    @ObservationIgnored private let folder: WorkingFolder
    @ObservationIgnored private let thermalState: @MainActor () -> ProcessInfo.ThermalState
    @ObservationIgnored private var flow = SessionFlow()
    @ObservationIgnored private var latestMedia: Double?
    private var targetFrameRate = FrameRateRule.normal
    @ObservationIgnored private var eventTask: Task<Void, Never>?

    init(club: ClubGroup, camera: any SwingCamera, folder: WorkingFolder = .session,
         thermalState: @escaping @MainActor () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }) {
        self.club = club
        self.camera = camera
        self.folder = folder
        self.thermalState = thermalState
    }

    /// True once the device is hot enough that filming has dropped to 120 fps.
    var isWarm: Bool { targetFrameRate < FrameRateRule.normal }

    func start() async {
        status = .starting
        do {
            try folder.clear()
            let events = try await camera.start(frameRate: targetFrameRate)
            status = .listening
            eventTask = Task { [weak self] in
                for await event in events { await self?.handle(event) }
            }
        } catch {
            failure = Self.failure(for: error)
            status = .ended
        }
    }

    func handle(_ event: CameraEvent) async {
        switch event {
        case .started(let rate):
            frameRate = rate
        case .impact(let time):
            flow.impactHeard(at: time)
            if replay == nil { status = .heard }
        case .mediaReached(let time):
            latestMedia = time
            checkHeat()
            for request in flow.mediaReached(time) { await save(request, replay: true) }
        case .interrupted:
            status = .interrupted
        case .resumed:
            status = .listening
        case .failed(let details):
            failure = Failure(message: "Filming stopped unexpectedly. End the session and start a new one.",
                              details: details)
        }
    }

    func keepThat() async {
        guard let latestMedia, let request = flow.keepThat(now: latestMedia) else { return }
        await save(request, replay: true)
    }

    func replayFinished() {
        replay = nil
        if status != .interrupted { status = .listening }
    }

    /// Saves anything still being filmed, then stops the camera.
    func end() async {
        guard status != .ended else { return }
        status = .ending
        replay = nil
        for request in flow.end(latestMedia: latestMedia) { await save(request, replay: false) }
        eventTask?.cancel()
        await camera.stop()
        status = .ended
    }

    private func save(_ request: CaptureRequest, replay showReplay: Bool) async {
        do {
            let url = try folder.newFile(extension: "mov")
            let clip = try await camera.saveClip(request, to: url)
            let swing = CapturedSwing(id: request.id, number: swings.count + 1, url: clip.url, club: club,
                                      impactInClip: request.impact.map { $0 - clip.startTime }, bytes: clip.bytes)
            swings.append(swing)
            guard showReplay else { return }
            status = .captured(number: swing.number)
            replay = swing
        } catch {
            failure = Failure(message: "That swing couldn't be saved. The session is still filming.",
                              details: String(describing: error))
        }
    }

    private func checkHeat() {
        let target = FrameRateRule.frameRate(for: thermalState(), current: targetFrameRate)
        guard target != targetFrameRate else { return }
        targetFrameRate = target
        Task { frameRate = await camera.setFrameRate(target) }
    }

    private static func failure(for error: Error) -> Failure {
        let opensSettings = [CameraError.cameraDenied, .microphoneDenied].contains(error as? CameraError)
        let message = switch error {
        case CameraError.cameraDenied:
            "WatchMySwing needs the camera to film your swing. Turn it on in Settings, then start again."
        case CameraError.microphoneDenied:
            "WatchMySwing needs the microphone to hear when you hit the ball. Turn it on in Settings, then start again."
        case CameraError.noCamera, CameraError.noMicrophone:
            "This device doesn't have the camera or microphone WatchMySwing needs."
        default:
            "The camera couldn't start. Try again."
        }
        return Failure(message: message, details: String(describing: error), opensSettings: opensSettings)
    }
}
