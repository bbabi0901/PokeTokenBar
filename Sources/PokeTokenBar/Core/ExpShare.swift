import Foundation

/// Exp. Share (D40): while on, every party member other than the representative gets half of each usage delta
/// (experience for an individual, incubation for an egg). Boxes and Lv.100 individuals get nothing. A shared level-up
/// evolves in its own slot, a shared egg hatches in its own slot. The menu bar / floating pet subject is untouched.
extension CompanionStore {
    /// Gives the non-representative party members `delta / 2`. Synchronous and cheap; evolution and hatching follow in
    /// `settleSharedParty` because they may need a network line.
    func shareExperience(_ delta: Int) {
        let half = delta / 2
        guard isExpShareEnabled, half > 0 else { return }
        let difficulty = growthDifficulty
        let details = pokemonDetailsByID
        mutateState { s in
            let rep = s.representativeIndex
            for i in s.party.indices where i != rep {
                if var mon = s.party[i].mon, var profile = mon.profile {
                    // The check has not seen the levels this grants, so evolution can tell what is new (as for the representative).
                    profile.evolutionCheckedLevel = profile.evolutionCheckedLevel ?? profile.level
                    let experience = mon.pokerusExperience(half)
                    profile.receiveExperience(experience, group: SpeciesGrowth.group(of: mon.currentID), difficulty: difficulty,
                                              growthMultiplier: mon.hasGrowthBoost ? PokemonBalance.repeatGrowthMultiplier : 1)
                    if let d = details[mon.currentID] { profile.enrich(with: d) }
                    mon.profile = profile
                    s.party[i].mon = mon
                } else if var egg = s.party[i].egg {
                    // Saturating: an imported or hand-edited usage must never trap on overflow.
                    egg.usage = egg.usage > SaveTransfer.maxTokenValue - half ? SaveTransfer.maxTokenValue : egg.usage + half
                    s.party[i].egg = egg
                }
            }
        }
    }

    /// Hatches shared eggs that reached the threshold, then evolves shared individuals whose level passed an evolution
    /// level. Anything that needs a line the provider cannot give right now simply waits for a later tick.
    func settleSharedParty() async {
        guard !isSharingPartyProgress else { return }
        setSharingPartyProgress(true)
        defer { setSharingPartyProgress(false) }
        for id in sharedSlotIDs() { await hatchPartyEgg(id: id) }
        for id in sharedSlotIDs() { await evolvePartyMon(id: id) }
    }

    private func sharedSlotIDs() -> [String] {
        let rep = state.representativeIndex
        return state.party.indices.filter { $0 != rep }.map { state.party[$0].id }
    }

    /// Index of a still-shared (non-representative) slot.
    private func sharedIndex(of id: String) -> Int? {
        guard let i = state.party.firstIndex(where: { $0.id == id }), i != state.representativeIndex else { return nil }
        return i
    }

    private func hatchPartyEgg(id: String) async {
        guard let i = sharedIndex(of: id), let egg = state.party[i].egg, egg.usage >= eggHatchThreshold else { return }
        if let after = sharedHatchRetryAfter[id], now < after { return }
        sharedHatchRetryAfter[id] = nil
        let backOff = { self.sharedHatchRetryAfter[id] = self.now.addingTimeInterval(30) }
        var base = egg.pendingHatchID
        if base == nil {
            guard let rolled = await chooseBase(tier: egg.tier) else { backOff(); return }
            guard let j = sharedIndex(of: id), state.party[j].egg?.pendingHatchID == nil else { return }
            let form = rollLineForm(baseID: rolled)
            mutateState { $0.party[j].egg?.pendingHatchID = rolled; $0.party[j].egg?.pendingForm = form }
            save()
            base = rolled
        }
        guard let base, let line = try? await provider.line(baseSpeciesID: base) else { backOff(); return }
        guard let j = sharedIndex(of: id), let current = state.party[j].egg,
              current.pendingHatchID == base, current.usage >= eggHatchThreshold else { return }
        if let tier = current.tier, line.rarity.sortRank < tier.sortRank {
            // Same last gate as the representative's hatch: keep the egg, re-roll on a later tick.
            mutateState { $0.party[j].egg?.pendingHatchID = nil; $0.party[j].egg?.pendingForm = nil }
            save()
            backOff()
            return
        }
        let overflow = max(0, current.usage - eggHatchThreshold)
        var (mon, showShiny, odds) = makeHatchling(line: line, pendingForm: current.pendingForm, prayers: current.prayers)
        // The overflow is real usage: it becomes experience; the evolution it unlocks happens in the same pass (`settleSharedParty` re-reads `sharedSlotIDs()`).
        let (grp, multiplier) = (group(of: mon), growthMultiplier(of: mon))
        mon.profile?.receiveExperience(overflow, group: grp, difficulty: growthDifficulty, growthMultiplier: multiplier)
        let slotID = mon.profile?.instanceID ?? id
        mutateState { $0.party[j] = PartySlot(id: slotID, mon: mon) }
        let (title, body) = hatchAnnouncement(line: line, mon: mon, showShiny: showShiny, shinyOdds: odds)
        notifyCompanionEvent(title, body, showsOnPet: false)
        save()
    }

    private func evolvePartyMon(id: String) async {
        guard let i = sharedIndex(of: id), let mon = state.party[i].mon, isAwaitingEvolutionCheck(mon) else { return }
        guard let line = try? await provider.line(baseSpeciesID: mon.baseID) else { return }
        guard let j = sharedIndex(of: id), var a = state.party[j].mon, a.baseID == mon.baseID,
              isAwaitingEvolutionCheck(a), let level = a.profile?.level else { return }
        a = normalizedEvolutionState(a, from: line.tree)
        // A level the check has not seen is a level-up; a hidden condition also fires at Lv.100 on any update (D18).
        let armed = level > (a.profile?.evolutionCheckedLevel ?? level)
        var evolved: [(from: String, to: String)] = []
        var sheds: [(edge: HiddenEvolution, source: MonState, name: String)] = []
        while evolved.count < 50, a.heldItem != .everstone, !a.hasSpecialLook,
              let node = line.tree.node(withID: a.currentID), !node.children.isEmpty {
            var next: EvoNode?
            if armed, a.plannedPathIDs.indices.contains(a.stageIndex + 1) {
                let due = RegionalEvolutions.rules(for: a).levels.filter { level >= $0.minLevel }
                let takeable = takeableChildren(of: node, form: a.form)
                // A plan that points to a branch this individual cannot take (stale, or a regional / plain mix-up) gives way to the due one.
                let planned = takeable.first(where: { $0.speciesID == a.plannedPathIDs[a.stageIndex + 1] })
                    ?? takeable.first(where: { child in due.contains { $0.to == child.speciesID } })
                if let planned {
                    let child = levelChild(instead: planned, from: a.currentID, in: node, level: level)
                    if due.contains(where: { $0.to == child.speciesID }) { next = child }
                }
            }
            let isHidden = next == nil
            if next == nil { next = hiddenChild(of: a, in: node, level: level, isRepresentative: false) }
            guard let next else { break }
            let from = formDisplayName(line.localizedName(a.currentID, state.language), speciesID: a.currentID, form: a.form)
            if let shed = isHidden ? nil : shedEdge(from: a, level: level) { sheds.append((shed, a, from)) }
            if isHidden {
                a = evolvedByHidden(a, to: next)
                loadDetailsIfMissing(for: next.speciesID)
            } else {
                a.pathIDs = Array(a.pathIDs.prefix(a.stageIndex + 1)) + [next.speciesID]
                a.stageIndex += 1
                a.adoptFormOfEvolution(to: next.speciesID)
                replanIfRedirected(&a, at: next)
                if let details = pokemonDetailsByID[next.speciesID] { a.profile?.enrich(with: details) }
            }
            let to = formDisplayName(line.localizedName(next.speciesID, state.language), speciesID: next.speciesID, form: a.form)
            evolved.append((from, to))
        }
        if !armed, evolved.isEmpty { return }   // Lv.100 with nothing to do: nothing to record either
        a.profile?.evolutionCheckedLevel = level
        let isFinal = line.tree.node(withID: a.currentID)?.children.isEmpty ?? true
        mutateState {
            $0.party[j].mon = a
            if level >= PokemonBalance.maxLevel, isFinal { $0.collectedFinals.insert("\(a.baseID):\(a.currentID)") }
        }
        for shed in sheds { spawnShedinja(shed.edge, from: shed.source, level: level, sourceName: shed.name) }
        save()
        for step in evolved { notifyCompanionEvent(l.notifEvolveTitle, l.notifEvolveBody(from: step.from, to: step.to), showsOnPet: false) }
    }

    /// A disguised Ditto reveals instead of evolving, and only the representative can reveal, so it is left alone.
    /// Awaiting = a level-up the check has not seen, or Lv.100 with a hidden condition still to be met (D18).
    private func isAwaitingEvolutionCheck(_ mon: MonState) -> Bool {
        guard let profile = mon.profile else { return false }
        let levelUp = profile.level > (profile.evolutionCheckedLevel ?? profile.level)
        let atMaxWithHidden = profile.level >= PokemonBalance.maxLevel && !RegionalEvolutions.rules(for: mon).hidden.isEmpty
        guard levelUp || atMaxWithHidden else { return false }
        return mon.dittoDisguise == nil || mon.dittoRevealed
    }

    /// The individual a hatch produces: shiny / nature / Ditto-disguise rolls, planned path, profile.
    /// The roll order is part of the seeded-RNG contract, so representative and shared hatches draw alike.
    func makeHatchling(line: EvoLine, pendingForm: PokemonForm?, prayers: PrayerRecord?)
        -> (mon: MonState, showShiny: Bool, shinyOdds: UInt64) {
        // 개체 롤 — shiny(1/64, 부적 1/48)·성격(25종)은 부화 순간 확정, 진화해도 유지.
        // 알림 문구는 이 판정과 같은 분모를 보여준다.
        let shinyOdds = shinyDenominator
        let isShiny = Self.rollsShiny(roll: nextRandom(), charmOwned: ownsShinyCharm)
        let nature = PokemonNature.allCases[Int(nextRandom() % UInt64(PokemonNature.allCases.count))]
        // 메타몽 위장 롤 — common·≥2형태에 한해 1/128. .app 게이트(&& 단락 → 비앱에선 rng 미소비로
        // 기존 테스트 RNG 시퀀스 무영향). 위장/리빌 로직은 상태 기반으로 별도 테스트한다.
        var dittoDisguise: Int?
        if dittoDisguiseRollingEnabled,
           Self.dittoDisguiseHit(rarity: line.rarity, totalForms: line.totalForms, roll: nextRandom()) {
            dittoDisguise = line.baseID
        }
        let evolutionPlan = makeEvolutionPlan(from: line.tree, baseID: line.baseID)
        var profile = PokemonProfile.generate(seed: nextRandom())
        if let details = pokemonDetailsByID[line.baseID] { profile.enrich(with: details) }
        let hasGrowthBoost = state.hasCollectedFinal(forBaseID: line.baseID)
        let form = pendingForm ?? rollLineForm(baseID: line.baseID)
        let formPlan = plan(evolutionPlan, following: form, in: line.tree, baseID: line.baseID)
        let mon = MonState(baseID: line.baseID, pathIDs: [line.baseID], plannedPathIDs: formPlan,
                           stageIndex: 0, usedAtStage: 0, rarity: line.rarity, totalForms: formPlan.count,
                           isShiny: isShiny, nature: nature, profile: profile, hasGrowthBoost: hasGrowthBoost,
                           dittoDisguise: dittoDisguise, form: form, prayers: prayers)
        // 위장 중엔 이로치를 숨긴다 — 부화 알림·연출도 일반체로(정체는 리빌 때 공개).
        return (mon, isShiny && dittoDisguise == nil, shinyOdds)
    }

    func hatchAnnouncement(line: EvoLine, mon: MonState, showShiny: Bool, shinyOdds: UInt64) -> (title: String, body: String) {
        let name = formDisplayName(line.localizedName(line.baseID, state.language), speciesID: line.baseID, form: mon.form)
        let title = showShiny ? l.notifShinyHatchTitle : l.notifHatchTitle
        if let prayers = mon.prayers, prayers.count > 0 {
            return (title, l.notifPrayerHatchBody(name, prayers: prayers.count, shiny: showShiny))
        }
        return (title, showShiny ? l.notifShinyHatchBody(name, odds: shinyOdds) : l.notifHatchBody(name))
    }
}
