// Body joint positions found in one video frame.
// Positions are 0–1 across the picture, measured from the bottom-left corner (Apple Vision's convention).

enum BodyJoint: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case nose, neck
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case leftHip, rightHip, root, leftKnee, rightKnee, leftAnkle, rightAnkle
}

struct PoseJoint: Codable, Sendable, Equatable {
    let x: Double
    let y: Double
    let confidence: Double
}

struct PoseSample: Codable, Sendable, Equatable {
    /// Seconds, in the clip's own timeline.
    let time: Double
    let joints: [BodyJoint: PoseJoint]
}
