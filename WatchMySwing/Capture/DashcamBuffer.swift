// Keeps the last few seconds of recorded media, like a dashcam, so a swing can be saved after it's heard.
// Video can only start on a key frame (a frame that doesn't depend on earlier ones), so clips start on
// the last key frame at or before the time asked for, and old media is dropped a whole piece at a time.

struct DashcamBuffer<Item> {
    struct Entry {
        let time: Double
        /// True if a clip may start here (a video key frame; every chunk of sound).
        let canStart: Bool
        let item: Item
    }

    /// How much history to keep, in seconds, behind the newest entry.
    let keepSeconds: Double
    private(set) var entries: [Entry] = []

    init(keepSeconds: Double) {
        self.keepSeconds = keepSeconds
    }

    var latestTime: Double? { entries.last?.time }

    mutating func append(time: Double, canStart: Bool, item: Item) {
        entries.append(Entry(time: time, canStart: canStart, item: item))
        dropOld(before: time - keepSeconds)
    }

    mutating func removeAll() {
        entries.removeAll()
    }

    /// Entries covering start...end: from the last start point at or before `start` (or the first start
    /// point there is, if the buffer begins later) up to the last entry at or before `end`.
    func entries(from start: Double, to end: Double) -> ArraySlice<Entry> {
        guard let first = startIndex(atOrBefore: start) ?? entries.firstIndex(where: \.canStart) else { return [] }
        var last = first
        while last < entries.count && entries[last].time <= end { last += 1 }
        return entries[first..<last]
    }

    private func startIndex(atOrBefore time: Double) -> Int? {
        entries.lastIndex { $0.canStart && $0.time <= time }
    }

    private mutating func dropOld(before cutoff: Double) {
        // Keep from the last start point at or before the cutoff, so the oldest kept media is playable.
        var keepFrom: Int?
        for index in entries.indices {
            if entries[index].time > cutoff { break }
            if entries[index].canStart { keepFrom = index }
        }
        if let keepFrom, keepFrom > 0 { entries.removeFirst(keepFrom) }
    }
}
