// Runs the swing analyzer on saved swings, one at a time in the background and only while not filming, so
// it can't slow capture, the link, or add heat. A swing opened on the review screen goes to the front.
// Body tracking stops working when the app leaves the screen, so analysis waits for the app to come back.
import Foundation
import Observation

@MainActor
@Observable
final class AnalysisQueue {
    /// Set when an analysis couldn't be made or saved; the swing itself is unaffected.
    private(set) var problem: String?
    /// True while a swing is being analysed.
    private(set) var isRunning = false
    /// The swing being analysed now (its clip's file name).
    private(set) var analysing: String?
    /// Results for the swings open on screen; others stay in the store, so memory stays small.
    private(set) var results: [String: SwingAnalysis] = [:]
    /// Why an open swing couldn't be analysed.
    private(set) var failures: [String: String] = [:]
    private(set) var isFilming = false
    /// False while the app is off screen (in the background or the phone locked).
    private(set) var isActive = true

    @ObservationIgnored private let analyzer: (any SwingAnalyzer)?
    @ObservationIgnored private let store: AnalysisStore
    /// Looks up a swing's current state (its other angle may have arrived since it was queued).
    @ObservationIgnored private let swingNamed: @MainActor (String) -> CapturedSwing?
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var open: Set<String> = []
    /// Set when the app leaves the screen during an analysis: its failure is the interruption, not the swing.
    @ObservationIgnored private var leftDuringAnalysis = false

    init(analyzer: (any SwingAnalyzer)?, store: AnalysisStore, swingNamed: @escaping @MainActor (String) -> CapturedSwing?) {
        self.analyzer = analyzer
        self.store = store
        self.swingNamed = swingNamed
    }

    /// Also called when the other angle arrives, so the swing is analysed again with both clips.
    func swingSaved(_ swing: CapturedSwing) {
        guard analyzer != nil else { return }
        let name = swing.url.lastPathComponent
        results[name] = nil
        failures[name] = nil
        if !waiting.contains(name) { waiting.append(name) }
        Task { await runWaiting() }
    }

    /// Whether `name` is a swing filmed in the app that can be analysed (imported clips aren't).
    func canAnalyse(_ name: String) -> Bool {
        analyzer != nil && swingNamed(name) != nil
    }

    /// The review screen opened a swing: show its stored result, or analyse it next.
    func open(_ name: String) {
        guard let analyzer, canAnalyse(name) else { return }
        open.insert(name)
        guard results[name] == nil, analysing != name else { return }
        do {
            if let stored = try store.analysis(for: name, analyzer: analyzer.name), stored.version == analyzer.version {
                results[name] = stored.analysis
                return
            }
        } catch {
            // An unreadable stored result is made again.
        }
        failures[name] = nil
        waiting.removeAll { $0 == name }
        waiting.insert(name, at: 0)
        Task { await runWaiting() }
    }

    func close(_ name: String) {
        open.remove(name)
        results[name] = nil
        failures[name] = nil
    }

    func appActiveChanged(_ active: Bool) {
        isActive = active
        if !active, analysing != nil { leftDuringAnalysis = true }
        if active { Task { await runWaiting() } }
    }

    func filmingChanged(_ filming: Bool) {
        isFilming = filming
        if !filming { Task { await runWaiting() } }
    }

    func swingsDeleted(_ fileNames: [String]) {
        waiting.removeAll { fileNames.contains($0) }
        fileNames.forEach(close)
        record { try store.remove(for: fileNames) }
    }

    func allSwingsDeleted() {
        waiting.removeAll()
        open.forEach(close)
        record { try store.removeAll() }
    }

    private func record(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            problem = "Swing analysis results couldn't be updated. " + String(describing: error)
        }
    }

    /// Analyses the waiting swings until none are left or filming starts. Waiting for it is for tests.
    func runWaiting() async {
        guard let analyzer, !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        while !isFilming, isActive, !waiting.isEmpty {
            let name = waiting.removeFirst()
            guard let swing = swingNamed(name) else { continue }   // Deleted meanwhile.
            analysing = name
            leftDuringAnalysis = false
            defer { analysing = nil }
            do {
                let analysis = try await Self.analyse(AnalysisInput(swing: swing), with: analyzer)
                guard swingNamed(name) != nil else { continue }   // Deleted while it was being analysed.
                try store.save(analysis, for: name, by: analyzer)
                if open.contains(name) { results[name] = analysis }
            } catch where leftDuringAnalysis {
                waiting.insert(name, at: 0)   // Tried again when the app comes back.
            } catch {
                problem = "A swing couldn't be analysed. " + String(describing: error)
                if open.contains(name) { failures[name] = String(describing: error) }
            }
        }
    }

    @concurrent private static func analyse(_ input: AnalysisInput, with analyzer: any SwingAnalyzer) async throws
        -> SwingAnalysis {
        try await analyzer.analyse(input)
    }
}
