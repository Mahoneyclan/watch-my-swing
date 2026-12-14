// Runs the swing analyzer on saved swings, one at a time in the background and only while not filming, so
// it can't slow capture, the link, or add heat. With no analyzer installed (today) it does nothing.
import Foundation
import Observation

@MainActor
@Observable
final class AnalysisQueue {
    /// Set when an analysis couldn't be made or saved; the swing itself is unaffected.
    private(set) var problem: String?
    /// True while a swing is being analysed.
    private(set) var isRunning = false

    @ObservationIgnored private let analyzer: (any SwingAnalyzer)?
    @ObservationIgnored private let store: AnalysisStore
    /// Looks up a swing's current state (its other angle may have arrived since it was queued).
    @ObservationIgnored private let swingNamed: @MainActor (String) -> CapturedSwing?
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var isFilming = false

    init(analyzer: (any SwingAnalyzer)?, store: AnalysisStore, swingNamed: @escaping @MainActor (String) -> CapturedSwing?) {
        self.analyzer = analyzer
        self.store = store
        self.swingNamed = swingNamed
    }

    func swingSaved(_ swing: CapturedSwing) {
        guard analyzer != nil else { return }
        let name = swing.url.lastPathComponent
        if !waiting.contains(name) { waiting.append(name) }
        Task { await runWaiting() }
    }

    func filmingChanged(_ filming: Bool) {
        isFilming = filming
        if !filming { Task { await runWaiting() } }
    }

    func swingsDeleted(_ fileNames: [String]) {
        waiting.removeAll { fileNames.contains($0) }
        record { try store.remove(for: fileNames) }
    }

    func allSwingsDeleted() {
        waiting.removeAll()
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
        while !isFilming, !waiting.isEmpty {
            let name = waiting.removeFirst()
            guard let swing = swingNamed(name) else { continue }   // Deleted meanwhile.
            do {
                let analysis = try await Self.analyse(AnalysisInput(swing: swing), with: analyzer)
                guard swingNamed(name) != nil else { continue }   // Deleted while it was being analysed.
                try store.save(analysis, for: name, by: analyzer)
            } catch {
                problem = "A swing couldn't be analysed. " + String(describing: error)
            }
        }
    }

    @concurrent private static func analyse(_ input: AnalysisInput, with analyzer: any SwingAnalyzer) async throws
        -> SwingAnalysis {
        try await analyzer.analyse(input)
    }
}
