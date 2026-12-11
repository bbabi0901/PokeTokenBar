import Foundation

/// One party cell: an individual (`mon`) or an egg (`mon == nil`).
/// For an individual, `id` is `mon.profile.instanceID` (kept in sync by `CompanionState.active`'s setter).
struct PartySlot: Codable, Sendable, Identifiable {
    var id: String
    var mon: MonState?

    init(id: String, mon: MonState?) {
        self.id = id
        self.mon = mon
    }

    // A slot whose `mon` is present but corrupt must fail (the Lossy wrapper then drops the slot)
    // instead of silently turning into an egg.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        mon = try c.decodeIfPresent(MonState.self, forKey: .mon)
    }
}

/// Storage for individuals that are not in the party. Boxes are filled in 30-cell chunks.
struct Box: Codable, Sendable {
    static let capacity = 30
    var mons: [MonState] = []

    init(mons: [MonState] = []) { self.mons = mons }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mons = c.lenient([Lossy<MonState>].self, forKey: .mons, default: []).compactMap(\.value)
    }
}

extension CompanionState {
    static let maxPartySize = 6

    private static func newEggSlotID() -> String { "egg-\(UUID().uuidString)" }

    private var representativeIndex: Int? {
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
            party[index] = PartySlot(id: id, mon: newValue)
            representativeID = id
        }
    }

    var boxMons: [MonState] { boxes.flatMap(\.mons) }
    /// Every individual the player owns (party + boxes).
    var ownedMons: [MonState] { party.compactMap(\.mon) + boxMons }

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

    /// Restore the party invariants: at least one slot, and `representativeID` names a party slot.
    mutating func normalizeParty() {
        if party.isEmpty { party = [PartySlot(id: Self.newEggSlotID(), mon: nil)] }
        if boxes.isEmpty { boxes = [Box()] }
        if !party.contains(where: { $0.id == representativeID }) { representativeID = party[0].id }
    }

    /// v1 -> v2 (D13). `active` becomes party slot 1 (or an egg), graduated records become boxed
    /// individuals, released records stay as registrations only, the species-level pin is dropped.
    mutating func adoptLegacy(active: MonState?, records: [DexEntry]) {
        if let active {
            let id = active.profile?.instanceID ?? Self.newEggSlotID()
            party = [PartySlot(id: id, mon: active)]
        } else {
            party = [PartySlot(id: Self.newEggSlotID(), mon: nil)]
        }
        representativeID = party[0].id
        representativeSpeciesID = nil
        representativeForm = nil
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
    /// A graduation record revived as a boxed individual: final form, growth at the limit.
    init(graduated e: DexEntry) {
        let chain = e.chainOrder.isEmpty ? [e.finalID] : e.chainOrder
        var profile = e.profile ?? PokemonProfile.generate(
            seed: PokemonProfileMigration.seed("dex:\(e.id):\(e.finalID)"), instanceID: e.id)
        profile.advanceGrowth(to: PokemonBalance.graduationTotal(e.rarity), rarity: e.rarity)
        self.init(baseID: e.baseID, pathIDs: chain, plannedPathIDs: chain, stageIndex: chain.count - 1,
                  usedAtStage: 0, rarity: e.rarity, totalForms: min(12, chain.count),
                  isShiny: e.isShiny, nature: e.nature, profile: profile, form: e.form, prayers: e.prayers)
        usedAtStage = phaseThreshold
        caughtAt = e.caughtAt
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
        namesVersion = mon.namesVersion
    }
}
