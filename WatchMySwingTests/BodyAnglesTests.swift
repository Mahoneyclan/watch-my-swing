// Checks the body angles for the swing report: the 13 Dec range swing from behind gives the spine tilt the
// frames show, bends are measured true to the picture's shape, unsure joints are left out, and the table
// lines up each angle under its moment.
import CoreGraphics
import Testing
@testable import WatchMySwing

struct BodyAnglesTests {
    private func pose(at time: Double, in poses: [PoseSample]) throws -> PoseSample {
        try #require(poses.min { abs($0.time - time) < abs($1.time - time) })
    }

    private func degrees(_ name: String, in angles: [BodyAngle]) -> Double? {
        angles.first { $0.name == name }?.degrees
    }

    /// From the frames (14 Dec prototype, checked by eye): spine about 38° forward at address, 28–29° at impact.
    @Test func rangeSwingFromBehindHasTheSpineTiltTheFramesShow() throws {
        let poses = try TestData.poses("poses-driver-range-behind")
        let address = BodyAngles.angles(in: try pose(at: 2.1, in: poses), view: .downTheLine, handedness: .right,
                                        aspect: 9.0 / 16)
        let impact = BodyAngles.angles(in: try pose(at: 3.236, in: poses), view: .downTheLine, handedness: .right,
                                       aspect: 9.0 / 16)
        #expect((34...41).contains(try #require(degrees("Spine tilt", in: address))))
        #expect((24...32).contains(try #require(degrees("Spine tilt", in: impact))))
        #expect(degrees("Left knee", in: address) != nil)
        #expect(degrees("Shoulder tilt", in: address) == nil)   // A face-on angle: not from behind.
    }

    private func joint(_ x: Double, _ y: Double, _ confidence: Double = 0.9) -> PoseJoint {
        PoseJoint(x: x, y: y, confidence: confidence)
    }

    /// A bent left arm (90°) and a straight right one, face-on. In a picture twice as wide as tall, the left arm's
    /// points are 0.25 apart across and 0.5 up: a right angle once the shape is allowed for.
    private func arms(elbowConfidence: Double = 0.9) -> PoseSample {
        PoseSample(time: 0, joints: [
            .leftShoulder: joint(0.25, 0.5), .leftElbow: joint(0.5, 0.5, elbowConfidence), .leftWrist: joint(0.5, 1.0),
            .rightShoulder: joint(0.25, 0.4), .rightElbow: joint(0.5, 0.4), .rightWrist: joint(0.75, 0.4),
        ])
    }

    @Test func bendsAreTrueToThePicturesShape() throws {
        let angles = BodyAngles.angles(in: arms(), view: .faceOn, handedness: nil, aspect: 2)
        #expect(abs(try #require(degrees("Left arm", in: angles)) - 90) < 0.001)
        #expect(abs(try #require(degrees("Right arm", in: angles)) - 180) < 0.001)
        let rightHanded = BodyAngles.angles(in: arms(), view: .faceOn, handedness: .right, aspect: 2)
        #expect(rightHanded.map(\.name).contains("Lead arm"))
        #expect(!rightHanded.map(\.name).contains("Right arm"))
    }

    @Test func unsureJointsAreLeftOut() {
        let angles = BodyAngles.angles(in: arms(elbowConfidence: 0.3), view: .faceOn, handedness: nil, aspect: 2)
        #expect(degrees("Left arm", in: angles) == nil)
        #expect(degrees("Right arm", in: angles) != nil)
        #expect(BodyAngles.angles(in: arms(), view: nil, handedness: nil, aspect: 2).isEmpty)
    }

    @Test func tableLinesUpEachAngleUnderItsMoment() {
        func angle(_ name: String, _ degrees: Double) -> BodyAngle {
            BodyAngle(name: name, degrees: degrees, kind: .fromUpright, points: [.zero, CGPoint(x: 0, y: 1)])
        }
        let table = AngleTable(columns: ["Address", "Top"], clips: [
            ("Down-the-line", [[angle("Spine tilt", 38)], [angle("Spine tilt", 34), angle("Left knee", 160)]]),
            ("Face-on", [[], []]),
        ])
        #expect(table.sections == [AngleTable.Section(title: "Down-the-line", rows: [
            .init(name: "Spine tilt", degrees: [38, 34]), .init(name: "Left knee", degrees: [nil, 160]),
        ])])
    }
}
