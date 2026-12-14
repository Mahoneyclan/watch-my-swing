// What a capture session needs from the camera and microphone, as a protocol so the session's logic can be
// tested with a fake. The real one is CameraRecorder.
import AVFoundation

/// Which camera films. Raw values are stored in settings: permanent, never rename.
enum CameraSide: String, CaseIterable, Sendable, Codable {
    case back
    case front

    static let storageKey = "cameraSide"

    var other: CameraSide { self == .back ? .front : .back }
    var position: AVCaptureDevice.Position { self == .back ? .back : .front }
}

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
    /// How well the golfer is framed in the live picture. Sent about four times a second.
    case framing(FramingAdvice)
    /// Where the golfer's hands were in a live frame; sent with the framing advice when the hands were found.
    case hands(HandSighting)
}

struct SavedClip: Sendable, Equatable {
    let url: URL
    /// The camera-clock time of the clip's first frame, so the impact can be found inside the clip.
    let startTime: Double
    let bytes: Int64
    var camera = CameraFacts()
}

enum CameraError: Error, Equatable {
    case cameraDenied
    case microphoneDenied
    case noCamera
    case noMicrophone
    case cannotConfigure
    case nothingFilmed
    case writeFailed(String)
    /// The device has no storage space left for the clip.
    case storageFull(String)
}

protocol SwingCamera: AnyObject, Sendable {
    /// For the live picture; nil in tests.
    var previewSession: AVCaptureSession? { get }
    /// Asks for camera and microphone permission if needed, then starts filming and listening.
    /// Starting again after stop() with the other side switches cameras.
    func start(frameRate: Double, side: CameraSide) async throws -> AsyncStream<CameraEvent>
    /// Returns the frame rate actually set (the camera may not go as high as asked).
    func setFrameRate(_ frameRate: Double) async -> Double
    /// The zoom the current camera allows, as in the Camera app (0.5 = ultra-wide, 1 = main camera).
    func zoomRange() async -> ClosedRange<Double>
    /// Returns the zoom now in use (the camera may not go as far as asked).
    func setZoom(_ zoom: Double) async -> Double
    func saveClip(_ request: CaptureRequest, to url: URL) async throws -> SavedClip
    func stop() async
}
