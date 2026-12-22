import Foundation

// Trade session protocol (#96, D28 / D50): hello -> offer -> confirm -> ready (prepare) -> commit, plus recovery after a cut
// inside the commit exchange. Transport-free: it only talks to a `TradeChannel`.

enum TradeSide: Equatable, Sendable { case me, partner }

enum TradeCancelReason: Equatable, Sendable { case versionMismatch, disconnected, protocolViolation, rejected(by: TradeSide, TradeRejection) }

enum TradeOutcome: Equatable, Sendable {
    /// Instance ids; `evolvedTo` = what the received one became on arrival.
    case completed(gave: String, received: String, evolvedTo: Int?)
    /// Nothing applied, no journal left.
    case cancelled(TradeCancelReason)
    /// The link died after this side journaled its commit: the journal stays in the save.
    case interrupted
    /// Reconnect reconciliation finished; `applied` = this side applied the trade now.
    case recovered(applied: Bool)
}

enum TradeSessionError: Error, Equatable { case alreadyInProgress, notActive, notInBox, unknownSlot, locked, noOffer, tooLate }

struct TradePartnerOffer: Equatable, Sendable { var speciesID: Int?; var isEgg: Bool }

@MainActor
final class TradeSession {
    static let protocolVersion = 1
    private struct Violation: Error {}
    private struct Offer { var id: String; var slot: Data; var species: Int? }

    private let store: CompanionStore
    private let channel: any TradeChannel
    private let deviceID: String
    private let version: Int

    private(set) var outcome: TradeOutcome?
    private(set) var partnerOffer: TradePartnerOffer?
    private(set) var iConfirmed = false
    private(set) var partnerConfirmed = false

    private var started = false
    private var recovering = false
    private var partnerDevice: String?
    private var mine: Offer?
    private var theirs: Offer?
    private var myRev = 0, partnerRev = 0
    private var prepareStarted = false
    private var prepared: PreparedTrade?
    private var iReady = false, partnerReady = false, commitSent = false

    init(store: CompanionStore, channel: any TradeChannel, deviceID: String, protocolVersion: Int = TradeSession.protocolVersion) {
        self.store = store
        self.channel = channel
        self.deviceID = deviceID
        self.version = protocolVersion
    }

    // MARK: Local actions

    func start() throws {
        guard !started, !store.isTradeSessionRunning else { throw TradeSessionError.alreadyInProgress }   // one per store (D28)
        started = true
        store.isTradeSessionRunning = true
        channel.onReceive = { [weak self] data in await self?.receive(data) }
        channel.onDisconnect = { [weak self] in await self?.disconnected() }
        send(TradeWire(type: "hello", version: version, deviceID: deviceID))
    }

    /// A box individual or box egg only; party and representative are refused.
    func offer(slotID: String) throws {
        try requireActive()
        guard !prepareStarted else { throw TradeSessionError.tooLate }
        if store.state.party.contains(where: { $0.id == slotID }) { throw TradeSessionError.notInBox }
        if let journal = store.state.pendingTrade, slotID == journal.givenID || slotID == journal.receivedID { throw TradeSessionError.locked }
        let slot: PartySlot
        if let mon = store.state.boxes.lazy.flatMap(\.mons).first(where: { $0.profile?.instanceID == slotID }) {
            slot = PartySlot(id: slotID, mon: mon)
        } else if let egg = store.state.boxes.lazy.flatMap(\.eggs).first(where: { $0.id == slotID }) {
            slot = egg
        } else { throw TradeSessionError.unknownSlot }
        let data = (try? JSONEncoder().encode(slot)) ?? Data()
        mine = Offer(id: slotID, slot: data, species: slot.mon?.currentID)
        myRev += 1
        iConfirmed = false
        partnerConfirmed = false
        send(TradeWire(type: "offer", slot: data, rev: myRev))
    }

    func confirm() throws {
        try requireActive()
        guard mine != nil, theirs != nil else { throw TradeSessionError.noOffer }
        guard !prepareStarted else { throw TradeSessionError.tooLate }
        guard !iConfirmed else { return }
        iConfirmed = true
        send(TradeWire(type: "confirm", rev: myRev, seen: partnerRev))
        // If the partner confirmed first, nothing else will arrive to trigger the prepare; a ready from the partner would also do it.
        if partnerConfirmed { Task { await prepareWhenBothConfirmed() } }
    }

    private func requireActive() throws {
        guard started, outcome == nil, !recovering else { throw TradeSessionError.notActive }
    }

    // MARK: Receiving

    private func receive(_ data: Data) async {
        guard outcome == nil else { return }
        guard data.count <= TradeWire.maxBytes, let message = try? JSONDecoder().decode(TradeWire.self, from: data),
              TradeWire.types.contains(message.type) else { return violation() }
        do { try await handle(message) } catch { violation() }
    }

    private func handle(_ m: TradeWire) async throws {
        switch m.type {
        case "hello":
            guard partnerDevice == nil, let theirVersion = m.version, let device = m.deviceID, !device.isEmpty, device.utf8.count <= 128 else { throw Violation() }
            guard theirVersion == version else { return end(.cancelled(.versionMismatch)) }
            partnerDevice = device
            if let journal = store.state.pendingTrade, journal.partnerDeviceID == device {
                recovering = true
                send(TradeWire(type: "recover", tradeID: journal.tradeID, givenID: journal.givenID))
            }
        case "recover":
            guard partnerDevice != nil, mine == nil, theirs == nil, let id = m.tradeID, let given = m.givenID else { throw Violation() }
            // Did this side take the partner's individual? Ownership is the record: a journal for the same trade means not yet.
            // ponytail: an individual traded onward before the partner reconnects reads as "not applied"; keep a done-list if that matters.
            send(TradeWire(type: "recoverAck", tradeID: id, applied: store.state.pendingTrade?.tradeID != id && store.owns(id: given)))
            if !recovering { end(.recovered(applied: false)) }
        case "recoverAck":
            guard recovering, let journal = store.state.pendingTrade, m.tradeID == journal.tradeID, let applied = m.applied else { throw Violation() }
            guard applied else {
                store.clearPendingTrade()
                return end(.recovered(applied: false))
            }
            switch await store.prepareReceive(journal.receivedSlot, partnerSpeciesID: journal.givenSpeciesID, giving: journal.givenID) {
            case .failure(let rejection):   // the journal stays: the player can clear it
                end(.cancelled(.rejected(by: .me, rejection)))
                channel.close()
            case .success(let ready):
                _ = store.placeReceived(ready, giving: journal.givenID)
                end(.recovered(applied: true))
            }
        case "offer":
            guard partnerDevice != nil, !recovering, !prepareStarted, let slot = m.slot, let rev = m.rev, rev > partnerRev,
                  let decoded = try? JSONDecoder().decode(PartySlot.self, from: slot), !decoded.id.isEmpty else { throw Violation() }
            theirs = Offer(id: decoded.id, slot: slot, species: decoded.mon?.currentID)
            partnerRev = rev
            partnerOffer = TradePartnerOffer(speciesID: decoded.mon?.currentID, isEgg: decoded.mon == nil)
            iConfirmed = false
            partnerConfirmed = false
        case "confirm":
            guard partnerDevice != nil, !recovering, mine != nil, theirs != nil, let rev = m.rev, let seen = m.seen else { throw Violation() }
            guard rev == partnerRev, seen == myRev, !prepareStarted else { return }   // crossed with an offer change: stale
            partnerConfirmed = true
            await prepareWhenBothConfirmed()
        case "ready":
            guard iConfirmed, partnerConfirmed, !partnerReady else { throw Violation() }
            partnerReady = true
            await prepareWhenBothConfirmed()
            commitWhenReady()
        case "reject":
            guard iConfirmed, partnerConfirmed, !commitSent, let reason = m.reason else { throw Violation() }
            end(.cancelled(.rejected(by: .partner, reason)))
        case "commit":
            guard iReady, partnerReady, commitSent, let prepared, let mine else { throw Violation() }
            switch store.placeReceived(prepared, giving: mine.id) {
            case .received(let id, let evolvedTo): end(.completed(gave: mine.id, received: id, evolvedTo: evolvedTo))
            case .rejected:   // the room or the id changed since prepare; the journal stays for the player to clear
                end(.interrupted)
                channel.close()
            }
        default: throw Violation()
        }
    }

    // MARK: Prepare and commit

    private func prepareWhenBothConfirmed() async {
        guard iConfirmed, partnerConfirmed, !prepareStarted, let mine, let theirs else { return }
        prepareStarted = true
        let result = await store.prepareReceive(theirs.slot, partnerSpeciesID: mine.species, giving: mine.id)
        guard outcome == nil else { return }
        switch result {
        case .failure(let rejection):
            send(TradeWire(type: "reject", reason: rejection))
            end(.cancelled(.rejected(by: .me, rejection)))
        case .success(let value):
            prepared = value
            iReady = true
            send(TradeWire(type: "ready"))
            commitWhenReady()
        }
    }

    /// Journal right before the own commit, so a cut in the exchange leaves a record to reconcile from.
    private func commitWhenReady() {
        guard outcome == nil, iReady, partnerReady, !commitSent, let mine, let theirs, let partnerDevice else { return }
        let tradeID = [deviceID, partnerDevice, mine.id, theirs.id].sorted().joined(separator: "|")
        store.beginPendingTrade(PendingTrade(tradeID: tradeID, partnerDeviceID: partnerDevice, givenID: mine.id, receivedID: theirs.id,
                                             receivedSlot: theirs.slot, givenSpeciesID: mine.species))
        commitSent = true
        send(TradeWire(type: "commit"))
    }

    // MARK: Ending

    private func disconnected() async {
        end(commitSent ? .interrupted : .cancelled(.disconnected))
    }

    private func violation() {
        end(commitSent ? .interrupted : .cancelled(.protocolViolation))
        channel.close()
    }

    private func end(_ result: TradeOutcome) {
        guard outcome == nil else { return }
        outcome = result
        store.isTradeSessionRunning = false
        channel.onReceive = nil
        channel.onDisconnect = nil
    }

    private func send(_ message: TradeWire) {
        if let data = try? JSONEncoder().encode(message) { channel.send(data) }
    }
}
