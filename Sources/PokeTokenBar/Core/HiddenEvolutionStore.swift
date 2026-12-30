import Foundation

/// One row of the detail view's evolution section: a next species and what it takes.
struct EvolutionRow: Equatable {
    let speciesID: Int
    let condition: EvolutionCondition
    /// The regional form the evolved species shows for THIS individual (#84); nil when it shows its usual look.
    var form: PokemonForm? = nil
}

enum EvolutionCondition: Equatable {
    case level(Int)
    case item(EvolutionItem, inBag: Bool)
    case trade
    /// A hidden condition of an evolution the player has not registered yet: only the category hint shows.
    case hidden(HiddenEvolutionCategory)
    /// A hidden condition whose evolved species is registered in the Pokédex: the condition itself shows.
    case revealed(HiddenEvolution)
}

struct EvolutionSection: Equatable {
    /// Ascending by species number.
    let rows: [EvolutionRow]
    let holdsEverstone: Bool
}

/// Hidden evolution conditions (#68): friendship, the evolution rules that read the clock / party / gender / stats,
/// and the evolution section of the detail view.
extension CompanionStore {
    // MARK: Friendship

    /// Party or box individual; 0 when unknown.
    func friendship(of instanceID: String) -> Int { state.individual(id: instanceID)?.friendship ?? 0 }

    /// The day's friendship, once per `todayDate`: representative +2, the other party individuals +1 (never boxes, never eggs),
    /// each capped at 10. The caller only asks on an update that added tokens.
    func grantDailyFriendship(todayDate: String) {
        guard state.friendshipDate != todayDate else { return }
        mutateState { s in
            let rep = s.representativeIndex
            for i in s.party.indices where s.party[i].mon != nil {
                let gain = i == rep ? 2 : 1
                s.party[i].mon!.friendship = min(HiddenEvolution.friendshipMax, s.party[i].mon!.friendship + gain)
            }
            s.friendshipDate = todayDate
        }
    }

    // MARK: Level-up evolution through a hidden condition

    /// The child `mon` evolves into at `level` through a hidden condition, nil when none holds. Shed rows are not conditions
    /// of their own (see `spawnShedinja`). Several may hold (Eevee at night with a Fairy in the party): the party row wins (Sylveon, D24).
    func hiddenChild(of mon: MonState, in node: EvoNode, level: Int, isRepresentative: Bool) -> EvoNode? {
        let others = state.party.compactMap(\.mon).filter { $0.profile?.instanceID != mon.profile?.instanceID }
        let time = EvolutionTimeOfDay.at(now)
        let holding = RegionalEvolutions.rules(for: mon).hidden.filter { edge in
            guard !edge.shed, node.children.contains(where: { $0.speciesID == edge.to }) else { return false }
            if let minLevel = edge.minLevel, level < minLevel { return false }
            if edge.friendship, mon.friendship < HiddenEvolution.friendshipNeeded { return false }
            if let t = edge.timeOfDay, !(isRepresentative && t == time) { return false }
            if let id = edge.partySpecies, !others.contains(where: { $0.currentID == id }) { return false }
            if let type = edge.partyType, !others.contains(where: { SpeciesTypes.types(of: $0.currentID).contains(type) }) { return false }
            if let gender = edge.gender, mon.profile?.gender != gender { return false }
            if let stats = edge.stats, !holds(stats, for: mon, level: level) { return false }
            if !specialConditionsHold(edge, for: mon) { return false }
            return true
        }
        let pick = holding.first { $0.partyType != nil || $0.partySpecies != nil } ?? holding.first
        return pick.flatMap { p in node.children.first { $0.speciesID == p.to } }
    }

    private func holds(_ comparison: StatsComparison, for mon: MonState, level: Int) -> Bool {
        let (attack, defense) = physicalStats(of: mon, level: level)
        switch comparison {
        case .attackGreater: return attack > defense
        case .defenseGreater: return defense > attack
        case .equal: return attack == defense
        }
    }

    /// Attack and Defense of the individual. Without the species details (not loaded yet) the base stats count as equal, so
    /// IVs and nature decide.
    private func physicalStats(of mon: MonState, level: Int) -> (attack: Int, defense: Int) {
        guard let profile = mon.profile else { return (0, 0) }
        loadDetailsIfMissing(for: mon.currentID)
        func value(_ stat: String, iv: Int) -> Int {
            let base = pokemonDetailsByID[mon.currentID]?.baseStats[stat] ?? 0
            let neutral = ((2 * base + iv) * level) / 100 + 5
            return Int((Double(neutral) * (mon.nature?.modifier(for: stat) ?? 1)).rounded(.down))
        }
        return (value("attack", iv: profile.ivs.attack), value("defense", iv: profile.ivs.defense))
    }

    /// A hatch roll can plan any child, Shedinja included; only Ninjask is a level evolution, so Nincada's level-up goes there.
    func levelChild(instead planned: EvoNode, from speciesID: Int, in node: EvoNode, level: Int) -> EvoNode {
        guard HiddenEvolutions.edges(from: speciesID).contains(where: { $0.shed && $0.to == planned.speciesID }),
              let main = node.children.first(where: { child in
                  SpeciesGrowth.levelEvolutions(from: speciesID).contains { $0.to == child.speciesID && level >= $0.minLevel }
              }) else { return planned }
        return main
    }

    /// After a level-up stepped `mon` onto `next` (already in `pathIDs`): when that is not the planned child
    /// (`levelChild(instead:)` redirected it), plan again from `next` the way `evolvedByItem` does.
    func replanIfRedirected(_ mon: inout MonState, at next: EvoNode) {
        guard mon.plannedPathIDs.indices.contains(mon.stageIndex), mon.plannedPathIDs[mon.stageIndex] != next.speciesID else { return }
        mon.plannedPathIDs = mon.pathIDs + makeEvolutionPlan(from: next, baseID: mon.baseID, form: mon.form).dropFirst()
        mon.totalForms = mon.plannedPathIDs.count
        mon.adoptFormOfEvolution(to: next.speciesID)
    }

    /// `mon` one step on through a hidden condition. The plan is kept when it already agrees, else planned again from `next`.
    func evolvedByHidden(_ mon: MonState, to next: EvoNode) -> MonState {
        guard !(mon.plannedPathIDs.indices.contains(mon.stageIndex + 1) && mon.plannedPathIDs[mon.stageIndex + 1] == next.speciesID)
        else {
            var evolved = mon
            evolved.pathIDs = Array(mon.pathIDs.prefix(mon.stageIndex + 1)) + [next.speciesID]
            evolved.stageIndex += 1
            evolved.adoptFormOfEvolution(to: next.speciesID)
            if let details = pokemonDetailsByID[next.speciesID] { evolved.profile?.enrich(with: details) }
            return withEvolvedLook(evolved)
        }
        return withEvolvedLook(evolvedByItem(mon, to: next))
    }

    /// The look decided at the moment of evolving (D67). Both species are reached through a hidden condition only.
    private func withEvolvedLook(_ mon: MonState) -> MonState {
        var mon = mon
        switch mon.currentID {
        case 745:
            let time: EvolutionTimeOfDay = Calendar.current.component(.hour, from: now) == 17 ? .dusk : .at(now)
            mon.form = HiddenEvolutions.edges(from: 744).first { $0.timeOfDay == time }?.evolvedForm
        case 982: mon.form = PokemonForm(nextRandom() % 100 == 0 ? "three-segment" : "two-segment")
        default: break
        }
        return mon
    }

    /// The Shedinja row that goes with the main level edge `mon` is about to take at `level`.
    func shedEdge(from mon: MonState, level: Int) -> HiddenEvolution? {
        HiddenEvolutions.edges(from: mon.currentID).first { $0.shed && level >= ($0.minLevel ?? 0) }
    }

    /// The extra individual of a Nincada that evolves: a new Shedinja in an empty party slot, else in the first box with room (a
    /// first box is created when none exists), registered in the Pokédex like any individual of the line. Party and boxes full: none. `source` is the Nincada before it evolved.
    func spawnShedinja(_ edge: HiddenEvolution, from source: MonState, level: Int) {
        guard state.hasRoomForEgg else { return }
        var profile = PokemonProfile.generate(seed: nextRandom())
        profile.level = level
        profile.evolutionCheckedLevel = level
        let nature = PokemonNature.allCases[Int(nextRandom() % UInt64(PokemonNature.allCases.count))]
        let path = Array(source.pathIDs.prefix(source.stageIndex + 1)) + [edge.to]
        var mon = MonState(baseID: source.baseID, pathIDs: path, plannedPathIDs: path, stageIndex: path.count - 1, usedAtStage: 0,
                           rarity: source.rarity, totalForms: path.count, isShiny: false, nature: nature, profile: profile,
                           hasGrowthBoost: source.hasGrowthBoost)
        let multiplier = growthMultiplier(of: mon)
        mon.profile?.experienceTokens = PokemonBalance.cumulativeAtStart(
            of: level, group: SpeciesGrowth.group(of: edge.to), growthMultiplier: multiplier)
        if let details = pokemonDetailsByID[edge.to] { mon.profile?.enrich(with: details) }
        let slotID = mon.profile?.instanceID ?? UUID().uuidString
        mutateState {
            if $0.party.count < CompanionState.maxPartySize { $0.party.append(PartySlot(id: slotID, mon: mon)); return }
            if $0.boxes.isEmpty { $0.boxes = [Box()] }
            if let b = $0.boxes.firstIndex(where: \.hasRoom) { $0.boxes[b].mons.append(mon) }
        }
        loadDetailsIfMissing(for: edge.to)
        notifyCompanionEvent(l.shedinjaAppearedTitle, l.shedinjaAppearedBody, showsOnPet: false)
    }

    // MARK: Evolution section

    /// Whether a revealed condition may show: any look registers the species (`ownsSpecies` without a form only asks
    /// for the default one).
    func hasRegisteredAnyLook(_ speciesID: Int) -> Bool {
        state.ownsSpecies(speciesID) || !state.collectedForms(speciesID: speciesID).isEmpty
    }

    /// The next evolutions of a party or box individual, one row each, for the detail view. Nil for an egg, an unknown id, or a
    /// species without any next evolution (the view hides the section).
    func evolutionSection(for instanceID: String) -> EvolutionSection? {
        guard let mon = state.individual(id: instanceID) else { return nil }
        let rules = RegionalEvolutions.rules(for: mon)
        // The form the evolved species shows for this individual, only when it is a regional look.
        let form = { (to: Int) in RegionalEvolutions.regionalForm(speciesID: to, form: mon.form) }
        var rows = rules.levels.map { EvolutionRow(speciesID: $0.to, condition: .level($0.minLevel), form: form($0.to)) }
        rows += rules.items.map {
            EvolutionRow(speciesID: $0.to, condition: .item($0.item, inBag: itemCount($0.item) >= 1),
                         form: $0.evolvedForm ?? form($0.to))
        }
        rows += rules.trades.map { EvolutionRow(speciesID: $0, condition: .trade, form: form($0)) }
        var seenHidden = Set<Int>()
        for edge in rules.hidden {
            let owned = hasRegisteredAnyLook(edge.to)
            // One row per species; once registered, one per look (Rockruff's three, D67).
            guard seenHidden.insert(edge.to).inserted || (owned && edge.evolvedForm != nil) else { continue }
            rows.append(EvolutionRow(speciesID: edge.to, condition: owned ? .revealed(edge) : .hidden(edge.category),
                                     form: owned ? edge.evolvedForm ?? form(edge.to) : form(edge.to)))
        }
        guard !rows.isEmpty else { return nil }
        let sorted = rows.enumerated().sorted { ($0.element.speciesID, $0.offset) < ($1.element.speciesID, $1.offset) }.map(\.element)
        return EvolutionSection(rows: sorted, holdsEverstone: mon.heldItem == .everstone)
    }
}
