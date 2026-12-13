// Runs body tracking on one live camera frame, on its own queue so filming isn't slowed, and turns the
// result into framing advice. Only one frame is looked at at a time; frames arriving meanwhile are skipped.
import CoreVideo
import ImageIO
import Synchronization
import Vision

final class FramingReader: Sendable {
    private let queue = DispatchQueue(label: "com.mahoney.watchmyswing.framing", qos: .utility)
    private let busy = Mutex(false)

    /// `rotationAngle` is the turn that makes the camera's picture upright (0, 90, 180 or 270).
    func check(_ frame: CVPixelBuffer, rotationAngle: Double, done: @escaping @Sendable (FramingAdvice) -> Void) {
        let alreadyBusy = busy.withLock { busy in
            defer { busy = true }
            return busy
        }
        guard !alreadyBusy else { return }
        let box = FrameBox(buffer: frame)
        queue.async { [self] in
            defer { busy.withLock { $0 = false } }
            let request = VNDetectHumanBodyPoseRequest()
            let handler = VNImageRequestHandler(cvPixelBuffer: box.buffer,
                                                orientation: Self.orientation(for: rotationAngle))
            // A frame Vision can't read just means no advice this time; the next check is half a second away.
            guard (try? handler.perform([request])) != nil else { return }
            let golfer = (request.results ?? []).map(Self.joints).max { Self.size($0) < Self.size($1) } ?? [:]
            done(FramingCheck.advice(for: golfer))
        }
    }

    static func orientation(for angle: Double) -> CGImagePropertyOrientation {
        switch Int(angle.rounded()) {
        case 90: .right
        case 180: .down
        case 270: .left
        default: .up
        }
    }

    /// The biggest person in the picture is taken to be the golfer; people walking past are smaller.
    private static func size(_ joints: [BodyJoint: PoseJoint]) -> Double {
        let xs = joints.values.map(\.x), ys = joints.values.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return 0 }
        return (maxX - minX) * (maxY - minY)
    }

    private static func joints(_ body: VNHumanBodyPoseObservation) -> [BodyJoint: PoseJoint] {
        guard let points = try? body.recognizedPoints(.all) else { return [:] }
        var joints: [BodyJoint: PoseJoint] = [:]
        for joint in BodyJoint.allCases {
            guard let point = points[VisionBodyPoseReader.visionName(joint)], point.confidence > 0.1 else { continue }
            joints[joint] = PoseJoint(x: point.location.x, y: point.location.y, confidence: Double(point.confidence))
        }
        return joints
    }
}

/// A camera frame handed to the framing queue. @unchecked: the frame is only read, never changed.
private struct FrameBox: @unchecked Sendable {
    let buffer: CVPixelBuffer
}
