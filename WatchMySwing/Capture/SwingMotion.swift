// Tells a real swing from a sound made elsewhere (a strike in the next bay): before a heard strike counts,
// the golfer's hands must have moved. Range clips, 13 Dec 2026: real swings moved the hands 45-75% of the
// golfer's height in the 2.5 s before impact; clips saved from a neighbour's strike, 2-4%.
import Foundation

/// Where the golfer's hands were in one live frame. Positions and size are in the upright picture's height
/// (x already corrected for the picture's shape), so distances can be compared in any direction.
struct HandSighting: Sendable, Equatable, Codable {
    /// Seconds, on the camera's clock.
    let time: Double
    let x: Double
    let y: Double
    /// Top to bottom of the golfer's tracked body.
    let bodyHeight: Double
}

struct SwingMotion {
    static let lookBackSeconds = 2.5
    /// A share of the golfer's height: well under the smallest real swing measured (45%), well over standing still (4%).
    static let minMove = 0.15
    /// Fewer sightings than this (golfer out of view or too close) is not a swing. Owner's clap test, 14 Dec 2026:
    /// keeping such strikes saved seven claps made at the desk and while moving the devices.
    static let minSightings = 4

    private var sightings: [HandSighting] = []

    /// The golfer's tracked height (share of the picture) last seen: the scale for measures later.
    var latestBodyHeight: Double? { sightings.last?.bodyHeight }

    mutating func add(_ sighting: HandSighting) {
        sightings.append(sighting)
        sightings.removeAll { $0.time < sighting.time - 2 * Self.lookBackSeconds }
    }

    /// True only if the golfer's hands were seen moving in the seconds before `impact`.
    func sawSwing(before impact: Double) -> Bool {
        let recent = sightings.filter { $0.time >= impact - Self.lookBackSeconds && $0.time <= impact }
        let height = Self.median(recent.map(\.bodyHeight))
        guard recent.count >= Self.minSightings, height > 0 else { return false }
        let middleX = Self.median(recent.map(\.x)), middleY = Self.median(recent.map(\.y))
        let farthest = recent.map { hypot($0.x - middleX, $0.y - middleY) }.max() ?? 0
        return farthest / height >= Self.minMove
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[sorted.count / 2]
    }
}
