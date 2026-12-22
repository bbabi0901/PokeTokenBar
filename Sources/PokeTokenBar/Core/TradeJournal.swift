import Foundation

/// The "trade in progress" record written right before this side sends its commit (#96, D28). It names the partner
/// and both individuals, and keeps what is needed to apply the trade later if the link dies in the commit exchange.
struct PendingTrade: Codable, Equatable, Sendable {
    static let appliedCapacity = 64
    var tradeID: String
    var partnerDeviceID: String
    /// The individual this side offered / the partner's.
    var givenID: String
    var receivedID: String
    /// The partner's offered slot as received, and the species this side gave (the trade evolution condition of category D).
    var receivedSlot: Data
    var givenSpeciesID: Int?
}

extension CompanionStore {
    func beginPendingTrade(_ trade: PendingTrade) {
        mutateState { $0.pendingTrade = trade }
        save()
    }

    /// The player's way out of a journal that never reconciles: it counts as a cancel (D28).
    func clearPendingTrade() {
        guard state.pendingTrade != nil else { return }
        mutateState { $0.pendingTrade = nil }
        save()
    }

    func owns(id: String) -> Bool {
        state.party.contains { $0.id == id } || state.boxes.contains { $0.mons.contains { $0.profile?.instanceID == id } || $0.eggs.contains { $0.id == id } }
    }
}
