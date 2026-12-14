// How much space this device's saved swings use, and a button to delete them all (with a confirm step), so
// the device doesn't run out of storage (the iPad did, 13 Dec 2026).
import SwiftUI

struct StorageRow: View {
    let coordinator: SessionCoordinator

    @State private var bytes: Int64?
    @State private var confirming = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bytes {
                Text(bytes == 0 ? "No swings saved on this \(deviceName)."
                                : "Swings on this \(deviceName) use \(bytes.formatted(.byteCount(style: .file))).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if bytes > 0 {
                    Button("Delete All Swings…", role: .destructive) { confirming = true }
                        .frame(minHeight: 44)
                }
            }
            if let failure {
                FailureView(message: "The swings couldn't all be deleted.", details: failure)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: coordinator.isFilming) { await refresh() }   // Again after each session.
        .confirmationDialog("Delete all swings on this \(deviceName)?", isPresented: $confirming,
                            titleVisibility: .visible) {
            Button("Delete All Swings", role: .destructive) { Task { await deleteAll() } }
        } message: {
            Text("This can't be undone. The other device keeps its own copies until you delete them there.")
        }
    }

    private var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    private func refresh() async {
        do {
            bytes = try await coordinator.storageUsed()
        } catch {
            failure = String(describing: error)
        }
    }

    private func deleteAll() async {
        failure = nil
        do {
            try await coordinator.deleteAllSwings()
        } catch {
            failure = String(describing: error)
        }
        await refresh()
    }
}
