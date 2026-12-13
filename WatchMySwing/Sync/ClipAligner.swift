// Works out how far apart two clips are, from the impact found in each (by sound first, then by the swing).

enum AlignmentSource: Sendable, Equatable {
    case singleClip
    case impactSound
    /// Both clips were saved by linked devices, so the shared clock says where the swing is in each.
    case sharedClock
    case swingPhase
    case notFound
}

struct ClipAlignment: Sendable, Equatable {
    /// Seconds to add to clip 1's time to get the same moment in clip 2.
    let offset: Double
    let source: AlignmentSource
}

/// When impact happens in one clip, by each method. Nil where that method found nothing.
struct ImpactMoments: Sendable, Equatable {
    var sound: Double?
    var swing: Double?
}

enum ClipAligner {
    /// Uses the same method for both clips: their timing biases differ, so they aren't mixed.
    static func align(_ first: ImpactMoments, _ second: ImpactMoments) -> ClipAlignment {
        if let a = first.sound, let b = second.sound {
            return ClipAlignment(offset: b - a, source: .impactSound)
        }
        if let a = first.swing, let b = second.swing {
            return ClipAlignment(offset: b - a, source: .swingPhase)
        }
        return ClipAlignment(offset: 0, source: .notFound)
    }
}
