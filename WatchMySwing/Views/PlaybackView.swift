// Main screen: the clips side by side (on every device: the owner's choice, 14 Dec 2026), how they were
// lined up, the controls, and Share (the standard iOS share sheet: save to Photos, AirDrop, Messages).
import SwiftUI

struct PlaybackView: View {
    @Bindable var model: PlaybackModel
    let onClose: () -> Void

    var body: some View {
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
        .padding()
        .navigationTitle("Swing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done", action: onClose)
            }
            ToolbarItem(placement: .primaryAction) {
                ShareLink(items: model.swing.clips.map(\.url)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private var videos: some View {
        HStack(spacing: 6) {
            ForEach(model.players.indices, id: \.self) { index in
                PlayerLayerView(player: model.players[index], framing: model.framings[index])
                    .background(.black)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if model.players.count > 1 {
                            Text("Clip \(index + 1)")
                                .font(.caption.bold())
                                .padding(6)
                                .background(.thinMaterial, in: .capsule)
                                .padding(8)
                        }
                    }
                    .accessibilityLabel("Clip \(index + 1) video")
            }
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
