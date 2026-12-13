// The real link between iPad and iPhone: Apple's Network framework over peer-to-peer Wi-Fi (no router or
// internet needed). The iPad listens; the iPhone looks for it and connects, and reconnects after a drop.
import CryptoKit
import Foundation
import Network

enum LinkMode: Sendable {
    case pairing
    case linked(PairedDevice)
}

enum LinkEvent: Sendable, Equatable {
    case ready
    case message(LinkMessage)
    case disconnected
    /// Not fatal: for example Wi-Fi is off or Local Network isn't allowed yet.
    case waiting(String)
    case failed(String)
}

protocol LinkTransport: AnyObject, Sendable {
    func start(_ mode: LinkMode, role: LinkRole, name: String) -> AsyncStream<LinkEvent>
    func send(_ message: LinkMessage)
    func stop()
}

/// All state lives on `queue`; Network framework calls its handlers there too.
final class NetworkLink: LinkTransport, @unchecked Sendable {
    // Also listed under NSBonjourServices in project.yml.
    static let pairingType = "_wms-pair._tcp"
    static let linkType = "_wms-link._tcp"

    private let queue = DispatchQueue(label: "com.mahoney.watchmyswing.link")
    private var mode = LinkMode.pairing
    private var role = LinkRole.host
    private var name = ""
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var reader = FrameReader()
    private var events: AsyncStream<LinkEvent>.Continuation?

    func start(_ mode: LinkMode, role: LinkRole, name: String) -> AsyncStream<LinkEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: LinkEvent.self)
        queue.async {
            self.tearDown()
            self.mode = mode
            self.role = role
            self.name = name
            self.events = continuation
            do {
                if role == .host { try self.listen() } else { try self.browse() }
            } catch {
                self.events?.yield(.failed(String(describing: error)))
            }
        }
        return stream
    }

    func send(_ message: LinkMessage) {
        queue.async {
            guard let connection = self.connection else { return }
            do {
                connection.send(content: try FrameCodec.encode(message), completion: .idempotent)
            } catch {
                self.events?.yield(.failed(String(describing: error)))
            }
        }
    }

    func stop() {
        queue.async {
            self.tearDown()
        }
    }

    private func tearDown() {
        listener?.cancel()
        browser?.cancel()
        connection?.cancel()
        listener = nil
        browser = nil
        connection = nil
        events?.finish()
        events = nil
    }

    // MARK: Finding each other

    private var serviceType: String {
        if case .pairing = mode { Self.pairingType } else { Self.linkType }
    }

    /// While linked, the iPad advertises under its pair ID, so the iPhone joins only its own iPad.
    private var serviceName: String {
        if case .linked(let device) = mode { "wms-\(device.pairID.prefix(18))" } else { name }
    }

    private func listen() throws {
        let listener = try NWListener(using: try parameters())
        listener.service = NWListener.Service(name: serviceName, type: serviceType)
        listener.newConnectionHandler = { [weak self] connection in self?.adopt(connection) }
        listener.stateUpdateHandler = { [weak self] state in self?.report(state) }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func browse() throws {
        let browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: try parameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in self?.found(results) }
        browser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .waiting(let error): self?.events?.yield(.waiting(String(describing: error)))
            case .failed(let error): self?.events?.yield(.failed(String(describing: error)))
            default: break
            }
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    private func report(_ state: NWListener.State) {
        switch state {
        case .waiting(let error): events?.yield(.waiting(String(describing: error)))
        case .failed(let error): events?.yield(.failed(String(describing: error)))
        default: break
        }
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        guard connection == nil else { return }
        let wanted = serviceName
        let match = results.first { result in
            guard case .service(let name, _, _, _) = result.endpoint else { return false }
            if case .linked = mode { return name == wanted }
            return true
        }
        guard let match else { return }
        browser?.cancel()
        browser = nil
        do {
            adopt(NWConnection(to: match.endpoint, using: try parameters()))
        } catch {
            events?.yield(.failed(String(describing: error)))
        }
    }

    // MARK: The connection

    private func adopt(_ newConnection: NWConnection) {
        // The newest connection wins: after a drop the iPad may still hold the old, dead one.
        connection?.cancel()
        connection = newConnection
        reader = FrameReader()
        newConnection.stateUpdateHandler = { [weak self, weak newConnection] state in
            guard let self, let newConnection, newConnection === self.connection else { return }
            switch state {
            case .ready:
                self.events?.yield(.ready)
                self.receive(on: newConnection)
            case .waiting:
                newConnection.cancel()   // The iPhone looks again rather than waiting on a stale address.
            case .failed, .cancelled:
                self.lost(newConnection)
            default:
                break
            }
        }
        newConnection.start(queue: queue)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self, weak connection] data, _, isComplete, error in
            guard let self, let connection, connection === self.connection else { return }
            if let data, !data.isEmpty {
                do {
                    for message in try self.reader.append(data) { self.events?.yield(.message(message)) }
                } catch {
                    connection.cancel()   // The other side sent something unreadable: drop it.
                    return
                }
            }
            if isComplete || error != nil {
                connection.cancel()
            } else {
                self.receive(on: connection)
            }
        }
    }

    private func lost(_ dead: NWConnection) {
        connection = nil
        events?.yield(.disconnected)
        // A dropped link is expected at the range: the iPhone keeps looking until stopped.
        guard role == .joiner, events != nil else { return }
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.events != nil, self.connection == nil, self.browser == nil else { return }
            do { try self.browse() } catch { self.events?.yield(.failed(String(describing: error))) }
        }
    }

    // MARK: Settings

    private func parameters() throws -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true   // Notice a vanished device in seconds, not minutes.
        tcp.keepaliveIdle = 2
        tcp.keepaliveInterval = 1
        tcp.keepaliveCount = 3
        tcp.noDelay = true
        let parameters: NWParameters
        switch mode {
        case .pairing:
            // Pairing messages are public keys and random numbers; the owner's digit check protects them.
            parameters = NWParameters(tls: nil, tcp: tcp)
        case .linked(let device):
            parameters = NWParameters(tls: try Self.tls(for: device), tcp: tcp)
        }
        parameters.includePeerToPeer = true
        return parameters
    }

    /// TLS with the key both devices worked out when linking: only the linked device can connect or read.
    private static func tls(for device: PairedDevice) throws -> NWProtocolTLS.Options {
        guard let suite = tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256)) else {
            throw LinkError.cannotSetUpEncryption
        }
        let options = NWProtocolTLS.Options()
        let key = device.key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(device.pairID.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(options.securityProtocolOptions,
                                                key as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(options.securityProtocolOptions, suite)
        // Apple's pre-shared-key TLS works only up to TLS 1.2.
        sec_protocol_options_set_min_tls_protocol_version(options.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options.securityProtocolOptions, .TLSv12)
        return options
    }
}
