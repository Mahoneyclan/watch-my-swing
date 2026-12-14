// Sends each saved swing clip to the other device, one clip at a time, in pieces the receiver asks for.
// Asking piece by piece means a dropped link resumes where it stopped: on reconnect the sender offers the
// clip again and the receiver asks for the next piece it doesn't have. File work runs here, off the main
// thread.
import Foundation

/// What a clip is, sent before its pieces. `moment` is the swing's time on the sender's clock (impact, or
/// when Keep That was tapped); `momentInClip` is the same moment as seconds into the clip.
struct ClipOffer: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let size: Int
    let moment: Double
    let momentInClip: Double
}

struct ReceivedClip: Equatable, Sendable {
    let url: URL
    /// On the sender's clock.
    let moment: Double
    let momentInClip: Double
}

struct ClipExchangeResult: Equatable, Sendable {
    var replies: [LinkMessage] = []
    var received: ReceivedClip?
    /// A plain message when a clip couldn't be sent or saved.
    var problem: String?
}

actor ClipExchange {
    static let pieceSize = 256 * 1024
    /// Far above a 5-second 240 fps clip (about 17 MB); anything bigger isn't one of ours.
    static let maxClipSize = 300 * 1024 * 1024

    private struct Outgoing {
        let offer: ClipOffer
        let url: URL
    }

    private struct Incoming {
        let offer: ClipOffer
        let partURL: URL
        var have: Int
    }

    private let folder: WorkingFolder
    private var outbox: [Outgoing] = []
    private var inbox: [String: Incoming] = [:]
    private var finished: Set<String> = []

    init(folder: WorkingFolder = .session) {
        self.folder = folder
    }

    // MARK: Sending

    /// Adds a saved clip to the queue. Returns the offer to send now if nothing else is being sent.
    func send(_ url: URL, moment: Double, momentInClip: Double) -> ClipExchangeResult {
        let size: Int
        do {
            size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        } catch {
            return ClipExchangeResult(problem: "A swing couldn't be sent to the other device.")
        }
        guard size > 0 else { return ClipExchangeResult(problem: "A swing couldn't be sent to the other device.") }
        let offer = ClipOffer(id: UUID().uuidString, name: url.lastPathComponent, size: size, moment: moment,
                              momentInClip: momentInClip)
        outbox.append(Outgoing(offer: offer, url: url))
        return ClipExchangeResult(replies: outbox.count == 1 ? [.clipOffer(offer)] : [])
    }

    /// After (re)connecting: offer the clip at the front of the queue again.
    func resume() -> [LinkMessage] {
        outbox.first.map { [.clipOffer($0.offer)] } ?? []
    }

    var waitingToSend: Int { outbox.count }

    /// The swings were deleted: stop sending them and drop half-received ones.
    func forgetAll() {
        outbox.removeAll()
        inbox.removeAll()
    }

    // MARK: Messages from the other device

    func receive(_ message: LinkMessage) -> ClipExchangeResult {
        switch message {
        case .clipOffer(let offer): offered(offer)
        case .clipWant(let id, let from): wanted(id, from: from)
        case .clipPiece(let id, let offset, let data): piece(id, offset: offset, data: data)
        case .clipReceived(let id): delivered(id)
        default: ClipExchangeResult()
        }
    }

    private func wanted(_ id: String, from: Int) -> ClipExchangeResult {
        guard let current = outbox.first, current.offer.id == id, (0..<current.offer.size).contains(from) else {
            return ClipExchangeResult()
        }
        do {
            let file = try FileHandle(forReadingFrom: current.url)
            defer { try? file.close() }   // Read-only: closing can't lose anything.
            try file.seek(toOffset: UInt64(from))
            let data = try file.read(upToCount: Self.pieceSize) ?? Data()
            guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            return ClipExchangeResult(replies: [.clipPiece(id: id, offset: from, data: data)])
        } catch {
            // Skip a clip that can't be read so the ones behind it still go.
            outbox.removeFirst()
            var result = ClipExchangeResult(replies: resume())
            result.problem = "A swing couldn't be sent to the other device."
            return result
        }
    }

    private func delivered(_ id: String) -> ClipExchangeResult {
        guard outbox.first?.offer.id == id else { return ClipExchangeResult() }
        outbox.removeFirst()
        return ClipExchangeResult(replies: resume())
    }

    // MARK: Receiving

    private func offered(_ offer: ClipOffer) -> ClipExchangeResult {
        // The other device is trusted only as far as it's checked: odd offers are ignored.
        guard Self.isSafe(offer) else { return ClipExchangeResult() }
        if finished.contains(offer.id) { return ClipExchangeResult(replies: [.clipReceived(id: offer.id)]) }
        if let incoming = inbox[offer.id] {
            return ClipExchangeResult(replies: [.clipWant(id: offer.id, from: incoming.have)])
        }
        do {
            let partURL = try folder.url().appending(path: offer.id + ".part")
            try FileManager.default.createDirectory(at: try folder.url(), withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: partURL.path(percentEncoded: false), contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            inbox[offer.id] = Incoming(offer: offer, partURL: partURL, have: 0)
            return ClipExchangeResult(replies: [.clipWant(id: offer.id, from: 0)])
        } catch {
            return ClipExchangeResult(problem: "A swing from the other device couldn't be saved here.")
        }
    }

    private func piece(_ id: String, offset: Int, data: Data) -> ClipExchangeResult {
        guard var incoming = inbox[id] else { return ClipExchangeResult() }
        // A piece out of order (say, one resent after a drop): ask again for the one that's needed.
        guard offset == incoming.have, !data.isEmpty, data.count <= Self.pieceSize,
              incoming.have + data.count <= incoming.offer.size else {
            return ClipExchangeResult(replies: [.clipWant(id: id, from: incoming.have)])
        }
        do {
            let file = try FileHandle(forWritingTo: incoming.partURL)
            try file.seekToEnd()
            try file.write(contentsOf: data)
            try file.close()
            incoming.have += data.count
            guard incoming.have == incoming.offer.size else {
                inbox[id] = incoming
                return ClipExchangeResult(replies: [.clipWant(id: id, from: incoming.have)])
            }
            let url = try folder.url().appending(path: incoming.offer.name)
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { try FileManager.default.removeItem(at: url) }
            try FileManager.default.moveItem(at: incoming.partURL, to: url)
            inbox[id] = nil
            finished.insert(id)
            return ClipExchangeResult(replies: [.clipReceived(id: id)],
                                      received: ReceivedClip(url: url, moment: incoming.offer.moment,
                                                             momentInClip: incoming.offer.momentInClip))
        } catch {
            inbox[id] = nil
            try? FileManager.default.removeItem(at: incoming.partURL)   // Best effort: it's an unusable part.
            return ClipExchangeResult(problem: "A swing from the other device couldn't be saved here.")
        }
    }

    /// Only plain clip names inside the session folder, and sizes a real clip could be.
    static func isSafe(_ offer: ClipOffer) -> Bool {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        return !offer.id.isEmpty && offer.id.count <= 64 && offer.id.allSatisfy(allowed.contains)
            && offer.name.count <= 160 && offer.name.hasSuffix(".mov") && !offer.name.hasPrefix(".")
            && offer.name.allSatisfy(allowed.contains)
            && (1...maxClipSize).contains(offer.size)
            && offer.moment.isFinite && offer.momentInClip.isFinite
    }
}
