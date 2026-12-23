import Foundation

/// Finding a nearby Mac and opening a trade channel to it (#98, D26/D28/D50). Network framework first, MultipeerConnectivity as the fallback.

enum TradeTransportKind: Sendable { case network, multipeer }

struct TradePeer: Equatable, Identifiable, Sendable {
    var deviceID: String
    var displayName: String
    var id: String { deviceID }
}

enum TradeNearbyError: Error, Equatable { case peerNotFound, declined, connectionFailed }

/// A peer asked to trade. Nothing is open until `accept()`.
@MainActor
final class TradeIncomingRequest {
    let peer: TradePeer
    private let acceptWork: () async throws -> any TradeChannel
    private let declineWork: () -> Void
    private var decided = false

    init(peer: TradePeer, accept: @escaping () async throws -> any TradeChannel, decline: @escaping () -> Void) {
        self.peer = peer
        acceptWork = accept
        declineWork = decline
    }

    func accept() async throws -> any TradeChannel {
        guard !decided else { throw TradeNearbyError.connectionFailed }
        decided = true
        return try await acceptWork()
    }

    func decline() {
        guard !decided else { return }
        decided = true
        declineWork()
    }
}

@MainActor
protocol TradeTransport: AnyObject {
    var kind: TradeTransportKind { get }
    /// This transport's full current list.
    var onPeersChanged: (([TradePeer]) -> Void)? { get set }
    var onIncoming: ((TradeIncomingRequest) -> Void)? { get set }
    /// Advertise and browse / stop both.
    func start()
    func stop()
    /// Throws `TradeNearbyError.declined` when the peer declines.
    func connect(to peer: TradePeer) async throws -> any TradeChannel
    /// True when `connect` bounds its own "link not ready" wait, so `TradeNearby` does not cut it short while the peer's user decides.
    var boundsItsOwnReadyWait: Bool { get }
    /// true = the OS denied local network access (browsing / advertising cannot proceed), false = it works. Only the Network framework transport reports.
    var onLocalNetworkDenied: ((Bool) -> Void)? { get set }
}

extension TradeTransport {
    var boundsItsOwnReadyWait: Bool { false }
    var onLocalNetworkDenied: ((Bool) -> Void)? { get { nil } set {} }
}

@MainActor
final class TradeNearby {
    nonisolated static let defaultConnectTimeout: Duration = .seconds(10)
    nonisolated private static let deviceIDKey = "tradeDeviceID"

    let deviceID: String
    /// What this Mac advertises.
    let displayName: String
    private(set) var peers: [TradePeer] = []
    var onPeersChanged: (([TradePeer]) -> Void)?
    var onIncomingRequest: ((TradeIncomingRequest) -> Void)?
    /// True while any transport reports the OS denied local network access; called when that changes.
    var onLocalNetworkDenied: ((Bool) -> Void)?
    private var denials: [ObjectIdentifier: Bool] = [:]
    private var denied = false

    let transports: [any TradeTransport]
    private let connectTimeout: Duration
    private var lists: [ObjectIdentifier: [TradePeer]] = [:]

    init(deviceID: String, displayName: String = "", transports: [any TradeTransport], connectTimeout: Duration = TradeNearby.defaultConnectTimeout) {
        self.deviceID = deviceID
        self.displayName = displayName
        self.transports = transports.sorted { $0.kind == .network && $1.kind != .network }
        self.connectTimeout = connectTimeout
        for t in self.transports {
            let key = ObjectIdentifier(t)
            t.onPeersChanged = { [weak self] in self?.lists[key] = $0; self?.recompute() }
            t.onLocalNetworkDenied = { [weak self] in
                guard let self else { return }
                self.denials[key] = $0
                let now = self.denials.values.contains(true)
                guard now != self.denied else { return }
                self.denied = now
                self.onLocalNetworkDenied?(now)
            }
            t.onIncoming = { [weak self] request in
                if let handler = self?.onIncomingRequest { handler(request) } else { request.decline() }
            }
        }
    }

    /// `displayName` nil = the trainer name setting (the Mac name when unset).
    static func live(defaults: UserDefaults = .standard, displayName: String? = nil,
                     useNetwork: Bool = true, useMultipeer: Bool = true, connectTimeout: Duration = TradeNearby.defaultConnectTimeout) -> TradeNearby {
        let id = deviceID(defaults: defaults)
        let displayName = displayName ?? TrainerName.current(defaults: defaults, hostName: TrainerName.hostName)
        var transports: [any TradeTransport] = []
        if useNetwork { transports.append(TradeNetworkTransport(deviceID: id, displayName: displayName, readyTimeout: connectTimeout)) }
        if useMultipeer { transports.append(TradeMultipeerTransport(deviceID: id, displayName: displayName)) }
        return TradeNearby(deviceID: id, displayName: displayName, transports: transports, connectTimeout: connectTimeout)
    }

    /// Random, made on first use, kept in the settings store (not the save, so it does not travel with a copied save).
    nonisolated static func deviceID(defaults: UserDefaults) -> String {
        if let id = defaults.string(forKey: deviceIDKey), !id.isEmpty { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: deviceIDKey)
        return id
    }

    func start() { transports.forEach { $0.start() } }

    func stop() {
        transports.forEach { $0.stop() }
        lists.removeAll()
        denials.removeAll()   // the next start decides again
        denied = false
        recompute()
    }

    func connect(to peer: TradePeer) async throws -> any TradeChannel {
        let candidates = transports.compactMap { t in lists[ObjectIdentifier(t)]?.first { $0.deviceID == peer.deviceID }.map { (t, $0) } }
        guard !candidates.isEmpty else { throw TradeNearbyError.peerNotFound }
        var failure: Error = TradeNearbyError.connectionFailed
        for (index, (transport, seen)) in candidates.enumerated() {
            let hasFallback = index < candidates.count - 1
            do {
                return try await attempt(transport, seen, timeout: hasFallback && !transport.boundsItsOwnReadyWait ? connectTimeout : nil)
            } catch let e as TradeNearbyError where e == .declined {
                throw e
            } catch {
                if Task.isCancelled { throw error }
                failure = error
            }
        }
        throw failure as? TradeNearbyError ?? TradeNearbyError.connectionFailed
    }

    /// With a timeout the attempt is cancelled when it passes, so a stalled attempt cannot deliver a second channel later.
    private func attempt(_ transport: any TradeTransport, _ peer: TradePeer, timeout: Duration?) async throws -> any TradeChannel {
        guard let timeout else { return try await transport.connect(to: peer) }
        let work = Task { try await transport.connect(to: peer) }
        let timer = Task {
            try? await Task.sleep(for: timeout)
            work.cancel()
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private func recompute() {
        var byID: [String: TradePeer] = [:]
        for t in transports {
            for p in lists[ObjectIdentifier(t)] ?? [] where p.deviceID != deviceID && byID[p.deviceID] == nil { byID[p.deviceID] = p }
        }
        let merged = byID.values.sorted { ($0.displayName, $0.deviceID) < ($1.displayName, $1.deviceID) }
        guard merged != peers else { return }
        peers = merged
        onPeersChanged?(merged)
    }
}
