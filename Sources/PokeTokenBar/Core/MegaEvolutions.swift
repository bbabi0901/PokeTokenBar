import Foundation

// Mega Evolution (#86, D6 / D7 / D22 / D36 / D47). The catalog data lives in `MegaEvolutionTable.swift`.

/// A mega stone: `itemName` is the PokeAPI item name = the inventory key = the sprite name.
struct MegaStone: Hashable, Sendable {
    let itemName: String
    init(_ itemName: String) { self.itemName = itemName }

    /// 1.25B at shop difficulty 1.0 (D56); the shop multiplies by the difficulty.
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

    /// "Mega Charizard X" in the app language; the identifier ("Mega X") until the names load.
    @MainActor
    static func label(_ entry: MegaEntry, language: AppLanguage, names: PokemonNameDisplayStore = .shared) -> String {
        names.names[nameResource(entry)].flatMap(language.resolveName)
            ?? PokemonNameLocalization.identifier(entry.value)
    }
}

extension CompanionState {
    func ownsMegaStone(_ stone: MegaStone) -> Bool { (inventory[stone.itemName] ?? 0) > 0 }

    /// What the individual can turn into now: stone owned (none needed for Rayquaza), the entry fits, not mega at the moment.
    func megaOptions(forIndividual id: String) -> [MegaEntry] {
        guard let mon = individual(id: id), !mon.hasSpecialLook else { return [] }
        return MegaEvolutions.entries(speciesID: mon.currentID).filter { entry in
            mon.fits(entry) && (entry.stone.map(ownsMegaStone) ?? true)
        }
    }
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
