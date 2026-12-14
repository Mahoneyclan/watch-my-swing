// Checks the two-angle framing: the golfer the same height in both views, feet always visible with space
// below, centred, and nothing shown from outside the picture unless the picture is too small.
import CoreGraphics
import Testing
@testable import WatchMySwing

struct GolferFramingTests {
    /// A golfer at address: Vision positions, 0–1 from the bottom-left.
    private static func golfer(x: Double, feet: Double, head: Double) -> PoseSample {
        PoseSample(time: 0, joints: [
            .nose: PoseJoint(x: x, y: head, confidence: 0.9),
            .neck: PoseJoint(x: x, y: head - 0.05, confidence: 0.9),
            .root: PoseJoint(x: x, y: (head + feet) / 2, confidence: 0.9),
            .leftAnkle: PoseJoint(x: x - 0.04, y: feet + 0.01, confidence: 0.9),
            .rightAnkle: PoseJoint(x: x + 0.04, y: feet, confidence: 0.9),
        ])
    }

    private let portrait = CGSize(width: 1080, height: 1920)
    private let pane = CGSize(width: 400, height: 700)

    /// Where the golfer's head and feet land in the view, 0–1 from the top.
    private func headAndFeet(_ framing: GolferFraming) -> (head: Double, feet: Double) {
        let crop = framing.crop(for: pane)
        let feetPixel = framing.feetY * framing.picture.height
        let headPixel = feetPixel - framing.golferHeight * framing.picture.height
        return ((headPixel - crop.minY) / crop.height, (feetPixel - crop.minY) / crop.height)
    }

    /// The range clips of 13 Dec 2026: a small golfer on the wide iPad, a large one on the iPhone.
    @Test func theGolferIsTheSameHeightInBothViews() throws {
        let iPad = try #require(GolferFraming.find(in: [Self.golfer(x: 0.5, feet: 0.3, head: 0.6)],
                                                   picture: CGSize(width: 1920, height: 1080)))
        let iPhone = try #require(GolferFraming.find(in: [Self.golfer(x: 0.4, feet: 0.2, head: 0.7)],
                                                     picture: portrait))
        let (a, b) = (headAndFeet(iPad), headAndFeet(iPhone))
        #expect(abs((a.feet - a.head) - (b.feet - b.head)) < 0.01)
        #expect(abs(a.feet - b.feet) < 0.01)
    }

    @Test func feetSitAboveTheBottomWithSpaceBelow() throws {
        let framing = try #require(GolferFraming.find(in: [Self.golfer(x: 0.5, feet: 0.3, head: 0.6)],
                                                      picture: portrait))
        #expect(abs(headAndFeet(framing).feet - (1 - GolferFraming.feetFromBottom)) < 0.01)
    }

    /// Seen at the range: the golfer at the very edge of the iPhone's picture. The view stays inside the
    /// picture sideways rather than showing black, and the feet are still at the usual level.
    @Test func aGolferAtTheEdgeKeepsTheViewInsideThePicture() throws {
        let framing = try #require(GolferFraming.find(in: [Self.golfer(x: 0.05, feet: 0.04, head: 0.5)],
                                                      picture: portrait))
        let crop = framing.crop(for: pane)
        #expect(crop.minX >= 0 && crop.maxX <= portrait.width + 0.5)
        #expect(abs(headAndFeet(framing).feet - (1 - GolferFraming.feetFromBottom)) < 0.01)
    }

    /// The camera filmed too close: the whole picture shows, smaller, with black around it, so the golfer
    /// is still the same size as in the other view.
    @Test func aGolferFillingThePictureIsShownWhole() throws {
        let framing = try #require(GolferFraming.find(in: [Self.golfer(x: 0.5, feet: 0.05, head: 0.95)],
                                                      picture: portrait))
        let crop = framing.crop(for: pane)
        #expect(crop.minY <= 0 && crop.maxY >= portrait.height)
        #expect(abs(headAndFeet(framing).feet - (1 - GolferFraming.feetFromBottom)) < 0.01)
    }

    @Test func oneOddFrameDoesNotMoveTheFraming() throws {
        let steady = Self.golfer(x: 0.5, feet: 0.3, head: 0.6)
        let framing = try #require(GolferFraming.find(
            in: [steady, steady, Self.golfer(x: 0.9, feet: 0.05, head: 0.95)], picture: portrait))
        #expect(abs(framing.centreX - 0.5) < 1e-9)
        #expect(abs(framing.golferHeight - 0.3) < 0.02)
    }

    @Test func noGolferMeansNoFraming() {
        #expect(GolferFraming.find(in: [PoseSample(time: 0, joints: [:])], picture: portrait) == nil)
    }
}
