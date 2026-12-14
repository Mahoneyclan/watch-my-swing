// The rules of a capture session, kept apart from the camera so they can be tested: when a crack is heard,
// wait until 1.5 s after it has been filmed, then ask for 3 s before to 1.5 s after to be saved.
// Also: file names for saved swings, and the message shown when filming can't start.
import Foundation

struct CaptureRequest: Equatable, Sendable {
    let id: Int
    let start: Double
    let end: Double
    /// When the crack was heard; nil when the golfer tapped Keep That.
    let impact: Double?
    /// Heard or kept on the other device (its time came across the clock gap), not here.
    var byOtherDevice = false

    var impactSource: ImpactSource {
        switch (impact == nil, byOtherDevice) {
        case (false, false): .heardHere
        case (false, true): .heardByOther
        case (true, false): .keptHere
        case (true, true): .keptByOther
        }
    }
}

extension CaptureRequest {
    /// e.g. "20261213-101502-driver-back-heard-3-": when, club, which camera, heard by the app or kept by a
    /// tap, swing number.
    func filePrefix(club: ClubGroup, side: CameraSide, number: Int) -> String {
        let how = impact == nil ? "kept" : "heard"
        let when = Date.now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                                timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        return "\(when)-\(club.rawValue)-\(side.rawValue)-\(how)-\(number)-"
    }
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
    mutating func impactHeard(at time: Double, byOtherDevice: Bool = false) -> Bool {
        guard !isEnded, !Self.isNear(time, recentStrikes, within: Self.sameStrikeSeconds) else { return false }
        Self.remember(time, in: &recentStrikes)
        waiting.append(makeRequest(start: time - Self.secondsBefore, end: time + Self.secondsAfter, impact: time,
                                   byOtherDevice: byOtherDevice))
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
        waiting.append(makeRequest(start: time - Self.secondsBefore - Self.secondsAfter, end: time, impact: nil,
                                   byOtherDevice: true))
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
                                  impact: request.impact, byOtherDevice: request.byOtherDevice)
        }
    }

    private mutating func makeRequest(start: Double, end: Double, impact: Double?,
                                      byOtherDevice: Bool = false) -> CaptureRequest {
        defer { nextID += 1 }
        return CaptureRequest(id: nextID, start: start, end: end, impact: impact, byOtherDevice: byOtherDevice)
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

/// What to tell the golfer when filming couldn't start.
extension SessionModel.Failure {
    init(startError error: Error) {
        let opensSettings = [CameraError.cameraDenied, .microphoneDenied].contains(error as? CameraError)
        let message = switch error {
        case CameraError.cameraDenied:
            "WatchMySwing needs the camera to film your swing. Turn it on in Settings, then start again."
        case CameraError.microphoneDenied:
            "WatchMySwing needs the microphone to hear when you hit the ball. Turn it on in Settings, then start again."
        case CameraError.noCamera, CameraError.noMicrophone:
            "This device doesn't have the camera or microphone WatchMySwing needs."
        default:
            "The camera couldn't start. Try again."
        }
        self.init(message: message, details: String(describing: error), opensSettings: opensSettings)
    }
}
