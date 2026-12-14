// The first screen: start a filming session, watch the last session's swings, choose videos from Photos, or open Settings.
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
                    Text("Set up your iPhone or iPad, pick your club and hit. Each swing is saved when the app hears the ball.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)
                .padding(.top)

                LinkStatusRow(link: link) { showingLink = true }
                    .padding(.horizontal)

                if !lastSession.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Last session").font(.headline).padding(.horizontal)
                        SwingStrip(swings: lastSession) { swing in
                            Task { await open(swing) }
                        }
                        if let reviewFailure {
                            FailureView(message: "That swing couldn't be opened.", details: reviewFailure)
                                .padding(.horizontal)
                        }
                    }
                }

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

    private func open(_ swing: CapturedSwing) async {
        reviewFailure = nil
        do {
            onLoaded(try await swing.load())
        } catch {
            reviewFailure = String(describing: error)
        }
    }
}
