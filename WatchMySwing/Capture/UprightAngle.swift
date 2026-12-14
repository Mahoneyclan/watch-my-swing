// Which way up the device is held, read from the motion sensor (gravity), and the turn that makes a clip
// play upright. Replaces Apple's rotation coordinator, which kept reporting 0 on both devices so every clip
// was saved sideways or upside down (owner, 13 Dec 2026).
import CoreMotion
import Synchronization

enum DeviceTurn: Sendable, Equatable {
    case portrait
    case upsideDown
    /// Landscape with the top of the device to the left.
    case topLeft
    /// Landscape with the top of the device to the right.
    case topRight
}

enum UprightAngle {
    /// Lying flatter than this, the device has no clear "up".
    static let flatGravity = 0.8

    /// Gravity in the device's own axes (x to the right, y to the top, z out of the screen), in g.
    static func turn(gravityX x: Double, y: Double, z: Double) -> DeviceTurn? {
        guard abs(z) < flatGravity else { return nil }
        if abs(y) >= abs(x) { return y < 0 ? .portrait : .upsideDown }
        return x < 0 ? .topLeft : .topRight
    }

    /// The turn to save in a clip, in degrees clockwise. Most cameras' raw picture is upright when the device
    /// is held with its top to the left; `cameraOffset` is the extra turn for a camera fitted another way.
    static func clipAngle(for turn: DeviceTurn, cameraOffset: Double = 0) -> Double {
        let angle: Double = switch turn {
        case .topLeft: 0
        case .portrait: 90
        case .topRight: 180
        case .upsideDown: 270
        }
        return (angle + cameraOffset).truncatingRemainder(dividingBy: 360)
    }

    /// The extra turn for a camera. An iPad's front camera sits on the long edge and its raw picture is the
    /// other way up from the iPhone's: the owner's iPad Air (M2) front-camera clips of 13 Dec 2026, filmed
    /// with the top to the left and no offset, played upside down, while the iPhone 17's were right.
    static func cameraOffset(isPad: Bool, isFront: Bool) -> Double {
        isPad && isFront ? 180 : 0
    }
}

/// Reads the motion sensor ten times a second and keeps the last clear reading.
final class TiltReader: Sendable {
    // nonisolated(unsafe): CMMotionManager is made once and only read after; Apple allows reading its latest
    // data from any thread.
    nonisolated(unsafe) private let motion = CMMotionManager()
    /// Until the first clear reading (a device that starts lying flat), portrait is the likeliest way up.
    private let lastTurn = Mutex(DeviceTurn.portrait)

    init() {
        motion.accelerometerUpdateInterval = 0.1
        motion.startAccelerometerUpdates()
    }

    deinit {
        motion.stopAccelerometerUpdates()
    }

    var turn: DeviceTurn {
        lastTurn.withLock { last in
            if let g = motion.accelerometerData?.acceleration,
               let now = UprightAngle.turn(gravityX: g.x, y: g.y, z: g.z) {
                last = now
            }
            return last
        }
    }

    func clipAngle(cameraOffset: Double) -> Double { UprightAngle.clipAngle(for: turn, cameraOffset: cameraOffset) }
}
