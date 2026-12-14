// Reads what a swing clip's file name records, for rebuilding records of clips that have none.
import Foundation

/// What a clip's file name says: "20261214-191044-driver-back-heard-3-<UUID>.mov" (SessionFlow's filePrefix).
/// Both angles of a swing share everything before the UUID.
struct SwingFileName: Equatable {
    let savedAt: Date
    let club: ClubGroup
    let side: CameraSide
    let kept: Bool
    let number: Int
    /// The name up to the UUID: the same for both angles of a swing.
    let swingKey: String

    /// Nil for any name the app didn't make (or a club that no longer exists).
    init?(_ fileName: String) {
        let parts = fileName.split(separator: "-", maxSplits: 6).map(String.init)
        guard parts.count == 7, fileName.hasSuffix(".mov"),
              let savedAt = Self.date(day: parts[0], time: parts[1]),
              let club = ClubGroup(rawValue: parts[2]), let side = CameraSide(rawValue: parts[3]),
              ["heard", "kept"].contains(parts[4]), let number = Int(parts[5]) else { return nil }
        self.savedAt = savedAt
        self.club = club
        self.side = side
        kept = parts[4] == "kept"
        self.number = number
        swingKey = parts[0...5].joined(separator: "-")
    }

    /// "20261214", "191044" on this device's calendar and time zone, as the names are written.
    private static func date(day: String, time: String) -> Date? {
        guard day.count == 8, time.count == 6, let d = Int(day), let t = Int(time) else { return nil }
        let parts = DateComponents(year: d / 10_000, month: d / 100 % 100, day: d % 100,
                                   hour: t / 10_000, minute: t / 100 % 100, second: t % 100)
        return Calendar(identifier: .gregorian).date(from: parts)
    }
}
