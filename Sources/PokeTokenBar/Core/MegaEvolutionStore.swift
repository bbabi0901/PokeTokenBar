import Foundation

/// Mega Evolution (#86): buying stones (once each, never consumed) and the free toggle between the plain look and the mega.
extension CompanionState {
    /// A species the Pokédex has registered or an individual has reached, whatever its look (a Magearna of the original color counts).
    func hasReached(_ speciesID: Int) -> Bool {
        dex.contains { $0.chainOrder.contains(speciesID) }
            || ownedMons.contains { $0.pathIDs.prefix($0.stageIndex + 1).contains(speciesID) }
    }
}

extension CompanionStore {
    func ownsMegaStone(_ stone: MegaStone) -> Bool { state.ownsMegaStone(stone) }

    func price(of stone: MegaStone) -> Int { PokemonBalance.scaled(stone.basePrice, by: shopDifficulty) }

    /// Unowned stones with a base species the Pokédex has (one stone can serve several species' looks), in catalog order.
    var shopMegaStones: [MegaStone] {
        let reached = Set(MegaEvolutions.catalog.map(\.speciesID)).filter(state.hasReached)
        return MegaEvolutions.stones.filter { stone in
            !ownsMegaStone(stone) && MegaEvolutions.entries(stone: stone).contains { reached.contains($0.speciesID) }
        }
    }

    func canBuy(_ stone: MegaStone) -> Bool { availableTokens >= price(of: stone) && shopMegaStones.contains(stone) }

    @discardableResult
    func buy(_ stone: MegaStone) -> Bool {
        guard canBuy(stone) else { return false }
        let cost = price(of: stone)
        mutateState {
            $0.spentTokens += cost
            $0.inventory[stone.itemName] = 1
        }
        save()
        return true
    }

    /// Owned stones, catalog order.
    var bagMegaStones: [MegaStone] { MegaEvolutions.stones.filter(ownsMegaStone) }

    func canMegaEvolve(_ instanceID: String, to entry: MegaEntry) -> Bool {
        state.megaOptions(forIndividual: instanceID).contains(entry)
    }

    /// Free and unlimited; the stone stays. False = nothing changed.
    @discardableResult
    func megaEvolve(_ instanceID: String, to entry: MegaEntry) -> Bool {
        guard canMegaEvolve(instanceID, to: entry), var mon = state.individual(id: instanceID) else { return false }
        let before = megaToggleName(instanceID, mon)
        mon.mega = entry.value
        mutateState {
            $0.setIndividual(id: instanceID, mon)
            $0.megaSeen.insert(entry.pokemonID)
        }
        Task { await self.loadMegaDetails(entry); await self.loadFormNames([MegaEvolutions.nameResource(entry)]) }
        save()
        announceMegaToggle(instanceID, before: before, after: MegaEvolutions.label(entry, language: language), title: entry.isPrimal ? l.notifPrimalTitle : l.notifMegaTitle, body: { entry.isPrimal ? l.notifPrimalBody(from: $0, to: $1) : l.notifMegaBody(from: $0, to: $1) })
        return true
    }

    @discardableResult
    func revertMega(_ instanceID: String) -> Bool {
        guard var mon = state.individual(id: instanceID), mon.megaEntry != nil else { return false }
        let before = megaToggleName(instanceID, mon)
        mon.mega = nil
        mutateState { $0.setIndividual(id: instanceID, mon) }
        save()
        announceMegaToggle(instanceID, before: before, after: megaToggleName(instanceID, mon), title: l.notifMegaTitle, body: { l.notifMegaRevertBody(from: $0, to: $1) })
        return true
    }

    /// The individual's name as shown now (the mega's name while mega).
    private func megaToggleName(_ instanceID: String, _ mon: MonState) -> String {
        PartyStrip.displayName(for: PartySlot(id: instanceID, mon: mon), language: language)
    }

    /// A light reuse of the evolution notice: the system notification always, the pet bubble only for the representative.
    private func announceMegaToggle(_ instanceID: String, before: String, after: String, title: String, body: (String, String) -> String) {
        let isRepresentative = instanceID == state.representativeID
        if isRepresentative { showRepresentativeOnPet() }
        notifyCompanionEvent(title, body(before, after), showsOnPet: isRepresentative)
    }
}
