// Finds the crack of the club hitting the ball: a sudden, loud jump in sound, far above the background.
// Low rumble is filtered out first: at an indoor range it was loud enough to hide the crack (13 Dec 2026).
// Works on sound in chunks, so the same code can read a saved clip now and listen live later.

import Foundation

struct ImpactCandidate: Sendable, Equatable {
    /// Seconds, in the sound's own timeline: the first moment the crack reaches half its peak.
    let time: Double
    /// Peak loudness divided by the loudness of the second before it.
    let strength: Float
}

struct ImpactDetector {
    struct Settings: Sendable {
        /// How much louder a 1 ms slice must be than the 50 ms before it.
        var minOnsetRatio: Float = 8
        /// How much louder the crack's peak must be than the second before it.
        /// The owner's driver on grass measured about 150; voices and footsteps under 10.
        var minPeakToBackground: Float = 30
        /// How loud the crack's peak must be on its own (after the rumble filter), 0 to 1. A ratio alone fails in
        /// a silent room, where a small knock is 60+ times the background (14 Dec 2026). Real strikes measured
        /// -4 to -8 dBFS; the knocks -20 to -32. 0.22 is about -13 dBFS, between the two.
        var minPeak: Float = 0.22
        /// After a crack, ignore this long so one impact isn't counted twice.
        var quietAfterSeconds: Double = 0.3
        /// Sound below this pitch is removed before listening; the crack is mostly above it, room rumble below.
        var highPassHz: Double = 2000
    }

    let sampleRate: Double
    let startTime: Double
    let settings: Settings

    private let windowSize: Int
    private let lookbackWindows = 50
    private let backgroundWindows = 1000
    /// Half a second of the room must be heard before anything counts as a crack; with no background yet,
    /// even a faint tick looks huge.
    private let minBackgroundWindows = 500
    private let peakWindows = 10

    // Recent sound kept for analysis. Indexes are counted from the first sample ever received.
    private var samples: [Float] = []
    private var samplesStart = 0
    private var energies: [Float] = []
    private var energiesStart = 0
    private var nextWindowToCheck: Int
    private var quietUntilWindow = 0
    private var filter: HighPassFilter

    init(sampleRate: Double, startTime: Double = 0, settings: Settings = Settings()) {
        self.sampleRate = sampleRate
        self.startTime = startTime
        self.settings = settings
        windowSize = max(1, Int(sampleRate / 1000))
        nextWindowToCheck = lookbackWindows
        filter = HighPassFilter(cutoff: settings.highPassHz, sampleRate: sampleRate)
    }

    /// Adds the next chunk of sound and returns any cracks it can now confirm.
    mutating func process(_ chunk: [Float]) -> [ImpactCandidate] {
        samples.append(contentsOf: filter.process(chunk))
        addWindowEnergies()
        var found: [ImpactCandidate] = []
        let windowsAvailable = energiesStart + energies.count
        while nextWindowToCheck + peakWindows <= windowsAvailable {
            if nextWindowToCheck >= quietUntilWindow, let candidate = check(window: nextWindowToCheck) {
                found.append(candidate)
                quietUntilWindow = nextWindowToCheck + Int(settings.quietAfterSeconds * 1000)
            }
            nextWindowToCheck += 1
        }
        dropOldSound()
        return found
    }

    /// The strongest crack in a whole clip, or nil if nothing stands out enough.
    static func strongestImpact(in audio: AudioSamples, settings: Settings = Settings(),
                                chunkSize: Int = 4096) -> ImpactCandidate? {
        var detector = ImpactDetector(sampleRate: audio.sampleRate, startTime: audio.startTime, settings: settings)
        var found: [ImpactCandidate] = []
        var index = 0
        while index < audio.samples.count {
            let end = min(index + max(1, chunkSize), audio.samples.count)
            found += detector.process(Array(audio.samples[index..<end]))
            index = end
        }
        return found.max { $0.strength < $1.strength }
    }

    private func sample(_ absolute: Int) -> Float { samples[absolute - samplesStart] }
    private func energy(_ window: Int) -> Float { energies[window - energiesStart] }

    private mutating func addWindowEnergies() {
        var window = energiesStart + energies.count
        while (window + 1) * windowSize <= samplesStart + samples.count {
            let from = window * windowSize - samplesStart
            var sum: Float = 0
            for k in from..<(from + windowSize) { sum += samples[k] * samples[k] }
            energies.append(sum / Float(windowSize))
            window += 1
        }
    }

    private func check(window i: Int) -> ImpactCandidate? {
        guard i >= lookbackWindows + minBackgroundWindows else { return nil }
        var recent: Float = 0
        for w in (i - lookbackWindows)..<i { recent += energy(w) }
        recent /= Float(lookbackWindows)
        guard energy(i) / max(recent, 1e-12) >= settings.minOnsetRatio else { return nil }

        // Background: up to a second before the jump, leaving out the last 50 ms where it may be building.
        let backgroundStart = max(energiesStart, i - backgroundWindows)
        let backgroundEnd = max(backgroundStart + 1, i - lookbackWindows)
        var background: Float = 0
        for w in backgroundStart..<backgroundEnd { background += energy(w) }
        let backgroundLevel = (background / Float(backgroundEnd - backgroundStart)).squareRoot()

        var peak: Float = 0
        var peakIndex = i * windowSize
        for k in (i * windowSize)..<((i + peakWindows) * windowSize) where abs(sample(k)) > peak {
            peak = abs(sample(k))
            peakIndex = k
        }
        let strength = peak / max(backgroundLevel, 1e-6)
        guard strength >= settings.minPeakToBackground, peak >= settings.minPeak else { return nil }

        var onset = max((i - 1) * windowSize, samplesStart)
        while onset < peakIndex && abs(sample(onset)) < peak * 0.5 { onset += 1 }
        return ImpactCandidate(time: startTime + Double(onset) / sampleRate, strength: strength)
    }

    /// Keeps memory flat during long live sessions; trims in batches so it stays cheap.
    private mutating func dropOldSound() {
        let keepWindowsFrom = max(0, nextWindowToCheck - lookbackWindows - backgroundWindows)
        if keepWindowsFrom - energiesStart > 4096 {
            energies.removeFirst(keepWindowsFrom - energiesStart)
            energiesStart = keepWindowsFrom
        }
        let keepSamplesFrom = max(0, (nextWindowToCheck - 1) * windowSize)
        if keepSamplesFrom - samplesStart > 65_536 {
            samples.removeFirst(keepSamplesFrom - samplesStart)
            samplesStart = keepSamplesFrom
        }
    }
}

/// A standard two-pole high-pass filter (the "audio EQ cookbook" design). It remembers its last samples, so
/// sound split into chunks comes out the same as sound processed in one go.
struct HighPassFilter {
    private let b0, b1, b2, a1, a2: Float
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    private let isPassThrough: Bool

    init(cutoff: Double, sampleRate: Double) {
        isPassThrough = cutoff <= 0 || cutoff >= sampleRate / 2
        let w = 2 * Double.pi * max(cutoff, 1) / sampleRate
        let alpha = sin(w) / (2 * 0.7071)
        let a0 = 1 + alpha
        b0 = Float((1 + cos(w)) / 2 / a0)
        b1 = Float(-(1 + cos(w)) / a0)
        b2 = b0
        a1 = Float(-2 * cos(w) / a0)
        a2 = Float((1 - alpha) / a0)
    }

    mutating func process(_ chunk: [Float]) -> [Float] {
        guard !isPassThrough else { return chunk }
        var out = [Float](repeating: 0, count: chunk.count)
        for (n, x) in chunk.enumerated() {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            out[n] = y
        }
        return out
    }
}
