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
    /// is held with its top to the left, and turns with the device.
    static func clipAngle(for turn: DeviceTurn, mount: CameraMount = .turnsWithDevice) -> Double {
        let angle: Double = switch turn {
        case .topLeft: 0
        case .portrait: 90
        case .topRight: 180
        case .upsideDown: 270
        }
        return switch mount {
        case .turnsWithDevice: angle
        case .turnsAgainstDevice: (540 - angle).truncatingRemainder(dividingBy: 360)
        }
    }

    /// An iPad's front camera sits on the long edge and turns the opposite way to the device: on the owner's
    /// iPad Air (M2) its clips played upside down both in landscape (13 Dec 2026) and, after a fixed
    /// half-turn was added, in portrait (14 Dec 2026). The iPhone 17's cameras and the iPad's back camera
    /// turn with the device.
    static func mount(isPad: Bool, isFront: Bool) -> CameraMount {
        isPad && isFront ? .turnsAgainstDevice : .turnsWithDevice
    }
}

/// How a camera's raw picture turns as the device turns.
enum CameraMount: Sendable {
    case turnsWithDevice
    /// Upright at a half-turn with the device's top to the left, and turning the other way.
    case turnsAgainstDevice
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

    /// The latest reading, for the record of how a clip was filmed; nil before the first one.
    var gravity: Gravity? {
        motion.accelerometerData.map { Gravity(x: $0.acceleration.x, y: $0.acceleration.y, z: $0.acceleration.z) }
    }

    func clipAngle(mount: CameraMount) -> Double { UprightAngle.clipAngle(for: turn, mount: mount) }
}
