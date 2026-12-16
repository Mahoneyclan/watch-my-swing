// One saved swing as the app shows it: this device's clip and, once it has arrived, the other device's.
import Foundation

struct CapturedSwing: Identifiable, Sendable, Equatable {
    let id: Int
    let number: Int
    let url: URL
    let club: ClubGroup
    let side: CameraSide
    /// Saved with Keep That rather than heard.
    let kept: Bool
    /// Seconds into the clip where the crack was heard; nil if kept by hand, or not known.
    let impactInClip: Double?
    let bytes: Int64
    /// The swing's time on this device's camera clock: the crack, or when Keep That was tapped. Matches the
    /// other device's clip of the same swing. Nil for swings rebuilt from a file name.
    let moment: Double?
    /// The same moment, as seconds into the clip.
    let momentInClip: Double?
    /// The other device's clip of this swing, once it has arrived.
    var otherAngle: OtherAngle?
    /// How it was filmed, for analysis later.
    var facts = SwingFacts()

    struct OtherAngle: Sendable, Equatable {
        let url: URL
        /// Nil when not known (rebuilt from a file name): the two clips are then lined up by the sound.
        let momentInClip: Double?
    }

    func load() async throws -> LoadedSwing {
        guard let otherAngle else {
            var swing = try await SwingLoader().load([url]) { _ in }
            swing.views = [facts.view]
            return swing
        }
        let offset = otherAngle.momentInClip.flatMap { other in momentInClip.map { other - $0 } }
        var swing = try await SwingLoader().load([url, otherAngle.url], knownOffset: offset) { _ in }
        swing.views = [facts.view, facts.view?.opposite]   // The other device films the other view.
        return swing
    }
}
