// Checks the framing advice: feet and head in the picture with space, and the golfer away from the edges.
import Testing
@testable import WatchMySwing

struct FramingCheckTests {
    /// A golfer standing in the middle of the picture, feet well above the bottom edge.
    private static let centred: [BodyJoint: PoseJoint] = [
        .nose: PoseJoint(x: 0.5, y: 0.75, confidence: 0.9), .neck: PoseJoint(x: 0.5, y: 0.7, confidence: 0.9),
        .leftShoulder: PoseJoint(x: 0.45, y: 0.68, confidence: 0.9), .rightShoulder: PoseJoint(x: 0.55, y: 0.68, confidence: 0.9),
        .root: PoseJoint(x: 0.5, y: 0.45, confidence: 0.9),
        .leftKnee: PoseJoint(x: 0.46, y: 0.3, confidence: 0.9), .rightKnee: PoseJoint(x: 0.54, y: 0.3, confidence: 0.9),
        .leftAnkle: PoseJoint(x: 0.44, y: 0.15, confidence: 0.9), .rightAnkle: PoseJoint(x: 0.56, y: 0.15, confidence: 0.9),
    ]

    private static func moved(_ joint: BodyJoint, x: Double? = nil, y: Double? = nil) -> [BodyJoint: PoseJoint] {
        var joints = centred
        let old = centred[joint]!
        joints[joint] = PoseJoint(x: x ?? old.x, y: y ?? old.y, confidence: old.confidence)
        return joints
    }

    @Test func aWellFramedGolferIsOK() {
        #expect(FramingCheck.advice(for: Self.centred) == .ok)
    }

    /// Seen at the range (13 Dec 2026): the back foot was at the very edge of the iPhone's picture.
    @Test(arguments: [
        (moved(.rightAnkle, y: 0.02), FramingAdvice.feetOut),
        (moved(.nose, y: 0.97), .headOut),
        (moved(.leftAnkle, x: 0.02), .nearLeftEdge),
        (moved(.rightShoulder, x: 0.98), .nearRightEdge),
    ])
    func problemsGetThePlainFix(joints: [BodyJoint: PoseJoint], expected: FramingAdvice) {
        #expect(FramingCheck.advice(for: joints) == expected)
    }

    @Test func aFootTheTrackerCannotSeeCountsAsOutOfThePicture() {
        var joints = Self.centred
        joints[.leftAnkle] = nil
        #expect(FramingCheck.advice(for: joints) == .feetOut)
    }

    /// Seen on the owner's iPad (14 Dec 2026): sitting low and looking up, it cut off the golfer's head, and
    /// kept saying "can't see you yet" while the rest of the body was in view.
    @Test func aBodyWithItsHeadCutOffIsAskedToFitTheHeadIn() {
        var joints = Self.centred
        joints[.nose] = nil
        joints[.neck] = nil
        #expect(FramingCheck.advice(for: joints) == .headOut)
    }

    @Test func nobodyInThePictureAsksForTheGolfer() {
        #expect(FramingCheck.advice(for: [:]) == .noGolfer)
    }
}
