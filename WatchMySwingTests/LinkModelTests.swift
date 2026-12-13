// Checks linking from the screens' point of view, with fake links standing in for Wi-Fi and a
// fake store standing in for the Keychain.
import Foundation
import Synchronization
import Testing
@testable import WatchMySwing

final class FakeLink: LinkTransport, Sendable {
    private let state = Mutex<(sent: [LinkMessage], modes: [String], stops: Int)>(([], [], 0))

    var sent: [LinkMessage] { state.withLock { $0.sent } }
    var modes: [String] { state.withLock { $0.modes } }

    func start(_ mode: LinkMode, role: LinkRole, name: String) -> AsyncStream<LinkEvent> {
        state.withLock {
            if case .pairing = mode { $0.modes.append("pairing") } else { $0.modes.append("linked") }
        }
        return AsyncStream { _ in }   // Tests deliver events with handle(_:).
    }

    func send(_ message: LinkMessage) { state.withLock { $0.sent.append(message) } }
    func stop() { state.withLock { $0.stops += 1 } }

    func takeSent() -> [LinkMessage] {
        state.withLock { state in
            defer { state.sent = [] }
            return state.sent
        }
    }
}

final class MemoryPairStore: PairStore, Sendable {
    private let device = Mutex<PairedDevice?>(nil)
    init(_ initial: PairedDevice? = nil) { device.withLock { $0 = initial } }
    func load() throws -> PairedDevice? { device.withLock { $0 } }
    func save(_ new: PairedDevice) throws { device.withLock { $0 = new } }
    func delete() throws { device.withLock { $0 = nil } }
}

@MainActor
struct LinkModelTests {
    /// Delivers each side's sent messages to the other until both go quiet.
    private func pump(_ a: LinkModel, _ aLink: FakeLink, _ b: LinkModel, _ bLink: FakeLink) {
        while true {
            let fromA = aLink.takeSent()
            let fromB = bLink.takeSent()
            if fromA.isEmpty && fromB.isEmpty { return }
            fromA.forEach { b.handle(.message($0)) }
            fromB.forEach { a.handle(.message($0)) }
        }
    }

    @Test func linkingNeedsMatchOnBothAndThenRemembersTheDevice() throws {
        let (hostLink, joinerLink) = (FakeLink(), FakeLink())
        let (hostStore, joinerStore) = (MemoryPairStore(), MemoryPairStore())
        let host = LinkModel(role: .host, name: "iPad", transport: hostLink, store: hostStore)
        let joiner = LinkModel(role: .joiner, name: "iPhone", transport: joinerLink, store: joinerStore)

        host.startPairing()
        joiner.startPairing()
        host.handle(.ready)
        joiner.handle(.ready)
        pump(host, hostLink, joiner, joinerLink)

        guard case .checkCode(let code) = host.status else { Issue.record("No code on iPad: \(host.status)"); return }
        #expect(joiner.status == .checkCode(code))

        host.match()
        pump(host, hostLink, joiner, joinerLink)
        #expect(host.status == .waitingForOther(code))
        #expect(try hostStore.load() == nil)

        joiner.match()
        pump(host, hostLink, joiner, joinerLink)
        #expect(host.status == .connecting)
        #expect(joiner.status == .connecting)
        let hostSaved = try #require(try hostStore.load())
        let joinerSaved = try #require(try joinerStore.load())
        #expect(hostSaved.key == joinerSaved.key)
        #expect(hostSaved.pairID == joinerSaved.pairID)
        #expect(hostSaved.peerName == "iPhone" && joinerSaved.peerName == "iPad")
        #expect(hostLink.modes == ["pairing", "linked"])
    }

    @Test func iPadLearnsTheClockGapFromPings() throws {
        let paired = PairedDevice(pairID: "p", peerName: "iPhone", key: Data(count: 32))
        let (hostLink, joinerLink) = (FakeLink(), FakeLink())
        let hostClock = Mutex(10.0)
        let host = LinkModel(role: .host, name: "iPad", transport: hostLink, store: MemoryPairStore(paired),
                             now: { hostClock.withLock { $0 } })
        let joiner = LinkModel(role: .joiner, name: "iPhone", transport: joinerLink, store: MemoryPairStore(paired),
                               now: { 250.004 })   // The iPhone's clock reads 240 s ahead, at mid-trip.
        host.connect()
        host.handle(.ready)
        #expect(host.status == .linked)
        _ = hostLink.takeSent()   // Drop the automatic first ping; send one at a known time.

        host.ping()
        joiner.handle(.message(try #require(hostLink.takeSent().first)))
        hostClock.withLock { $0 = 10.008 }
        host.handle(.message(try #require(joinerLink.takeSent().first)))

        let best = try #require(host.clock.best)
        #expect(abs(best.offset - 240) < 1e-9)
        #expect(abs(best.roundTrip - 0.008) < 1e-9)
    }

    @Test func dropWhileLinkedLooksAgainAndRecovers() {
        let paired = PairedDevice(pairID: "p", peerName: "iPad", key: Data(count: 32))
        let link = FakeLink()
        let model = LinkModel(role: .joiner, name: "iPhone", transport: link, store: MemoryPairStore(paired))
        model.connect()
        model.handle(.ready)
        model.handle(.disconnected)
        #expect(model.status == .reconnecting)
        #expect(model.failure == nil)
        model.handle(.ready)
        #expect(model.status == .linked)
    }

    @Test func dropWhileLinkingExplainsAndSavesNothing() throws {
        let store = MemoryPairStore()
        let model = LinkModel(role: .host, name: "iPad", transport: FakeLink(), store: store)
        model.startPairing()
        model.handle(.ready)
        model.handle(.disconnected)
        #expect(model.status == .notLinked)
        #expect(model.failure != nil)
        #expect(try store.load() == nil)
    }
}
