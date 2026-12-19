// The first screen: start a filming session, watch or delete the last session's swings, open all swings, choose videos from Photos, or open Settings.
import SwiftUI

struct HomeView: View {
    let link: LinkModel
    let lastSession: [CapturedSwing]
    let onStartSession: (ClubGroup) -> Void
    let swingStorage: SessionCoordinator
    let onLoaded: (LoadedSwing) -> Void

    @AppStorage(ClubGroup.storageKey) private var savedClub = ClubGroup.driver
    @State private var reviewFailure: String?
    @State private var showingLink = false
    @State private var showingSettings = false
    /// Non-nil while choosing swings to delete.
    @State private var chosen: Set<Int>?
    @State private var confirmingDelete = false
    @State private var deleteFailure: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 12) {
                    Menu {
                        Section("Which club?") {
                            ForEach(ClubGroup.allCases) { club in
                                Button {
                                    savedClub = club
                                    onStartSession(club)
                                } label: {
                                    if club == savedClub {
                                        Label(club.label, systemImage: "checkmark")
                                    } else {
                                        Text(club.label)
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("Start Session", systemImage: "video")
                            .font(.headline)
                            .frame(minHeight: 44)
                            .padding(.horizontal)
                    }
                    .buttonStyle(.borderedProminent)
                    Text("Put your iPhone on the ground behind you, looking down the line, pick your club and hit. Each swing is saved when the app hears the ball. Add a 2nd device side on for a second angle.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)
                .padding(.top)

                LinkStatusRow(link: link) { showingLink = true }
                    .padding(.horizontal)

                if let problem = swingStorage.library.problem {
                    FailureView(message: "Saved swing details had a problem. Your clips are still on this device.",
                                details: problem)
                        .padding(.horizontal)
                }

                if !lastSession.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        lastSessionHeader
                        SwingStrip(swings: lastSession, chosen: chosenBinding) { swing in
                            Task { await open(swing) }
                        }
                        if let deleteFailure {
                            FailureView(message: "Some swings couldn't be deleted.", details: deleteFailure)
                                .padding(.horizontal)
                        }
                        if let reviewFailure {
                            FailureView(message: "That swing couldn't be opened.", details: reviewFailure)
                                .padding(.horizontal)
                        }
                    }
                }

                NavigationLink {
                    SwingsView(coordinator: swingStorage)
                } label: {
                    Label("All Swings", systemImage: "film.stack")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .padding(.horizontal)

                ImportView(onLoaded: onLoaded)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { showingSettings = true }
            }
        }
        .sheet(isPresented: $showingLink) {
            LinkView(link: link) { showingLink = false }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(swingStorage: swingStorage) { showingSettings = false }
        }
    }

    private var lastSessionHeader: some View {
        HStack {
            Text("Last session").font(.headline)
            Spacer()
            if let chosen {
                Button("Delete", role: .destructive) { confirmingDelete = true }
                    .disabled(chosen.isEmpty)
                Button("Cancel") { self.chosen = nil }
            } else {
                Button("Choose") {
                    deleteFailure = nil
                    chosen = []
                }
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal)
        .confirmationDialog(deleteQuestion, isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await deleteChosen() } }
        } message: {
            Text("They'll be removed from this device. The other device keeps its own copies.")
        }
    }

    private var chosenBinding: Binding<Set<Int>>? {
        guard chosen != nil else { return nil }
        return Binding { chosen ?? [] } set: { chosen = $0 }
    }

    private var deleteQuestion: String {
        let count = chosen?.count ?? 0
        return count == 1 ? "Delete 1 swing? This can't be undone." : "Delete \(count) swings? This can't be undone."
    }

    private func deleteChosen() async {
        guard let ids = chosen else { return }
        chosen = nil
        do {
            try await swingStorage.deleteSwings(lastSession.filter { ids.contains($0.id) })
        } catch {
            deleteFailure = String(describing: error)
        }
    }

    private func open(_ swing: CapturedSwing) async {
        reviewFailure = nil
        do {
            onLoaded(try await swing.load())
        } catch {
            reviewFailure = String(describing: error)
        }
    }
}
