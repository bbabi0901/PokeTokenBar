import Foundation

// Mega Evolution (#86, D6 / D7 / D22 / D36 / D47). The catalog data lives in `MegaEvolutionTable.swift`.

/// A mega stone: `itemName` is the PokeAPI item name = the inventory key = the sprite name.
struct MegaStone: Hashable, Sendable {
    let itemName: String
    init(_ itemName: String) { self.itemName = itemName }

    /// 1.25B (D56).
    var basePrice: Int { 1_250_000_000 }
    var spriteName: String { itemName }

    /// PokeAPI names; Portuguese and Russian are not in PokeAPI and fall back to English.
    func displayName(_ language: AppLanguage) -> String {
        let byLanguage = MegaEvolutions.stoneNames[itemName] ?? [:]
        return byLanguage[language.rawValue] ?? byLanguage["en"] ?? itemName
    }
}

/// One mega / primal variety. `value` is the species-relative PokeAPI suffix, saved as `MonState.mega`.
struct MegaEntry: Equatable, Sendable {
    let speciesID: Int
    let value: String
    let pokemonID: Int
    let formID: Int
    /// Nil only where PokeAPI has no item (Mega Rayquaza: Dragon Ascent), which needs no stone.
    let stone: MegaStone?
    /// The look the individual must have (Tatsugiri curly / droopy / stretchy, Magearna original).
    let baseForm: PokemonForm?
    /// Meowstic's male / female mega.
    let gender: PokemonGender?

    /// Primal Reversion (Kyogre / Groudon) is worded differently from a Mega Evolution.
    var isPrimal: Bool { [10077, 10078].contains(pokemonID) }
}

enum MegaEvolutions {
    /// Distinct stones of the catalog, in catalog order.
    static let stones: [MegaStone] = {
        var seen = Set<MegaStone>()
        return catalog.compactMap(\.stone).filter { seen.insert($0).inserted }
    }()

    static func entries(speciesID: Int) -> [MegaEntry] { catalog.filter { $0.speciesID == speciesID } }
    static func entry(pokemonID: Int) -> MegaEntry? { catalog.first { $0.pokemonID == pokemonID } }
    static func entry(speciesID: Int, value: String) -> MegaEntry? {
        catalog.first { $0.speciesID == speciesID && $0.value == value }
    }

    /// Entries a stone unlocks (one stone can serve several looks).
    static func entries(stone: MegaStone) -> [MegaEntry] { catalog.filter { $0.stone == stone } }

    /// Button title for one option: "Mega Evolve", and "Mega Evolve X" where one species has an X / Y / Z pair.
    static func buttonTitle(pokemonID: Int, language: AppLanguage) -> String {
        let l = L(language)
        if entry(pokemonID: pokemonID)?.isPrimal == true { return l.partyPrimalReversion }
        let title = l.partyMegaEvolve
        guard let entry = entry(pokemonID: pokemonID), entries(speciesID: entry.speciesID).count > 1,
              let letter = entry.value.split(separator: "-").last, letter.count == 1 else { return title }
        return "\(title) \(letter.uppercased())"
    }

    static func groupTitle(_ language: AppLanguage) -> String { L(language).megaStonesGroup }
    static func ownedText(_ language: AppLanguage) -> String { L(language).ownedAlready }

    /// `pokemon-form` of the mega: `names` first, `form_names` for the languages `names` lacks.
    static func nameResource(_ entry: MegaEntry) -> PokemonNameResource {
        PokemonNameResource(kind: .megaForm, name: String(entry.formID))
    }

    /// "Mega Charizard X" in the app language, composed from `speciesName` where PokéAPI has none ("메가라이츄X",
    /// "원시가이오가"); English without a species name, the identifier ("Mega X") until the names load.
    @MainActor
    static func label(_ entry: MegaEntry, language: AppLanguage, speciesName: String? = nil,
                      names: PokemonNameDisplayStore = .shared) -> String {
        // Only a one-letter last part is part of the name (mega-x, mega-z); words like "original" or "curly" are not.
        let last = entry.value.split(separator: "-").last ?? ""
        let letter = last.count == 1 ? last.uppercased() : ""
        // PokéAPI's ko / ja / es primal names are the bare form ("원시회귀의 모습").
        return SpecialFormName.resolve(names.names[nameResource(entry)], language: language, speciesName: speciesName,
                                       ownIsBareForm: entry.isPrimal && [.ko, .ja, .es].contains(language), compose: { species in
            switch (entry.isPrimal, language) {
            case (true, .ko): "원시\(species)"
            case (true, .ja): "ゲンシ\(species)"
            case (true, .es): "\(species) Primigenio"
            case (false, .ko): "메가\(species)\(letter)"
            case (false, .es), (false, .de): "Mega-\(species)" + (letter.isEmpty ? "" : " \(letter)")
            default: nil
            }
        }, unloaded: PokemonNameLocalization.identifier(entry.value))
    }
}

extension CompanionState {
    /// A stone counts as owned in the bag and in an individual's hands (D66).
    func ownsMegaStone(_ stone: MegaStone) -> Bool {
        (inventory[stone.itemName] ?? 0) > 0 || ownedMons.contains { $0.megaStone == stone.itemName }
    }

    /// What the individual can turn into now: it holds the stone (none needed for Rayquaza), the entry fits, not mega at the moment.
    func megaOptions(forIndividual id: String) -> [MegaEntry] {
        guard let mon = individual(id: id), mon.megaEntry == nil else { return [] }
        return MegaEvolutions.entries(speciesID: mon.currentID).filter { entry in
            mon.fits(entry) && (entry.stone.map { mon.megaStone == $0.itemName } ?? true)
        }
    }

    /// Empties the individual's hands into the bag. Its Mega goes off with the stone (Mega Rayquaza has none).
    mutating func returnHeld(from mon: inout MonState) {
        if let item = mon.heldItem { inventory[item.rawValue, default: 0] += 1 }
        if let stone = mon.megaStone {
            inventory[stone, default: 0] += 1
            if mon.megaEntry?.stone != nil { mon.mega = nil }
        }
        mon.heldItem = nil
        mon.megaStone = nil
    }

    /// Something for `returnUnfitStones` to do: a stone that does not fit, or a stone beside an evolution item.
    var hasUnfitStone: Bool { ownedMons.contains { $0.holdsUnfitStone || ($0.megaStone != nil && $0.heldItem != nil) } }

    /// A stone that does not fit its holder (an evolution, a hand-edited save) is not held: a known one goes back to the
    /// bag, an unknown one is dropped. A holder of a fitting stone holds nothing else.
    mutating func returnUnfitStones() {
        var returned: [String] = []
        updateEveryMon { mon in
            guard let name = mon.megaStone else { return }
            if mon.holdsUnfitStone {
                if MegaEvolutions.stones.contains(MegaStone(name)) { returned.append(name) }
                mon.megaStone = nil
                if mon.megaEntry?.stone != nil { mon.mega = nil }
            } else if let item = mon.heldItem {
                returned.append(item.rawValue)
                mon.heldItem = nil
            }
        }
        for key in returned { inventory[key, default: 0] += 1 }
    }

    /// D66 conversion of Mega individuals saved without a held stone: each takes its stone out of the bag, the lead first,
    /// then party order, then box order. One that finds none, or is promised in an interrupted trade, returns to its usual look. A second run changes nothing:
    /// every mega individual holds its stone by then.
    mutating func holdStonesOfMegas() {
        returnUnfitStones()
        var bag = inventory
        let promised = pendingTrade?.givenID
        func claim(_ mon: inout MonState) {
            guard let stone = mon.megaEntry?.stone?.itemName, mon.megaStone != stone else { return }
            guard promised == nil || mon.profile?.instanceID != promised,
                  mon.megaStone == nil, let count = bag[stone], count > 0 else { mon.mega = nil; return }
            bag[stone] = count - 1
            if let item = mon.heldItem { bag[item.rawValue, default: 0] += 1 }
            mon.heldItem = nil
            mon.megaStone = stone
        }
        if let i = party.firstIndex(where: { $0.id == representativeID && $0.mon != nil }) { claim(&party[i].mon!) }
        updateEveryMon(claim)
        inventory = bag
    }
}

extension MonState {
    /// What it holds, as a shop / bag entry (the icon on its sprite, the trade screens).
    var heldEntry: ShopEntry? {
        megaStone.map { .megaStone(MegaStone($0)) } ?? heldItem.map { .evolutionItem($0) }
    }

    /// Some mega of this stone is this individual's.
    func canHold(_ stone: MegaStone) -> Bool {
        MegaEvolutions.entries(stone: stone).contains { $0.speciesID == currentID && fits($0) }
    }

    var holdsUnfitStone: Bool { megaStone.map { !canHold(MegaStone($0)) } ?? false }
}

extension MonState {
    /// Whether this individual's look and gender fit the entry (callers pass an entry of its own species).
    func fits(_ entry: MegaEntry) -> Bool {
        if let gender = entry.gender, profile?.gender != gender { return false }
        if let look = entry.baseForm { return form == look }
        // A plain entry belongs to the species' default look only (a regional form never megas, D47) ...
        guard PokemonForm.isDefault(form, speciesID: entry.speciesID) else { return false }
        // ... and not to the looks that have an entry of their own (plain Magearna).
        return !MegaEvolutions.entries(speciesID: entry.speciesID).contains { $0.baseForm != nil && $0.baseForm == form }
    }

    /// What `mega` names for this individual's species / look / gender; nil for unknown or foreign values.
    var megaEntry: MegaEntry? {
        guard let mega, let entry = MegaEvolutions.entry(speciesID: currentID, value: mega), fits(entry) else { return nil }
        return entry
    }

    /// What the sprite loaders take as `form` while mega (see `PokemonForm.megaLook`); nil when not mega.
    var megaLook: PokemonForm? { megaEntry.map { PokemonForm.megaLook($0.value) } }
}

extension PokemonForm {
    private static let megaPrefix = "mega:"

    /// A mega look travels through the sprite loaders in the `form` slot (`mega:mega-x`) so no loader needs a second
    /// parameter. It is never saved and never part of `catalog`; `resolved` lets a valid one through.
    static func megaLook(_ value: String) -> PokemonForm { PokemonForm(megaPrefix + value) }

    var megaValue: String? { rawValue.hasPrefix(Self.megaPrefix) ? String(rawValue.dropFirst(Self.megaPrefix.count)) : nil }

    static func megaEntry(speciesID: Int, form: PokemonForm?) -> MegaEntry? {
        form?.megaValue.flatMap { MegaEvolutions.entry(speciesID: speciesID, value: $0) }
    }
}
