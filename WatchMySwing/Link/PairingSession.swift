// Links an iPad and an iPhone the first time: both work out a shared secret key and show the same
// 6 digits, which the owner checks by eye. Works like Bluetooth's "numeric comparison" pairing.
import CryptoKit
import Foundation

enum LinkRole: String, Sendable { case host, joiner }   // The iPad hosts; the iPhone joins.

/// What both devices remember after linking. Kept in the Keychain on each device.
struct PairedDevice: Codable, Equatable, Sendable {
    let pairID: String
    let peerName: String
    let key: Data
}

/// Steps (iPad = host, iPhone = joiner):
/// 1. joiner → hello with its public key; 2. host → its public key and a new pair ID;
/// 3. joiner → a commitment to a random number it keeps secret for now; 4. host → its random number;
/// 5. joiner → its random number, which the host checks against the commitment.
/// Because the joiner commits before seeing the host's number, someone in the middle gets one
/// one-in-a-million guess at making both screens show the same digits, not as many as they like.
struct PairingSession {
    let role: LinkRole
    private let name: String
    private let privateKey: Curve25519.KeyAgreement.PrivateKey
    private let nonce: Data
    private var pairID: String?
    private var peerName = ""
    private var peerKey: Curve25519.KeyAgreement.PublicKey?
    private var commitment: Data?
    private var matchedHere = false
    private var matchedThere = false
    private var linkKey: Data?
    private(set) var code: String?

    init(role: LinkRole, name: String, pairID: String = UUID().uuidString,
         privateKey: Curve25519.KeyAgreement.PrivateKey = .init(), nonce: Data = PairingSession.randomNonce()) {
        self.role = role
        self.name = name
        self.privateKey = privateKey
        self.nonce = nonce
        self.pairID = role == .host ? pairID : nil
    }

    static func randomNonce() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    /// The first message, sent as soon as the connection is up.
    func opening() -> [LinkMessage] {
        role == .joiner ? [.pairHello(key: privateKey.publicKey.rawRepresentation, name: name)] : []
    }

    /// Set once both devices have tapped Match.
    var result: PairedDevice? {
        guard matchedHere, matchedThere, let pairID, let linkKey else { return nil }
        return PairedDevice(pairID: pairID, peerName: peerName, key: linkKey)
    }

    mutating func confirm() -> [LinkMessage] {
        guard code != nil, !matchedHere else { return [] }
        matchedHere = true
        return [.pairMatched]
    }

    mutating func receive(_ message: LinkMessage) throws -> [LinkMessage] {
        switch (role, message) {
        case (.host, .pairHello(let key, let name)) where peerKey == nil:
            peerKey = try Self.publicKey(key)
            peerName = name
            return [.pairHostKey(key: privateKey.publicKey.rawRepresentation, pairID: pairID ?? "", name: self.name)]

        case (.joiner, .pairHostKey(let key, let pairID, let name)) where peerKey == nil:
            let hostKey = try Self.publicKey(key)
            guard !pairID.isEmpty, pairID.count <= 64 else { throw LinkError.badData }
            peerKey = hostKey
            self.pairID = pairID
            peerName = name
            return [.pairCommit(Self.commitment(joinerKey: privateKey.publicKey.rawRepresentation,
                                                hostKey: key, nonce: nonce))]

        case (.host, .pairCommit(let value)) where peerKey != nil && commitment == nil:
            commitment = value
            return [.pairNonce(nonce)]

        case (.joiner, .pairNonce(let hostNonce)) where peerKey != nil && code == nil:
            try finish(hostNonce: hostNonce, joinerNonce: nonce)
            return [.pairNonce(nonce)]

        case (.host, .pairNonce(let joinerNonce)) where commitment != nil && code == nil:
            guard let peerKey, Self.commitment(joinerKey: peerKey.rawRepresentation,
                                               hostKey: privateKey.publicKey.rawRepresentation,
                                               nonce: joinerNonce) == commitment else {
                throw LinkError.codeCheckFailed
            }
            try finish(hostNonce: nonce, joinerNonce: joinerNonce)
            return []

        case (_, .pairMatched) where code != nil:
            matchedThere = true
            return []

        default:
            throw LinkError.unexpectedMessage
        }
    }

    private mutating func finish(hostNonce: Data, joinerNonce: Data) throws {
        guard hostNonce.count == 16, joinerNonce.count == 16, let peerKey else { throw LinkError.badData }
        let own = privateKey.publicKey.rawRepresentation
        let (hostKey, joinerKey) = role == .host ? (own, peerKey.rawRepresentation) : (peerKey.rawRepresentation, own)
        code = Self.code(hostKey: hostKey, joinerKey: joinerKey, hostNonce: hostNonce, joinerNonce: joinerNonce)
        let secret = try privateKey.sharedSecretFromKeyAgreement(with: peerKey)
        let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: hostNonce + joinerNonce,
                                                 sharedInfo: Data("WatchMySwing link key".utf8), outputByteCount: 32)
        linkKey = key.withUnsafeBytes { Data($0) }
    }

    private static func publicKey(_ data: Data) throws -> Curve25519.KeyAgreement.PublicKey {
        do { return try .init(rawRepresentation: data) } catch { throw LinkError.badData }
    }

    static func commitment(joinerKey: Data, hostKey: Data, nonce: Data) -> Data {
        Data(SHA256.hash(data: Data("commit".utf8) + joinerKey + hostKey + nonce))
    }

    /// Six digits, leading zeros kept.
    static func code(hostKey: Data, joinerKey: Data, hostNonce: Data, joinerNonce: Data) -> String {
        let hash = SHA256.hash(data: Data("code".utf8) + hostKey + joinerKey + hostNonce + joinerNonce)
        let number = hash.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 1_000_000
        return String(format: "%06u", number)
    }
}
