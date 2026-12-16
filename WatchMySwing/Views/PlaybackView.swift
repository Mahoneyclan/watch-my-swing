// Main screen: the clips side by side (on every device: the owner's choice, 14 Dec 2026), how they were
// lined up, the controls, Share (the standard iOS share sheet: save to Photos, AirDrop, Messages), the body
// tracking switch and the swing feedback (slice 5).
import SwiftUI

struct PlaybackView: View {
    @Bindable var model: PlaybackModel
    let onClose: () -> Void

    @Environment(\.analysisQueue) private var analysisQueue
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Stored setting: never rename.
    @AppStorage("showsTracking") private var showsTracking = true
    @State private var share = SwingShare()

    /// The swing's analysis is filed under this device's clip.
    private var swingName: String { model.swing.clips.first?.url.lastPathComponent ?? "" }
    private var analysis: SwingAnalysis? { analysisQueue?.results[swingName] }

    var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: 16) {
                    review
                    AnalysisPanel(queue: analysisQueue, swingName: swingName, compact: false)
                }
            } else {
                review.safeAreaInset(edge: .bottom) {
                    AnalysisPanel(queue: analysisQueue, swingName: swingName, compact: true)
                }
            }
        }
        .padding()
        .navigationTitle("Swing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done", action: onClose)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: $showsTracking) {
                    Label("Body tracking lines", systemImage: "figure.golf")
                }
                .toggleStyle(.button)
                shareMenu
            }
        }
        .overlay {
            if share.state == .making {
                VStack(spacing: 12) {
                    ProgressView("Making the swing report…")
                    Button("Cancel") { share.cancel() }
                        .buttonStyle(.bordered)
                }
                .padding(24)
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .sheet(isPresented: Binding(get: { share.isReady }, set: { if !$0 { share.finished() } })) {
            if case .ready(let files) = share.state { ShareSheet(items: files) }
        }
        .alert("The swing report couldn't be made.", isPresented: Binding(
            get: { if case .failed = share.state { true } else { false } }, set: { if !$0 { share.finished() } })) {
            Button("OK") { share.finished() }
        } message: {
            if case .failed(let details) = share.state { Text("Details: \(details)") }
        }
        .task { analysisQueue?.open(swingName) }
        .onChange(of: analysis, initial: true) { _, analysis in
            if let analysis { model.frame(from: analysis) }
        }
        .onDisappear {
            share.cancel()
            analysisQueue?.close(swingName)
        }
    }

    /// The videos as they are, or the swing report (photos and PDF) once the swing has been analysed.
    private var shareMenu: some View {
        Menu {
            Button {
                if let analysis { share.makeReport(for: model, analysis: analysis) }
            } label: {
                Label("Swing report (PDF and photos)", systemImage: "doc.richtext")
            }
            .disabled(analysis == nil || share.state == .making)
            ShareLink(items: model.swing.clips.map(\.url)) {
                Label("Videos", systemImage: "video")
            }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }

    private var review: some View {
        VStack(spacing: 12) {
            videos
            if let note = alignmentNote {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            PlaybackControls(model: model)
        }
    }

    private var videos: some View {
        HStack(spacing: 6) {
            ForEach(model.players.indices, id: \.self) { index in
                PlayerLayerView(player: model.players[index], framing: model.framings[index])
                    .background(.black)
                    .overlay { tracking(for: index) }
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if model.players.count > 1 {
                            Text(model.swing.clipNames[index])
                                .font(.caption.bold())
                                .padding(6)
                                .background(.thinMaterial, in: .capsule)
                                .padding(8)
                        }
                    }
                    .accessibilityLabel("\(model.swing.clipNames[index]) video")
            }
        }
    }

    @ViewBuilder private func tracking(for index: Int) -> some View {
        let fileName = model.swing.clips[index].url.lastPathComponent
        if showsTracking, let track = analysis?.tracks?.first(where: { $0.fileName == fileName }) {
            SkeletonOverlay(pose: track.pose(at: model.timeline.clipTime(index, at: model.currentTime)),
                            aspect: track.aspect, framing: model.framings[index])
        }
    }

    private var alignmentNote: String? {
        switch model.swing.alignment.source {
        case .singleClip: nil
        case .impactSound: "Lined up on the sound of impact."
        case .sharedClock: "Lined up by the two devices' shared clock. Nudge if it's a frame out."
        case .swingPhase: "No clear impact sound, so lined up on the swing itself. Step to impact and nudge if it's out."
        case .notFound: "Couldn't find impact in both clips. Use the nudge buttons to line them up."
        }
    }
}
