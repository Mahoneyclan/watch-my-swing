// Checks that two linked devices keep one session in step: start, end, club and camera from either one,
// with fake links and cameras standing in for the network and the real cameras.
import Foundation
import Testing
@testable import WatchMySwing

@MainActor
struct SessionCoordinatorTests {

    private struct Pair {
        let iPad: SessionCoordinator
        let iPhone: SessionCoordinator
        let iPadLink: FakeLink
        let iPhoneLink: FakeLink
    }

    /// Each device has its own folder, as on two real devices. `folders` keeps a test that deletes files
    /// apart from the others, which run at the same time.
    private func linkedPair(folders: String = "SessionCoordinatorTests") -> Pair {
        let iPadFolder = WorkingFolder(name: folders + "-iPad")
        let iPhoneFolder = WorkingFolder(name: folders + "-iPhone")
        let (iPadLink, iPhoneLink) = (FakeLink(), FakeLink())
        let device = PairedDevice(pairID: "p", peerName: "other", key: Data(count: 32))
        // The two clocks are 100 s apart, as two devices' clocks would be.
        let iPadModel = LinkModel(role: .host, name: "iPad", transport: iPadLink, store: MemoryPairStore(device),
                                  clips: ClipExchange(folder: iPadFolder), now: { 1_000 })
        let iPhoneModel = LinkModel(role: .joiner, name: "iPhone", transport: iPhoneLink,
                                    store: MemoryPairStore(device), clips: ClipExchange(folder: iPhoneFolder),
                                    now: { 1_100 })
        let pair = Pair(iPad: SessionCoordinator(link: iPadModel,
                                                 library: SwingLibrary(container: SwingLibrary.inMemory(), folder: iPadFolder),
                                                 folder: iPadFolder, makeCamera: { FakeCamera() }),
                        iPhone: SessionCoordinator(link: iPhoneModel,
                                                   library: SwingLibrary(container: SwingLibrary.inMemory(), folder: iPhoneFolder),
                                                   folder: iPhoneFolder, makeCamera: { FakeCamera() }),
                        iPadLink: iPadLink, iPhoneLink: iPhoneLink)
        connect(pair)
        return pair
    }

    private func connect(_ pair: Pair) {
        pair.iPad.link.connect()
        pair.iPhone.link.connect()
        pair.iPad.link.handle(.ready)
        pair.iPhone.link.handle(.ready)
        pair.iPad.link.ping()       // Each learns the clock gap from a ping and its reply.
        pair.iPhone.link.ping()
        pump(pair)
    }

    /// Delivers each side's messages to the other until both go quiet.
    private func pump(_ pair: Pair) {
        while true {
            let fromIPad = pair.iPadLink.takeSent()
            let fromIPhone = pair.iPhoneLink.takeSent()
            if fromIPad.isEmpty && fromIPhone.isEmpty { return }
            fromIPad.forEach { pair.iPhone.link.handle(.message($0)) }
            fromIPhone.forEach { pair.iPad.link.handle(.message($0)) }
        }
    }

    /// Lets the session's background steps (ending, switching camera) finish.
    private func settle(until done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func startingOnOneDeviceStartsTheOtherWithTheSameClubAndCamera() throws {
        let pair = linkedPair()
        pair.iPhone.startHere(club: .wedge, side: .front)
        pump(pair)

        let other = try #require(pair.iPad.session)
        #expect(pair.iPad.isFilming)
        #expect(other.club == .wedge)
        #expect(other.side == .front)
        #expect(pair.iPad.linkNote == "Linked: other")
    }

    @Test func changingTheClubOnEitherDeviceChangesItOnBoth() throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        try #require(pair.iPhone.session).club = .midIron
        pump(pair)
        #expect(pair.iPad.session?.club == .midIron)

        try #require(pair.iPad.session).club = .wedge
        pump(pair)
        #expect(pair.iPhone.session?.club == .wedge)
    }

    @Test func endingOnEitherDeviceEndsBoth() async throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPhoneSession = try #require(pair.iPhone.session)
        await iPhoneSession.start()

        try await #require(pair.iPad.session).end()
        pair.iPad.endHere()
        pump(pair)
        await settle { !pair.iPhone.isFilming }

        #expect(iPhoneSession.status == .ended)
        #expect(!pair.iPhone.isFilming)
    }

    @Test func switchingCameraOnOneDeviceSwitchesTheOther() async throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()

        await iPad.switchCamera()
        pump(pair)
        await settle { iPhone.side == .front }
        #expect(iPhone.side == .front)
    }

    @Test func bothDevicesAgreeWhenTheyChangeTheClubAtTheSameMoment() throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        try #require(pair.iPad.session).club = .wedge
        try #require(pair.iPhone.session).club = .longIron
        pump(pair)

        #expect(pair.iPad.session?.club == pair.iPhone.session?.club)
        #expect(pair.iPad.link.shared == pair.iPhone.link.shared)
    }

    @Test func aChangeMadeWhileTheLinkWasDownReachesTheOtherDeviceOnReconnect() throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        pair.iPad.link.handle(.disconnected)
        pair.iPhone.link.handle(.disconnected)

        try #require(pair.iPhone.session).club = .shortIron
        pump(pair)
        #expect(pair.iPad.session?.club == .driver)
        #expect(pair.iPhone.linkNote == "Not linked: filming here only")

        connect(pair)
        #expect(pair.iPad.session?.club == .shortIron)
    }

    @Test func aStrikeHeardOnOneDeviceIsSavedOnBothAtTheSameMoment() async throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()
        await iPhone.handle(.mediaReached(1_110))

        await iPad.handleSwing(at: 1_005)      // iPad clock; the same moment is 1 105 on the iPhone's.
        pump(pair)
        await settle { iPhone.swings.count == 1 }

        let swing = try #require(iPhone.swings.first)
        #expect(abs(try #require(swing.impactInClip) - 3.1) < 1e-6)   // FakeCamera clips start 0.1 s early.
        #expect(iPhone.status == .captured(number: 1))
    }

    @Test func aStrikeBothDevicesHeardIsSavedOncePerDevice() async throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()

        await iPad.handleSwing(at: 1_005)
        await iPhone.handleSwing(at: 1_105.05)
        pump(pair)
        await iPad.handle(.mediaReached(1_010))
        await iPhone.handle(.mediaReached(1_110))
        await settle { iPad.swings.count >= 1 && iPhone.swings.count >= 1 }

        #expect(iPad.swings.count == 1)
        #expect(iPhone.swings.count == 1)
    }

    @Test func keepThatOnOneDeviceKeepsTheSameMomentOnTheOther() async throws {
        let pair = linkedPair()
        pair.iPhone.startHere(club: .wedge, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()
        await iPad.handle(.mediaReached(1_010))
        await iPhone.handle(.mediaReached(1_110))

        await iPhone.keepThat()
        pump(pair)
        await settle { iPad.swings.count == 1 }

        #expect(iPad.swings.count == 1)
        #expect(iPad.swings.first?.impactInClip == nil)
    }

    @Test func eachDeviceEndsUpWithBothAnglesOfTheSameSwing() async throws {
        let pair = linkedPair()
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()

        await iPad.handleSwing(at: 1_005)      // The same moment is 1 105 on the iPhone's clock.
        pump(pair)
        await iPad.handle(.mediaReached(1_010))
        await iPhone.handle(.mediaReached(1_110))
        // Clip pieces are handled in the background: keep passing messages until both clips have arrived.
        await settle {
            pump(pair)
            return iPad.swings.first?.otherAngle != nil && iPhone.swings.first?.otherAngle != nil
        }

        let onIPad = try #require(iPad.swings.first)
        let onIPhone = try #require(iPhone.swings.first)
        let iPhoneClipOnIPad = try #require(onIPad.otherAngle)
        #expect(try Data(contentsOf: iPhoneClipOnIPad.url) == Data(contentsOf: onIPhone.url))
        #expect(iPhoneClipOnIPad.momentInClip == onIPhone.momentInClip)
        #expect(onIPhone.otherAngle?.momentInClip == onIPad.momentInClip)
    }

    @Test func deletingAllSwingsClearsThemFromThisDeviceOnly() async throws {
        let pair = linkedPair(folders: "SessionCoordinatorTests-delete")
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()
        await iPad.handleSwing(at: 1_005)
        pump(pair)
        await iPad.handle(.mediaReached(1_010))
        await iPhone.handle(.mediaReached(1_110))
        await settle { iPad.swings.count == 1 && iPhone.swings.count == 1 }

        // Not while filming: the session would lose clips it's still saving.
        try await pair.iPad.deleteAllSwings()
        #expect(try await pair.iPad.storageUsed() > 0)

        await iPad.end()
        pair.iPad.endHere()
        try await pair.iPad.deleteAllSwings()
        #expect(try await pair.iPad.storageUsed() == 0)
        #expect(pair.iPad.session == nil)
        #expect(try await pair.iPhone.storageUsed() > 0)
    }

    /// Owner's request, 14 Dec 2026: delete chosen swings. Only those, both angles of each, this device only.
    @Test func deletingChosenSwingsRemovesOnlyThoseAndBothTheirAngles() async throws {
        let pair = linkedPair(folders: "SessionCoordinatorTests-deleteSome")
        pair.iPad.startHere(club: .driver, side: .back)
        pump(pair)
        let iPad = try #require(pair.iPad.session)
        let iPhone = try #require(pair.iPhone.session)
        await iPad.start()
        await iPhone.start()
        for time in [1_005.0, 1_020.0] {
            await iPad.handleSwing(at: time)
            pump(pair)
            await iPad.handle(.mediaReached(time + 5))
            await iPhone.handle(.mediaReached(time + 105))
        }
        await settle {
            pump(pair)
            return iPad.swings.count == 2 && iPad.swings.allSatisfy { $0.otherAngle != nil }
        }
        let gone = try #require(iPad.swings.first)
        let kept = try #require(iPad.swings.last)

        try await pair.iPad.deleteSwings([gone])        // Not while filming.
        #expect(iPad.swings.count == 2)

        await iPad.end()
        pair.iPad.endHere()
        try await pair.iPad.deleteSwings([gone])
        #expect(iPad.swings == [kept])
        #expect(pair.iPad.library.lastSession.map(\.url) == [kept.url])
        let fileThere = { (url: URL?) in url.map { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } }
        #expect(fileThere(gone.url) == false && fileThere(gone.otherAngle?.url) == false)
        #expect(fileThere(kept.url) == true && fileThere(kept.otherAngle?.url) == true)
        #expect(iPhone.swings.count == 2)
    }
}
