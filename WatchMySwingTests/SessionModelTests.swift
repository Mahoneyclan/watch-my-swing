// Checks a session from the camera's point of view, with a fake camera standing in for the real one.
import AVFoundation
import Foundation
import Testing
@testable import WatchMySwing

@MainActor
struct SessionModelTests {
    private let folder = WorkingFolder(name: "SessionModelTests")

    /// The replay is the owner's setting, off unless turned on (14 Dec 2026).
    @Test(arguments: [false, true])
    func heardSwingIsSavedWithItsClubAndReplayedOnlyIfAsked(replaysSwings: Bool) async throws {
        let camera = FakeCamera()
        let model = SessionModel(club: .midIron, camera: camera, folder: folder, thermalState: { .nominal })
        model.replaysSwings = replaysSwings
        await model.start()
        await model.handleSwing(at: 20)
        #expect(model.status == .heard)
        await model.handle(.mediaReached(21.0))
        #expect(model.swings.isEmpty)
        await model.handle(.mediaReached(21.6))

        #expect(await camera.saved == [CaptureRequest(id: 1, start: 17, end: 21.5, impact: 20)])
        let swing = try #require(model.swings.first)
        #expect(swing.club == .midIron)
        #expect(swing.url.lastPathComponent.contains("-midIron-back-heard-1-"))
        #expect(abs(try #require(swing.impactInClip) - 3.1) < 1e-9)
        #expect(model.replay == (replaysSwings ? swing : nil))
        #expect(model.status == .captured(number: 1))
        #expect(model.canKeep && model.canSwitchCamera)
        if replaysSwings {
            model.replayFinished()
            #expect(model.status == .listening)
        }
    }

    /// The golfer, at the ball, hears that a swing was saved; with two linked devices only one says it.
    @Test(arguments: [true, false])
    func aSavedSwingIsSaidOutLoud(announces: Bool) async throws {
        let speaker = FakeSpeaker()
        let model = SessionModel(club: .driver, camera: FakeCamera(), folder: folder, speaker: speaker,
                                 thermalState: { .nominal })
        model.speaksFraming = true
        model.swingView = .downTheLine
        model.announcesSaves = { announces }
        await model.start()
        await model.handleSwing(at: 20)
        await model.handle(.mediaReached(21.6))
        #expect(model.status == .captured(number: 1))
        #expect(speaker.said == (announces ? ["Down-the-line camera, swing 1 saved"] : []))
    }

    /// A strike heard while the golfer stood still came from somewhere else (the next bay) and isn't saved;
    /// nor is one with no golfer in view (owner's clap test, 14 Dec 2026: claps at the desk and while moving
    /// the devices were all saved). Only with the hands seen moving is it saved.
    @Test(arguments: [(seen: false, moved: false), (seen: true, moved: false), (seen: true, moved: true)])
    func heardStrikeIsSavedOnlyIfTheHandsWereSeenMoving(seen: Bool, moved: Bool) async throws {
        let handsMoved = seen && moved
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        for k in 0..<10 where seen {
            let t = 17.5 + Double(k) * 0.25
            let y = moved && k == 7 ? 0.8 : 0.4
            await model.handle(.hands(HandSighting(time: t, x: 0.5, y: y, bodyHeight: 0.6)))
        }
        await model.handle(.impact(20))
        await model.handle(.mediaReached(21.6))
        #expect(model.swings.count == (handsMoved ? 1 : 0))
        #expect(model.status == (handsMoved ? .captured(number: 1) : .listening))
    }

    /// The device's own voice could sound like a strike: strikes heard here while it talks are ignored.
    @Test func strikesHeardWhileTheDeviceTalksAreIgnored() async {
        let speaker = FakeSpeaker()
        let model = await talkingModel(speaker)
        #expect(speaker.said == ["Face-on camera, feet out of the picture"])

        await model.handleSwing(at: 12)                       // Still talking: ignored.
        #expect(model.status == .listening)
        await model.handleSwing(at: 16)                       // Finished talking.
        #expect(model.status == .heard)
    }

    /// Seen on the owner's devices (14 Dec 2026): the iPad, talking, dropped a swing the iPhone heard. The
    /// device that heard it has already checked the golfer swung, so it's saved here too.
    @Test func aStrikeTheOtherDeviceHeardIsSavedWhileThisOneTalks() async {
        let model = await talkingModel(FakeSpeaker())
        await model.otherDeviceCaptured(at: 12, kept: false)
        #expect(model.status == .heard)
    }

    /// A session whose device has just started saying "feet out of the picture", at camera time 11.
    private func talkingModel(_ speaker: FakeSpeaker) async -> SessionModel {
        let model = SessionModel(club: .driver, camera: FakeCamera(), folder: folder, speaker: speaker,
                                 thermalState: { .nominal })
        model.speaksFraming = true
        model.swingView = .faceOn
        await model.start()
        await model.handle(.mediaReached(10))
        await model.handle(.framing(.feetOut))
        await model.handle(.mediaReached(11))
        await model.handle(.framing(.feetOut))
        return model
    }

    /// Each camera keeps its own zoom, between switches and sessions, within what it can do.
    @Test func zoomIsRememberedForEachCamera() async throws {
        let defaults = try #require(UserDefaults(suiteName: "SessionModelTests-zoom"))
        defaults.removePersistentDomain(forName: "SessionModelTests-zoom")
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, defaults: defaults,
                                 thermalState: { .nominal })
        await model.start()
        #expect(model.zoom == 1)                       // Nothing remembered yet: the main camera.

        await model.setZoom(0.2)
        #expect(model.zoom == 0.5)                     // No wider than the ultra-wide.
        await model.switchCamera()
        #expect(model.zoomRange == 1...3 && model.zoom == 1)
        await model.setZoom(2)
        await model.switchCamera()
        #expect(model.zoom == 0.5)
        #expect(await camera.zoom == 0.5)

        let next = SessionModel(club: .driver, camera: FakeCamera(), folder: folder, defaults: defaults,
                                thermalState: { .nominal })
        await next.start()
        #expect(next.zoom == 0.5)
    }

    /// What analysis will need later is saved with each swing: the view, handedness, and how impact was found.
    @Test func eachSwingRecordsHowItWasFilmed() async throws {
        let model = SessionModel(club: .driver, camera: FakeCamera(), folder: folder, thermalState: { .nominal })
        model.swingView = .faceOn
        model.handedness = .left
        await model.start()
        await model.handleSwing(at: 20)
        await model.otherDeviceCaptured(at: 30, kept: false)
        await model.handle(.mediaReached(32))

        #expect(model.swings.map(\.facts.impactSource) == [.heardHere, .heardByOther])
        let facts = try #require(model.swings.first?.facts)
        #expect(facts.view == .faceOn && facts.handedness == .left)
        #expect(facts.golferHeightInFrame == 0.6)        // From the hands seen before the swing.
        #expect(facts.deviceModel?.isEmpty == false)
    }

    @Test func keptSwingIsNamedWithItsClubCameraAndKept() async throws {
        let camera = FakeCamera()
        let model = SessionModel(club: .wedge, side: .front, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handle(.mediaReached(10))
        await model.keepThat()

        let swing = try #require(model.swings.first)
        #expect(swing.url.lastPathComponent.contains("-wedge-front-kept-1-"))
    }

    /// Clips are kept across sessions so range recordings can be copied off later (decision 2026-12-13).
    @Test func startingASessionKeepsEarlierClips() async throws {
        let earlier = try folder.newFile(extension: "mov")
        try Data([1]).write(to: earlier)
        let model = SessionModel(club: .driver, camera: FakeCamera(), folder: folder, thermalState: { .nominal })
        await model.start()
        #expect(FileManager.default.fileExists(atPath: earlier.path(percentEncoded: false)))
    }

    /// Seen on the owner's iPad (13 Dec 2026): video stopped arriving, and three Keep That taps saved the same
    /// old few seconds with no sound. While paused, Keep That must save nothing.
    @Test func keepThatSavesNothingWhileFilmingIsPaused() async {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handle(.mediaReached(10))
        await model.handle(.interrupted)
        #expect(!model.canKeep)
        await model.keepThat()
        #expect(await camera.saved.isEmpty)

        await model.handle(.resumed)
        await model.handle(.mediaReached(12))
        await model.keepThat()
        #expect(await camera.saved.count == 1)
    }

    /// The other device switched camera while a swing was being saved here: follow once it's saved.
    @Test func followingTheOtherDevicesCameraWaitsUntilTheSwingIsSaved() async {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handleSwing(at: 20)
        await model.follow(side: .front)
        #expect(await camera.starts == [.back])

        await model.handle(.mediaReached(21.6))
        #expect(await camera.saved.count == 1)
        #expect(await camera.starts == [.back, .front])
        #expect(model.side == .front)
    }

    @Test func endingMidSwingSavesItWithoutReplay() async throws {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handleSwing(at: 20)
        await model.handle(.mediaReached(20.5))
        await model.end()

        #expect(await camera.saved.map(\.end) == [20.5])
        #expect(model.swings.count == 1)
        #expect(model.replay == nil)
        #expect(model.status == .ended)
        #expect(await camera.stopped)
    }

    @Test func hotDeviceDropsTo120() async {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .serious })
        await model.start()
        await model.handle(.mediaReached(1))
        #expect(model.isWarm)
        #expect(await camera.waitForFrameRate() == 120)
    }

    @Test func switchingRestartsFilmingOnTheOtherCamera() async {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, side: .front, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        #expect(model.canSwitchCamera)
        await model.switchCamera()

        #expect(await camera.starts == [.front, .back])
        #expect(await camera.stopped)
        #expect(model.side == .back)
        #expect(model.status == .listening)
    }

    @Test func noSwitchingWhileASwingIsBeingSaved() async {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handleSwing(at: 20)
        await model.handle(.mediaReached(20.5))
        #expect(!model.canSwitchCamera)
        await model.switchCamera()
        #expect(await camera.starts == [.back])

        await model.handle(.mediaReached(21.6))   // The swing is saved; switching is allowed again.
        #expect(model.canSwitchCamera)
    }

    @Test func deniedCameraExplainsAndOffersSettings() async throws {
        let camera = FakeCamera(startError: .cameraDenied)
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        #expect(model.status == .ended)
        #expect(try #require(model.failure).opensSettings)
    }
}

/// Stands in for the device's voice: records what would have been said.
@MainActor
final class FakeSpeaker: Speaker {
    private(set) var said: [String] = []
    func say(_ text: String) { said.append(text) }
}

/// Stands in for the camera: records what was asked of it and "saves" clips starting 0.1 s before the window.
actor FakeCamera: SwingCamera {
    private(set) var saved: [CaptureRequest] = []
    private(set) var stopped = false
    private(set) var starts: [CameraSide] = []
    private(set) var zoom = 1.0
    private var frameRates: [Double] = []
    private var frameRateWaiter: CheckedContinuation<Double, Never>?
    private let startError: CameraError?

    init(startError: CameraError? = nil) {
        self.startError = startError
    }

    nonisolated var previewSession: AVCaptureSession? { nil }

    func start(frameRate: Double, side: CameraSide) async throws -> AsyncStream<CameraEvent> {
        if let startError { throw startError }
        starts.append(side)
        return AsyncStream { $0.finish() }
    }

    /// Like an iPhone: the back camera zooms out to 0.5×, the front one only in.
    func zoomRange() async -> ClosedRange<Double> { starts.last == .front ? 1...3 : 0.5...3 }

    func setZoom(_ zoom: Double) async -> Double {
        let range = await zoomRange()
        self.zoom = min(max(zoom, range.lowerBound), range.upperBound)
        return self.zoom
    }

    func setFrameRate(_ frameRate: Double) async -> Double {
        frameRates.append(frameRate)
        frameRateWaiter?.resume(returning: frameRate)
        frameRateWaiter = nil
        return frameRate
    }

    /// The model changes frame rate in the background, so the test waits for it.
    func waitForFrameRate() async -> Double {
        if let last = frameRates.last { return last }
        return await withCheckedContinuation { frameRateWaiter = $0 }
    }

    func saveClip(_ request: CaptureRequest, to url: URL) async throws -> SavedClip {
        saved.append(request)
        try Data(repeating: UInt8(request.id % 256), count: 1_000).write(to: url)   // So the clip can be sent.
        return SavedClip(url: url, startTime: request.start - 0.1, bytes: 1_000)
    }

    func stop() async {
        stopped = true
    }
}
