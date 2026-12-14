// Runs body tracking on a live camera frame four times a second, on its own queue so filming isn't slowed,
// and turns the result into framing advice and where the hands are (for SwingMotion). Only one frame is looked
// at at a time; frames arriving meanwhile are skipped.
import CoreVideo
import ImageIO
import Synchronization
import Vision

final class FramingReader: Sendable {
    private let queue = DispatchQueue(label: "com.mahoney.watchmyswing.framing", qos: .utility)
    private let busy = Mutex(false)
    private let lastCheck = Mutex(-Double.infinity)
    static let everySeconds = 0.25

    /// Call with every frame; one is looked at every quarter second. `time` is the frame's camera-clock time;
    /// `rotationAngle` is the turn that makes the camera's picture upright (0, 90, 180 or 270).
    func offer(_ frame: CVPixelBuffer, time: Double, rotationAngle: Double,
               done: @escaping @Sendable (FramingAdvice, HandSighting?) -> Void) {
        let isDue = lastCheck.withLock { last in
            guard time - last >= Self.everySeconds else { return false }
            last = time
            return true
        }
        guard isDue else { return }
        let alreadyBusy = busy.withLock { busy in
            defer { busy = true }
            return busy
        }
        guard !alreadyBusy else { return }
        let width = Double(CVPixelBufferGetWidth(frame)), height = Double(CVPixelBufferGetHeight(frame))
        let isTurned = Int(rotationAngle.rounded()) % 180 == 90
        let uprightShape = isTurned ? height / width : width / height
        let box = FrameBox(buffer: frame)
        queue.async { [self] in
            defer { busy.withLock { $0 = false } }
            let request = VNDetectHumanBodyPoseRequest()
            let handler = VNImageRequestHandler(cvPixelBuffer: box.buffer,
                                                orientation: Self.orientation(for: rotationAngle))
            // A frame Vision can't read just means no advice this time; the next check is a quarter second away.
            guard (try? handler.perform([request])) != nil else { return }
            let golfer = (request.results ?? []).map(Self.joints).max { Self.size($0) < Self.size($1) } ?? [:]
            done(FramingCheck.advice(for: golfer), Self.hands(of: golfer, at: time, shape: uprightShape))
        }
    }

    /// The midpoint of the wrists the tracker is sure of, with x stretched by the picture's width ÷ height so
    /// both directions are in picture heights. Nil if no wrist or too little of the body was found.
    static func hands(of golfer: [BodyJoint: PoseJoint], at time: Double, shape: Double) -> HandSighting? {
        let sure = golfer.filter { $0.value.confidence >= 0.3 }
        let wrists = [sure[.leftWrist], sure[.rightWrist]].compactMap { $0 }
        guard !wrists.isEmpty, let top = sure.values.map(\.y).max(), let bottom = sure.values.map(\.y).min(),
              top > bottom else { return nil }
        let count = Double(wrists.count)
        return HandSighting(time: time, x: wrists.map(\.x).reduce(0, +) / count * shape,
                            y: wrists.map(\.y).reduce(0, +) / count, bodyHeight: top - bottom)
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
