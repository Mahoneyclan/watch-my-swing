// The Settings sheet, opened from the gear on the home screen: whether each swing replays straight away, whether framing advice is spoken,
// and the space saved swings use, with Delete All Swings.
import SwiftUI

struct SettingsView: View {
    let swingStorage: SessionCoordinator
    let onDone: () -> Void

    @AppStorage(SessionModel.replaysSwingsKey) private var replaysSwings = false
    @AppStorage(SessionModel.speaksFramingKey) private var speaksFraming = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Replay Each Swing", isOn: $replaysSwings)
                    Toggle("Speak Framing Advice", isOn: $speaksFraming)
                } header: {
                    Text("During a session")
                } footer: {
                    Text("Replay plays each swing at quarter speed as soon as it's saved; filming carries on behind it. Framing advice is spoken while you set up, so you don't need to see the screen.")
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
