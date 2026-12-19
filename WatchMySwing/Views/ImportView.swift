// First screen: choose one or two swing videos from Photos, then wait while they're lined up.
import os
import PhotosUI
import SwiftUI

struct ImportView: View {
    let onLoaded: (LoadedSwing) -> Void

    @State private var selection: [PhotosPickerItem] = []
    @State private var step: LoadStep?
    @State private var failure: Failure?

    private let loader = SwingLoader()
    private static let log = Logger(subsystem: "com.mahoney.watchmyswing", category: "import")

    struct Failure {
        let message: String
        let details: String
    }

    var body: some View {
        VStack(spacing: 24) {
            if let step {
                ProgressView(Self.text(for: step))
                    .controlSize(.large)
            } else {
                ContentUnavailableView {
                    Label("Choose your swing", systemImage: "figure.golf")
                } description: {
                    Text("Choose one video, or two videos of the same swing from different angles. Two videos are lined up on the sound of impact.")
                } actions: {
                    PhotosPicker(selection: $selection, maxSelectionCount: 2, matching: .videos,
                                 preferredItemEncoding: .current) {
                        Label("Choose Swings", systemImage: "photo.on.rectangle")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
                if let failure {
                    FailureView(message: failure.message, details: failure.details)
                }
            }
        }
        .padding()
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            Task { await load(items) }
        }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        failure = nil
        step = .readingClips
        defer {
            step = nil
            selection = []
        }
        do {
            try WorkingFolder.imports.clear()
            var urls: [URL] = []
            for item in items {
                guard let movie = try await item.loadTransferable(type: ImportedMovie.self) else {
                    throw SwingLoadError.noVideo
                }
                urls.append(movie.url)
            }
            let swing = try await loader.load(urls) { step = $0 }
            onLoaded(swing)
        } catch {
            Self.log.error("Loading swings failed: \(String(describing: error), privacy: .public)")
            failure = Failure(message: Self.message(for: error), details: String(describing: error))
        }
    }

    private static func text(for step: LoadStep) -> String {
        switch step {
        case .readingClips: "Getting your videos…"
        case .listeningForImpact: "Listening for impact…"
        case .lookingForSwing: "No clear impact sound. Looking for the swing instead…"
        }
    }

    private static func message(for error: Error) -> String {
        switch error {
        case SwingLoadError.noVideo: "That doesn't look like a video WatchMySwing can play. Try another one."
        case SwingLoadError.unreadableTiming: "WatchMySwing couldn't read the timing in that video. Try another one."
        default: "Something went wrong getting those videos. Try again, or pick different ones."
        }
    }
}

struct FailureView: View {
    let message: String
    let details: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle")
            DisclosureGroup("Details") {
                Text(details)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
        }
        .padding()
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
    }
}
