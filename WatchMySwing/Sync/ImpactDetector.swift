// Finds the crack of the club hitting the ball: a sudden, loud jump in sound, far above the background.
// Works on sound in chunks, so the same code can read a saved clip now and listen live later.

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
        /// After a crack, ignore this long so one impact isn't counted twice.
        var quietAfterSeconds: Double = 0.3
    }

    let sampleRate: Double
    let startTime: Double
    let settings: Settings

    private let windowSize: Int
    private let lookbackWindows = 50
    private let backgroundWindows = 1000
    private let peakWindows = 10

    // Recent sound kept for analysis. Indexes are counted from the first sample ever received.
    private var samples: [Float] = []
    private var samplesStart = 0
    private var energies: [Float] = []
    private var energiesStart = 0
    private var nextWindowToCheck: Int
    private var quietUntilWindow = 0

    init(sampleRate: Double, startTime: Double = 0, settings: Settings = Settings()) {
        self.sampleRate = sampleRate
        self.startTime = startTime
        self.settings = settings
        windowSize = max(1, Int(sampleRate / 1000))
        nextWindowToCheck = lookbackWindows
    }

    /// Adds the next chunk of sound and returns any cracks it can now confirm.
    mutating func process(_ chunk: [Float]) -> [ImpactCandidate] {
        samples.append(contentsOf: chunk)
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
        guard strength >= settings.minPeakToBackground else { return nil }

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
