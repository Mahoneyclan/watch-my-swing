// Runs one capture session: starts the camera, saves each swing the microphone hears (or the golfer keeps),
// can show a replay, and drops to 120 fps when the device gets hot.
import Foundation
import Observation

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
    /// Saved with each swing for analysis later: this device's view (filming screen) and the golfer's
    /// handedness (Settings). Nil if not set.
    var swingView: SwingView?
    var handedness: Handedness?
    static let replaysSwingsKey = "replaysSwings"
    /// Whether framing advice is spoken. The owner's setting, on unless turned off (14 Dec 2026).
    var speaksFraming = false
    static let speaksFramingKey = "speaksFraming"
    /// Whether this device says "Swing 3 saved": with two linked devices only one does, so it isn't said twice.
    @ObservationIgnored var announcesSaves: @MainActor () -> Bool = { true }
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
    /// Called when the other device's clip of a swing has been matched to it.
    @ObservationIgnored var onOtherAngle: (@MainActor (CapturedSwing) -> Void)?
    /// Clips from the other device that arrived before the matching swing was saved here.
    @ObservationIgnored private var unmatched: [(moment: Double, angle: CapturedSwing.OtherAngle)] = []
    /// The same swing's moment on the two devices differs by the clock reading and the two reports'
    /// spacing; a Keep That from each device up to 1 s apart is one swing (SessionFlow.sameKeepSeconds).
    static let sameSwingSeconds = SessionFlow.sameKeepSeconds
    /// A camera the other device asked for, waiting until switching is safe.
    @ObservationIgnored private var wantedSide: CameraSide?

    /// The camera's zoom as in the Camera app (0.5 = ultra-wide, 1 = main camera), and how far it can go.
    private(set) var zoom = 1.0
    private(set) var zoomRange: ClosedRange<Double> = 1...1
    @ObservationIgnored private var isApplyingZoom = false
    /// Remembers each camera's zoom between sessions.
    @ObservationIgnored private let defaults: UserDefaults

    let camera: any SwingCamera
    @ObservationIgnored private let folder: WorkingFolder
    @ObservationIgnored private let thermalState: @MainActor () -> ProcessInfo.ThermalState
    @ObservationIgnored private var flow = SessionFlow()
    @ObservationIgnored private var motion = SwingMotion()
    @ObservationIgnored private var latestMedia: Double?
    /// The framing check's answer while waiting for a swing (mid-swing it flickers), saved with the swing.
    @ObservationIgnored private var framingBeforeSwing: FramingAdvice?
    @ObservationIgnored private var voice = FramingVoice()
    @ObservationIgnored private let speaker: any Speaker
    /// While this device is talking (camera clock), a strike sound could be its own voice.
    @ObservationIgnored private var talkingUntil = -Double.infinity
    private var targetFrameRate = FrameRateRule.normal
    @ObservationIgnored private var eventTask: Task<Void, Never>?

    init(club: ClubGroup, side: CameraSide = .back, camera: any SwingCamera, folder: WorkingFolder = .session,
         speaker: any Speaker = SystemSpeaker(), defaults: UserDefaults = .standard,
         thermalState: @escaping @MainActor () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }) {
        self.club = club
        self.speaker = speaker
        self.defaults = defaults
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
            failure = Failure(startError: error)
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
            failure = Failure(startError: error)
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

    /// Stored settings keys: never rename.
    static func zoomKey(for side: CameraSide) -> String { "zoom." + side.rawValue }

    /// Sets the zoom now for the label, and the camera as fast as it keeps up (a pinch sends many).
    /// Crossing 1× swaps lens, which restarts the picture briefly, so only between swings.
    func setZoom(_ wanted: Double) async {
        let target = min(max(wanted, zoomRange.lowerBound), zoomRange.upperBound)
        guard canSwitchCamera || (target < 1) == (zoom < 1) else { return }
        zoom = target
        defaults.set(zoom, forKey: Self.zoomKey(for: side))
        guard !isApplyingZoom else { return }
        isApplyingZoom = true
        defer { isApplyingZoom = false }
        var applied: Double
        repeat {
            let target = zoom
            applied = await camera.setZoom(target)
            if target == zoom { zoom = applied }
        } while applied != zoom
    }

    private func startCamera() async throws {
        let events = try await camera.start(frameRate: targetFrameRate, side: side)
        status = .listening
        zoomRange = await camera.zoomRange()
        zoom = 1
        await setZoom(defaults.object(forKey: Self.zoomKey(for: side)) as? Double ?? 1)
        eventTask = Task { [weak self] in
            for await event in events { await self?.handle(event) }
        }
    }

    func handle(_ event: CameraEvent) async {
        switch event {
        case .started(let rate):
            frameRate = rate
        case .impact(let time):
            // A sound without the golfer seen swinging came from somewhere else (the next bay, say), or was
            // this device talking.
            guard time > talkingUntil, motion.sawSwing(before: time), flow.impactHeard(at: time) else { return }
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
            if status == .listening { framingBeforeSwing = advice }
            speak(advice)
        case .hands(let sighting):
            motion.add(sighting)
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
        let isNew = kept ? flow.otherDeviceKept(at: time) : flow.impactHeard(at: time, byOtherDevice: true)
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
        // Every swing filmed in this session has a moment; only rebuilt ones don't.
        let gaps = swings.indices.compactMap { i in swings[i].moment.map { (index: i, gap: abs($0 - moment)) } }
            .filter { swings[$0.index].otherAngle == nil && $0.gap < Self.sameSwingSeconds }
        guard let index = gaps.min(by: { $0.gap < $1.gap })?.index else { return false }
        swings[index].otherAngle = angle
        if replay?.id == swings[index].id { replay = swings[index] }
        onOtherAngle?(swings[index])
        return true
    }

    /// Takes deleted swings off the list; their files are already gone.
    func forget(_ clips: Set<URL>) {
        swings.removeAll { clips.contains($0.url) }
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
            let url = try folder.newFile(prefix: request.filePrefix(club: club, side: side, number: swings.count + 1),
                                         extension: "mov")
            let clip = try await camera.saveClip(request, to: url)
            let moment = request.impact ?? request.end
            var swing = CapturedSwing(id: request.id, number: swings.count + 1, url: clip.url, club: club, side: side,
                                      kept: request.impact == nil,
                                      impactInClip: request.impact.map { $0 - clip.startTime }, bytes: clip.bytes,
                                      moment: moment, momentInClip: moment - clip.startTime)
            swing.facts = SwingFacts(view: swingView, handedness: handedness, deviceModel: DeviceFacts.model,
                                     cameraLens: clip.camera.cameraLens, zoomFactor: clip.camera.zoomFactor,
                                     gravity: clip.camera.gravity, framing: framingBeforeSwing,
                                     golferHeightInFrame: motion.latestBodyHeight, impactSource: request.impactSource,
                                     appBuild: DeviceFacts.appBuild)
            swings.append(swing)
            onSaved?(swing)
            unmatched.removeAll { attach($0.angle, at: $0.moment) }
            guard showReplay, status != .interrupted else { return }
            if announcesSaves() { announce("swing \(swing.number) saved") }
            status = .captured(number: swing.number)
            if replaysSwings { replay = swing }
        } catch {
            let message = if case CameraError.storageFull = error {
                "This device is out of storage space, so that swing couldn't be saved. Free up some space in Settings, then carry on."
            } else {
                "That swing couldn't be saved. The session is still filming."
            }
            failure = Failure(message: message, details: String(describing: error))
            if showReplay { announce("that swing wasn't saved") }
        }
    }

    /// Says news the golfer can't see from the ball, such as a saved swing or a lost link, with the
    /// spoken framing (same setting), so they needn't walk over to the screen.
    func announce(_ news: String) {
        guard speaksFraming, canKeep else { return }
        say(news)
    }

    /// Only while waiting for a swing: mid-swing the body moves and the advice would flicker.
    private func speak(_ advice: FramingAdvice) {
        guard speaksFraming, status == .listening, replay == nil, let latestMedia,
              let phrase = voice.heard(advice, at: latestMedia) else { return }
        say(phrase)
    }

    /// Starts with the camera's name, so it's clear which one needs moving. Strikes heard while talking are
    /// ignored: the voice could sound like one.
    private func say(_ phrase: String) {
        let words = "\(cameraName), \(phrase)"
        speaker.say(words)
        if let latestMedia { talkingUntil = max(talkingUntil, latestMedia) + FramingVoice.seconds(toSay: words) }
    }

    private var cameraName: String {
        swingView.map { "\($0.label) camera" } ?? "Camera"
    }

    private func checkHeat() {
        let target = FrameRateRule.frameRate(for: thermalState(), current: targetFrameRate)
        guard target != targetFrameRate else { return }
        targetFrameRate = target
        Task { frameRate = await camera.setFrameRate(target) }
    }
}
