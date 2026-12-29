import Foundation

/// Gigantamax (#88, D66): buying Max Soup (stacks, never leaves the shop), feeding one once, and the free toggle after that.
extension CompanionStore {
    var maxSoupCount: Int { state.maxSoupCount }
    var maxSoupPrice: Int { Gigantamax.soupBasePrice }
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

    /// Uses up one soup, for good, and switches Gigantamax on. False = nothing changed.
    @discardableResult
    func feedMaxSoup(to instanceID: String) -> Bool {
        guard maxSoupCount >= 1, !isPromisedInTrade(instanceID), var mon = state.individual(id: instanceID), !mon.gmaxFed,
              let entry = mon.gigantamaxFit else { return false }
        mon.gmaxFed = true
        mutateState {
            $0.setIndividual(id: instanceID, mon)
            $0.inventory[Gigantamax.soupItemName] = $0.maxSoupCount - 1
        }
        return gigantamax(instanceID, to: entry)   // saves both changes at once
    }

    /// Free once fed; Mega goes off. False = nothing changed.
    @discardableResult
    func gigantamax(_ instanceID: String, to entry: GigantamaxEntry) -> Bool {
        guard canGigantamax(instanceID, to: entry), var mon = state.individual(id: instanceID) else { return false }
        let before = megaToggleName(instanceID, mon)
        mon.gmax = entry.value
        mon.mega = nil
        mutateState {
            $0.setIndividual(id: instanceID, mon)
            $0.gmaxSeen.insert(entry.pokemonID)
        }
        Task { await self.loadGigantamaxDetails(entry); await self.loadFormNames([Gigantamax.nameResource(entry)]) }
        save()
        announceMegaToggle(instanceID, before: before, after: megaToggleName(instanceID, mon),
                           title: l.notifGmaxTitle, body: { l.notifGmaxBody(from: $0, to: $1) })
        return true
    }

    /// Back to the usual look, free. False (not gmax) = nothing changed.
    @discardableResult
    func revertGigantamax(_ instanceID: String) -> Bool {
        guard var mon = state.individual(id: instanceID), mon.gmaxEntry != nil else { return false }
        let before = megaToggleName(instanceID, mon)
        mon.gmax = nil
        mutateState { $0.setIndividual(id: instanceID, mon) }
        save()
        announceMegaToggle(instanceID, before: before, after: megaToggleName(instanceID, mon),
                           title: l.notifGmaxTitle, body: { l.notifMegaRevertBody(from: $0, to: $1) })
        return true
    }
}
