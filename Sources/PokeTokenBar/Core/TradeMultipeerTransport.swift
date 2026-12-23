import Foundation
import MultipeerConnectivity

/// MultipeerConnectivity fallback (#98, D50): service `ptb-trade`, `encryptionPreference: .required`.
/// Every invitation is accepted at the link level and the user's verdict travels as the first frames (`TradeHandshake`), so MPC can tell a decline from a failure.
@MainActor
final class TradeMultipeerTransport: NSObject, TradeTransport {
    let kind = TradeTransportKind.multipeer
    var onPeersChanged: (([TradePeer]) -> Void)?
    var onIncoming: ((TradeIncomingRequest) -> Void)?

    private static let serviceType = "ptb-trade"
    private static let inviteTimeout: TimeInterval = 30
    private(set) var me: TradePeer
    private let myPeerID: MCPeerID
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var found: [MCPeerID: TradePeer] = [:]
    private lazy var handshakes = TradeHandshakeListener { [weak self] in self?.onIncoming?($0) }

    init(deviceID: String, displayName: String) {
        me = TradePeer(deviceID: deviceID, displayName: displayName)
        myPeerID = MCPeerID(displayName: deviceID)
    }

    func start() {
        guard advertiser == nil else { return }
        let a = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: ["id": me.deviceID, "n": me.displayName, "v": String(TradeSession.protocolVersion)], serviceType: Self.serviceType)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
        let b = MCNearbyServiceBrowser(peer: myPeerID, serviceType: Self.serviceType)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        found.removeAll()
    }

    func connect(to peer: TradePeer) async throws -> any TradeChannel {
        guard let browser, let remote = found.first(where: { $0.value.deviceID == peer.deviceID })?.key else { throw TradeNearbyError.peerNotFound }
        let link = TradeMPCLink(myPeerID: myPeerID, remote: remote)
        do {
            return try await withTaskCancellationHandler {
                browser.invitePeer(remote, to: link.session, withContext: nil, timeout: Self.inviteTimeout)
                try await link.connected.wait(timeout: .seconds(Self.inviteTimeout + 5))
                return try await TradeHandshake.request(channel: TradeFramedChannel(stream: link), me: me)
            } onCancel: { Task { @MainActor in link.close() } }
        } catch {
            link.close()
            throw error
        }
    }

    private func publish() { onPeersChanged?(Array(found.values)) }
}

extension TradeMultipeerTransport: MCNearbyServiceBrowserDelegate, MCNearbyServiceAdvertiserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard let id = info?["id"], !id.isEmpty else { return }
        let peer = TradePeer(deviceID: id, displayName: info?["n"] ?? id), box = SendablePeerID(peerID)
        DispatchQueue.main.async { MainActor.assumeIsolated { guard self.browser != nil else { return }; self.found[box.id] = peer; self.publish() } }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        let box = SendablePeerID(peerID)
        DispatchQueue.main.async { MainActor.assumeIsolated { if self.found.removeValue(forKey: box.id) != nil { self.publish() } } }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // The handler is not Sendable; MPC wants it called once, so the link is made on the main actor and answered from there.
        nonisolated(unsafe) let answer = invitationHandler
        let box = SendablePeerID(peerID)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let link = TradeMPCLink(myPeerID: self.myPeerID, remote: box.id)
                answer(true, link.session)
                Task {
                    do { try await link.connected.wait(timeout: .seconds(Self.inviteTimeout)) } catch { return link.close() }
                    self.handshakes.listen(on: link)
                }
            }
        }
    }
}

/// `MCPeerID` is an immutable identity token; this lets it cross to the main queue.
private struct SendablePeerID: @unchecked Sendable {
    let id: MCPeerID
    init(_ id: MCPeerID) { self.id = id }
}

/// One `MCSession` with one remote peer as a byte pipe. Data that arrives before anyone listens is kept.
@MainActor
final class TradeMPCLink: NSObject, TradeByteStream, MCSessionDelegate {
    var onBytes: ((Data) -> Void)? {
        didSet { if let onBytes { let held = pending; pending = []; held.forEach(onBytes) } }
    }
    var onClosed: (() -> Void)?
    var isClosed: Bool { closed }
    let connected = TradeGate()
    let session: MCSession

    private let remote: MCPeerID
    private var pending: [Data] = []
    private var isConnected = false, closed = false

    init(myPeerID: MCPeerID, remote: MCPeerID) {
        session = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        self.remote = remote
        super.init()
        session.delegate = self
    }

    func write(_ bytes: Data) {
        guard !closed else { return }
        try? session.send(bytes, toPeers: [remote], with: .reliable)
    }

    func close() {
        guard !closed else { return }
        closed = true
        connected.fail()
        // ponytail: MPC has no flush callback, so give queued writes a moment before hanging up.
        // Ceiling: 0.5 s may not be enough on a slow link, so a decline can reach the requester as `.connectionFailed` instead of `.declined`.
        let session = session
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { session.disconnect() }
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let box = SendablePeerID(peerID)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard box.id == self.remote else { return }
                switch state {
                case .connected:
                    self.isConnected = true
                    self.connected.open()
                case .notConnected:
                    self.connected.fail()
                    guard !self.closed else { return }
                    self.closed = true
                    self.session.disconnect()
                    self.onClosed?()
                default: break
                }
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let box = SendablePeerID(peerID)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard !self.closed, box.id == self.remote else { return }
                if let onBytes = self.onBytes { onBytes(data) } else { self.pending.append(data) }
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}
