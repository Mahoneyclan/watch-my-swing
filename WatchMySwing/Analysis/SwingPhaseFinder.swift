// Finds address, top of backswing and impact from where the hands go: the backup way to line up clips.
// Idea: the hands rest low at address, travel up and away, and come back to nearly the same spot at impact.

struct SwingPhases: Codable, Sendable, Equatable {
    let address: Double
    let top: Double
    let impact: Double
    /// The hands' highest point after impact; nil if the clip ends too soon to see it.
    var finish: Double? = nil
}

enum SwingPhaseFinder {
    private struct HandPoint {
        let time: Double
        let x: Double
        let y: Double
    }

    private static let minConfidence = 0.3
    private static let stillSeconds = 0.3
    private static let stillTolerance = 0.015
    private static let searchBeforeFastest = 2.5
    private static let leaveDistance = 0.08
    private static let returnDistance = 0.03
    private static let impactSearchSeconds = 0.15
    /// Address ends when the hands first creep this far from rest. The club starts the takeaway while the hands
    /// barely move, so a bigger step (0.02 before 15 Dec) started the backswing too late and made the tempo
    /// read quick: 1.6 to 1 for the 13 Dec range swing, which is about 2.4 to 1 by eye.
    private static let addressDistance = 0.008

    static func find(in poses: [PoseSample]) -> SwingPhases? {
        let hands = handPath(poses)
        guard hands.count >= 10, let fastest = fastestMove(hands),
              let rest = addressRest(hands, before: hands[fastest].time) else { return nil }

        func distanceFromRest(_ k: Int) -> Double { distance(hands[k], rest.x, rest.y) }

        var k = rest.end
        while k < hands.count && distanceFromRest(k) < leaveDistance { k += 1 }
        guard k < hands.count else { return nil }
        let leave = k
        while k < hands.count && distanceFromRest(k) > returnDistance { k += 1 }
        guard k < hands.count else { return nil }
        let back = k

        var impact = back
        var j = back
        while j < hands.count && hands[j].time <= hands[back].time + impactSearchSeconds {
            if distanceFromRest(j) < distanceFromRest(impact) { impact = j }
            j += 1
        }
        guard let top = (leave...back).max(by: { hands[$0].y < hands[$1].y }) else { return nil }
        let address = (0..<leave).last { distanceFromRest($0) <= addressDistance } ?? rest.end
        return SwingPhases(address: hands[address].time, top: hands[top].time, impact: hands[impact].time)
    }

    /// When impact is already known from the sound: the top is the hands' highest point in the backswing
    /// before it, and address the still spot before that. Unlike `find(in:)`, it doesn't need the hands to
    /// come back to their address spot at impact. Seen from a camera low on the ground and at an angle, they
    /// come through well ahead of it (owner's floor camera, 15 Dec 2026).
    static func find(in poses: [PoseSample], impact: Double) -> SwingPhases? {
        let hands = handPath(poses)
        let backswing = hands.indices.filter {
            hands[$0].time >= impact - longestBackswing && hands[$0].time <= impact - shortestDownswing
        }
        guard let top = backswing.max(by: { hands[$0].y < hands[$1].y }),
              let rest = addressRest(hands, before: hands[top].time) else { return nil }
        func distanceFromRest(_ k: Int) -> Double { distance(hands[k], rest.x, rest.y) }
        // No real swing (a strike heard from the next bay) if the hands never left address.
        guard let leave = (rest.end...top).first(where: { distanceFromRest($0) >= leaveDistance }) else { return nil }
        let address = (0..<leave).last { distanceFromRest($0) <= addressDistance } ?? rest.end
        return SwingPhases(address: hands[address].time, top: hands[top].time, impact: impact)
    }

    /// The follow-through: the hands' highest point after impact (at least this long after it, so the
    /// hands are on their way up). Nil if the clip has no tracked hands that late.
    static func finish(in poses: [PoseSample], after impact: Double) -> Double? {
        handPath(poses).filter { $0.time >= impact + finishAfterImpact }.max { $0.y < $1.y }?.time
    }

    private static let finishAfterImpact = 0.25

    /// The top is looked for this long before impact at most, and at least this long before it.
    private static let longestBackswing = 1.5
    private static let shortestDownswing = 0.12

    /// Midpoint of the wrists the tracker is sure of; frames with neither are left out.
    private static func handPath(_ poses: [PoseSample]) -> [HandPoint] {
        poses.sorted { $0.time < $1.time }.compactMap { pose in
            let wrists = [pose.joints[.leftWrist], pose.joints[.rightWrist]]
                .compactMap { $0 }
                .filter { $0.confidence >= minConfidence }
            guard !wrists.isEmpty else { return nil }
            let count = Double(wrists.count)
            return HandPoint(time: pose.time,
                             x: wrists.map(\.x).reduce(0, +) / count,
                             y: wrists.map(\.y).reduce(0, +) / count)
        }
    }

    /// Index of the quickest hand movement: somewhere in the downswing or just after impact.
    private static func fastestMove(_ hands: [HandPoint]) -> Int? {
        var best: (index: Int, speed: Double)?
        for k in 1..<hands.count {
            let dt = hands[k].time - hands[k - 1].time
            guard dt > 0 else { continue }
            let speed = distance(hands[k], hands[k - 1].x, hands[k - 1].y) / dt
            if speed > (best?.speed ?? 0) { best = (k, speed) }
        }
        return best?.index
    }

    /// The still stretch with the lowest hands in the seconds before the fastest move: address.
    /// (The top of the backswing can be just as still, but the hands are higher there.)
    private static func addressRest(_ hands: [HandPoint], before fastest: Double)
        -> (x: Double, y: Double, end: Int)? {
        var best: (x: Double, y: Double, end: Int)?
        for start in hands.indices where hands[start].time >= fastest - searchBeforeFastest {
            let windowEnd = hands[start].time + stillSeconds
            guard windowEnd <= fastest - stillSeconds else { break }
            let window = hands[start...].prefix { $0.time <= windowEnd }
            guard window.count >= 3 else { continue }
            let count = Double(window.count)
            let meanX = window.map(\.x).reduce(0, +) / count
            let meanY = window.map(\.y).reduce(0, +) / count
            guard window.allSatisfy({ distance($0, meanX, meanY) <= stillTolerance }) else { continue }
            if meanY < (best?.y ?? .infinity) { best = (meanX, meanY, start + window.count - 1) }
        }
        return best
    }

    private static func distance(_ point: HandPoint, _ x: Double, _ y: Double) -> Double {
        ((point.x - x) * (point.x - x) + (point.y - y) * (point.y - y)).squareRoot()
    }
}
