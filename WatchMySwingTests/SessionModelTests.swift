// Checks a session from the camera's point of view, with a fake camera standing in for the real one.
import AVFoundation
import Foundation
import Testing
@testable import WatchMySwing

@MainActor
struct SessionModelTests {
    private let folder = WorkingFolder(name: "SessionModelTests")

    @Test func heardSwingIsSavedAndReplayedWithItsClub() async throws {
        let camera = FakeCamera()
        let model = SessionModel(club: .midIron, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handle(.impact(20))
        #expect(model.status == .heard)
        await model.handle(.mediaReached(21.0))
        #expect(model.swings.isEmpty)
        await model.handle(.mediaReached(21.6))

        #expect(await camera.saved == [CaptureRequest(id: 1, start: 17, end: 21.5, impact: 20)])
        let swing = try #require(model.swings.first)
        #expect(swing.club == .midIron)
        #expect(abs(try #require(swing.impactInClip) - 3.1) < 1e-9)
        #expect(model.replay == swing)
        #expect(model.status == .captured(number: 1))
        model.replayFinished()
        #expect(model.status == .listening)
    }

    @Test func endingMidSwingSavesItWithoutReplay() async throws {
        let camera = FakeCamera()
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        await model.handle(.impact(20))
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

    @Test func deniedCameraExplainsAndOffersSettings() async throws {
        let camera = FakeCamera(startError: .cameraDenied)
        let model = SessionModel(club: .driver, camera: camera, folder: folder, thermalState: { .nominal })
        await model.start()
        #expect(model.status == .ended)
        #expect(try #require(model.failure).opensSettings)
    }
}

/// Stands in for the camera: records what was asked of it and "saves" clips starting 0.1 s before the window.
private actor FakeCamera: SwingCamera {
    private(set) var saved: [CaptureRequest] = []
    private(set) var stopped = false
    private var frameRates: [Double] = []
    private var frameRateWaiter: CheckedContinuation<Double, Never>?
    private let startError: CameraError?

    init(startError: CameraError? = nil) {
        self.startError = startError
    }

    nonisolated var previewSession: AVCaptureSession? { nil }

    func start(frameRate: Double) async throws -> AsyncStream<CameraEvent> {
        if let startError { throw startError }
        return AsyncStream { $0.finish() }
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
        return SavedClip(url: url, startTime: request.start - 0.1, bytes: 1_000)
    }

    func stop() async {
        stopped = true
    }
}
