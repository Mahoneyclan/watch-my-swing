// Works out the gap between the iPad's clock and the iPhone's from ping round trips, so the iPad
// can tell the iPhone which moment of its video to keep.
import Foundation

struct ClockSync {
    struct Sample: Equatable {
        let roundTrip: Double
        /// Remote clock minus local clock.
        let offset: Double
    }

    let keep: Int
    private(set) var samples: [Sample] = []

    init(keep: Int = 8) {
        self.keep = keep
    }

    /// `sent` and `received` are local times; `replied` is the remote clock when it answered.
    /// Assumes the trip there took as long as the trip back, so a short round trip is the most trustworthy.
    mutating func add(sent: Double, replied: Double, received: Double) {
        let roundTrip = received - sent
        guard roundTrip >= 0, roundTrip < 5 else { return }
        samples.append(Sample(roundTrip: roundTrip, offset: replied - (sent + received) / 2))
        if samples.count > keep { samples.removeFirst(samples.count - keep) }
    }

    /// The recent sample with the shortest round trip: the least delayed by Wi-Fi.
    var best: Sample? { samples.min { $0.roundTrip < $1.roundTrip } }

    func remoteTime(forLocal time: Double) -> Double? { best.map { time + $0.offset } }
    func localTime(forRemote time: Double) -> Double? { best.map { time - $0.offset } }

    mutating func reset() { samples.removeAll() }
}
