// The rules of a capture session, kept apart from the camera so they can be tested: when a crack is heard,
// wait until 1.5 s after it has been filmed, then ask for 3 s before to 1.5 s after to be saved.
import Foundation

struct CaptureRequest: Equatable, Sendable {
    let id: Int
    let start: Double
    let end: Double
    /// When the crack was heard; nil when the golfer tapped Keep That.
    let impact: Double?
}

struct SessionFlow {
    static let secondsBefore = 3.0
    static let secondsAfter = 1.5
    /// When both linked devices hear the same strike, the two reports land this close together: one swing.
    static let sameStrikeSeconds = 0.3
    /// Two Keep That taps this close together (one on each device, say) are one swing.
    static let sameKeepSeconds = 1.0

    /// Swings heard but not yet filmed to the end of their window.
    private(set) var waiting: [CaptureRequest] = []
    private(set) var isEnded = false
    private var nextID = 1
    private var recentStrikes: [Double] = []
    private var recentKeeps: [Double] = []

    /// A strike heard here or by the other device. Returns false if it's one already being saved.
    @discardableResult
    mutating func impactHeard(at time: Double) -> Bool {
        guard !isEnded, !Self.isNear(time, recentStrikes, within: Self.sameStrikeSeconds) else { return false }
        Self.remember(time, in: &recentStrikes)
        waiting.append(makeRequest(start: time - Self.secondsBefore, end: time + Self.secondsAfter, impact: time))
        return true
    }

    /// Keep That saves the same length of clip, ending now: for a soft shot the microphone didn't hear.
    mutating func keepThat(now: Double) -> CaptureRequest? {
        guard !isEnded, !Self.isNear(now, recentKeeps, within: Self.sameKeepSeconds) else { return nil }
        Self.remember(now, in: &recentKeeps)
        return makeRequest(start: now - Self.secondsBefore - Self.secondsAfter, end: now, impact: nil)
    }

    /// Keep That tapped on the other device at `time` (this device's clock). Saved once filmed to that moment.
    @discardableResult
    mutating func otherDeviceKept(at time: Double) -> Bool {
        guard !isEnded, !Self.isNear(time, recentKeeps, within: Self.sameKeepSeconds) else { return false }
        Self.remember(time, in: &recentKeeps)
        waiting.append(makeRequest(start: time - Self.secondsBefore - Self.secondsAfter, end: time, impact: nil))
        return true
    }

    private static func isNear(_ time: Double, _ times: [Double], within seconds: Double) -> Bool {
        times.contains { abs($0 - time) < seconds }
    }

    private static func remember(_ time: Double, in times: inout [Double]) {
        times.append(time)
        if times.count > 10 { times.removeFirst() }
    }

    /// Call as media arrives: returns the swings whose whole window has now been filmed.
    mutating func mediaReached(_ time: Double) -> [CaptureRequest] {
        let ready = waiting.filter { $0.end <= time }
        waiting.removeAll { $0.end <= time }
        return ready
    }

    /// Ending mid-capture keeps what was filmed so far, rather than losing the last swing.
    mutating func end(latestMedia: Double?) -> [CaptureRequest] {
        isEnded = true
        defer { waiting.removeAll() }
        guard let latestMedia else { return [] }
        return waiting.compactMap { request in
            guard latestMedia > request.start else { return nil }
            return CaptureRequest(id: request.id, start: request.start, end: min(request.end, latestMedia),
                                  impact: request.impact)
        }
    }

    private mutating func makeRequest(start: Double, end: Double, impact: Double?) -> CaptureRequest {
        defer { nextID += 1 }
        return CaptureRequest(id: nextID, start: start, end: end, impact: impact)
    }
}

/// Films at 240 frames a second, dropping to 120 when the device gets hot. It only goes back up once the
/// device has fully cooled, so it doesn't flick between the two.
enum FrameRateRule {
    static let normal = 240.0
    static let warm = 120.0

    static func frameRate(for state: ProcessInfo.ThermalState, current: Double) -> Double {
        switch state {
        case .nominal: normal
        case .serious, .critical: warm
        default: current
        }
    }
}
