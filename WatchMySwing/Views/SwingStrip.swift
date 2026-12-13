// A row of the session's swings, newest last. Tap one to watch it in the player.
import SwiftUI

struct SwingStrip: View {
    let swings: [CapturedSwing]
    let onSelect: (CapturedSwing) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(swings) { swing in
                        Button { onSelect(swing) } label: { tile(for: swing) }
                            .buttonStyle(.plain)
                            .id(swing.id)
                            .accessibilityLabel(accessibilityText(for: swing))
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            .onChange(of: swings.last?.id) { _, last in
                if let last { withAnimation { proxy.scrollTo(last) } }
            }
        }
    }

    private func tile(for swing: CapturedSwing) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Swing \(swing.number)").font(.subheadline.bold())
            Text(swing.club.label).font(.caption)
            Text(details(for: swing)).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 96, minHeight: 44, alignment: .leading)
        .padding(10)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
    }

    private func details(for swing: CapturedSwing) -> String {
        let size = swing.bytes.formatted(.byteCount(style: .file))
        let angles = swing.otherAngle == nil ? "" : "2 angles · "
        return angles + (swing.impactInClip == nil ? "Kept · \(size)" : size)
    }

    private func accessibilityText(for swing: CapturedSwing) -> String {
        "Swing \(swing.number), \(swing.club.label)" + (swing.impactInClip == nil ? ", kept by hand" : "")
            + (swing.otherAngle == nil ? "" : ", both angles")
    }
}
