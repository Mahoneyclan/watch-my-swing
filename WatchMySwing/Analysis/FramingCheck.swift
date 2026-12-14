// Checks the golfer is well framed before swinging: head and both feet inside the picture with some space,
// and roughly centred. Gives one plain instruction to fix the most important problem.
// Positions are 0–1 across the upright picture, from the bottom-left corner (Apple Vision's convention).

/// Raw values are stored with each swing: never rename.
enum FramingAdvice: String, Equatable, Sendable {
    case ok
    case noGolfer
    case feetOut
    case headOut
    /// The golfer is near this edge of the picture.
    case nearLeftEdge
    case nearRightEdge

    var message: String {
        switch self {
        case .ok: "Framing OK"
        case .noGolfer: "Can't see a golfer yet: stand at the ball, facing the camera or side-on"
        case .feetOut: "Feet out of the picture: tilt the camera down or move it back"
        case .headOut: "Head out of the picture: tilt the camera up or move it back"
        case .nearLeftEdge: "Aim the camera a little left: the golfer is near the edge"
        case .nearRightEdge: "Aim the camera a little right: the golfer is near the edge"
        }
    }
}

enum FramingCheck {
    static let minConfidence = 0.3
    /// Space to leave between the body and the picture's edge, as a share of the picture.
    static let edgeMargin = 0.05
    /// Space under the feet: they must always be clearly visible.
    static let floorMargin = 0.06

    static func advice(for joints: [BodyJoint: PoseJoint]) -> FramingAdvice {
        let seen = joints.filter { $0.value.confidence >= minConfidence }
        guard seen.count >= 6 else { return .noGolfer }
        let ankles = [seen[.leftAnkle], seen[.rightAnkle]].compactMap { $0 }
        // Two feet are needed: a missing ankle usually means that foot is out of the picture.
        if ankles.count < 2 || ankles.contains(where: { $0.y < floorMargin }) { return .feetOut }
        // A body seen without its head: the head is out of the picture (a low camera looking up).
        guard let head = seen[.nose] ?? seen[.neck], head.y <= 1 - edgeMargin * 2 else { return .headOut }
        if seen.values.contains(where: { $0.x < edgeMargin }) { return .nearLeftEdge }
        if seen.values.contains(where: { $0.x > 1 - edgeMargin }) { return .nearRightEdge }
        return .ok
    }
}
