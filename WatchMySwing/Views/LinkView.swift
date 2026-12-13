// Linking the iPhone and iPad: a status row for the home screen and the sheet that walks through linking.
import SwiftUI

struct LinkStatusRow: View {
    let link: LinkModel
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: link.status == .linked ? "link.circle.fill" : "link.circle")
                    .font(.title2)
                    .foregroundStyle(link.status == .linked ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding()
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }

    private var other: String { link.role == .host ? "iPhone" : "iPad" }

    private var title: String {
        link.paired == nil ? (link.role == .host ? "Link iPhone" : "Link to iPad") : "Linked \(other)"
    }

    private var detail: String {
        switch link.status {
        case .linked: "Connected"
        case .connecting, .reconnecting: "Looking for your \(other)…"
        case .searching, .checkCode, .waitingForOther: "Linking…"
        case .notLinked: link.paired == nil ? "Film from two angles with your \(other)" : "Not connected"
        }
    }
}

struct LinkView: View {
    let link: LinkModel
    let onDone: () -> Void

    @State private var confirmingForget = false

    private var other: String { link.role == .host ? "iPhone" : "iPad" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    content
                    if let note = link.note {
                        Label(note, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let failure = link.failure {
                        FailureView(message: failure.message, details: failure.details)
                    }
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(link.role == .host ? "iPhone camera" : "Link to iPad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch link.status {
        case .notLinked:
            VStack(spacing: 16) {
                Text("Open WatchMySwing on your \(other) and tap \(link.role == .host ? "Link to iPad" : "Link iPhone") there too. Keep Wi-Fi on for both; they don't need to be on a network.")
                    .multilineTextAlignment(.center)
                Button(link.paired == nil ? "Start Linking" : "Link Again") { link.startPairing() }
                    .buttonStyle(.borderedProminent)
                if link.paired != nil {
                    Button("Connect") { link.connect() }
                }
            }
        case .searching:
            VStack(spacing: 16) {
                ProgressView()
                Text("Looking for your \(other). Open WatchMySwing on it and start linking there too.")
                    .multilineTextAlignment(.center)
                Button("Cancel", role: .cancel) { link.cancel() }
            }
        case .checkCode(let code):
            VStack(spacing: 16) {
                codeText(code)
                Text("Does your \(other) show the same number?").multilineTextAlignment(.center)
                Button("Match") { link.match() }
                    .buttonStyle(.borderedProminent)
                Button("Doesn't Match", role: .cancel) { link.cancel() }
            }
        case .waitingForOther(let code):
            VStack(spacing: 16) {
                codeText(code)
                ProgressView()
                Text("Now tap Match on your \(other).").multilineTextAlignment(.center)
                Button("Cancel", role: .cancel) { link.cancel() }
            }
        case .connecting, .reconnecting:
            VStack(spacing: 16) {
                ProgressView()
                Text(link.status == .reconnecting ? "Lost the link. Looking for your \(other) again…"
                                                   : "Looking for your \(other)… Open WatchMySwing on it.")
                    .multilineTextAlignment(.center)
                forgetButton
            }
        case .linked:
            VStack(spacing: 16) {
                Label("Linked to your \(other)", systemImage: "checkmark.circle.fill")
                    .font(.title3.bold())
                    .foregroundStyle(.green)
                if let best = link.clock.best {
                    // Shown while slice 3 is being tested: how well the two clocks agree.
                    Text("Clock gap \(best.offset * 1000, specifier: "%.1f") ms · round trip \(best.roundTrip * 1000, specifier: "%.1f") ms")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                forgetButton
            }
        }
    }

    private func codeText(_ code: String) -> some View {
        Text("\(code.prefix(3)) \(code.suffix(3))")
            .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
            .accessibilityLabel(code.map(String.init).joined(separator: " "))
    }

    private var forgetButton: some View {
        Button("Forget This \(other)", role: .destructive) { confirmingForget = true }
            .confirmationDialog("Forget this \(other)?", isPresented: $confirmingForget, titleVisibility: .visible) {
                Button("Forget", role: .destructive) { link.forget() }
            } message: {
                Text("You'll need to link again with the 6-digit check before filming from two angles.")
            }
    }
}
