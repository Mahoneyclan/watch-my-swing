// The real camera and microphone: films at up to 240 frames a second, compresses frames as they arrive and
// keeps the last 8 seconds, and listens for the crack of impact. Sound and picture share the camera's clock.
import AVFoundation

final class CameraRecorder: NSObject, SwingCamera, @unchecked Sendable {
    // @unchecked: everything that changes after init is only touched on `queue`.
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.mahoney.watchmyswing.camera")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var camera: AVCaptureDevice?
    private var cameraInput: AVCaptureDeviceInput?
    /// Created and read on the main thread: one made on `queue` kept its first reading and never followed the
    /// device turning, so iPad clips were saved sideways or upside down.
    @MainActor private var rotation: AVCaptureDevice.RotationCoordinator?
    private var encoder: VideoEncoder?
    private var frameRate = FrameRateRule.normal
    private var video = DashcamBuffer<CMSampleBuffer>(keepSeconds: 8)
    private var audio = DashcamBuffer<CMSampleBuffer>(keepSeconds: 8)
    private let microphone = MicrophoneConverter()
    private var detector: ImpactDetector?
    private var expectedNextSound: Double?
    private var events: AsyncStream<CameraEvent>.Continuation?
    private var lastReported = -Double.infinity
    private var reportedEncodeFailure = false
    /// Bumped whenever the encoder is replaced or filming stops, so late frames from an old one are ignored.
    private var encoderGeneration = 0
    private var recentRebuilds: [UInt64] = []
    /// Watches for compressed video stopping while the session looks alive (seen on the iPad, 13 Dec 2026).
    private var watchdog: DispatchSourceTimer?
    private var lastFrameArrival: UInt64 = 0
    private var isStalled = false
    private let framing = FramingReader()
    private var lastFramingCheck: UInt64 = 0
    /// The upright turn for the framing check, refreshed from the main thread twice a second.
    private var framingAngle = 0.0
    private var observers: [NSObjectProtocol] = []

    var previewSession: AVCaptureSession? { session }

    func start(frameRate requested: Double, side: CameraSide) async throws -> AsyncStream<CameraEvent> {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw CameraError.cameraDenied }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CameraError.microphoneDenied }
        let (stream, continuation) = AsyncStream<CameraEvent>.makeStream()
        let (actual, camera): (Double, CameraBox) = try await onQueue {
            self.events = continuation
            try self.configure(side)
            let actual = self.applyFrameRate(requested)
            self.session.startRunning()
            return (actual, CameraBox(device: self.camera))
        }
        await MainActor.run {
            self.rotation = camera.device.map { AVCaptureDevice.RotationCoordinator(device: $0, previewLayer: nil) }
        }
        await onQueue {
            self.watchForInterruptions()
            self.startWatchdog()
        }
        continuation.yield(.started(frameRate: actual))
        return stream
    }

    func setFrameRate(_ requested: Double) async -> Double {
        await onQueue { self.applyFrameRate(requested) }
    }

    func saveClip(_ request: CaptureRequest, to url: URL) async throws -> SavedClip {
        let angle = await MainActor.run { self.rotation?.videoRotationAngleForHorizonLevelCapture ?? 0 }
        let (frames, sounds) = await onQueue {
            (self.video.entries(from: request.start, to: request.end).map { SampleBox(sample: $0.item) },
             self.audio.entries(from: request.start, to: request.end).map { SampleBox(sample: $0.item) })
        }
        guard let first = frames.first else { throw CameraError.nothingFilmed }
        try await ClipWriter.write(video: frames.map(\.sample), audio: sounds.map(\.sample), to: url, rotationAngle: angle)
        let size = try FileManager.default.attributesOfItem(atPath: url.path())[.size] as? Int64
        return SavedClip(url: url, startTime: first.sample.presentationTimeStamp.seconds, bytes: size ?? 0)
    }

    func stop() async {
        await onQueue {
            self.observers.forEach(NotificationCenter.default.removeObserver)
            self.observers = []
            self.watchdog?.cancel()
            self.watchdog = nil
            self.session.stopRunning()
            self.encoder?.finish()
            self.encoder = nil
            self.encoderGeneration += 1
            self.lastReported = -Double.infinity
            self.reportedEncodeFailure = false
            self.isStalled = false
            self.video.removeAll()
            self.audio.removeAll()
            self.detector = nil
            self.events?.finish()
            self.events = nil
        }
    }

    // MARK: Set-up (on the queue)

    private func configure(_ side: CameraSide) throws {
        if camera?.position == side.position { return }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: side.position) else {
            throw CameraError.noCamera
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.inputs.isEmpty {
            try addMicrophoneAndOutputs()
        }
        if let cameraInput { session.removeInput(cameraInput) }
        let newInput = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(newInput) else { throw CameraError.cannotConfigure }
        session.addInput(newInput)
        cameraInput = newInput
        // True left and right on both cameras (owner's choice): the front camera isn't mirrored.
        if let connection = videoOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        guard let format = Self.fastestFullHDFormat(of: camera) else { throw CameraError.cannotConfigure }
        try camera.lockForConfiguration()
        camera.activeFormat = format
        camera.unlockForConfiguration()
        self.camera = camera
    }

    private func addMicrophoneAndOutputs() throws {
        guard let microphone = AVCaptureDevice.default(for: .audio) else { throw CameraError.noMicrophone }
        session.sessionPreset = .inputPriority
        let microphoneInput = try AVCaptureDeviceInput(device: microphone)
        guard session.canAddInput(microphoneInput) else { throw CameraError.cannotConfigure }
        session.addInput(microphoneInput)
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
        for output in [videoOutput, audioOutput] as [AVCaptureOutput] {
            guard session.canAddOutput(output) else { throw CameraError.cannotConfigure }
            session.addOutput(output)
        }
    }

    /// Sets the nearest rate the camera allows at or below the one asked for, and returns it.
    private func applyFrameRate(_ requested: Double) -> Double {
        guard let camera else { return requested }
        let maximum = Self.maxFrameRate(of: camera.activeFormat)
        let rate = min(requested, maximum)
        do {
            try camera.lockForConfiguration()
            let duration = CMTime(value: 1, timescale: CMTimeScale(rate.rounded()))
            camera.activeVideoMinFrameDuration = duration
            camera.activeVideoMaxFrameDuration = duration
            camera.unlockForConfiguration()
        } catch {
            return frameRate
        }
        frameRate = rate
        encoder?.setFrameRate(rate)
        return rate
    }

    private static func fastestFullHDFormat(of camera: AVCaptureDevice) -> AVCaptureDevice.Format? {
        camera.formats
            .filter {
                let size = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                return size.width == 1920 && size.height == 1080
            }
            .max { maxFrameRate(of: $0) < maxFrameRate(of: $1) }
    }

    private static func maxFrameRate(of format: AVCaptureDevice.Format) -> Double {
        format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
    }

    private func watchForInterruptions() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) {
                [weak self] _ in self?.send(.interrupted)
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) {
                [weak self] _ in self?.send(.resumed)
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) {
                [weak self] note in self?.send(.failed(String(describing: note.userInfo?[AVCaptureSessionErrorKey])))
            },
        ]
    }

    /// Twice a second: if no compressed video has arrived for 1.5 s, say filming is paused (so Keep That
    /// can't save stale video) and try to get it going again.
    private func startWatchdog() {
        lastFrameArrival = DispatchTime.now().uptimeNanoseconds
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5)
        timer.setEventHandler { [weak self] in self?.checkVideoIsArriving() }
        timer.resume()
        watchdog = timer
    }

    private func checkVideoIsArriving() {
        Task { @MainActor [weak self] in
            guard let self, let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture else { return }
            self.queue.async { self.framingAngle = angle }
        }
        let silentFor = Double(DispatchTime.now().uptimeNanoseconds - lastFrameArrival) / 1e9
        guard silentFor > 1.5, !isStalled else { return }
        isStalled = true
        events?.yield(.interrupted)
        rebuildEncoder()
        if !session.isRunning && !session.isInterrupted { session.startRunning() }
    }

    /// Throws the encoder away; the next frame makes a fresh one. Gives up only if it keeps failing.
    private func rebuildEncoder() {
        encoder?.finish()
        encoder = nil
        encoderGeneration += 1
        let now = DispatchTime.now().uptimeNanoseconds
        recentRebuilds = recentRebuilds.filter { now - $0 < 5_000_000_000 } + [now]
        if recentRebuilds.count > 3 { reportEncodeFailure() }
    }

    private func send(_ event: CameraEvent) {
        queue.async { self.events?.yield(event) }
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try work() }) }
        }
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }
}

/// A finished media buffer handed between queues.
/// @unchecked: compressed frames and copied sound are never changed after they're made.
struct SampleBox: @unchecked Sendable {
    let sample: CMSampleBuffer
}

/// The camera handed to the main thread, only to set up the rotation coordinator.
/// @unchecked: AVCaptureDevice is thread-safe for reading; nothing here changes it.
private struct CameraBox: @unchecked Sendable {
    let device: AVCaptureDevice?
}

// MARK: Frames and sound arriving (on the queue)

extension CameraRecorder: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput { compress(sample) } else { listen(to: sample) }
    }

    private func compress(_ sample: CMSampleBuffer) {
        guard let image = sample.imageBuffer else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        if now - lastFramingCheck > 500_000_000 {
            lastFramingCheck = now
            framing.check(image, rotationAngle: framingAngle) { [weak self] advice in self?.send(.framing(advice)) }
        }
        if encoder == nil {
            do {
                encoder = try VideoEncoder(width: Int32(CVPixelBufferGetWidth(image)),
                                           height: Int32(CVPixelBufferGetHeight(image)), frameRate: frameRate)
            } catch {
                return reportEncodeFailure()
            }
        }
        guard let encoder else { return }
        let generation = encoderGeneration
        encoder.encode(image, time: sample.presentationTimeStamp, duration: sample.duration) { [weak self] result in
            guard let self else { return }
            self.queue.async { self.handle(result, generation: generation) }
        }
    }

    private func handle(_ result: VideoEncoder.Result, generation: Int) {
        guard generation == encoderGeneration else { return }
        switch result {
        case .compressed(let sample): keep(sample)
        case .dropped: break
        case .failed: rebuildEncoder()
        }
    }

    private func keep(_ compressed: CMSampleBuffer) {
        lastFrameArrival = DispatchTime.now().uptimeNanoseconds
        if isStalled {
            isStalled = false
            events?.yield(.resumed)
        }
        let time = compressed.presentationTimeStamp.seconds
        video.append(time: time, canStart: VideoEncoder.isKeyFrame(compressed), item: compressed)
        if time - lastReported >= 0.1 {
            lastReported = time
            events?.yield(.mediaReached(time))
        }
    }

    private func reportEncodeFailure() {
        guard !reportedEncodeFailure else { return }
        reportedEncodeFailure = true
        events?.yield(.failed("Video frames couldn't be compressed."))
    }

    private func listen(to sample: CMSampleBuffer) {
        guard let (samples, sampleRate) = microphone.monoSamples(from: sample) else { return }
        let time = sample.presentationTimeStamp.seconds
        // The impact finder counts samples to tell the time, so it restarts if the sound skips.
        if detector == nil || abs(time - (expectedNextSound ?? time)) > 0.005 {
            detector = ImpactDetector(sampleRate: sampleRate, startTime: time)
        }
        expectedNextSound = time + Double(samples.count) / sampleRate
        for impact in detector?.process(samples) ?? [] { events?.yield(.impact(impact.time)) }
        if let copy = AudioBufferMaker.sampleBuffer(samples, sampleRate: sampleRate, time: sample.presentationTimeStamp) {
            audio.append(time: time, canStart: true, item: copy)
        }
    }
}
