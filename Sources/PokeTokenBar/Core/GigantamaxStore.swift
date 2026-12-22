import Foundation

/// Gigantamax (#88): buying Max Soup (stacks, never leaves the shop) and the soup-per-press toggle (D7, D48).
extension CompanionStore {
    var maxSoupCount: Int { state.maxSoupCount }
    var maxSoupPrice: Int { PokemonBalance.scaled(Gigantamax.soupBasePrice, by: shopDifficulty) }
    var canBuyMaxSoup: Bool { availableTokens >= maxSoupPrice }

    @discardableResult
    func buyMaxSoup() -> Bool {
        guard canBuyMaxSoup else { return false }
        let cost = maxSoupPrice
        mutateState {
            $0.spentTokens += cost
            $0.inventory[Gigantamax.soupItemName, default: 0] += 1
        }
        save()
        return true
    }

    func canGigantamax(_ instanceID: String, to entry: GigantamaxEntry) -> Bool {
        state.gigantamaxOption(forIndividual: instanceID) == entry
    }

    /// Costs one soup. False = nothing changed.
    @discardableResult
    func gigantamax(_ instanceID: String, to entry: GigantamaxEntry) -> Bool {
        guard canGigantamax(instanceID, to: entry), var mon = state.individual(id: instanceID) else { return false }
        let before = megaToggleName(instanceID, mon)
        mon.gmax = entry.value
        mutateState {
            $0.setIndividual(id: instanceID, mon)
            $0.inventory[Gigantamax.soupItemName] = $0.maxSoupCount - 1
            $0.gmaxSeen.insert(entry.pokemonID)
        }
        Task { await self.loadGigantamaxDetails(entry); await self.loadFormNames([Gigantamax.nameResource(entry)]) }
        save()
        announceMegaToggle(instanceID, before: before, after: megaToggleName(instanceID, mon),
                           title: l.notifGmaxTitle, body: { l.notifGmaxBody(from: $0, to: $1) })
        return true
    }

    /// Back to the usual look; costs one soup too (D7). False (no soup, not gmax) = nothing changed.
    @discardableResult
    func revertGigantamax(_ instanceID: String) -> Bool {
        guard maxSoupCount >= 1, var mon = state.individual(id: instanceID), mon.gmaxEntry != nil else { return false }
        let before = megaToggleName(instanceID, mon)
        mon.gmax = nil
        mutateState {
            $0.setIndividual(id: instanceID, mon)
            $0.inventory[Gigantamax.soupItemName] = $0.maxSoupCount - 1
        }
        save()
        announceMegaToggle(instanceID, before: before, after: megaToggleName(instanceID, mon),
                           title: l.notifGmaxTitle, body: { l.notifMegaRevertBody(from: $0, to: $1) })
        return true
    }
}
