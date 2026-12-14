// Runs one capture session: starts the camera, saves each swing the microphone hears (or the golfer keeps),
// can show a replay, and drops to 120 fps when the device gets hot.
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
    /// The swing's time on this device's camera clock: the crack, or when Keep That was tapped. Matches the
    /// other device's clip of the same swing.
    let moment: Double
    /// The same moment, as seconds into the clip.
    let momentInClip: Double
    /// The other device's clip of this swing, once it has arrived.
    var otherAngle: OtherAngle?

    struct OtherAngle: Sendable, Equatable {
        let url: URL
        let momentInClip: Double
    }

    func load() async throws -> LoadedSwing {
        guard let otherAngle else { return try await SwingLoader().load([url]) { _ in } }
        return try await SwingLoader().load([url, otherAngle.url],
                                            knownOffset: otherAngle.momentInClip - momentInClip) { _ in }
    }
}

@MainActor
@Observable
final class SessionModel {
    enum Status: Equatable {
        case starting
        case listening
        case switching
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
    /// Whether each saved swing plays straight away. The owner's setting, off unless turned on (14 Dec 2026).
    var replaysSwings = false
    static let replaysSwingsKey = "replaysSwings"
    private(set) var frameRate: Double?
    private(set) var failure: Failure?
    private(set) var side: CameraSide
    /// The latest framing advice from the live picture; nil until the first check.
    private(set) var framing: FramingAdvice?
    var club: ClubGroup {
        didSet { if club != oldValue { onSettingsChange?(club, side) } }
    }
    /// Called when the club or camera changes here, so the other device can follow.
    @ObservationIgnored var onSettingsChange: (@MainActor (ClubGroup, CameraSide) -> Void)?
    /// Called when a swing is heard or kept here (camera-clock time), so the other device saves it too.
    @ObservationIgnored var onCapture: (@MainActor (_ time: Double, _ kept: Bool) -> Void)?
    /// Called when a swing's clip is saved here, so it can be sent to the other device.
    @ObservationIgnored var onSaved: (@MainActor (CapturedSwing) -> Void)?
    /// Clips from the other device that arrived before the matching swing was saved here.
    @ObservationIgnored private var unmatched: [(moment: Double, angle: CapturedSwing.OtherAngle)] = []
    /// The same swing's moment on the two devices differs by the clock reading and the two reports'
    /// spacing; a Keep That from each device up to 1 s apart is one swing (SessionFlow.sameKeepSeconds).
    static let sameSwingSeconds = SessionFlow.sameKeepSeconds
    /// A camera the other device asked for, waiting until switching is safe.
    @ObservationIgnored private var wantedSide: CameraSide?

    let camera: any SwingCamera
    @ObservationIgnored private let folder: WorkingFolder
    @ObservationIgnored private let thermalState: @MainActor () -> ProcessInfo.ThermalState
    @ObservationIgnored private var flow = SessionFlow()
    @ObservationIgnored private var latestMedia: Double?
    private var targetFrameRate = FrameRateRule.normal
    @ObservationIgnored private var eventTask: Task<Void, Never>?

    init(club: ClubGroup, side: CameraSide = .back, camera: any SwingCamera, folder: WorkingFolder = .session,
         thermalState: @escaping @MainActor () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }) {
        self.club = club
        self.side = side
        self.camera = camera
        self.folder = folder
        self.thermalState = thermalState
    }

    /// True once the device is hot enough that filming has dropped to 120 fps.
    var isWarm: Bool { targetFrameRate < FrameRateRule.normal }

    func start() async {
        status = .starting
        do {
            try await startCamera()
        } catch {
            failure = Self.failure(for: error)
            status = .ended
            return
        }
        await switchToWantedSide()
    }

    /// Only between swings: switching restarts filming, which would cut a swing being saved in half.
    var canSwitchCamera: Bool {
        switch status {
        case .listening, .captured: flow.waiting.isEmpty
        default: false
        }
    }

    func switchCamera() async {
        guard canSwitchCamera else { return }
        status = .switching
        eventTask?.cancel()
        await camera.stop()
        latestMedia = nil   // The new camera's buffer starts empty; Keep That waits for fresh video.
        side = side.other
        do {
            try await startCamera()
        } catch {
            failure = Self.failure(for: error)
            status = .ended
            return
        }
        onSettingsChange?(club, side)
    }

    /// The other device switched camera: follow it now, or as soon as no swing is being saved.
    func follow(side wanted: CameraSide) async {
        wantedSide = wanted
        await switchToWantedSide()
    }

    private func switchToWantedSide() async {
        guard let wanted = wantedSide else { return }
        guard wanted != side else { wantedSide = nil; return }
        guard canSwitchCamera else { return }
        wantedSide = nil
        await switchCamera()
    }

    private func startCamera() async throws {
        let events = try await camera.start(frameRate: targetFrameRate, side: side)
        status = .listening
        eventTask = Task { [weak self] in
            for await event in events { await self?.handle(event) }
        }
    }

    func handle(_ event: CameraEvent) async {
        switch event {
        case .started(let rate):
            frameRate = rate
        case .impact(let time):
            guard flow.impactHeard(at: time) else { return }
            onCapture?(time, false)
            if replay == nil && status != .interrupted { status = .heard }
        case .mediaReached(let time):
            latestMedia = time
            checkHeat()
            for request in flow.mediaReached(time) { await save(request, replay: true) }
            await switchToWantedSide()
        case .interrupted:
            status = .interrupted
        case .resumed:
            status = .listening
        case .framing(let advice):
            framing = advice
        case .failed(let details):
            failure = Failure(message: "Filming stopped unexpectedly. End the session and start a new one.",
                              details: details)
        }
    }

    /// Only while filming: when paused, the newest video is old and Keep That would save the wrong moment.
    var canKeep: Bool {
        switch status {
        case .listening, .heard, .captured: true
        case .starting, .switching, .interrupted, .ending, .ended: false
        }
    }

    func keepThat() async {
        guard canKeep, let latestMedia, let request = flow.keepThat(now: latestMedia) else { return }
        onCapture?(request.end, true)
        await save(request, replay: true)
    }

    /// The other device heard a strike or had Keep That tapped, at `time` on this device's camera clock.
    func otherDeviceCaptured(at time: Double, kept: Bool) async {
        guard canKeep else { return }
        let isNew = kept ? flow.otherDeviceKept(at: time) : flow.impactHeard(at: time)
        guard isNew else { return }
        if !kept && replay == nil { status = .heard }
        // Usually that moment is already filmed here, so it can be saved straight away.
        if let latestMedia {
            for request in flow.mediaReached(latestMedia) { await save(request, replay: true) }
        }
    }

    /// A clip of one of these swings arrived from the other device. `moment` is on this device's clock.
    func otherAngleArrived(_ url: URL, moment: Double, momentInClip: Double) {
        let angle = CapturedSwing.OtherAngle(url: url, momentInClip: momentInClip)
        if !attach(angle, at: moment) { unmatched.append((moment, angle)) }
    }

    private func attach(_ angle: CapturedSwing.OtherAngle, at moment: Double) -> Bool {
        let near = swings.indices.filter {
            swings[$0].otherAngle == nil && abs(swings[$0].moment - moment) < Self.sameSwingSeconds
        }
        guard let index = near.min(by: { abs(swings[$0].moment - moment) < abs(swings[$1].moment - moment) }) else {
            return false
        }
        swings[index].otherAngle = angle
        if replay?.id == swings[index].id { replay = swings[index] }
        return true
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
            let url = try folder.newFile(prefix: Self.filePrefix(for: request, club: club, side: side, number: swings.count + 1),
                                         extension: "mov")
            let clip = try await camera.saveClip(request, to: url)
            let moment = request.impact ?? request.end
            let swing = CapturedSwing(id: request.id, number: swings.count + 1, url: clip.url, club: club,
                                      impactInClip: request.impact.map { $0 - clip.startTime }, bytes: clip.bytes,
                                      moment: moment, momentInClip: moment - clip.startTime)
            swings.append(swing)
            onSaved?(swing)
            unmatched.removeAll { attach($0.angle, at: $0.moment) }
            guard showReplay, status != .interrupted else { return }
            status = .captured(number: swing.number)
            if replaysSwings { replay = swing }
        } catch {
            let message = if case CameraError.storageFull = error {
                "This device is out of storage space, so that swing couldn't be saved. Free up some space in Settings, then carry on."
            } else {
                "That swing couldn't be saved. The session is still filming."
            }
            failure = Failure(message: message, details: String(describing: error))
        }
    }

    /// e.g. "20261213-101502-driver-back-heard-3-": when, club, which camera, heard by the app or kept by a
    /// tap, swing number.
    private static func filePrefix(for request: CaptureRequest, club: ClubGroup, side: CameraSide,
                                   number: Int) -> String {
        let how = request.impact == nil ? "kept" : "heard"
        let when = Date.now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                                timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        return "\(when)-\(club.rawValue)-\(side.rawValue)-\(how)-\(number)-"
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
