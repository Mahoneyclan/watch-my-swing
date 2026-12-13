// The link as the screens see it: linking for the first time, staying linked, the clock gap, and the
// session settings both devices share.
import CoreMedia
import Foundation
import Observation

@MainActor @Observable
final class LinkModel {
    enum Status: Equatable {
        case notLinked
        case searching
        case checkCode(String)
        case waitingForOther(String)
        case connecting
        case linked
        case reconnecting
    }

    struct Failure: Equatable {
        let message: String
        let details: String
    }

    let role: LinkRole
    private(set) var status = Status.notLinked
    private(set) var paired: PairedDevice?
    private(set) var failure: Failure?
    private(set) var note: String?
    private(set) var clock = ClockSync()
    private(set) var shared = SharedSession()
    /// Called when the shared settings change, from either device.
    @ObservationIgnored var onSharedChange: (@MainActor (SharedSession) -> Void)?
    /// Called when the other device captures a swing, with the time already on this device's clock.
    @ObservationIgnored var onRemoteCapture: (@MainActor (_ time: Double, _ kept: Bool) -> Void)?

    private let transport: LinkTransport
    private let store: PairStore
    private let name: String
    private let now: @Sendable () -> Double
    private var pairing: PairingSession?
    private var listening: Task<Void, Never>?
    private var pinging: Task<Void, Never>?
    private var nextPing = 0

    init(role: LinkRole, name: String, transport: LinkTransport, store: PairStore,
         now: @escaping @Sendable () -> Double = { CMClockGetTime(CMClockGetHostTimeClock()).seconds }) {
        self.role = role
        self.name = name
        self.transport = transport
        self.store = store
        self.now = now
        do {
            paired = try store.load()
        } catch {
            failure = Failure(message: "The linked device couldn't be read. Link again.", details: String(describing: error))
        }
    }

    // MARK: Actions

    func startPairing() {
        failure = nil
        pairing = PairingSession(role: role, name: name)
        status = .searching
        run(.pairing)
    }

    func match() {
        guard case .checkCode(let code) = status, var session = pairing else { return }
        let replies = session.confirm()
        pairing = session
        status = .waitingForOther(code)
        replies.forEach(transport.send)
        finishPairingIfDone()
    }

    func cancel() {
        stopRunning()
        pairing = nil
        status = paired == nil ? .notLinked : .connecting
        if paired != nil { connect() }
    }

    /// Links to the remembered device, if there is one and it isn't linked already.
    func connect() {
        guard let paired, pairing == nil else { return }
        if listening != nil, [.connecting, .linked, .reconnecting].contains(status) { return }
        status = .connecting
        run(.linked(paired))
    }

    /// Changes the shared settings here and tells the other device. Returns false if nothing changed.
    @discardableResult
    func change(_ edit: (inout SharedSession) -> Void) -> Bool {
        var next = shared
        edit(&next)
        guard !next.sameSettings(as: shared) else { return false }
        next.version = shared.version + 1
        next.author = role.rawValue
        shared = next
        if status == .linked { transport.send(.session(next)) }
        onSharedChange?(next)
        return true
    }

    /// Tells the other device a swing was heard or kept here, so it saves the same moment.
    func sendCapture(at time: Double, kept: Bool) {
        guard status == .linked else { return }
        transport.send(.capture(time: time, kept: kept))
    }

    func forget() {
        stopRunning()
        do {
            try store.delete()
        } catch {
            failure = Failure(message: "The link couldn't be removed.", details: String(describing: error))
        }
        paired = nil
        status = .notLinked
    }

    // MARK: Events

    func handle(_ event: LinkEvent) {
        switch event {
        case .ready:
            note = nil
            if pairing != nil {
                pairing?.opening().forEach(transport.send)
            } else {
                status = .linked
                clock.reset()
                transport.send(.session(shared))
                startPinging()
            }
        case .message(let message):
            receive(message)
        case .disconnected:
            pinging?.cancel()
            if pairing != nil {
                fail("Lost touch with the other device before linking finished. Try again.", details: "Disconnected while linking")
            } else if paired != nil {
                status = .reconnecting
            }
        case .waiting:
            note = "Waiting for the network. Check Wi-Fi is on and Local Network is allowed for WatchMySwing in Settings."
        case .failed(let detail):
            fail("The link stopped working.", details: detail)
        }
    }

    private func receive(_ message: LinkMessage) {
        switch message {
        case .ping(let id, let sent):
            transport.send(.pong(id: id, sent: sent, replied: now()))
        case .pong(_, let sent, let replied):
            clock.add(sent: sent, replied: replied, received: now())
        case .capture(let time, let kept):
            // Without a clock reading yet (the first second after linking) the moment can't be placed;
            // that swing is then saved on one device only.
            guard let local = clock.localTime(forRemote: time) else { return }
            onRemoteCapture?(local, kept)
        case .session(let incoming):
            guard pairing == nil, incoming.wins(over: shared) else { return }
            let changed = !incoming.sameSettings(as: shared)
            shared = incoming
            if changed { onSharedChange?(incoming) }
        default:
            guard var session = pairing else { return }
            do {
                let replies = try session.receive(message)
                pairing = session
                replies.forEach(transport.send)
                if let code = session.code, status == .searching { status = .checkCode(code) }
                finishPairingIfDone()
            } catch {
                fail("The devices couldn't be linked. Try again.", details: String(describing: error))
            }
        }
    }

    private func finishPairingIfDone() {
        guard let device = pairing?.result else { return }
        do {
            try store.save(device)
        } catch {
            fail("The link couldn't be saved.", details: String(describing: error))
            return
        }
        stopRunning()
        pairing = nil
        paired = device
        status = .connecting
        run(.linked(device))
    }

    // MARK: Running the transport

    private func run(_ mode: LinkMode) {
        stopRunning()
        let events = transport.start(mode, role: role, name: name)
        listening = Task { [weak self] in
            for await event in events { self?.handle(event) }
        }
    }

    private func stopRunning() {
        listening?.cancel()
        listening = nil
        pinging?.cancel()
        pinging = nil
        transport.stop()
    }

    /// Each device pings once a second; the replies keep its own reading of the clock gap fresh.
    private func startPinging() {
        pinging?.cancel()
        pinging = Task { [weak self] in
            while !Task.isCancelled {
                self?.ping()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    func ping() {
        nextPing += 1
        transport.send(.ping(id: nextPing, sent: now()))
    }

    private func fail(_ message: String, details: String) {
        stopRunning()
        pairing = nil
        failure = Failure(message: message, details: details)
        status = .notLinked
    }
}
