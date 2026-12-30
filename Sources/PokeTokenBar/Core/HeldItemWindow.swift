import Foundation

/// What the held-item window of one individual shows (#153, D66). Pure data: `HeldItemWindowView` only draws it.
struct HeldItemWindow: Equatable {
    struct MegaSwitch: Equatable {
        let entry: MegaEntry
        let isOn: Bool
        let title: String
    }
    enum MaxSoup: Equatable {
        case feed(button: String)
        case gigantamax(isOn: Bool)
        case unavailable(note: String)
    }
    /// Nil = holds nothing.
    let item: ShopEntry?
    let title: String
    let detail: String?
    let mega: MegaSwitch?
    /// Nil = no Gigantamax form.
    let maxSoup: MaxSoup?
    let giveTitle: String
    let takeBackTitle: String?
    let holdable: [ShopEntry]
    /// Only when `holdable` is empty.
    let nothingToGive: String?
    /// Offered or promised in a trade: no give, take back or feed.
    let isPromised: Bool

    /// Nil for an egg or an unknown id.
    @MainActor init?(store: CompanionStore, instanceID: String) {
        guard let mon = store.state.individual(id: instanceID) else { return nil }
        let l = store.l
        item = mon.heldEntry
        title = item.map(store.shopEntryName) ?? l.tradeNoHeldItem
        detail = switch item {
        case .evolutionItem(let held): store.evolutionItemDescription(held)
        case .megaStone(let stone): l.heldStoneDetail(primal: MegaEvolutions.entries(stone: stone).contains(where: \.isPrimal))
        default: nil
        }
        let on = mon.megaEntry
        mega = (on ?? store.state.megaOptions(forIndividual: instanceID).first).map {
            MegaSwitch(entry: $0, isOn: on != nil,
                       title: MegaEvolutions.buttonTitle(pokemonID: $0.pokemonID, language: store.language))
        }
        // Promised in a trade: the store refuses every change to its hands, so none is offered.
        let promised = store.isPromisedInTrade(instanceID)
        isPromised = promised
        maxSoup = if mon.gigantamaxFit == nil {
            nil
        } else if mon.gmaxFed {
            .gigantamax(isOn: mon.gmaxEntry != nil)
        } else if promised {
            nil
        } else if store.maxSoupCount > 0 {
            .feed(button: l.maxSoupFeed)
        } else {
            .unavailable(note: l.maxSoupNote)
        }
        giveTitle = item == nil ? l.heldGive : l.heldGiveAnother
        takeBackTitle = item == nil || promised ? nil : l.bagTakeBack
        holdable = promised ? [] : store.holdableItems(for: instanceID)
        nothingToGive = holdable.isEmpty ? l.heldNothingToGive : nil
    }
}
