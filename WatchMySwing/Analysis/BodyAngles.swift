// Body angles at one moment of the swing, from one clip's body tracking, for the swing report: drawn on the
// photos and listed in a table. Each view shows only the angles it can see. These are 2D angles in this
// camera's picture, best for comparing your own swings rather than against tour numbers.
import CoreGraphics

struct BodyAngle: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// The angle at the middle point between the lines to the two others (180° is straight).
        case bend
        /// How far the line between the two points leans from upright.
        case fromUpright
        /// How far the line between the two points tilts from level.
        case fromLevel
    }

    let name: String
    let degrees: Double
    let kind: Kind
    /// Positions in the picture, Vision's 0–1 from the bottom-left. Bend: end, corner, end. Others: two points.
    let points: [CGPoint]
}

enum BodyAngles {
    static let minConfidence = 0.5

    static func angles(in pose: PoseSample, view: SwingView?, handedness: Handedness?, aspect: Double) -> [BodyAngle] {
        let reader = Reader(pose: pose, aspect: aspect)
        switch view {
        case .downTheLine:
            return [reader.fromUpright("Spine tilt", from: [.leftHip, .rightHip], to: [.leftShoulder, .rightShoulder]),
                    reader.bend("Hip hinge", [.leftShoulder, .rightShoulder], [.leftHip, .rightHip], [.leftKnee, .rightKnee]),
                    reader.bend("Left knee", [.leftHip], [.leftKnee], [.leftAnkle]),
                    reader.bend("Right knee", [.rightHip], [.rightKnee], [.rightAnkle])].compactMap { $0 }
        case .faceOn:
            let arms: [(String, BodyJoint, BodyJoint, BodyJoint)] = switch handedness {
            case .right: [("Lead arm", .leftShoulder, .leftElbow, .leftWrist)]
            case .left: [("Lead arm", .rightShoulder, .rightElbow, .rightWrist)]
            case nil: [("Left arm", .leftShoulder, .leftElbow, .leftWrist), ("Right arm", .rightShoulder, .rightElbow, .rightWrist)]
            }
            return ([reader.fromLevel("Shoulder tilt", .leftShoulder, .rightShoulder),
                     reader.fromLevel("Hip tilt", .leftHip, .rightHip),
                     reader.fromUpright("Side bend", from: [.leftHip, .rightHip], to: [.leftShoulder, .rightShoulder])]
                    + arms.map { reader.bend($0.0, [$0.1], [$0.2], [$0.3]) }).compactMap { $0 }
        case nil:
            return []
        }
    }

    private struct Reader {
        let pose: PoseSample
        let aspect: Double

        /// The mean of `joints` in Vision's units, if every one is tracked surely enough.
        func point(_ joints: [BodyJoint]) -> CGPoint? {
            let found = joints.compactMap { pose.joints[$0] }.filter { $0.confidence >= minConfidence }
            guard found.count == joints.count, !found.isEmpty else { return nil }
            let count = Double(found.count)
            return CGPoint(x: found.map(\.x).reduce(0, +) / count, y: found.map(\.y).reduce(0, +) / count)
        }

        /// In picture proportions, so angles are true to the picture's shape.
        func scaled(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * aspect, y: point.y) }

        func bend(_ name: String, _ a: [BodyJoint], _ corner: [BodyJoint], _ b: [BodyJoint]) -> BodyAngle? {
            guard let p = point(a), let c = point(corner), let q = point(b) else { return nil }
            let u = scaled(p), v = scaled(c), w = scaled(q)
            let first = atan2(u.y - v.y, u.x - v.x), second = atan2(w.y - v.y, w.x - v.x)
            var degrees = abs(first - second) * 180 / .pi
            if degrees > 180 { degrees = 360 - degrees }
            return BodyAngle(name: name, degrees: degrees, kind: .bend, points: [p, c, q])
        }

        func fromUpright(_ name: String, from low: [BodyJoint], to high: [BodyJoint]) -> BodyAngle? {
            guard let p = point(low), let q = point(high) else { return nil }
            let u = scaled(p), w = scaled(q)
            guard w.y > u.y else { return nil }
            return BodyAngle(name: name, degrees: atan2(abs(w.x - u.x), w.y - u.y) * 180 / .pi, kind: .fromUpright,
                             points: [p, q])
        }

        func fromLevel(_ name: String, _ a: BodyJoint, _ b: BodyJoint) -> BodyAngle? {
            guard let p = point([a]), let q = point([b]) else { return nil }
            let u = scaled(p), w = scaled(q)
            guard abs(w.x - u.x) > 0.001 else { return nil }
            return BodyAngle(name: name, degrees: atan(abs(w.y - u.y) / abs(w.x - u.x)) * 180 / .pi, kind: .fromLevel,
                             points: [p, q])
        }
    }
}

/// The report's table: one section per view, a row per angle, a column per moment.
struct AngleTable: Equatable {
    struct Row: Equatable {
        let name: String
        let degrees: [Double?]
    }

    struct Section: Equatable {
        let title: String
        let rows: [Row]
    }

    let columns: [String]
    let sections: [Section]

    /// `angles[moment]` for each clip, titled by its view.
    init(columns: [String], clips: [(title: String, angles: [[BodyAngle]])]) {
        self.columns = columns
        sections = clips.compactMap { clip in
            var names: [String] = []
            for angle in clip.angles.joined() where !names.contains(angle.name) { names.append(angle.name) }
            guard !names.isEmpty else { return nil }
            return Section(title: clip.title, rows: names.map { name in
                Row(name: name, degrees: clip.angles.map { moment in moment.first { $0.name == name }?.degrees })
            })
        }
    }
}
