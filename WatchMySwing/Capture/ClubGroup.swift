// The six club groups a golfer picks at the start of a session. Each captured swing is tagged with one.
// Raw values are stored (in settings now, in saved swings later), so they must never be renamed.

enum ClubGroup: String, CaseIterable, Identifiable, Sendable, Codable {
    case driver
    case fairwayHybrid
    case longIron
    case midIron
    case shortIron
    case wedge
    /// Temporary, for testing the sound trigger with claps only (owner, 14 Dec 2026). Remove after testing.
    case testClap

    var id: String { rawValue }

    var label: String {
        switch self {
        case .driver: "Driver"
        case .fairwayHybrid: "Fairway wood / hybrid"
        case .longIron: "Long iron"
        case .midIron: "Mid iron"
        case .shortIron: "Short iron"
        case .wedge: "Wedge"
        case .testClap: "TEST CLAP"
        }
    }

    /// Settings key for the last club group used. Permanent: never rename.
    static let storageKey = "lastClubGroup"
}
