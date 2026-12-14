// Checks the turn saved in each clip from which way up the device is held (clips played sideways or upside
// down before, 13 Dec 2026: every clip was saved with no turn).
import Testing
@testable import WatchMySwing

struct UprightAngleTests {
    @Test(arguments: [
        // Gravity x, y, z → the turn saved in the clip.
        (0.0, -1.0, 0.0, 90.0),          // iPhone upright in portrait, on a tripod.
        (0.05, -0.95, -0.3, 90),         // Portrait, leaning back a little.
        (-1.0, 0.0, 0.0, 0),             // Landscape, top of the device to the left.
        (1.0, 0.1, 0.2, 180),            // Landscape, top to the right: was played upside down.
        (0.0, 1.0, 0.0, 270),            // Upside down.
    ])
    func theTurnFollowsHowTheDeviceIsHeld(x: Double, y: Double, z: Double, expected: Double) throws {
        let turn = try #require(UprightAngle.turn(gravityX: x, y: y, z: z))
        #expect(UprightAngle.clipAngle(for: turn) == expected)
    }

    /// The owner's iPad Air (M2) front camera sits on the long edge, so it turns the opposite way to the
    /// device. Landscape, top to the left: clips saved with no turn played upside down (13 Dec 2026). Upright
    /// in portrait: clips saved at 270 played upside down and the framing check couldn't find the golfer
    /// (14 Dec 2026). The iPhone's cameras and the iPad's back camera are unchanged.
    @Test(arguments: [
        (DeviceTurn.topLeft, 180.0), (.portrait, 90), (.topRight, 0), (.upsideDown, 270),
    ])
    func theIPadFrontCameraIsTheOtherWayUp(turn: DeviceTurn, expected: Double) {
        let mount = UprightAngle.mount(isPad: true, isFront: true)
        #expect(UprightAngle.clipAngle(for: turn, mount: mount) == expected)
        #expect(UprightAngle.mount(isPad: false, isFront: true) == .turnsWithDevice)
        #expect(UprightAngle.mount(isPad: true, isFront: false) == .turnsWithDevice)
    }

    @Test func aDeviceLyingFlatHasNoUp() {
        #expect(UprightAngle.turn(gravityX: 0.1, y: -0.2, z: -0.97) == nil)
    }
}
