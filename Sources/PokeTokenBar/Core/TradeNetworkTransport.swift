import CryptoKit
import Foundation
import Network

/// Bonjour `_ptb-trade-nw._tcp` + TLS-PSK over the Network framework (#98, D50). The key comes from the protocol version, so it only keeps other apps out; same-fork Macs trust each other (D28).
@MainActor
final class TradeNetworkTransport: TradeTransport {
    let kind = TradeTransportKind.network
    var onPeersChanged: (([TradePeer]) -> Void)?
    var onIncoming: ((TradeIncomingRequest) -> Void)?
    var onLocalNetworkDenied: ((Bool) -> Void)?
    var boundsItsOwnReadyWait: Bool { true }

    private static let serviceType = "_ptb-trade-nw._tcp"
    private(set) var me: TradePeer
    private let readyTimeout: Duration
    private(set) var listenerPort: UInt16?
    private var listener: NWListener?
    private lazy var handshakes = TradeHandshakeListener { [weak self] in self?.onIncoming?($0) }
    private var browser: NWBrowser?
    private var endpoints: [String: NWEndpoint] = [:]
    private var listenerDenied = false, browserDenied = false

    /// `kDNSServiceErr_PolicyDenied`: what Network framework reports while local network access is off.
    static func isPolicyDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return code == -65570 }
        return false
    }

    /// What a listener state means for the denial flag: true = denied, false = it works or is torn down, nil = leave it as is.
    static func deniedChange(listener state: NWListener.State) -> Bool? {
        switch state {
        case .waiting(let error): isPolicyDenied(error) ? true : nil
        case .ready, .failed: false
        default: nil
        }
    }

    /// The same for a browser state.
    static func deniedChange(browser state: NWBrowser.State) -> Bool? {
        switch state {
        case .waiting(let error): isPolicyDenied(error) ? true : nil
        case .ready, .failed: false
        default: nil
        }
    }

    /// Internal (not private) so tests can drive the listener/browser combination.
    func setDenied(listener: Bool? = nil, browser: Bool? = nil) {
        let before = listenerDenied || browserDenied
        if let listener { listenerDenied = listener }
        if let browser { browserDenied = browser }
        let now = listenerDenied || browserDenied
        if now != before { onLocalNetworkDenied?(now) }
    }

    init(deviceID: String, displayName: String, readyTimeout: Duration) {
        me = TradePeer(deviceID: deviceID, displayName: displayName)
        self.readyTimeout = readyTimeout
    }

    static func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let key = SymmetricKey(data: Data("ptb-trade-v\(TradeSession.protocolVersion)".utf8))
        let psk = Data(HMAC<SHA256>.authenticationCode(for: Data("ptb".utf8), using: key))
        let identity = Data("ptb-trade".utf8)
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions,
                                                psk.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData,
                                                identity.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let parameters = NWParameters(tls: tls)
        parameters.includePeerToPeer = true
        // A Mac that drops off the network without closing the link is noticed in seconds, not after the system's two-hour default.
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 5
            tcp.keepaliveInterval = 3
            tcp.keepaliveCount = 3
        }
        return parameters
    }

    func start() {
        guard browser == nil else { return }
        let txt = NWTXTRecord(["id": me.deviceID, "n": me.displayName, "v": String(TradeSession.protocolVersion)])
        if listener == nil, let l = try? NWListener(using: Self.parameters()) {
            l.service = NWListener.Service(name: me.deviceID, type: Self.serviceType, txtRecord: txt)
            l.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self else { return connection.cancel() }
                    let stream = TradeNWByteStream(connection)
                    stream.start()
                    self.handshakes.listen(on: stream)
                }
            }
            l.stateUpdateHandler = { [weak self, weak l] state in
                MainActor.assumeIsolated {
                    guard let self, let l, self.listener === l else { return }
                    if let denied = Self.deniedChange(listener: state) { self.setDenied(listener: denied) }
                    switch state {
                    case .ready: self.listenerPort = l.port?.rawValue
                    case .failed:
                        l.cancel()
                        self.listener = nil
                        self.listenerPort = nil
                    default: break
                    }
                }
            }
            l.start(queue: .main)
            listener = l
        }
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: Self.parameters())
        b.browseResultsChangedHandler = { [weak self, weak b] results, _ in
            MainActor.assumeIsolated {
                guard let self, let b, self.browser === b else { return }   // late results after stop() are ignored
                self.found(results)
            }
        }
        b.stateUpdateHandler = { [weak self, weak b] state in
            MainActor.assumeIsolated {
                guard let self, let b, self.browser === b else { return }
                if let denied = Self.deniedChange(browser: state) { self.setDenied(browser: denied) }
                guard case .failed = state else { return }
                b.cancel()
                self.browser = nil
                self.endpoints.removeAll()
                self.onPeersChanged?([])
            }
        }
        b.start(queue: .main)
        browser = b
    }

    func stop() {
        listenerDenied = false; browserDenied = false   // the next start decides again
        listener?.cancel(); listener = nil; listenerPort = nil
        browser?.cancel(); browser = nil
        endpoints.removeAll()
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        var peers: [TradePeer] = []
        endpoints.removeAll()
        for r in results {
            guard case let .bonjour(txt) = r.metadata, let id = txt["id"], !id.isEmpty else { continue }
            endpoints[id] = r.endpoint
            peers.append(TradePeer(deviceID: id, displayName: txt["n"] ?? id))
        }
        onPeersChanged?(peers)
    }

    func connect(to peer: TradePeer) async throws -> any TradeChannel {
        guard let endpoint = endpoints[peer.deviceID] else { throw TradeNearbyError.peerNotFound }
        let stream = TradeNWByteStream(NWConnection(to: endpoint, using: Self.parameters()))
        do {
            return try await withTaskCancellationHandler {
                stream.start()
                try await stream.ready.wait(timeout: readyTimeout)
                return try await TradeHandshake.request(channel: TradeFramedChannel(stream: stream), me: me)
            } onCancel: { Task { @MainActor in stream.close() } }
        } catch {
            stream.close()
            throw error
        }
    }
}

/// One `NWConnection` as a byte pipe. Receiving starts only once someone listens, so no bytes are lost before the channel exists.
@MainActor
final class TradeNWByteStream: TradeByteStream {
    var onBytes: ((Data) -> Void)? { didSet { receiveIfPossible() } }
    var onClosed: (() -> Void)?
    let ready = TradeGate()

    private let connection: NWConnection
    private var isReady = false, receiving = false, closed = false
    var isClosed: Bool { closed }

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in MainActor.assumeIsolated { self?.changed(state) } }
        connection.start(queue: .main)
    }

    private func changed(_ state: NWConnection.State) {
        switch state {
        case .ready:
            isReady = true
            ready.open()
            receiveIfPossible()
        case .failed, .cancelled:
            ready.fail()
            ended()
        default: break
        }
    }

    private func receiveIfPossible() {
        guard isReady, !receiving, !closed, onBytes != nil else { return }
        receiving = true
        receiveNext()
    }

    private func receiveNext() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                if let data, !data.isEmpty { self.onBytes?(data) }
                if error != nil || isComplete { self.ended() } else { self.receiveNext() }
            }
        }
    }

    func write(_ bytes: Data) {
        guard !closed else { return }
        connection.send(content: bytes, completion: .idempotent)
    }

    func close() {
        guard !closed else { return }
        closed = true
        ready.fail()
        guard isReady else { return connection.cancel() }
        // Finish what was written first (a decline, a last trade message), then cancel; the timer covers a stuck link.
        let connection = connection
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { connection.cancel() }
    }

    private func ended() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClosed?()
    }
}
