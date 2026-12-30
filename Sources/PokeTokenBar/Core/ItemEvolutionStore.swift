import Foundation

/// A bag target for an evolution item: an individual (never an egg) and whether the item can go to it.
struct ItemTarget: Equatable {
    let instanceID: String
    let isEligible: Bool
}

extension CompanionState {
    /// Party individuals, then boxed ones (eggs are not individuals). The id is the profile's instance id.
    var individualIDs: [String] { individuals.map(\.id) }

    /// Party then box individuals with their state, in one pass (no per-id lookup).
    var individuals: [(id: String, mon: MonState)] {
        party.compactMap { slot in slot.mon.map { (slot.id, $0) } }
            + boxes.flatMap(\.mons).compactMap { mon in mon.profile.map { ($0.instanceID, mon) } }
    }

    func individual(id: String) -> MonState? {
        if let slot = party.first(where: { $0.id == id }) { return slot.mon }
        return boxes.lazy.flatMap(\.mons).first { $0.profile?.instanceID == id }
    }

    mutating func setIndividual(id: String, _ mon: MonState) {
        if let i = party.firstIndex(where: { $0.id == id && $0.mon != nil }) { party[i].mon = mon; return }
        for b in boxes.indices {
            if let m = boxes[b].mons.firstIndex(where: { $0.profile?.instanceID == id }) { boxes[b].mons[m] = mon; return }
        }
    }
}

/// Evolution items (#65): buying, using, giving and taking back, and the held-item level-up evolution.
extension CompanionStore {
    // MARK: Shop and bag counts

    func itemCount(_ item: EvolutionItem) -> Int { state.inventory[item.rawValue] ?? 0 }

    /// The shop price.
    func price(of item: EvolutionItem) -> Int { item.basePrice }

    /// Several of one item can be owned, so only the wallet decides.
    func canBuy(_ item: EvolutionItem) -> Bool { availableTokens >= price(of: item) }

    @discardableResult
    func buy(_ item: EvolutionItem) -> Bool {
        guard canBuy(item) else { return false }
        let cost = price(of: item)
        mutateState {
            $0.spentTokens += cost
            $0.inventory[item.rawValue, default: 0] += 1
        }
        save()
        return true
    }

    // MARK: Targets

    /// Party then box individuals. Eligible = the item can be used on it (use items) or held by it (the other roles).
    func itemTargets(for item: EvolutionItem) -> [ItemTarget] {
        state.individualIDs.map { ItemTarget(instanceID: $0, isEligible: item.role == .use ? canUseItem(item, on: $0) : !isPromisedInTrade($0)) }
    }

    func heldItem(of instanceID: String) -> EvolutionItem? { state.individual(id: instanceID)?.heldItem }

    /// Individuals (party then box) holding `item` — the bag card lists them with a [Take back].
    func holders(of item: EvolutionItem) -> [String] {
        state.individuals.compactMap { $0.mon.heldItem == item ? $0.id : nil }
    }

    /// Bag cards: an owned item, or one that is only out on loan (that is where it is taken back).
    var bagEvolutionItems: [EvolutionItem] {
        let held = Set(state.individuals.compactMap(\.mon.heldItem))
        return EvolutionItem.allCases.filter { itemCount($0) > 0 || held.contains($0) }
    }

    /// Species name and level of an individual, for the target list and the holder line.
    func individualLabel(_ instanceID: String) -> String {
        guard let mon = state.individual(id: instanceID) else { return "" }
        // The same name source as the home card: the loaded line for the lead, the saved names otherwise.
        let name = instanceID == state.representativeID && currentLine != nil ? displayName
            : PartyStrip.displayName(for: PartySlot(id: instanceID, mon: mon), language: language)
        return "\(name) Lv.\(level(of: mon))"
    }

    /// The species a use item turns this individual's current species into, nil when it opens nothing: the gender must match
    /// when the row has one; the Peat Block is gated by the moon instead of a table row (#70).
    private func useTarget(_ item: EvolutionItem, for mon: MonState) -> (to: Int, form: PokemonForm?)? {
        if item == .peatBlock { return peatBlockTarget(for: mon).map { ($0, nil) } }
        return RegionalEvolutions.rules(for: mon).items.first {
            $0.item == item && ($0.gender == nil || $0.gender == mon.profile?.gender)
        }.map { ($0.to, $0.evolvedForm) }
    }

    func canUseItem(_ item: EvolutionItem, on instanceID: String) -> Bool {
        // Evolving a promised one would spend the item on an individual that leaves as it was offered.
        guard item.role == .use, itemCount(item) >= 1, !isPromisedInTrade(instanceID), let mon = state.individual(id: instanceID),
              mon.heldItem != .everstone, !mon.hasSpecialLook, mon.dittoDisguise == nil || mon.dittoRevealed else { return false }
        return useTarget(item, for: mon) != nil
    }

    // MARK: Use

    /// Evolves the target along the edge this item opens, at any level, and consumes one item. The path is planned again
    /// from the new species. Nothing changes when it fails (missing item, no edge, line unavailable).
    @discardableResult
    func useItem(_ item: EvolutionItem, on instanceID: String) async -> Bool {
        guard canUseItem(item, on: instanceID), let mon = state.individual(id: instanceID),
              let line = try? await provider.line(baseSpeciesID: mon.baseID) else { return false }
        // The line fetch may have taken a while: look again before changing anything.
        guard canUseItem(item, on: instanceID), let current = state.individual(id: instanceID), current.currentID == mon.currentID,
              let target = useTarget(item, for: current), let node = line.tree.node(withID: current.currentID),
              let next = node.children.first(where: { $0.speciesID == target.to }) else { return false }
        let evolved = evolvedByItem(current, to: next, form: target.form)
        let name = { (id: Int, form: PokemonForm?) in
            self.formDisplayName(line.localizedName(id, self.state.language), speciesID: id, form: form)
        }
        let (oldName, newName) = (name(current.currentID, current.form), name(next.speciesID, evolved.form))
        let isRepresentative = instanceID == state.representativeID
        let remaining = itemCount(item) - 1
        mutateState {
            $0.setIndividual(id: instanceID, evolved)
            $0.inventory[item.rawValue] = remaining
            if (evolved.profile?.level ?? 0) >= PokemonBalance.maxLevel, next.children.isEmpty {
                $0.collectedFinals.insert("\(evolved.baseID):\(evolved.currentID)")
            }
        }
        loadDetailsIfMissing(for: next.speciesID)
        save()
        if isRepresentative {
            celebrateRepresentativeEvolution(from: oldName, to: newName)
        } else {
            notifyCompanionEvent(l.notifEvolveTitle, l.notifEvolveBody(from: oldName, to: newName), showsOnPet: false)
        }
        return true
    }

    /// `mon` one step on, at `next`; the plan is rebuilt from there (the old plan may point down another branch).
    func evolvedByItem(_ mon: MonState, to next: EvoNode, form: PokemonForm? = nil) -> MonState {
        var evolved = mon
        evolved.pathIDs = Array(mon.pathIDs.prefix(mon.stageIndex + 1)) + [next.speciesID]
        evolved.stageIndex = evolved.pathIDs.count - 1
        evolved.plannedPathIDs = evolved.pathIDs + makeEvolutionPlan(from: next, baseID: mon.baseID, form: mon.form).dropFirst()
        evolved.totalForms = evolved.plannedPathIDs.count
        evolved.adoptFormOfEvolution(to: next.speciesID)
        if let form { evolved.form = form }
        if let details = pokemonDetailsByID[next.speciesID] { evolved.profile?.enrich(with: details) }
        return evolved
    }

    func loadDetailsIfMissing(for speciesID: Int) {
        if pokemonDetailsByID[speciesID] == nil { Task { await self.loadPokemonDetails(speciesID: speciesID) } }
    }

    // MARK: Give and take back

    /// Holds the item (one per individual): what it held before, item or Mega Stone, returns to the bag.
    @discardableResult
    func giveItem(_ item: EvolutionItem, to instanceID: String) -> Bool {
        guard item.role != .use, itemCount(item) >= 1, !isPromisedInTrade(instanceID), var mon = state.individual(id: instanceID) else { return false }
        mutateState {
            $0.inventory[item.rawValue, default: 0] -= 1
            $0.returnHeld(from: &mon)
            mon.heldItem = item
            $0.setIndividual(id: instanceID, mon)
        }
        save()
        return true
    }

    /// Takes back the evolution item or the Mega Stone (which switches its Mega off).
    @discardableResult
    func takeBackItem(from instanceID: String) -> Bool {
        guard !isPromisedInTrade(instanceID), var mon = state.individual(id: instanceID), mon.heldEntry != nil else { return false }
        mutateState {
            $0.returnHeld(from: &mon)
            $0.setIndividual(id: instanceID, mon)
        }
        save()
        return true
    }

    /// What the bag has that this individual can hold: evolution items, then fitting Mega Stones. Not what it holds already.
    func holdableItems(for instanceID: String) -> [ShopEntry] {
        guard let mon = state.individual(id: instanceID) else { return [] }
        let items = EvolutionItem.allCases.filter { $0.role != .use && $0 != mon.heldItem && itemCount($0) > 0 }
        let stones = MegaEvolutions.stones.filter {
            (state.inventory[$0.itemName] ?? 0) > 0 && $0.itemName != mon.megaStone && mon.canHold($0)
        }
        return items.map { .evolutionItem($0) } + stones.map { .megaStone($0) }
    }

    // MARK: Held level-up item

    /// The representative holds a razor fang / razor claw / oval stone whose time of day is now: it evolves and the item is gone.
    /// Called by the level evolution once a level-up (or Lv.100) allows it; non-representatives never come here.
    func evolveByHeldItem(in line: EvoLine) {
        guard let a = state.active, !a.hasSpecialLook, let held = a.heldItem, held.role == .heldLevelUp,
              a.dittoDisguise == nil || a.dittoRevealed, let node = line.tree.node(withID: a.currentID) else { return }
        let time = EvolutionTimeOfDay.at(now)
        guard let edge = RegionalEvolutions.rules(for: a).items.first(where: { $0.item == held && $0.timeOfDay == time }),
              let next = node.children.first(where: { $0.speciesID == edge.to }) else { return }
        var evolved = evolvedByItem(a, to: next)
        evolved.heldItem = nil
        mutateState { $0.active = evolved }
        loadDetailsIfMissing(for: next.speciesID)
        let name = { (id: Int) in self.formDisplayName(line.localizedName(id, self.state.language), speciesID: id, form: a.form) }
        celebrateRepresentativeEvolution(from: name(a.currentID), to: name(next.speciesID))
    }
}
