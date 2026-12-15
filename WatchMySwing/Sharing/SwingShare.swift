// Makes a swing report to share from the review screen: the photos at each moment and the PDF, written to a
// temporary folder, then handed to the iOS share sheet. Made only when asked, never while filming.
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class SwingShare {
    enum State: Equatable {
        case idle
        case making
        case ready([URL])
        case failed(String)
    }

    private(set) var state = State.idle
    @ObservationIgnored private var task: Task<Void, Never>?

    var isReady: Bool {
        if case .ready = state { true } else { false }
    }

    func makeReport(for model: PlaybackModel, analysis: SwingAnalysis) {
        guard state != .making else { return }
        state = .making
        let urls = model.swing.clips.map(\.url)
        let moments = SwingStills.moments(tracks: analysis.tracks ?? [], clipFileNames: urls.map(\.lastPathComponent),
                                          timeline: model.timeline)
        let framings = model.framings
        task = Task {
            do {
                let files = try await Self.write(urls: urls, moments: moments, analysis: analysis, framings: framings)
                guard !Task.isCancelled else { return }
                state = .ready(files)
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed(String(describing: error))
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        state = .idle
    }

    func finished() {
        state = .idle
    }

    /// The report's heading, from the clip's file name: "Swing 3 · Long iron" and when it was filmed.
    nonisolated static func heading(for fileName: String) -> (title: String, subtitle: String) {
        guard let name = SwingFileName(fileName) else { return ("Swing", "") }
        let when = name.savedAt.formatted(date: .abbreviated, time: .shortened)
        return ("Swing \(name.number) · \(name.club.label)", "Filmed \(when)")
    }

    @concurrent
    private static func write(urls: [URL], moments: [SwingMoment], analysis: SwingAnalysis,
                              framings: [GolferFraming?]) async throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Swing report")
        try? FileManager.default.removeItem(at: folder)   // Last report's files; there may be none.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var photos: [(title: String, image: UIImage)] = []
        var files: [URL] = []
        for (number, moment) in moments.enumerated() {
            try Task.checkCancellation()
            var frames: [CGImage] = []
            for (index, url) in urls.enumerated() { frames.append(try await SwingStills.frame(of: url, at: moment.clipTimes[index])) }
            let poses = urls.indices.map { index in
                analysis.tracks?.first { $0.fileName == urls[index].lastPathComponent }?.pose(at: moment.clipTimes[index])
            }
            let image = SwingStills.photo(title: moment.title, frames: frames, poses: poses, framings: framings)
            guard let jpeg = image.jpegData(compressionQuality: 0.85) else { continue }
            let file = folder.appending(path: "\(number + 1) \(moment.title).jpg")
            try jpeg.write(to: file)
            photos.append((moment.title, image))
            files.append(file)
        }
        let heading = heading(for: urls.first?.lastPathComponent ?? "")
        let pdf = SwingReport.pdf(title: heading.title, subtitle: heading.subtitle,
                                  headline: SwingTips.headline(for: analysis), photos: photos,
                                  notes: SwingTips.notes(for: analysis))
        let report = folder.appending(path: "\(heading.title.replacingOccurrences(of: " · ", with: " ")) report.pdf")
        try pdf.write(to: report)
        return [report] + files
    }
}
