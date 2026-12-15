// The swing feedback on the review screen (owner's layout, 14 Dec 2026): a panel down the right on the iPad,
// and a card at the bottom on the iPhone showing one line, tapped or dragged up for the full list.
import SwiftUI

extension EnvironmentValues {
    /// The app's swing analysis, for the review screen; nil if its results store couldn't be opened.
    @Entry var analysisQueue: AnalysisQueue? = nil
}

struct AnalysisPanel: View {
    let queue: AnalysisQueue?
    let swingName: String
    /// The iPhone's card rather than the iPad's panel.
    let compact: Bool

    @State private var expanded = false

    private enum Status {
        case message(String)
        case analysing
        case failed(String)
        case ready(SwingAnalysis)
    }

    private var status: Status {
        guard let queue else { return .message("Swing analysis isn't available on this device right now.") }
        if let result = queue.results[swingName] { return .ready(result) }
        if let failure = queue.failures[swingName] { return .failed(failure) }
        if !queue.canAnalyse(swingName) { return .message("Swing analysis is for swings filmed in this app.") }
        if queue.isFilming { return .message("This swing is analysed when you stop filming.") }
        return .analysing
    }

    private var headline: String {
        switch status {
        case .message(let text): text
        case .analysing: "Analysing this swing…"
        case .failed: "This swing couldn't be analysed."
        case .ready(let analysis): SwingTips.headline(for: analysis)
        }
    }

    var body: some View {
        if compact { card } else { panel }
    }

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Swing analysis").font(.headline)
                details
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .frame(width: 320)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().fill(.secondary).frame(width: 36, height: 5).frame(maxWidth: .infinity)
            Button { withAnimation { expanded.toggle() } } label: {
                HStack {
                    if case .analysing = status { ProgressView() }
                    Text(headline).font(.subheadline.bold()).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.up")
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Hides the details." : "Shows the details.")
            if expanded {
                ScrollView { details.frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 340)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .gesture(DragGesture(minimumDistance: 20).onEnded { drag in
            withAnimation { expanded = drag.translation.height < 0 }
        })
    }

    @ViewBuilder private var details: some View {
        switch status {
        case .message(let text):
            Text(text).foregroundStyle(.secondary)
        case .analysing:
            HStack(spacing: 8) {
                ProgressView()
                Text("Analysing this swing. Body tracking takes a little while.")
            }
            .foregroundStyle(.secondary)
        case .failed(let details):
            FailureView(message: "This swing couldn't be analysed.", details: details)
        case .ready(let analysis):
            VStack(alignment: .leading, spacing: 14) {
                ForEach(SwingTips.notes(for: analysis)) { note in
                    NoteRow(note: note)
                }
                Text("Measured by body tracking on each video. A guide, not a coach.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct NoteRow: View {
    let note: MeasureNote

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(note.title).font(.subheadline.bold())
                Spacer()
                if note.worthAWatch {
                    Label("Worth a look", systemImage: "exclamationmark.circle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
            }
            Text(note.reading)
            if !note.tip.isEmpty {
                Text(note.tip).font(.footnote).foregroundStyle(.secondary)
            }
            Text(note.evidence).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
