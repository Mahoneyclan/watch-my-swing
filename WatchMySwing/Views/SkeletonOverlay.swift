// The body tracking lines drawn over a video on the review screen: shoulders, spine, hips, arms and legs at
// the frame showing. Placed exactly where the player puts the picture, framed or whole.
import SwiftUI

struct SkeletonOverlay: View {
    let pose: PoseSample?
    /// The upright picture's width ÷ height.
    let aspect: Double
    let framing: GolferFraming?

    private nonisolated static let bones: [(BodyJoint, BodyJoint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip), (.neck, .root),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
    ]
    private nonisolated static let minConfidence = 0.3

    var body: some View {
        Canvas { context, size in
            guard let pose else { return }
            let skeleton = Self.skeleton(pose, in: Self.pictureRect(in: size, aspect: aspect, framing: framing))
            context.stroke(skeleton.lines, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(skeleton.lines, with: .color(.yellow), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            if let head = skeleton.head {
                context.stroke(Path(ellipseIn: CGRect(x: head.x - 7, y: head.y - 7, width: 14, height: 14)),
                               with: .color(.yellow), lineWidth: 2.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The lines and head position for `pose` on a picture placed at `picture`. Also used for the shared photos.
    nonisolated static func skeleton(_ pose: PoseSample, in picture: CGRect) -> (lines: Path, head: CGPoint?) {
        func place(_ joint: BodyJoint) -> CGPoint? {
            guard let found = pose.joints[joint], found.confidence >= minConfidence else { return nil }
            // Vision measures from the bottom-left; the screen from the top-left.
            return CGPoint(x: picture.minX + found.x * picture.width, y: picture.minY + (1 - found.y) * picture.height)
        }
        var lines = Path()
        for (from, to) in bones {
            guard let start = place(from), let end = place(to) else { continue }
            lines.move(to: start)
            lines.addLine(to: end)
        }
        return (lines, place(.nose))
    }

    /// Matches PlayerUIView: the framing's placement, or the whole picture fitted and centred.
    nonisolated static func pictureRect(in size: CGSize, aspect: Double, framing: GolferFraming?) -> CGRect {
        if let framing { return framing.pictureRect(in: size) }
        guard size.width > 0, size.height > 0, aspect > 0 else { return CGRect(origin: .zero, size: size) }
        let width = min(size.width, size.height * aspect)
        let height = width / aspect
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}
