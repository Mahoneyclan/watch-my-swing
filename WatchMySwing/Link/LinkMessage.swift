// What the iPhone and iPad say to each other, and how each message is packed for the wire.
import Foundation

enum LinkMessage: Codable, Equatable, Sendable {
    // Linking for the first time (see PairingSession).
    case pairHello(key: Data, name: String)
    case pairHostKey(key: Data, pairID: String, name: String)
    case pairCommit(Data)
    case pairNonce(Data)
    case pairMatched
    // Keeping the two clocks in step (see ClockSync). Times are each device's own clock, in seconds.
    case ping(id: Int, sent: Double)
    case pong(id: Int, sent: Double, replied: Double)
    // The shared session settings, sent whenever either device changes them and on every reconnect.
    case session(SharedSession)
    // A strike heard, or Keep That tapped, on the sender, at this time on the sender's clock.
    case capture(time: Double, kept: Bool)
    // Sending a saved clip to the other device (see ClipExchange).
    case clipOffer(ClipOffer)
    case clipWant(id: String, from: Int)
    case clipPiece(id: String, offset: Int, data: Data)
    case clipReceived(id: String)
}

enum LinkError: Error, Equatable {
    case badData
    case unexpectedMessage
    case codeCheckFailed
    case cannotSetUpEncryption
}

/// Each message is a 4-byte length followed by JSON. TCP delivers a stream of bytes, not messages,
/// so one read can hold half a message or several.
enum FrameCodec {
    static let maxFrame = 1 << 20

    static func encode(_ message: LinkMessage) throws -> Data {
        let body = try JSONEncoder().encode(message)
        let length = UInt32(body.count)
        var frame = Data([UInt8(length >> 24 & 0xFF), UInt8(length >> 16 & 0xFF),
                          UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)])
        frame.append(body)
        return frame
    }
}

struct FrameReader {
    private var buffer = Data()

    /// Adds received bytes and returns every message now complete. The other device's bytes are
    /// untrusted: an oversized or unreadable frame throws, and the caller drops the connection.
    mutating func append(_ data: Data) throws -> [LinkMessage] {
        buffer.append(data)
        var messages: [LinkMessage] = []
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard length <= FrameCodec.maxFrame else { throw LinkError.badData }
            guard buffer.count >= 4 + length else { break }
            let body = Data(buffer.dropFirst(4).prefix(length))
            do {
                messages.append(try JSONDecoder().decode(LinkMessage.self, from: body))
            } catch {
                throw LinkError.badData
            }
            buffer = Data(buffer.dropFirst(4 + length))
        }
        return messages
    }
}
