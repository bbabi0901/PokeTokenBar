import Foundation

/// A Mega or Gigantamax slot of the Pokédex form picker (#86, #88): both are a look of one species with a
/// variety id of their own, a localized name and their own details.
enum SpecialEntry: Equatable {
    case mega(MegaEntry)
    case gmax(GigantamaxEntry)

    var pokemonID: Int {
        switch self {
        case .mega(let e): e.pokemonID
        case .gmax(let e): e.pokemonID
        }
    }

    var look: PokemonForm {
        switch self {
        case .mega(let e): PokemonForm.megaLook(e.value)
        case .gmax(let e): PokemonForm.gmaxLook(e.value)
        }
    }

    var nameResource: PokemonNameResource {
        switch self {
        case .mega(let e): MegaEvolutions.nameResource(e)
        case .gmax(let e): Gigantamax.nameResource(e)
        }
    }

    @MainActor
    func label(language: AppLanguage, speciesName: String) -> String {
        switch self {
        case .mega(let e): MegaEvolutions.label(e, language: language, speciesName: speciesName)
        case .gmax(let e): Gigantamax.label(e, language: language, speciesName: speciesName)
        }
    }

    /// Seen slots of the species: megas first, then gmax.
    @MainActor
    static func seen(speciesID: Int, in state: CompanionState) -> [SpecialEntry] {
        MegaEvolutions.entries(speciesID: speciesID).filter { state.megaSeen.contains($0.pokemonID) }.map(SpecialEntry.mega)
            + Gigantamax.entries(speciesID: speciesID).filter { state.gmaxSeen.contains($0.pokemonID) }.map(SpecialEntry.gmax)
    }
}

/// The one naming rule of Mega, Primal and Gigantamax (#152). PokéAPI lacks ko / es / de names for newer forms, so the
/// app composes them: the name in the app language, else `compose` with the species name, else English, else `unloaded`.
enum SpecialFormName {
    /// `ownIsBareForm`: what is loaded in the app language is only a form name, not the Pokémon's name, so drop it.
    static func resolve(_ loaded: [String: String]?, language: AppLanguage, speciesName: String?, ownIsBareForm: Bool,
                        compose: (String) -> String?, unloaded: String) -> String {
        var loaded = loaded
        if ownIsBareForm {
            for code in language.apiCodes { loaded?[PokemonNameLocalization.languageCode(code)] = nil }
        }
        if let loaded, let own = language.apiCodes.lazy.compactMap({ loaded[PokemonNameLocalization.languageCode($0)] }).first {
            return own
        }
        // "#26" is a caller's placeholder for a species name it does not have yet.
        let species = speciesName.flatMap { $0.hasPrefix("#") ? nil : $0 }
        return species.flatMap(compose) ?? loaded.flatMap(language.resolveName) ?? unloaded
    }
}

extension CompanionStore {
    func details(of entry: SpecialEntry) -> PokemonDetails? {
        switch entry {
        case .mega(let e): megaDetails(e)
        case .gmax(let e): gigantamaxDetails(e)
        }
    }

    func loadDetails(of entry: SpecialEntry) async {
        switch entry {
        case .mega(let e): await loadMegaDetails(e)
        case .gmax(let e): await loadGigantamaxDetails(e)
        }
    }
}
