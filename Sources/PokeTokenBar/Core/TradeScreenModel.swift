import Foundation
import Observation

/// Reports every event on the channel (after the session handled it) so the model can mirror the session without polling.
@MainActor
private final class ObservedChannel: TradeChannel {
    var onReceive: ((Data) async -> Void)?
    var onDisconnect: (() async -> Void)?
    private let inner: any TradeChannel
    private let changed: () -> Void

    init(_ inner: any TradeChannel, changed: @escaping () -> Void) {
        self.inner = inner
        self.changed = changed
        inner.onReceive = { [weak self] data in await self?.onReceive?(data); self?.changed() }
        inner.onDisconnect = { [weak self] in await self?.onDisconnect?(); self?.changed() }
    }

    /// The session may end right after it sends (a reject), so the report waits one hop.
    func send(_ data: Data) {
        inner.send(data)
        Task { @MainActor [changed] in changed() }
    }

    func close() { inner.close() }
}

/// The trade screen's state (#102, D28/D50/D53): the lobby over `TradeNearby`, then one `TradeSession` per table.
@MainActor @Observable
final class TradeScreenModel {
    enum Phase: Equatable { case lobby, requesting(TradePeer), incoming(TradePeer), table, trading, result(TradeScreenResult) }

    private let store: CompanionStore
    private let nearby: TradeNearby
    private(set) var phase: Phase = .lobby
    private(set) var peers: [TradePeer] = []
    private(set) var notice: TradeScreenNotice?
    /// The display name of the Mac at the table.
    private(set) var partnerName = ""
    /// The OS reports local network access is off (set by the transport while the screen is open).
    private(set) var localNetworkDenied = false
    static let localNetworkSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!
    private(set) var isConfirmingClear = false
    private(set) var myOffer: String?
    private(set) var theirOffer: TradePartnerOffer?
    private(set) var iConfirmed = false
    private(set) var theyConfirmed = false
    let boxes: BoxController

    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var session: TradeSession?
    @ObservationIgnored private var link: ObservedChannel?
    @ObservationIgnored private var incoming: TradeIncomingRequest?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Identifies the request / accept work that may still write the screen: anything that ends or replaces it bumps the token,
    /// so a late result of old work (a connect that finishes after a decline or after a new prompt) changes nothing.
    @ObservationIgnored private var token = 0

    init(store: CompanionStore, nearby: TradeNearby) {
        self.store = store
        self.nearby = nearby
        boxes = BoxController(store: store)
    }

    var trainerName: String { nearby.displayName }
    var hasPendingTrade: Bool { store.state.pendingTrade != nil }
    var canConfirm: Bool { phase == .table && myOffer != nil && theirOffer != nil && !iConfirmed }

    /// The partner's offered individual, for the table card (level, held item). Nil for an egg or nothing offered.
    var theirMon: MonState? { theirOffer == nil ? nil : session?.partnerMon }

    /// The partner's offered individual as its own save names it (it travels in the slot); an egg reads "Egg".
    var theirName: String {
        guard let offer = theirOffer else { return "" }
        guard !offer.isEgg, let mon = theirMon else { return store.l.partyEgg }
        return PartyStrip.displayName(for: PartySlot(id: mon.profile?.instanceID ?? "", mon: mon), language: store.language)
    }

    func canOffer(_ slotID: String) -> Bool {
        phase == .table && !iConfirmed && !hasPendingTrade && BoxGrid.boxIndex(of: slotID, in: store.state) != nil
    }

    // MARK: Screen lifetime

    func open() {
        guard !isOpen else { return }
        isOpen = true
        nearby.onPeersChanged = { [weak self] in self?.peers = $0 }
        nearby.onIncomingRequest = { [weak self] in self?.received($0) }
        nearby.onLocalNetworkDenied = { [weak self] in self?.localNetworkDenied = $0 }
        localNetworkDenied = false
        nearby.start()
        peers = nearby.peers
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        teardown()
        incoming?.decline()
        incoming = nil
        nearby.stop()
        nearby.onPeersChanged = nil
        nearby.onIncomingRequest = nil
        nearby.onLocalNetworkDenied = nil
        localNetworkDenied = false
        peers = []
        notice = nil
        isConfirmingClear = false
        phase = .lobby
    }

    /// Cancels the session (a cancel before the own commit, an interruption after it) and drops the link.
    private func teardown() {
        token += 1
        work?.cancel()
        work = nil
        session?.cancel()
        link?.close()
        session = nil
        link = nil
        myOffer = nil
        theirOffer = nil
        iConfirmed = false
        theyConfirmed = false
    }

    // MARK: Lobby

    /// While a record is open only its partner may be requested (D28); clearing the record frees the others.
    func canRequest(_ peer: TradePeer) -> Bool {
        phase == .lobby && (store.state.pendingTrade.map { $0.partnerDeviceID == peer.deviceID } ?? true)
    }

    func request(_ peer: TradePeer) {
        guard isOpen, work == nil, canRequest(peer) else { return }
        notice = nil
        isConfirmingClear = false
        token += 1
        let mine = token
        // The phase flips inside the task, in the same turn as the connect call: `work` keeps a second tap out until then.
        work = Task { [weak self] in
            guard let self, mine == self.token else { return }
            self.phase = .requesting(peer)
            do {
                let channel = try await self.nearby.connect(to: peer)
                guard mine == self.token else { channel.close(); return }
                self.seat(channel, with: peer)
            } catch {
                guard mine == self.token else { return }
                self.notice = (error as? TradeNearbyError) == .declined ? .declined : .connectionFailed
                self.phase = .lobby
            }
            if mine == self.token { self.work = nil }
        }
    }

    func cancelRequest() {
        guard case .requesting = phase else { return }
        token += 1
        work?.cancel()
        work = nil
        phase = .lobby
    }

    private func received(_ request: TradeIncomingRequest) {
        guard isOpen, phase == .lobby else { return request.decline() }
        notice = nil
        isConfirmingClear = false
        token += 1   // a new prompt: whatever an earlier accept is still doing no longer counts
        incoming = request
        phase = .incoming(request.peer)
    }

    /// Also ends an accept that is still connecting: its channel, if one comes up later, is closed.
    func decline() {
        guard case .incoming = phase else { return }
        token += 1
        work?.cancel()
        work = nil
        incoming?.decline()
        incoming = nil
        phase = .lobby
    }

    func accept() {
        guard case .incoming(let peer) = phase, let request = incoming else { return }
        incoming = nil
        token += 1
        let mine = token
        work = Task { [weak self] in
            do {
                let channel = try await request.accept()
                guard let self, mine == self.token else { channel.close(); return }
                self.seat(channel, with: peer)
            } catch {
                guard let self, mine == self.token else { return }
                self.notice = .connectionFailed
                self.phase = .lobby
            }
            if let self, mine == self.token { self.work = nil }
        }
    }

    func askClearPendingTrade() {
        guard phase == .lobby, hasPendingTrade else { return }
        isConfirmingClear = true
    }

    func clearPendingTrade() {
        guard phase == .lobby, isConfirmingClear else { return }
        store.clearPendingTrade()
        isConfirmingClear = false
    }

    func cancelClearPendingTrade() { isConfirmingClear = false }

    // MARK: Table

    private func seat(_ channel: any TradeChannel, with peer: TradePeer) {
        let observed = ObservedChannel(channel) { [weak self] in self?.sync() }
        let next = TradeSession(store: store, channel: observed, deviceID: nearby.deviceID, trainerName: nearby.displayName)
        do { try next.start() } catch {
            channel.close()
            notice = .connectionFailed
            phase = .lobby
            return
        }
        session = next
        link = observed
        partnerName = peer.displayName
        myOffer = nil
        theirOffer = nil
        iConfirmed = false
        theyConfirmed = false
        phase = .table
        sync()
    }

    /// Offers the slot, withdraws it when it is already the offer, or replaces the offer.
    func toggleOffer(_ slotID: String) {
        guard canOffer(slotID), let session else { return }
        if myOffer == slotID {
            guard (try? session.withdraw()) != nil else { return }
            myOffer = nil
        } else {
            guard (try? session.offer(slotID: slotID)) != nil else { return }
            myOffer = slotID
        }
        sync()
    }

    func confirm() {
        guard canConfirm, let session else { return }
        try? session.confirm()
        sync()
    }

    /// Re-sends the same offer: that is what clears both confirms on the partner's side.
    func unconfirm() {
        guard phase == .table, iConfirmed, let session, let id = myOffer else { return }
        try? session.offer(slotID: id)
        sync()
    }

    /// Only at the table; once both confirmed ("trading") the buttons are blocked.
    func cancelTrade() {
        guard phase == .table else { return }
        teardown()
        phase = .lobby
    }

    func dismissResult() {
        guard case .result = phase else { return }
        teardown()
        isConfirmingClear = false
        phase = .lobby
    }

    // MARK: Mirroring the session

    private func sync() {
        guard let session else { return }
        theirOffer = session.partnerOffer
        iConfirmed = session.iConfirmed
        theyConfirmed = session.partnerConfirmed
        if let outcome = session.outcome { return finish(outcome) }
        if phase == .table || phase == .trading { phase = iConfirmed && theyConfirmed ? .trading : .table }
    }

    private func finish(_ outcome: TradeOutcome) {
        let result: TradeScreenResult
        switch outcome {
        case .completed(_, let received, let evolvedTo):
            let species = store.state.individual(id: received)?.currentID
            result = .received(id: received, species: species, evolvedFrom: evolvedTo == nil ? nil : theirOffer?.speciesID)
        case .cancelled(let reason): result = .cancelled(reason)
        case .interrupted: result = .interrupted
        case .recovered(let applied): result = .recovered(applied: applied)
        }
        isConfirmingClear = false
        phase = .result(result)
        // The session is over; the link stays until the result is dismissed so the partner's last message is not cut off.
        session = nil
    }
}
