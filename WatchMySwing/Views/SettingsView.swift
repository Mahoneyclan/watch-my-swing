// The Settings sheet, opened from the gear on the home screen: whether each swing replays straight away,
// and the space saved swings use, with Delete All Swings.
import SwiftUI

struct SettingsView: View {
    let swingStorage: SessionCoordinator
    let onDone: () -> Void

    @AppStorage(SessionModel.replaysSwingsKey) private var replaysSwings = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Replay Each Swing", isOn: $replaysSwings)
                } header: {
                    Text("During a session")
                } footer: {
                    Text("Plays each swing at quarter speed as soon as it's saved. Filming carries on behind it.")
                }
                Section("Saved swings") {
                    StorageRow(coordinator: swingStorage)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
        }
    }
}
