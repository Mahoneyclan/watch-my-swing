// The session settings both devices share: filming or not, the club and the camera. Either device can
// change them; each change gets a higher version number, and the highest version wins on both devices, so
// they always agree, even after the link drops and comes back.
import Foundation

struct SharedSession: Codable, Equatable, Sendable {
    var running = false
    var club = ClubGroup.driver
    var side = CameraSide.back
    var version = 0
    /// Breaks a tie when both devices change something at the same moment: "host" beats "joiner".
    var author = ""

    func wins(over other: SharedSession) -> Bool {
        (version, author) > (other.version, other.author)
    }

    func sameSettings(as other: SharedSession) -> Bool {
        running == other.running && club == other.club && side == other.side
    }
}
