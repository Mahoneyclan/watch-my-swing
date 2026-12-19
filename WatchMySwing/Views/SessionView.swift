// The filming screen: the live camera, what the app is doing, the club, Keep That, and this session's swings.
import SwiftUI

struct SessionView: View {
    @Bindable var model: SessionModel
    /// Whether the other device is following this session; nil when no device is linked.
    var linkNote: String?
    /// The linked device has stopped following: warned about on screen and out loud.
    var linkDown = false
    let onClose: () -> Void

    @AppStorage(ClubGroup.storageKey) private var savedClub = ClubGroup.driver
    @AppStorage(CameraSide.storageKey) private var savedSide = CameraSide.back
    @AppStorage(SessionModel.replaysSwingsKey) private var replaysSwings = false
    /// This device's view, remembered per device; empty until first chosen (never guessed).
    @AppStorage(SwingView.storageKey) private var savedView = ""
    @AppStorage(Handedness.storageKey) private var handedness = Handedness.right
    @AppStorage(SessionModel.speaksFramingKey) private var speaksFraming = true
    @State private var review: PlaybackModel?
    @State private var reviewFailure: String?
    /// The zoom when the current pinch began.
    @State private var pinchStart: Double?
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreviewView(session: model.camera.previewSession, isRunning: model.status != .starting,
                              side: model.side)
                .ignoresSafeArea()
                .gesture(pinchToZoom)
                .onTapGesture(count: 2) { Task { await model.setZoom(1) } }
            VStack(spacing: 12) {
                topBar
                Spacer()
                if let replay = model.replay {
                    ReplayView(swing: replay, onFinish: model.replayFinished)
                        .id(replay.id)
                        .frame(maxWidth: 720, maxHeight: 520)
                        .padding(.horizontal)
                }
                Spacer()
                messages
                bottomBar
            }
            .padding(.vertical)
        }
        .task {
            model.replaysSwings = replaysSwings
            model.swingView = chosenView
            model.handedness = handedness
            model.speaksFraming = speaksFraming
            await model.start()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: model.club) { _, club in savedClub = club }
        .onChange(of: model.side) { _, side in savedSide = side }
        .onChange(of: linkDown) { _, down in
            model.announce(down ? "link lost, filming here only" : "linked again")
        }
        .sheet(isPresented: Binding(get: { review != nil }, set: { if !$0 { closeReview() } })) {
            if let review {
                NavigationStack { PlaybackView(model: review, onClose: closeReview) }
            }
        }
    }

    /// Which way this device looks at the golfer, saved with each swing for analysis later.
    private var viewMenu: some View {
        Menu {
            Picker("This camera films", selection: Binding<SwingView?>(
                get: { chosenView },
                set: {
                    savedView = $0?.rawValue ?? ""
                    model.swingView = $0
                })) {
                ForEach(SwingView.allCases) { Text($0.label).tag(Optional($0)) }
            }
        } label: {
            Label(chosenView.label, systemImage: "eye")
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(minHeight: 44)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial, in: .capsule)
        }
        .accessibilityLabel("View: \(chosenView.label). Change view.")
    }

    /// The view picked on this device, or the usual one for it until then.
    private var chosenView: SwingView {
        SwingView(rawValue: savedView) ?? .usual(isPad: UIDevice.current.userInterfaceIdiom == .pad)
    }

    /// Rows sized for a narrow iPhone with large text: the session buttons, then the club and view (each
    /// sharing the width so their names show), then the status.
    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                // A Mac has one camera, with no front or back to switch between.
                if !ProcessInfo.processInfo.isMacCatalystApp {
                    Button {
                        Task { await model.switchCamera() }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: .circle)
                    }
                    .disabled(!model.canSwitchCamera)
                    .accessibilityLabel(model.side == .back ? "Switch to front camera" : "Switch to back camera")
                }
                Spacer(minLength: 0)
                Button {
                    Task {
                        await model.end()
                        onClose()
                    }
                } label: {
                    Text(model.status == .ended ? "Close" : "End Session")
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                        .foregroundStyle(.white)
                        .background(.red, in: .capsule)
                }
                .disabled(model.status == .ending)
            }
            HStack(spacing: 10) {
                Menu {
                    Picker("Club", selection: $model.club) {
                        ForEach(ClubGroup.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    Label(model.club.label, systemImage: "figure.golf")
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial, in: .capsule)
                }
                .accessibilityLabel("Club: \(model.club.label). Change club.")
                viewMenu
            }
            // Solid and large, to read in sunshine from the ball.
            Text(statusText)
                .font(.title2.bold())
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(.black.opacity(0.8), in: .rect(cornerRadius: 12))
            if let linkNote {
                Label(linkNote, systemImage: linkDown ? "exclamationmark.triangle.fill" : "link")
                    .font(linkDown ? .subheadline.bold() : .footnote)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(linkDown ? AnyShapeStyle(.red) : AnyShapeStyle(.black.opacity(0.7)), in: .capsule)
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder private var messages: some View {
        if let failure = model.failure {
            VStack(spacing: 8) {
                FailureView(message: failure.message, details: failure.details)
                if failure.opensSettings, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(settings) }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.horizontal)
        }
        if let reviewFailure {
            FailureView(message: "That swing couldn't be opened.", details: reviewFailure)
                .background(.regularMaterial, in: .rect(cornerRadius: 12))
                .padding(.horizontal)
        }
        // Only while waiting for a swing: mid-swing the body moves and the advice would flicker.
        if let framing = model.framing, model.status == .listening, model.replay == nil {
            Label(framing.message, systemImage: framing == .ok ? "checkmark.circle.fill" : "viewfinder")
                .font(.callout.weight(.semibold))
                .foregroundStyle(framing == .ok ? .green : .orange)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: .capsule)
                .padding(.horizontal)
        }
        if model.isWarm {
            Label("The device is warm, so filming has dropped to 120 fps.", systemImage: "thermometer.high")
                .font(.footnote)
                .padding(8)
                .background(.regularMaterial, in: .capsule)
        }
    }

    /// Pinch the live picture to zoom the camera, as in the Camera app; it changes what's filmed.
    private var pinchToZoom: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? model.zoom
                pinchStart = start
                Task { await model.setZoom(start * value.magnification) }
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// Shows the zoom; tapping swaps between 1× and the widest (or back to 1×), like the Camera app.
    @ViewBuilder private var zoomButton: some View {
        if model.zoomRange.upperBound > model.zoomRange.lowerBound {
            let label = model.zoom.formatted(.number.precision(.fractionLength(0...1))) + "×"
            Button {
                let wide = model.zoomRange.lowerBound
                Task { await model.setZoom(model.zoom == 1 && wide < 1 ? wide : 1) }
            } label: {
                Text(label)
                    .font(.footnote.bold().monospacedDigit())
                    .frame(minWidth: 44, minHeight: 44)
                    .background(.regularMaterial, in: .circle)
            }
            .foregroundStyle(model.zoom == 1 ? Color.primary : Color.yellow)
            .accessibilityLabel("Zoom \(label)")
            .accessibilityHint("Pinch the picture to zoom in or out. Double-tap the picture to go back to 1×.")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.5 : -0.5
                Task { await model.setZoom(model.zoom + step) }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            zoomButton
            Button {
                Task { await model.keepThat() }
            } label: {
                Label("Keep That", systemImage: "square.and.arrow.down")
                    .font(.title3.bold())
                    .frame(maxWidth: 500, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal)
            .disabled(!model.canKeep)
            .accessibilityHint("Saves the last few seconds, for a shot the app didn't hear.")
            if !model.swings.isEmpty {
                SwingStrip(swings: model.swings) { swing in
                    Task { await openReview(swing) }
                }
            }
        }
    }

    private var statusText: String {
        let rate = model.frameRate.map { " · \(Int($0)) fps" } ?? ""
        return switch model.status {
        case .starting: "Starting camera…"
        case .switching: "Switching camera…"
        case .listening: "Listening" + rate
        case .heard: "Heard it…"
        case .captured(let number): "Swing \(number) saved"
        case .interrupted: "Paused: camera not filming"
        case .ending: "Saving…"
        case .ended: "Session ended"
        }
    }

    private func openReview(_ swing: CapturedSwing) async {
        reviewFailure = nil
        do {
            review = PlaybackModel(swing: try await swing.load())
        } catch {
            reviewFailure = String(describing: error)
        }
    }

    private func closeReview() {
        review?.tearDown()
        review = nil
    }
}
