// A row of the session's swings, newest last. Tap one to watch it in the player, or, when choosing swings
// to delete, to tick it.
import SwiftUI

struct SwingStrip: View {
    let swings: [CapturedSwing]
    /// The ticked swings while choosing; nil when tapping opens a swing.
    var chosen: Binding<Set<Int>>? = nil
    let onSelect: (CapturedSwing) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(swings) { swing in
                        Button { tap(swing) } label: { tile(for: swing) }
                            .buttonStyle(.plain)
                            .id(swing.id)
                            .accessibilityLabel(accessibilityText(for: swing))
                            .accessibilityAddTraits(isTicked(swing) ? .isSelected : [])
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

    private func tap(_ swing: CapturedSwing) {
        guard let chosen else { return onSelect(swing) }
        if chosen.wrappedValue.contains(swing.id) {
            chosen.wrappedValue.remove(swing.id)
        } else {
            chosen.wrappedValue.insert(swing.id)
        }
    }

    private func isTicked(_ swing: CapturedSwing) -> Bool {
        chosen?.wrappedValue.contains(swing.id) == true
    }

    private func tile(for swing: CapturedSwing) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Swing \(swing.number)").font(.subheadline.bold())
                if chosen != nil {
                    Spacer(minLength: 4)
                    Image(systemName: isTicked(swing) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isTicked(swing) ? Color.accentColor : .secondary)
                }
            }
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
