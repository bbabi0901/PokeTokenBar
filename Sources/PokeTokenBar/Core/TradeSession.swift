import Foundation

// Trade session protocol (#96, D28 / D50): hello -> offer -> confirm -> ready (prepare) -> commit, plus recovery after a cut
// inside the commit exchange. Transport-free: it only talks to a `TradeChannel`.

enum TradeSide: Equatable, Sendable { case me, partner }

enum TradeCancelReason: Equatable, Sendable { case versionMismatch, disconnected, protocolViolation, cancelledByUser, offerGone, rejected(by: TradeSide, TradeRejection) }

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
    static let protocolVersion = 2   // 2: the held Mega Stone and the fed state travel; a version 1 build would drop them
    private struct Violation: Error {}
    private struct Offer { var id: String; var slot: Data; var species: Int? }

    private let store: CompanionStore
    private let channel: any TradeChannel
    private let deviceID: String
    private let trainerName: String
    private let version: Int

    private(set) var outcome: TradeOutcome?
    private(set) var partnerOffer: TradePartnerOffer?
    /// The individual behind `partnerOffer` (nil for an egg), for the table card's level and held item. Display only.
    private(set) var partnerMon: MonState?
    private(set) var iConfirmed = false
    private(set) var partnerConfirmed = false

    private var started = false
    private var recovering = false
    private var partnerDevice: String?
    private let myNonce = UUID().uuidString
    private var partnerNonce = ""
    private var mine: Offer?
    private var theirs: Offer?
    private var myRev = 0, partnerRev = 0
    private var prepareStarted = false
    private var prepared: PreparedTrade?
    private var iReady = false, partnerReady = false, commitSent = false

    init(store: CompanionStore, channel: any TradeChannel, deviceID: String, trainerName: String = "", protocolVersion: Int = TradeSession.protocolVersion) {
        self.store = store
        self.channel = channel
        self.deviceID = deviceID
        self.trainerName = trainerName
        self.version = protocolVersion
    }

    // MARK: Local actions

    func start() throws {
        guard !started, !store.isTradeSessionRunning else { throw TradeSessionError.alreadyInProgress }   // one per store (D28)
        started = true
        store.isTradeSessionRunning = true
        channel.onReceive = { [weak self] data in await self?.receive(data) }
        channel.onDisconnect = { [weak self] in await self?.disconnected() }
        send(TradeWire(type: "hello", version: version, deviceID: deviceID, nonce: myNonce))
    }

    /// A box individual or box egg only; party and representative are refused.
    func offer(slotID: String) throws {
        try requireActive()
        guard !prepareStarted else { throw TradeSessionError.tooLate }
        if store.state.party.contains(where: { $0.id == slotID }) { throw TradeSessionError.notInBox }
        if store.state.pendingTrade != nil { throw TradeSessionError.locked }   // only reconciliation or clearPendingTrade() removes a journal
        let slot: PartySlot
        if let mon = store.state.boxes.lazy.flatMap(\.mons).first(where: { $0.profile?.instanceID == slotID }) {
            slot = PartySlot(id: slotID, mon: mon)
        } else if let egg = store.state.boxes.lazy.flatMap(\.eggs).first(where: { $0.id == slotID }) {
            slot = egg
        } else { throw TradeSessionError.unknownSlot }
        var sent = slot
        if sent.mon?.originalTrainer == nil { sent.mon?.originalTrainer = OriginalTrainer(id: deviceID, name: trainerName) }   // stamped on the wire only (D52)
        let data = (try? JSONEncoder().encode(sent)) ?? Data()
        mine = Offer(id: slotID, slot: data, species: slot.mon?.currentID)
        store.tradeOfferedID = slotID   // the previous offer is free again
        myRev += 1
        iConfirmed = false
        partnerConfirmed = false
        send(TradeWire(type: "offer", slot: data, rev: myRev))
    }

    /// Takes the offer back, like changing it: the rev goes up and both confirms clear. The wire form is an `offer` with a rev and no slot.
    /// Nothing offered: nothing happens and nothing is sent.
    func withdraw() throws {
        try requireActive()
        guard !prepareStarted else { throw TradeSessionError.tooLate }
        guard mine != nil else { return }
        mine = nil
        store.tradeOfferedID = nil   // the individual is free again
        myRev += 1
        iConfirmed = false
        partnerConfirmed = false
        send(TradeWire(type: "offer", rev: myRev))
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

    /// Ends the session here: before the own commit it is a cancel, after it the journal stays (`.interrupted`). Safe to repeat.
    func cancel() {
        guard started, outcome == nil else { return }
        end(commitSent ? .interrupted : .cancelled(.cancelledByUser))
        channel.close()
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
            guard partnerDevice == nil, let theirVersion = m.version, let device = m.deviceID, !device.isEmpty, device.utf8.count <= 128, (m.nonce?.utf8.count ?? 0) <= 64 else { throw Violation() }
            guard theirVersion == version else { return end(.cancelled(.versionMismatch)) }
            partnerDevice = device
            partnerNonce = m.nonce ?? ""
            if let journal = store.state.pendingTrade, journal.partnerDeviceID == device {
                recovering = true
                send(TradeWire(type: "recover", tradeID: journal.tradeID, givenID: journal.givenID))
            }
        case "recover":
            // Answered in any state before the prepare: the partner may have offered or confirmed before it saw this side's journal.
            guard partnerDevice != nil, !prepareStarted, !commitSent, let id = m.tradeID, m.givenID != nil else { throw Violation() }
            send(TradeWire(type: "recoverAck", tradeID: id, applied: store.state.appliedTradeIDs.contains(id)))
            if !recovering { end(.recovered(applied: false)) }
        case "recoverAck":
            guard recovering, let journal = store.state.pendingTrade, m.tradeID == journal.tradeID, let applied = m.applied else { throw Violation() }
            guard applied else {
                store.clearPendingTrade()
                return end(.recovered(applied: false))
            }
            let result = await store.prepareReceive(journal.receivedSlot, partnerSpeciesID: journal.givenSpeciesID, giving: journal.givenID, myDeviceID: deviceID)
            guard outcome == nil else { return }   // the session ended while the line was fetched: apply nothing
            var failure: TradeRejection?
            switch result {
            case .failure(let rejection): failure = rejection
            case .success(let ready):
                if case .rejected(let rejection) = store.placeReceived(ready, giving: journal.givenID) { failure = rejection }
            }
            if let failure {   // the journal stays: the player can clear it
                end(.cancelled(.rejected(by: .me, failure)))
                channel.close()
            } else {
                end(.recovered(applied: true))
            }
        case "offer":
            if recovering { return }   // the partner has not seen this side's recover yet
            guard partnerDevice != nil, !prepareStarted, let rev = m.rev, rev > partnerRev else { throw Violation() }
            if let slot = m.slot {
                guard let decoded = try? JSONDecoder().decode(PartySlot.self, from: slot), (1...128).contains(decoded.id.utf8.count) else { throw Violation() }   // the id goes into the journal and the trade id
                theirs = Offer(id: decoded.id, slot: slot, species: decoded.mon?.currentID)
                partnerMon = decoded.mon
                partnerOffer = TradePartnerOffer(speciesID: decoded.mon?.currentID, isEgg: decoded.mon == nil)
            } else {   // a withdraw: no slot
                theirs = nil
                partnerMon = nil
                partnerOffer = nil
            }
            partnerRev = rev
            iConfirmed = false
            partnerConfirmed = false
        case "confirm":
            if recovering { return }
            guard partnerDevice != nil, myRev > 0, partnerRev > 0, let rev = m.rev, let seen = m.seen else { throw Violation() }   // a confirm means both sides had offered
            guard mine != nil, theirs != nil, rev == partnerRev, seen == myRev, !prepareStarted else { return }   // crossed with an offer change or a withdraw: stale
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
        let result = await store.prepareReceive(theirs.slot, partnerSpeciesID: mine.species, giving: mine.id, myDeviceID: deviceID)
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
        // The offered individual must still be in a box, or the journal would promise something this side cannot give.
        guard store.state.boxes.contains(where: { $0.mons.contains { $0.profile?.instanceID == mine.id } || $0.eggs.contains { $0.id == mine.id } }) else {
            end(.cancelled(.offerGone))
            channel.close()
            return
        }
        let tradeID = [deviceID, partnerDevice, mine.id, theirs.id, myNonce, partnerNonce].sorted().joined(separator: "|")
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
        store.tradeOfferedID = nil
        channel.onReceive = nil
        channel.onDisconnect = nil
    }

    private func send(_ message: TradeWire) {
        if let data = try? JSONEncoder().encode(message) { channel.send(data) }
    }
}
