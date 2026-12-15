// Checks the swing measures: the owner's 13 Dec range driver swing from behind gives the tempo and posture
// change the prototype found by eye, face-on sway reads the target side from the swing itself, and unsure
// tracking says "couldn't measure" rather than a number.
import Foundation
import Testing
@testable import WatchMySwing

private struct RecordedPoses: BodyPoseSource {
    let samples: [PoseSample]
    func poses(in url: URL, every interval: Double) async throws -> [PoseSample] { samples }
}

/// The owner's iPhone filmed upright: 1080 × 1920.
private struct UprightPhone: ClipShapeSource {
    func aspect(of url: URL) async throws -> Double { 9.0 / 16 }
}

struct BodyMeasuresTests {
    private func swing(view: SwingView?, other: CapturedSwing.OtherAngle? = nil) -> CapturedSwing {
        var swing = CapturedSwing(id: 0, number: 1, url: URL(filePath: "/s/a.mov"), club: .driver, side: .back,
                                  kept: false, impactInClip: 3.236, bytes: 1, moment: 20, momentInClip: 3.236,
                                  otherAngle: other)
        swing.facts.view = view
        return swing
    }

    private func value(_ name: String, in analysis: SwingAnalysis) -> Double? {
        guard case .value(let value, _) = analysis.measures.first(where: { $0.name == name })?.result else { return nil }
        return value
    }

    /// Checked by eye on the video (15 Dec): club starts back about 2.38 s, top about 2.9 s, impact about
    /// 3.22 s: tempo about 1.8 to 1. (The 14 Dec prototype's 2.4 to 1 started the backswing too early.)
    /// Spine 38° at address to 29° at impact: about 9° more upright, as the frames show.
    @Test func rangeDriverFromBehindMatchesThePrototype() async throws {
        let analyzer = BodyMeasures(poses: RecordedPoses(samples: try TestData.poses("poses-driver-range-behind")),
                                    shapes: UprightPhone())
        let analysis = try await analyzer.analyse(AnalysisInput(swing: swing(view: .downTheLine)))

        let tempo = try #require(value(SwingMeasureMaths.Name.tempo, in: analysis))
        #expect((1.6...2.0).contains(tempo), "tempo \(tempo), phases \(String(describing: analysis.tracks?.first?.phases))")
        let stoodUp = try #require(value(SwingMeasureMaths.Name.spineTiltChange, in: analysis))
        #expect((6...12).contains(stoodUp))
        #expect(value(SwingMeasureMaths.Name.headHeightImpact, in: analysis) != nil)
        #expect(!analysis.measures.contains { $0.name == SwingMeasureMaths.Name.hipSwayImpact })
        let phases = try #require(analysis.tracks?.first?.phases)
        let finish = try #require(phases.finish)
        #expect(finish > phases.impact + 0.25)
        #expect(SwingTips.headline(for: analysis).hasPrefix("Tempo"), "\(SwingTips.headline(for: analysis)) \(stoodUp)")
    }

    /// 15 Dec, iPhone on the ground at an angle (owner: "need to cope with being on floor"). From there the hands
    /// come through impact well ahead of where they were at address. By eye: takeaway about 2.0–2.2 s, top
    /// about 2.7 s, impact (sound) 3.06 s.
    @Test func floorCameraAtAnAngleStillFindsTheSwing() async throws {
        var floor = CapturedSwing(id: 0, number: 3, url: URL(filePath: "/s/a.mov"), club: .longIron, side: .front,
                                  kept: false, impactInClip: 3.064, bytes: 1, moment: 20, momentInClip: 3.064)
        floor.facts.view = .downTheLine
        let analyzer = BodyMeasures(poses: RecordedPoses(samples: try TestData.poses("poses-longiron-floor-angled")),
                                    shapes: UprightPhone())
        let analysis = try await analyzer.analyse(AnalysisInput(swing: floor))

        let phases = try #require(analysis.tracks?.first?.phases)
        #expect((1.9...2.25).contains(phases.address), "address \(phases.address)")
        #expect((2.6...2.85).contains(phases.top), "top \(phases.top)")
        #expect(abs(phases.impact - 3.064) < 0.001)
        #expect(value(SwingMeasureMaths.Name.tempo, in: analysis) != nil)
    }

    /// The other device's clip is the other view, with impact carried across by the shared moment.
    @Test func theOtherClipIsTheOtherViewAndFindsImpactByTheSharedMoment() {
        let input = AnalysisInput(swing: swing(view: .faceOn,
                                               other: .init(url: URL(filePath: "/s/b.mov"), momentInClip: 2.9)))
        #expect(BodyMeasures.view(of: 1, in: input) == .downTheLine)
        #expect(BodyMeasures.impact(of: 1, in: input) == 2.9)
        #expect(BodyMeasures.view(of: 1, in: AnalysisInput(swing: swing(view: nil))) == nil)
    }

    // MARK: Face-on sway, from three made-up readings: address, top, impact

    private func joint(_ x: Double, _ y: Double, _ confidence: Double = 0.9) -> PoseJoint {
        PoseJoint(x: x, y: y, confidence: confidence)
    }

    /// Target to the right (+x). Hands go away from it by the top; hips move 0.05 toward it by impact,
    /// half a hip-width. `mirrored` flips the picture, as the front camera's video can be.
    private func faceOnPoses(mirrored: Bool, hipConfidence: Double = 0.9) -> [PoseSample] {
        func x(_ value: Double) -> Double { mirrored ? 1 - value : value }
        func pose(_ time: Double, hands: Double, hips: Double) -> PoseSample {
            PoseSample(time: time, joints: [
                .leftWrist: joint(x(hands), 0.5), .rightWrist: joint(x(hands), 0.5),
                .leftHip: joint(x(hips - 0.05), 0.5, hipConfidence), .rightHip: joint(x(hips + 0.05), 0.5, hipConfidence),
                .nose: joint(x(0.5), 0.8), .leftAnkle: joint(x(0.45), 0.2), .rightAnkle: joint(x(0.55), 0.2),
            ])
        }
        return [pose(0, hands: 0.5, hips: 0.5), pose(1, hands: 0.38, hips: 0.5), pose(1.3, hands: 0.5, hips: 0.55)]
    }

    private let phases = SwingPhases(address: 0, top: 1, impact: 1.3)

    @Test(arguments: [false, true])
    func hipsMovingTowardTheTargetReadPositiveEitherWayRound(mirrored: Bool) throws {
        let clip = TrackedClip(poses: faceOnPoses(mirrored: mirrored), aspect: 1, view: .faceOn)
        let measures = SwingMeasureMaths.measures(for: clip, phases: phases)
        let impact = try #require(measures.first { $0.name == SwingMeasureMaths.Name.hipSwayImpact })
        guard case .value(let widths, "hipWidths") = impact.result else { Issue.record("no reading"); return }
        #expect(abs(widths - 0.5) < 0.001)
        #expect(abs((tempo(in: measures) ?? 0) - 1 / 0.3) < 0.001)
    }

    @Test func unsureTrackingSaysCouldNotMeasure() throws {
        let clip = TrackedClip(poses: faceOnPoses(mirrored: false, hipConfidence: 0.3), aspect: 1, view: .faceOn)
        let measures = SwingMeasureMaths.measures(for: clip, phases: phases)
        let impact = try #require(measures.first { $0.name == SwingMeasureMaths.Name.hipSwayImpact })
        #expect(impact.confidence == nil)
        guard case .couldNotMeasure = impact.result else { Issue.record("measured from unsure tracking"); return }
        #expect(SwingTips.note(for: impact).reading == SwingTips.couldNotMeasure)
    }

    /// The 15 Dec practice swing read a head rise of 58% of the owner's height: impossible, so not shown.
    @Test func impossibleReadingsAreNotShown() throws {
        var poses = faceOnPoses(mirrored: false)
        let last = poses.removeLast()
        var joints = last.joints
        joints[.nose] = joint(0.5, 0.8 + 0.6 * 0.58)
        poses.append(PoseSample(time: last.time, joints: joints))
        let measures = SwingMeasureMaths.measures(for: TrackedClip(poses: poses, aspect: 1, view: .faceOn),
                                                  phases: phases)
        let head = try #require(measures.first { $0.name == SwingMeasureMaths.Name.headHeightImpact })
        #expect(head.result == .couldNotMeasure(reason: "The reading was outside what a real swing does, so it isn't shown."))
        let early = PoseSample(time: -1, joints: poses[0].joints)
        let slow = SwingMeasureMaths.measures(for: TrackedClip(poses: [early] + poses, aspect: 1, view: .faceOn),
                                              phases: SwingPhases(address: -1, top: 1, impact: 1.3))
        #expect(tempo(in: slow) == nil)   // A 2-second backswing: the swing was found in the wrong place.
    }

    private func tempo(in measures: [SwingAnalysis.Measure]) -> Double? {
        guard case .value(let value, _) = measures.first(where: { $0.name == SwingMeasureMaths.Name.tempo })?.result
        else { return nil }
        return value
    }
}
