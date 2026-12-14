// The lasting record of one saved swing: what the clip file name can't hold (the impact time, which clip is
// the other angle), so swings survive closing the app. Field names are permanent: add new ones with defaults.
import Foundation
import SwiftData

@Model
final class SavedSwing {
    /// The clip's file name in the swings folder (never a full path: the app's folder moves on updates).
    @Attribute(.unique) var fileName: String
    /// Swings filmed in one session share this. Rebuilt records use "rebuilt-" and the first swing's name.
    var sessionID: String
    var savedAt: Date
    var clubRawValue: String
    var sideRawValue: String
    var number: Int
    var kept: Bool
    var bytes: Int64
    /// Seconds into the clip; nil for records rebuilt from a file name.
    var impactInClip: Double?
    var momentInClip: Double?
    var otherFileName: String?
    var otherMomentInClip: Double?

    init(fileName: String, sessionID: String, savedAt: Date, club: ClubGroup, side: CameraSide, number: Int,
         kept: Bool, bytes: Int64, impactInClip: Double? = nil, momentInClip: Double? = nil) {
        self.fileName = fileName
        self.sessionID = sessionID
        self.savedAt = savedAt
        clubRawValue = club.rawValue
        sideRawValue = side.rawValue
        self.number = number
        self.kept = kept
        self.bytes = bytes
        self.impactInClip = impactInClip
        self.momentInClip = momentInClip
    }
}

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
