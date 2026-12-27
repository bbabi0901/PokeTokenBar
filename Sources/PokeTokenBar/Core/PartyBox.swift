import Foundation

/// Per-egg state: what used to live once at the top of the save, now carried by each egg slot.
struct EggState: Codable, Sendable, Equatable {
    /// Tokens incubated so far (hatch incubation, separate from the lifetime counter).
    var usage = 0
    /// Rarity floor this egg guarantees (premium eggs). Persisted: the roll needs the network and happens later.
    var tier: Rarity?
    /// Species pre-rolled while an egg (prefetch), kept across restarts.
    var pendingHatchID: Int?
    /// Form chosen with the species so prefetch warms the exact sprite that will hatch.
    var pendingForm: PokemonForm?
    /// Prayers said over this egg; copied onto the hatched individual.
    var prayers: PrayerRecord?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        usage = c.lenient(Int.self, forKey: .usage, default: 0)
        tier = c.lenientOptional(Rarity.self, forKey: .tier)
        pendingHatchID = c.lenientOptional(Int.self, forKey: .pendingHatchID)
        pendingForm = PokemonForm.resolved(baseID: pendingHatchID ?? 0,
            form: PokemonForm.decoded(from: decoder, keys: "pendingForm", "pendingUnownForm"))
        prayers = c.lenientOptional(PrayerRecord.self, forKey: .prayers)
    }
}

/// One party cell: an individual (`mon`) or an egg (`mon == nil`, `egg` always present).
/// For an individual, `id` is `mon.profile.instanceID` (kept in sync by `CompanionState.active`'s setter).
struct PartySlot: Codable, Sendable, Identifiable {
    var id: String
    var mon: MonState?
    var egg: EggState?

    init(id: String, mon: MonState?, egg: EggState? = nil) {
        self.id = id
        self.mon = mon
        self.egg = mon == nil ? (egg ?? EggState()) : nil
    }

    // A slot whose `mon` is present but corrupt must fail (the Lossy wrapper then drops the slot)
    // instead of silently turning into an egg.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        mon = try c.decodeIfPresent(MonState.self, forKey: .mon)
        // An egg slot written before per-egg state existed has no `egg` key: it starts empty here and
        // `CompanionState` moves the old top-level egg fields onto the representative one.
        egg = mon == nil ? (c.lenientOptional(EggState.self, forKey: .egg) ?? EggState()) : nil
    }
}

/// Storage for individuals and eggs that are not in the party. Boxes are filled in 30-cell chunks.
struct Box: Codable, Sendable {
    static let capacity = 30
    var mons: [MonState] = []
    /// Boxed eggs (`mon == nil`, `egg != nil`).
    var eggs: [PartySlot] = []

    var filled: Int { mons.count + eggs.count }
    var hasRoom: Bool { filled < Self.capacity }

    init(mons: [MonState] = [], eggs: [PartySlot] = []) {
        self.mons = mons
        self.eggs = eggs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mons = c.lenient([Lossy<MonState>].self, forKey: .mons, default: []).compactMap(\.value)
        eggs = c.lenient([Lossy<PartySlot>].self, forKey: .eggs, default: []).compactMap(\.value)
            .filter { $0.mon == nil }
    }
}

extension CompanionState {
    static let maxPartySize = 6

    private static func newEggSlotID() -> String { "egg-\(UUID().uuidString)" }

    var representativeIndex: Int? {
        party.firstIndex { $0.id == representativeID } ?? (party.isEmpty ? nil : 0)
    }

    /// The individual being raised = the representative party slot's mon (nil = egg).
    /// Writing keeps the slot id and `representativeID` in step with `profile.instanceID`.
    var active: MonState? {
        get { representativeIndex.flatMap { party[$0].mon } }
        set {
            guard let index = representativeIndex else {
                let id = newValue?.profile?.instanceID ?? Self.newEggSlotID()
                party = [PartySlot(id: id, mon: newValue)]
                representativeID = id
                return
            }
            let old = party[index]
            let id: String
            if let newValue { id = newValue.profile?.instanceID ?? old.id }
            else { id = old.mon == nil ? old.id : Self.newEggSlotID() }
            party[index] = PartySlot(id: id, mon: newValue, egg: old.egg)   // an egg stays itself when re-set to nil
            representativeID = id
        }
    }

    /// The representative slot's egg, or nil while an individual is being raised. The top-level egg names
    /// (`eggUsage`...) read and write through this, so a write while an individual is raised is a no-op
    /// (it must never leak onto another egg).
    private var representativeEgg: EggState? {
        get { representativeIndex.flatMap { party[$0].egg } }
        set {
            guard let index = representativeIndex, party[index].egg != nil, let newValue else { return }
            party[index].egg = newValue
        }
    }
    var eggUsage: Int {
        get { representativeEgg?.usage ?? 0 }
        set { representativeEgg?.usage = newValue }
    }
    var eggTier: Rarity? {
        get { representativeEgg?.tier }
        set { representativeEgg?.tier = newValue }
    }
    var pendingHatchID: Int? {
        get { representativeEgg?.pendingHatchID }
        set { representativeEgg?.pendingHatchID = newValue }
    }
    var pendingForm: PokemonForm? {
        get { representativeEgg?.pendingForm }
        set { representativeEgg?.pendingForm = newValue }
    }
    var eggPrayers: PrayerRecord? {
        get { representativeEgg?.prayers }
        set { representativeEgg?.prayers = newValue }
    }

    /// Every egg the player owns (party + boxes).
    var allEggSlots: [PartySlot] { party.filter { $0.egg != nil } + boxes.flatMap(\.eggs) }

    /// Free cell for a purchased egg: party end first, else the first box with room (a box is created
    /// only when none exists). nil = party and every box are full.
    @discardableResult
    mutating func addEgg(_ egg: EggState) -> Bool {
        let slot = PartySlot(id: Self.newEggSlotID(), mon: nil, egg: egg)
        if party.count < Self.maxPartySize { party.append(slot); return true }
        if boxes.isEmpty { boxes = [Box()] }
        guard let b = boxes.firstIndex(where: \.hasRoom) else { return false }
        boxes[b].eggs.append(slot)
        return true
    }

    /// Party slots plus the cells of every box; with no box yet the free first box counts as a whole one (like `hasRoomForEgg`).
    var totalCells: Int { Self.maxPartySize + max(1, boxes.count) * Box.capacity }
    var freeCells: Int { totalCells - party.count - boxes.reduce(0) { $0 + $1.filled } }
    var usedCells: Int { totalCells - freeCells }

    var hasRoomForEgg: Bool { party.count < Self.maxPartySize || boxes.isEmpty || boxes.contains(where: \.hasRoom) }

    var boxMons: [MonState] { boxes.flatMap(\.mons) }
    /// Every individual the player owns (party + boxes).
    var ownedMons: [MonState] { party.compactMap(\.mon) + boxMons }

    /// Visits every stored individual exactly once (representative and other party mons, then boxed mons;
    /// eggs are skipped). Bulk updates go through here so a new kind of slot cannot be missed (#9).
    mutating func updateEveryMon(_ body: (inout MonState) -> Void) {
        for i in party.indices where party[i].mon != nil { body(&party[i].mon!) }
        for b in boxes.indices {
            for m in boxes[b].mons.indices { body(&boxes[b].mons[m]) }
        }
    }

    /// Pokédex registrations that are not individuals plus every individual that is not the one being
    /// raised (that one is synthesized by the store so it can carry live line names).
    var registeredEntries: [DexEntry] {
        let others = party.enumerated().compactMap { index, slot -> DexEntry? in
            guard index != representativeIndex, let mon = slot.mon else { return nil }
            return DexEntry(mon, id: slot.id)
        }
        return dex + boxMons.map { DexEntry($0, id: $0.profile?.instanceID) } + others
    }

    /// Collection size shown in save summaries: registrations plus boxed individuals.
    var dexCount: Int { dex.count + boxMons.count }

    /// Box -> party end. False when the party is full or the id is not boxed.
    @discardableResult
    mutating func moveToParty(slotID: String) -> Bool {
        guard slotID != pendingTrade?.givenID else { return false }   // journaled trade (#96)
        guard party.count < Self.maxPartySize else { return false }
        for b in boxes.indices {
            if let i = boxes[b].mons.firstIndex(where: { $0.profile?.instanceID == slotID }) {
                party.append(PartySlot(id: slotID, mon: boxes[b].mons.remove(at: i)))
                return true
            }
            if let i = boxes[b].eggs.firstIndex(where: { $0.id == slotID }) {
                party.append(boxes[b].eggs.remove(at: i))
                return true
            }
        }
        return false
    }

    /// Non-representative party slot -> first box with room (the first box is created when none exists).
    @discardableResult
    mutating func moveToBox(slotID: String) -> Bool {
        guard slotID != pendingTrade?.givenID else { return false }
        guard slotID != representativeID, let i = party.firstIndex(where: { $0.id == slotID }) else { return false }
        if boxes.isEmpty { boxes = [Box()] }
        guard let b = boxes.firstIndex(where: \.hasRoom) else { return false }
        let slot = party.remove(at: i)
        if let mon = slot.mon { boxes[b].mons.append(mon) } else { boxes[b].eggs.append(slot) }
        return true
    }

    /// Remove a non-representative party slot or any boxed slot. A released individual stays in the Pokédex
    /// as a released registration of the forms it reached; an egg leaves nothing. Only individuals add to `releasedMonCount`.
    @discardableResult
    mutating func release(slotID: String, at date: Date) -> Bool {
        guard slotID != pendingTrade?.givenID else { return false }
        var gone: MonState?
        if slotID != representativeID, let i = party.firstIndex(where: { $0.id == slotID }) {
            gone = party.remove(at: i).mon
        } else {
            var found = false
            for b in boxes.indices where !found {
                if let i = boxes[b].mons.firstIndex(where: { $0.profile?.instanceID == slotID }) {
                    gone = boxes[b].mons.remove(at: i); found = true
                } else if let i = boxes[b].eggs.firstIndex(where: { $0.id == slotID }) {
                    boxes[b].eggs.remove(at: i); found = true
                }
            }
            if !found { return false }
        }
        if let item = gone?.heldItem { inventory[item.rawValue, default: 0] += 1 }   // a held item goes back to the bag
        if gone != nil { releasedMonCount += 1 }   // eggs and failed releases do not count (free egg, D17)
        if let mon = gone { releasedBySpecies[mon.currentID, default: 0] += 1 }   // by the species it is now (Bisharp, #70)
        if gone != nil {   // every individual still in the party counts the release (Basculegion, #84); boxes and eggs do not
            for i in party.indices where party[i].mon != nil {
                party[i].mon!.partyReleases = min(SaveTransfer.maxTokenValue, party[i].mon!.partyReleases + 1)
            }
        }
        if let mon = gone, !dex.contains(where: { $0.id == slotID }) {
            var entry = DexEntry(mon, id: slotID)
            entry.caughtAt = date
            entry.releasedAt = date
            dex.append(entry)
        }
        return true
    }

    /// Restore the party invariants: at least one slot, and `representativeID` names a party slot.
    mutating func normalizeParty() {
        party = party.map { PartySlot(id: $0.id, mon: $0.mon, egg: $0.egg) }   // egg == nil <=> individual
        if party.isEmpty { party = [PartySlot(id: Self.newEggSlotID(), mon: nil)] }
        if boxes.isEmpty { boxes = [Box()] }
        if !party.contains(where: { $0.id == representativeID }) { representativeID = party[0].id }
    }

    /// v1 -> v2 (D13). `active` becomes party slot 1 (or an egg), graduated records become boxed
    /// individuals, released records stay as registrations only.
    mutating func adoptLegacy(active: MonState?, records: [DexEntry]) {
        if let active {
            let id = active.profile?.instanceID ?? Self.newEggSlotID()
            party = [PartySlot(id: id, mon: active)]
        } else {
            party = [PartySlot(id: Self.newEggSlotID(), mon: nil)]
        }
        representativeID = party[0].id
        dex = records.filter(\.isReleased)
        let mons = records.filter { !$0.isReleased }.map(MonState.init(graduated:))
        boxes = stride(from: 0, to: mons.count, by: Box.capacity).map {
            Box(mons: Array(mons[$0..<min($0 + Box.capacity, mons.count)]))
        }
    }

    /// True when the raw file predates the v2 structure (no `saveVersion >= 2` and no `party`/`boxes`).
    /// Must agree with the decoder's v2 test in `init(from:)`.
    static func isLegacyJSON(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        if object["party"] != nil || object["boxes"] != nil { return false }
        return ((object["saveVersion"] as? Int) ?? 1) < 2
    }
}

extension MonState {
    /// A graduation record revived as a boxed individual: final form, Lv.100.
    init(graduated e: DexEntry) {
        let chain = e.chainOrder.isEmpty ? [e.finalID] : e.chainOrder
        var profile = e.profile ?? PokemonProfile.generate(
            seed: PokemonProfileMigration.seed("dex:\(e.id):\(e.finalID)"), instanceID: e.id)
        profile.level = PokemonBalance.maxLevel
        profile.experienceTokens = max(profile.experienceTokens ?? 0, PokemonBalance.cumulativeAtStart(
            of: PokemonBalance.maxLevel, group: SpeciesGrowth.group(of: e.finalID)))
        profile.evolutionCheckedLevel = PokemonBalance.maxLevel
        self.init(baseID: e.baseID, pathIDs: chain, plannedPathIDs: chain, stageIndex: chain.count - 1,
                  usedAtStage: 0, rarity: e.rarity, totalForms: min(12, chain.count),
                  isShiny: e.isShiny, nature: e.nature, profile: profile, form: e.form, prayers: e.prayers)
        caughtAt = e.caughtAt
        originalTrainer = e.originalTrainer
        names = e.names
        namesVersion = e.namesVersion
    }
}

extension DexEntry {
    /// The Pokédex view of an owned individual: the forms it has reached.
    init(_ mon: MonState, id: String?) {
        let reached = Array(mon.pathIDs.prefix(max(1, mon.stageIndex + 1)))
        self.init(id: id ?? UUID().uuidString, baseID: mon.baseID, finalID: reached.last ?? mon.baseID,
                  chainOrder: reached, rarity: mon.rarity, caughtAt: mon.caughtAt, isShiny: mon.displaysShiny,
                  nature: mon.nature, profile: mon.profile, names: mon.names, form: mon.form,
                  prayers: mon.prayers)
        originalTrainer = mon.originalTrainer
        namesVersion = mon.namesVersion
    }
}

/// The "N cells left" notice: shown from `threshold` free cells down. The egg card shows the full hint at 0 instead.
enum StorageNotice {
    enum Surface { case boxHeader, eggCard }
    static let threshold = 5

    static func cellsLeft(for state: CompanionState, surface: Surface) -> Int? {
        let n = state.freeCells
        return n <= threshold && n >= (surface == .eggCard ? 1 : 0) ? n : nil
    }
}
