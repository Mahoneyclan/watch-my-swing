// What a capture session needs from the camera and microphone, as a protocol so the session's logic can be
// tested with a fake. The real one is CameraRecorder.
import AVFoundation

enum CameraEvent: Sendable, Equatable {
    /// Filming has begun, at this many frames a second.
    case started(frameRate: Double)
    /// The crack of impact was heard at this time (seconds, on the camera's clock).
    case impact(Double)
    /// Video has been recorded up to this time. Sent about ten times a second.
    case mediaReached(Double)
    /// Something else is using the camera (a call, another app); filming resumes by itself afterwards.
    case interrupted
    case resumed
    /// Filming stopped and couldn't restart. Technical detail for "Details".
    case failed(String)
}

struct SavedClip: Sendable, Equatable {
    let url: URL
    /// The camera-clock time of the clip's first frame, so the impact can be found inside the clip.
    let startTime: Double
    let bytes: Int64
}

enum CameraError: Error, Equatable {
    case cameraDenied
    case microphoneDenied
    case noCamera
    case noMicrophone
    case cannotConfigure
    case nothingFilmed
    case writeFailed(String)
}

protocol SwingCamera: AnyObject, Sendable {
    /// For the live picture; nil in tests.
    var previewSession: AVCaptureSession? { get }
    /// Asks for camera and microphone permission if needed, then starts filming and listening.
    func start(frameRate: Double) async throws -> AsyncStream<CameraEvent>
    /// Returns the frame rate actually set (the camera may not go as high as asked).
    func setFrameRate(_ frameRate: Double) async -> Double
    func saveClip(_ request: CaptureRequest, to url: URL) async throws -> SavedClip
    func stop() async
}
