// Checks the link's pure parts: message framing, the 6-digit pairing check and the clock-gap maths.
import CryptoKit
import Foundation
import Testing
@testable import WatchMySwing

struct FrameReaderTests {
    private let messages: [LinkMessage] = [.ping(id: 1, sent: 2.5), .pairMatched, .pong(id: 1, sent: 2.5, replied: 9)]

    @Test(arguments: [1, 3, 7, 1000])
    func messagesSurviveAnySplit(chunkSize: Int) throws {
        let stream = try messages.reduce(Data()) { $0 + (try FrameCodec.encode($1)) }
        var reader = FrameReader()
        var received: [LinkMessage] = []
        var start = stream.startIndex
        while start < stream.endIndex {
            let end = min(start + chunkSize, stream.endIndex)
            received += try reader.append(stream[start..<end])
            start = end
        }
        #expect(received == messages)
    }

    @Test func oversizedFrameIsRefused() {
        var reader = FrameReader()
        #expect(throws: LinkError.badData) { try reader.append(Data([0x7F, 0xFF, 0xFF, 0xFF])) }
    }

    @Test func unreadableFrameIsRefused() {
        var reader = FrameReader()
        #expect(throws: LinkError.badData) { try reader.append(Data([0, 0, 0, 3]) + Data("abc".utf8)) }
    }
}

struct PairingSessionTests {
    /// Passes messages back and forth until both sides go quiet.
    private func exchange(_ host: inout PairingSession, _ joiner: inout PairingSession,
                          tamper: (LinkMessage) -> LinkMessage = { $0 }) throws {
        var toHost = joiner.opening()
        var toJoiner: [LinkMessage] = []
        while !toHost.isEmpty || !toJoiner.isEmpty {
            for message in toHost { toJoiner += try host.receive(tamper(message)) }
            toHost = []
            for message in toJoiner { toHost += try joiner.receive(message) }
            toJoiner = []
        }
    }

    @Test func bothSidesShowTheSameCodeAndKeepTheSameKey() throws {
        var host = PairingSession(role: .host, name: "iPad")
        var joiner = PairingSession(role: .joiner, name: "iPhone")
        try exchange(&host, &joiner)

        let code = try #require(host.code)
        #expect(code.count == 6 && code.allSatisfy(\.isNumber))
        #expect(joiner.code == code)
        #expect(host.result == nil)   // Nobody has tapped Match yet.

        let fromHost = host.confirm()
        for message in fromHost { _ = try joiner.receive(message) }
        #expect(joiner.result == nil)   // The iPhone hasn't tapped Match.
        for message in joiner.confirm() { _ = try host.receive(message) }

        let hostSide = try #require(host.result)
        let joinerSide = try #require(joiner.result)
        #expect(hostSide.key == joinerSide.key)
        #expect(hostSide.key.count == 32)
        #expect(hostSide.pairID == joinerSide.pairID)
        #expect(hostSide.peerName == "iPhone")
        #expect(joinerSide.peerName == "iPad")
    }

    @Test func swappedRandomNumberIsCaught() {
        var host = PairingSession(role: .host, name: "iPad")
        var joiner = PairingSession(role: .joiner, name: "iPhone")
        #expect(throws: LinkError.codeCheckFailed) {
            try exchange(&host, &joiner) { message in
                if case .pairNonce = message { return .pairNonce(Data(repeating: 7, count: 16)) }
                return message
            }
        }
    }

    @Test func someoneInTheMiddleMakesTheCodesDiffer() throws {
        // An attacker runs a separate pairing with each device, so each side sees the attacker's key.
        var host = PairingSession(role: .host, name: "iPad")
        var attackerAsJoiner = PairingSession(role: .joiner, name: "iPhone")
        try exchange(&host, &attackerAsJoiner)
        var attackerAsHost = PairingSession(role: .host, name: "iPad")
        var joiner = PairingSession(role: .joiner, name: "iPhone")
        try exchange(&attackerAsHost, &joiner)

        #expect(try #require(host.code) != (try #require(joiner.code)))
    }

    @Test func outOfOrderOrMalformedMessagesAreRefused() {
        var host = PairingSession(role: .host, name: "iPad")
        #expect(throws: LinkError.unexpectedMessage) { try host.receive(.pairNonce(Data(count: 16))) }
        #expect(throws: LinkError.badData) { try host.receive(.pairHello(key: Data([1, 2, 3]), name: "x")) }
        #expect(host.confirm().isEmpty)   // No code yet, so nothing to match.
    }
}

struct ClockSyncTests {
    @Test func evenTripsGiveTheExactGap() throws {
        var clock = ClockSync()
        // Remote is 100 s ahead; 4 ms each way.
        clock.add(sent: 10, replied: 110.004, received: 10.008)
        let best = try #require(clock.best)
        #expect(abs(best.offset - 100) < 1e-9)
        #expect(abs(try #require(clock.remoteTime(forLocal: 12)) - 112) < 1e-9)
        #expect(abs(try #require(clock.localTime(forRemote: 112)) - 12) < 1e-9)
    }

    @Test func shortestRoundTripWinsOverNoisyOnes() throws {
        var clock = ClockSync()
        clock.add(sent: 0, replied: 100.050, received: 0.060)   // Slow and lopsided: offset reads 100.02.
        clock.add(sent: 1, replied: 101.002, received: 1.004)   // Quick: offset 100.
        clock.add(sent: 2, replied: 102.001, received: 2.090)   // Slow the other way: offset 99.956.
        #expect(abs(try #require(clock.best).offset - 100) < 1e-9)
    }

    @Test func impossibleAndOldSamplesAreDropped() {
        var clock = ClockSync(keep: 2)
        clock.add(sent: 5, replied: 0, received: 4)   // Arrived before it was sent.
        #expect(clock.samples.isEmpty)
        clock.add(sent: 0, replied: 50, received: 0.001)
        clock.add(sent: 1, replied: 51, received: 1.010)
        clock.add(sent: 2, replied: 52, received: 2.010)
        #expect(clock.samples.count == 2)
        #expect(clock.best?.roundTrip ?? 0 > 0.005)   // The quick first sample has aged out.
    }
}
