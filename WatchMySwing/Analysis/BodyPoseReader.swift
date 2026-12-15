// Finds body joints through a clip with Apple's on-device body tracking (Vision).
// Behind a protocol so tests can use recorded joint positions instead.
import AVFoundation
import Vision

protocol BodyPoseSource: Sendable {
    func poses(in url: URL, every interval: Double) async throws -> [PoseSample]
    /// Only the part of the clip from `start` to `end` seconds (nil: to the end).
    func poses(in url: URL, every interval: Double, from start: Double, until end: Double?) async throws -> [PoseSample]
}

extension BodyPoseSource {
    /// For recorded poses: the whole clip's, trimmed.
    func poses(in url: URL, every interval: Double, from start: Double, until end: Double?) async throws -> [PoseSample] {
        try await poses(in: url, every: interval).filter { $0.time >= start && $0.time <= (end ?? .infinity) }
    }
}

struct VisionBodyPoseReader: BodyPoseSource {
    func poses(in url: URL, every interval: Double) async throws -> [PoseSample] {
        try await poses(in: url, every: interval, from: 0, until: nil)
    }

    @concurrent
    func poses(in url: URL, every interval: Double, from start: Double, until limit: Double?) async throws -> [PoseSample] {
        let asset = AVURLAsset(url: url)
        let duration = min(try await asset.load(.duration).seconds, limit ?? .infinity)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        let tolerance = CMTime(seconds: interval / 2, preferredTimescale: 60_000)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let times = stride(from: max(0, start), to: duration, by: interval).map { CMTime(seconds: $0, preferredTimescale: 60_000) }
        var result: [PoseSample] = []
        for await frame in generator.images(for: times) {
            try Task.checkCancellation()
            // A frame that can't be decoded is skipped: the swing finder works from the frames around it.
            guard let image = try? frame.image, let time = try? frame.actualTime else { continue }
            result.append(PoseSample(time: time.seconds, joints: try Self.joints(in: image)))
        }
        return result
    }

    private static func joints(in image: CGImage) throws -> [BodyJoint: PoseJoint] {
        let request = VNDetectHumanBodyPoseRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let body = request.results?.first else { return [:] }
        let points = try body.recognizedPoints(.all)
        var joints: [BodyJoint: PoseJoint] = [:]
        for joint in BodyJoint.allCases {
            guard let point = points[visionName(joint)], point.confidence > 0.1 else { continue }
            joints[joint] = PoseJoint(x: point.location.x, y: point.location.y, confidence: Double(point.confidence))
        }
        return joints
    }

    static func visionName(_ joint: BodyJoint) -> VNHumanBodyPoseObservation.JointName {
        switch joint {
        case .nose: .nose
        case .neck: .neck
        case .leftShoulder: .leftShoulder
        case .rightShoulder: .rightShoulder
        case .leftElbow: .leftElbow
        case .rightElbow: .rightElbow
        case .leftWrist: .leftWrist
        case .rightWrist: .rightWrist
        case .leftHip: .leftHip
        case .rightHip: .rightHip
        case .root: .root
        case .leftKnee: .leftKnee
        case .rightKnee: .rightKnee
        case .leftAnkle: .leftAnkle
        case .rightAnkle: .rightAnkle
        }
    }
}
