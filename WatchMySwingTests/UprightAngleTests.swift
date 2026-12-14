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

    /// The owner's iPad Air (M2), landscape with its top to the left, front camera: clips saved with no
    /// turn played upside down (13 Dec 2026). The iPhone's cameras and the iPad's back camera are unchanged.
    @Test(arguments: [
        (DeviceTurn.topLeft, 180.0), (.portrait, 270), (.topRight, 0), (.upsideDown, 90),
    ])
    func theIPadFrontCameraIsTheOtherWayUp(turn: DeviceTurn, expected: Double) {
        let offset = UprightAngle.cameraOffset(isPad: true, isFront: true)
        #expect(UprightAngle.clipAngle(for: turn, cameraOffset: offset) == expected)
        #expect(UprightAngle.cameraOffset(isPad: false, isFront: true) == 0)
        #expect(UprightAngle.cameraOffset(isPad: true, isFront: false) == 0)
    }

    @Test func aDeviceLyingFlatHasNoUp() {
        #expect(UprightAngle.turn(gravityX: 0.1, y: -0.2, z: -0.97) == nil)
    }
}
