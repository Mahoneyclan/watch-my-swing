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

    /// Swings heard but not yet filmed to the end of their window.
    private(set) var waiting: [CaptureRequest] = []
    private(set) var isEnded = false
    private var nextID = 1

    mutating func impactHeard(at time: Double) {
        guard !isEnded else { return }
        waiting.append(makeRequest(start: time - Self.secondsBefore, end: time + Self.secondsAfter, impact: time))
    }

    /// Keep That saves the same length of clip, ending now: for a soft shot the microphone didn't hear.
    mutating func keepThat(now: Double) -> CaptureRequest? {
        guard !isEnded else { return nil }
        return makeRequest(start: now - Self.secondsBefore - Self.secondsAfter, end: now, impact: nil)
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
