import Foundation
import Observation

enum EggPurchaseStatus: Equatable {
    case buyable, noRoom, notEnoughTokens

    func reasonText(in l: L) -> String? {
        switch self {
        case .buyable: nil
        case .noRoom: l.eggShopNoRoomHint
        case .notEnoughTokens: l.notEnoughTokens
        }
    }

    /// The full-storage hint comes with a way to make room.
    var offersTidy: Bool { self == .noRoom }
}

enum EggDestination: Equatable { case party, box }

enum EggPurchase {
    /// "No room" outranks "not enough tokens": it stays true after the wallet fills up.
    @MainActor
    static func status(tier: Rarity?, store: CompanionStore) -> EggPurchaseStatus {
        if !store.state.hasRoomForEgg { return .noRoom }
        // An unsold tier cannot be bought either; it reads as not affordable.
        return store.canBuyEgg(tier) ? .buyable : .notEnoughTokens
    }

    @MainActor
    static func openTidy(nav: PopoverNavigation) { nav.tab = .box }

    @MainActor
    static func destination(store: CompanionStore) -> EggDestination {
        store.state.party.count < CompanionState.maxPartySize ? .party : .box
    }
}

/// Shop egg card: one inline confirm step, no extra warning for precious individuals (buying replaces nothing).
@MainActor @Observable
final class EggCardController {
    enum Stage { case idle, confirm }

    private let store: CompanionStore
    private let tier: Rarity?
    private(set) var stage: Stage = .idle

    init(store: CompanionStore, tier: Rarity?) {
        self.store = store
        self.tier = tier
    }

    func buy() {
        if EggPurchase.status(tier: tier, store: store) == .buyable { stage = .confirm }
    }

    @discardableResult
    func confirm() -> Bool {
        stage = .idle
        return store.buyEgg(tier)
    }

    func cancel() { stage = .idle }
}
