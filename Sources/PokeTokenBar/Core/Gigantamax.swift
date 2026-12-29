import Foundation

// Gigantamax (#88, D7 / D22 / D48). The catalog data lives in `GigantamaxTable.swift`.

/// One Gigantamax variety. `value` is the species-relative PokeAPI suffix, saved as `MonState.gmax`.
struct GigantamaxEntry: Equatable, Sendable {
    let speciesID: Int
    let value: String
    let pokemonID: Int
    let formID: Int
    /// The look the individual must have where one species has a Gigantamax per look (Toxtricity, Urshifu); else nil.
    let baseForm: PokemonForm?
}

enum Gigantamax {
    /// PokeAPI has no Max Soup item: the key, price, icon and the 8 names are written by hand (D48).
    static let soupItemName = "max-soup"
    static let soupBasePrice = 1_250_000_000   // D56
    static let soupSpriteName = "max-mushrooms"

    static func soupName(_ language: AppLanguage) -> String {
        L(language).t("다이스프", "Max Soup", "ダイスープ", "Maxisopa", "Maxi Soupe", "Maxissopa", "Dyna-Suppe", "Макс-суп")
    }

    static func entries(speciesID: Int) -> [GigantamaxEntry] { catalog.filter { $0.speciesID == speciesID } }
    static func entry(pokemonID: Int) -> GigantamaxEntry? { catalog.first { $0.pokemonID == pokemonID } }
    static func entry(speciesID: Int, value: String) -> GigantamaxEntry? {
        catalog.first { $0.speciesID == speciesID && $0.value == value }
    }

    /// `pokemon-form` of the variety: `names` first, `form_names` for the languages `names` lacks.
    static func nameResource(_ entry: GigantamaxEntry) -> PokemonNameResource {
        PokemonNameResource(kind: .gmaxForm, name: String(entry.formID))
    }

    /// "Gigantamax Charizard" in the app language. PokéAPI has no ko / es name and only a
    /// bare form name in ja, so those compose the word and `speciesName` ("거다이맥스 리자몽", "キョダイマックスリザードン", "Charizard Gigamax"). Without a species name: English,
    /// or the identifier and the number ("Gmax #6", so two species stay apart) until the names load.
    @MainActor
    static func label(_ entry: GigantamaxEntry, language: AppLanguage, speciesName: String? = nil,
                      names: PokemonNameDisplayStore = .shared) -> String {
        let loaded = names.names[nameResource(entry)]
        let word = L(language).partyGigantamax
        let identifier = PokemonNameLocalization.identifier(entry.value)
        return SpecialFormName.resolve(loaded, language: language, speciesName: speciesName,
                                       ownIsBareForm: language == .ja, compose: { species in
            switch language {
            case .ko: "\(word) \(species)"
            case .ja: "\(word)\(species)"
            case .es: "\(species) \(word)"
            default: loaded == nil ? "\(identifier) \(species)" : nil
            }
        }, unloaded: "\(identifier) #\(entry.speciesID)")
    }
}

extension MonState {
    /// Whether this individual's species and look fit the entry (a regional form never takes the plain entry, D48).
    func fits(_ entry: GigantamaxEntry) -> Bool {
        guard entry.speciesID == currentID else { return false }
        if let look = entry.baseForm { return PokemonForm.resolved(speciesID: currentID, form: form) == look }
        return PokemonForm.isDefault(form, speciesID: currentID)
    }

    /// The Gigantamax this individual's species and look have; nil when none.
    var gigantamaxFit: GigantamaxEntry? { Gigantamax.entries(speciesID: currentID).first(where: fits) }

    /// What `gmax` names for this individual; nil for unknown or foreign values.
    var gmaxEntry: GigantamaxEntry? {
        guard let gmax, let entry = Gigantamax.entry(speciesID: currentID, value: gmax), fits(entry) else { return nil }
        return entry
    }

    /// What the sprite loaders take as `form` while gmax (see `PokemonForm.gmaxLook`); nil when not gmax.
    var gmaxLook: PokemonForm? { gmaxEntry.map { PokemonForm.gmaxLook($0.value) } }

    /// The mega or gmax look of the sprite loaders' `form` slot; nil in the usual look.
    var specialLook: PokemonForm? { megaLook ?? gmaxLook }
    /// Mega and Gigantamax individuals do not evolve (D47, D48).
    var hasSpecialLook: Bool { megaEntry != nil || gmaxEntry != nil }
}

extension PokemonForm {
    private static let gmaxPrefix = "gmax:"

    /// Travels through the sprite loaders in the `form` slot like `megaLook`; never saved, never part of `catalog`.
    static func gmaxLook(_ value: String) -> PokemonForm { PokemonForm(gmaxPrefix + value) }

    var gmaxValue: String? { rawValue.hasPrefix(Self.gmaxPrefix) ? String(rawValue.dropFirst(Self.gmaxPrefix.count)) : nil }

    static func gmaxEntry(speciesID: Int, form: PokemonForm?) -> GigantamaxEntry? {
        form?.gmaxValue.flatMap { Gigantamax.entry(speciesID: speciesID, value: $0) }
    }
}

extension CompanionState {
    var maxSoupCount: Int { inventory[Gigantamax.soupItemName] ?? 0 }

    /// What the individual can turn into now: fed a Max Soup, not gmax, and an entry that fits its look.
    func gigantamaxOption(forIndividual id: String) -> GigantamaxEntry? {
        guard let mon = individual(id: id), mon.gmaxFed, mon.gmaxEntry == nil else { return nil }
        return mon.gigantamaxFit
    }
}
