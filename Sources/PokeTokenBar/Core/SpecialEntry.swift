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
        case .mega(let e): MegaEvolutions.label(e, language: language)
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
