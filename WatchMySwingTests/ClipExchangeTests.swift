// Checks sending clips between devices: pieces in order, resuming after a dropped link, one clip at a time,
// and ignoring offers that aren't safe to save.
import Foundation
import Testing
@testable import WatchMySwing

struct ClipExchangeTests {
    private func makeClip(bytes: Int, in folder: WorkingFolder) throws -> URL {
        let url = try folder.newFile(prefix: "20261213-101502-driver-back-heard-1-", extension: "mov")
        try Data((0..<bytes).map { UInt8($0 % 251) }).write(to: url)
        return url
    }

    /// Passes messages back and forth until both go quiet, or until `limit` messages have gone across.
    private func deliver(_ first: [LinkMessage], from sender: ClipExchange, to receiver: ClipExchange,
                         limit: Int = .max) async -> (received: ReceivedClip?, count: Int) {
        var toReceiver = first, toSender: [LinkMessage] = [], received: ReceivedClip?, count = 0
        while !(toReceiver.isEmpty && toSender.isEmpty), count < limit {
            var nextToSender: [LinkMessage] = []
            for message in toReceiver where count < limit {
                count += 1
                let result = await receiver.receive(message)
                nextToSender += result.replies
                received = result.received ?? received
            }
            toReceiver = []
            for message in toSender where count < limit {
                count += 1
                toReceiver += await sender.receive(message).replies
            }
            toSender = nextToSender
        }
        return (received, count)
    }

    @Test func aClipArrivesWholeAfterTheLinkDropsPartWay() async throws {
        let (sendFolder, receiveFolder) = (WorkingFolder(name: "ClipExchangeTests-send"),
                                           WorkingFolder(name: "ClipExchangeTests-receive"))
        try? receiveFolder.clear()
        let original = try makeClip(bytes: ClipExchange.pieceSize * 3 + 1_234, in: sendFolder)
        let (sender, receiver) = (ClipExchange(folder: sendFolder), ClipExchange(folder: receiveFolder))

        let start = await sender.send(original, moment: 1_005, momentInClip: 3.1)
        let dropped = await deliver(start.replies, from: sender, to: receiver, limit: 4)   // Two pieces, then the link drops.
        #expect(dropped.received == nil)

        let resumed = await deliver(await sender.resume(), from: sender, to: receiver)
        let clip = try #require(resumed.received)
        #expect(try Data(contentsOf: clip.url) == Data(contentsOf: original))
        #expect(clip.url.lastPathComponent == original.lastPathComponent)
        #expect(clip.moment == 1_005 && clip.momentInClip == 3.1)
        #expect(await sender.waitingToSend == 0)
        // Offer, then want/piece pairs: resuming didn't start again from the first piece.
        #expect(dropped.count + resumed.count < 2 * 5 + 4)
    }

    @Test func aSecondClipWaitsUntilTheFirstHasArrived() async throws {
        let folder = WorkingFolder(name: "ClipExchangeTests-queue")
        let sender = ClipExchange(folder: folder)
        let first = await sender.send(try makeClip(bytes: 10, in: folder), moment: 1, momentInClip: 1)
        let second = await sender.send(try makeClip(bytes: 10, in: folder), moment: 2, momentInClip: 1)
        #expect(first.replies.count == 1)
        #expect(second.replies.isEmpty)

        guard case .clipOffer(let offer) = try #require(first.replies.first) else { Issue.record(); return }
        let next = await sender.receive(.clipReceived(id: offer.id))
        guard case .clipOffer(let nextOffer) = try #require(next.replies.first) else { Issue.record(); return }
        #expect(nextOffer.moment == 2)
    }

    /// The other device's messages are untrusted: a name that leaves the folder or an absurd size is ignored.
    @Test(arguments: [
        ClipOffer(id: "a", name: "../../Documents/x.mov", size: 10, moment: 1, momentInClip: 1),
        ClipOffer(id: "a", name: ".hidden.mov", size: 10, moment: 1, momentInClip: 1),
        ClipOffer(id: "a", name: "clip.sh", size: 10, moment: 1, momentInClip: 1),
        ClipOffer(id: "a/b", name: "clip.mov", size: 10, moment: 1, momentInClip: 1),
        ClipOffer(id: "a", name: "clip.mov", size: ClipExchange.maxClipSize + 1, moment: 1, momentInClip: 1),
        ClipOffer(id: "a", name: "clip.mov", size: 10, moment: .nan, momentInClip: 1),
    ])
    func unsafeOffersAreIgnored(offer: ClipOffer) async {
        let receiver = ClipExchange(folder: WorkingFolder(name: "ClipExchangeTests-unsafe"))
        #expect(await receiver.receive(.clipOffer(offer)).replies.isEmpty)
    }

    @Test func aPieceThatOverrunsTheClipIsRefused() async throws {
        let receiver = ClipExchange(folder: WorkingFolder(name: "ClipExchangeTests-overrun"))
        _ = await receiver.receive(.clipOffer(ClipOffer(id: "a", name: "clip.mov", size: 10, moment: 1, momentInClip: 1)))
        let result = await receiver.receive(.clipPiece(id: "a", offset: 0, data: Data(count: 11)))
        #expect(result.replies == [.clipWant(id: "a", from: 0)])
        #expect(result.received == nil)
    }
}
