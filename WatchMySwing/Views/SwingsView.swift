// Every swing saved on this device, newest session first: tap one to watch it (and share it from there), or
// choose some to delete.
// Choosing and deleting work as on the home screen's Last session row.
import SwiftUI

struct SwingsView: View {
    let coordinator: SessionCoordinator

    @State private var chosen: Set<Int>?
    @State private var confirmingDelete = false
    @State private var bytes: Int64?
    @State private var failure: (message: String, details: String)?
    @State private var review: PlaybackModel?

    private var sessions: [SavedSession] { coordinator.library.sessions }

    var body: some View {
        List {
            if sessions.isEmpty {
                ContentUnavailableView("No Swings Yet", systemImage: "figure.golf",
                                       description: Text("Start a session and each swing you hit is saved here."))
            } else {
                if let bytes {
                    Text("Swings on this \(deviceName) use \(bytes.formatted(.byteCount(style: .file))).")
                        .foregroundStyle(.secondary)
                }
                if let failure {
                    FailureView(message: failure.message, details: failure.details)
                }
                ForEach(sessions) { session in
                    Section(title(for: session)) {
                        ForEach(session.swings) { swing in
                            Button { tap(swing) } label: { row(for: swing) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(swing.spokenSummary)
                                .accessibilityAddTraits(chosen?.contains(swing.id) == true ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .navigationTitle("All Swings")
        .toolbar { toolbar }
        // If the folder can't be measured the figure is left out; Settings shows the same with its error.
        .task(id: sessions) { bytes = try? await coordinator.storageUsed() }
        .confirmationDialog(deleteQuestion, isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await deleteChosen() } }
        } message: {
            Text("They'll be removed from this device. The other device keeps its own copies.")
        }
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { closeReview() } })) {
            if let review {
                NavigationStack { PlaybackView(model: review, onClose: closeReview) }
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if let chosen {
                Button("Delete", role: .destructive) { confirmingDelete = true }
                    .disabled(chosen.isEmpty)
                Button("Cancel") { self.chosen = nil }
            } else if !sessions.isEmpty {
                Button("Choose") {
                    failure = nil
                    chosen = []
                }
            }
        }
    }

    private func row(for swing: CapturedSwing) -> some View {
        HStack(spacing: 12) {
            SwingThumbnail(swing: swing)
            VStack(alignment: .leading, spacing: 2) {
                Text("Swing \(swing.number) · \(swing.club.label)").font(.headline)
                Text(swing.details).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if let chosen {
                Image(systemName: chosen.contains(swing.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen.contains(swing.id) ? Color.accentColor : .secondary)
                    .imageScale(.large)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private func title(for session: SavedSession) -> String {
        let count = session.swings.count
        return session.startedAt.formatted(.dateTime.weekday().day().month().hour().minute())
            + " · " + (count == 1 ? "1 swing" : "\(count) swings")
    }

    private var deleteQuestion: String {
        let count = chosen?.count ?? 0
        return count == 1 ? "Delete 1 swing? This can't be undone." : "Delete \(count) swings? This can't be undone."
    }

    private var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    private func tap(_ swing: CapturedSwing) {
        guard var ticked = chosen else {
            Task { await open(swing) }
            return
        }
        if ticked.contains(swing.id) { ticked.remove(swing.id) } else { ticked.insert(swing.id) }
        chosen = ticked
    }

    private func deleteChosen() async {
        guard let ids = chosen else { return }
        chosen = nil
        let swings = sessions.flatMap(\.swings).filter { ids.contains($0.id) }
        do {
            try await coordinator.deleteSwings(swings)
        } catch {
            failure = ("Some swings couldn't be deleted.", String(describing: error))
        }
    }

    private func open(_ swing: CapturedSwing) async {
        failure = nil
        do {
            review = PlaybackModel(swing: try await swing.load())
        } catch {
            failure = ("That swing couldn't be opened.", String(describing: error))
        }
    }

    private func closeReview() {
        review?.tearDown()
        review = nil
    }
}
