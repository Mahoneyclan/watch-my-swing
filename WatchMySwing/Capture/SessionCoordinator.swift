// Keeps this device's filming session in step with the shared settings, so either linked device can start
// or end the session, or change the club or camera, and the other follows. With no link it simply runs the
// session here: the same path, with nobody else listening.
import Foundation
import Observation

@MainActor
@Observable
final class SessionCoordinator {
    let link: LinkModel
    let library: SwingLibrary
    private(set) var session: SessionModel?
    /// True while the filming screen should be showing.
    var isFilming = false {
        didSet { if isFilming != oldValue { analysis?.filmingChanged(isFilming) } }
    }
    /// Analyses swings once filming stops; nil in tests that don't need it.
    @ObservationIgnored var analysis: AnalysisQueue?

    @ObservationIgnored private let makeCamera: @MainActor () -> any SwingCamera
    @ObservationIgnored private let folder: WorkingFolder

    init(link: LinkModel, library: SwingLibrary, folder: WorkingFolder = .session,
         makeCamera: @escaping @MainActor () -> any SwingCamera) {
        self.link = link
        self.library = library
        self.folder = folder
        self.makeCamera = makeCamera
        link.onSharedChange = { [weak self] shared in self?.apply(shared) }
        link.onRemoteCapture = { [weak self] time, kept in
            guard let session = self?.session, session.status != .ended else { return }
            Task { await session.otherDeviceCaptured(at: time, kept: kept) }
        }
        link.onClipReceived = { [weak self] url, moment, momentInClip in
            // Without a clock reading the swing can't be matched; the clip stays in the folder.
            guard let moment, let session = self?.session else { return }
            session.otherAngleArrived(url, moment: moment, momentInClip: momentInClip)
        }
    }

    /// Start Session tapped on this device.
    func startHere(club: ClubGroup, side: CameraSide) {
        let changed = link.change {
            $0.running = true
            $0.club = club
            $0.side = side
        }
        // Already marked as running (say, a session that ended with a camera problem): start afresh.
        if !changed { apply(link.shared) }
    }

    /// End Session or Close tapped on this device, after the session here has stopped.
    func endHere() {
        link.change { $0.running = false }
        isFilming = false
    }

    /// Deletes every swing saved on this device (the other device keeps its own). Not while filming.
    func deleteAllSwings() async throws {
        guard !isFilming else { return }
        await link.forgetClips()
        try await Self.clear(folder)
        library.removeAll()
        analysis?.allSwingsDeleted()
        session = nil
    }

    /// This session's swings, or after a restart the last session's from the saved records.
    var lastSession: [CapturedSwing] {
        session?.swings ?? library.lastSession
    }

    /// Deletes the chosen swings, both angles of each, from this device (the other device keeps its own).
    /// Not while filming: a clip could still be being saved or sent.
    func deleteSwings(_ swings: [CapturedSwing]) async throws {
        guard !isFilming else { return }
        for swing in swings {
            try await Self.remove([swing.url] + [swing.otherAngle?.url].compactMap { $0 })
            // One at a time, so the list never shows a swing whose file is gone.
            session?.forget([swing.url])
            library.remove([swing])
            analysis?.swingsDeleted([swing.url.lastPathComponent])
        }
    }

    /// Bytes the saved swings use on this device.
    func storageUsed() async throws -> Int64 {
        try await Self.bytesUsed(folder)
    }

    // File work, kept off the main thread.
    @concurrent private static func clear(_ folder: WorkingFolder) async throws { try folder.clear() }
    @concurrent private static func remove(_ urls: [URL]) async throws {
        for url in urls { try FileManager.default.removeItem(at: url) }
    }
    @concurrent private static func bytesUsed(_ folder: WorkingFolder) async throws -> Int64 { try folder.bytesUsed() }

    /// Shown on the filming screen, so it's clear whether the other device is following.
    var linkNote: String? {
        guard let paired = link.paired else { return nil }
        let state = link.status == .linked ? "Linked: \(paired.peerName)" : "Not linked: filming here only"
        return [state, link.clipProblem].compactMap { $0 }.joined(separator: ". ")
    }

    /// A linked device isn't following: shown as a warning and said out loud.
    var linkDown: Bool { link.paired != nil && link.status != .linked }

    private func apply(_ shared: SharedSession) {
        guard shared.running else {
            guard let session, session.status != .ended else {
                isFilming = false
                return
            }
            Task {
                await session.end()
                isFilming = false
            }
            return
        }
        if let session, session.status != .ended {
            if session.club != shared.club { session.club = shared.club }
            Task { await session.follow(side: shared.side) }
            return
        }
        let model = SessionModel(club: shared.club, side: shared.side, camera: makeCamera(), folder: folder)
        let sessionID = UUID().uuidString
        model.onSettingsChange = { [weak self] club, side in
            self?.link.change {
                $0.club = club
                $0.side = side
            }
        }
        model.onCapture = { [weak self] time, kept in self?.link.sendCapture(at: time, kept: kept) }
        // Linked, the iPhone says it (the camera nearer the golfer, from behind); alone, each device does.
        model.announcesSaves = { [weak self] in
            guard let link = self?.link else { return true }
            return link.status != .linked || link.role == .joiner
        }
        model.onSaved = { [weak self] swing in
            var recorded = swing
            if self?.link.paired != nil { recorded.facts.clockRoundTrip = self?.link.clock.best?.roundTrip }
            self?.library.add(recorded, session: sessionID)
            self?.analysis?.swingSaved(recorded)
            // Swings filmed here always have their clock reading.
            guard self?.link.paired != nil, let moment = swing.moment, let momentInClip = swing.momentInClip else { return }
            self?.link.sendClip(swing.url, moment: moment, momentInClip: momentInClip)
        }
        model.onOtherAngle = { [weak self] swing in
            self?.library.otherAngleArrived(for: swing)
            self?.analysis?.swingSaved(swing)   // Analysed again with both angles.
        }
        session = model
        isFilming = true
    }
}
