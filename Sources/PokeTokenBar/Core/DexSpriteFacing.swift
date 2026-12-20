import Foundation

/// Which side of a Pokémon the Pokédex detail draws (#79). Always starts at the front.
enum DexSpriteFacing: Equatable {
    case front, back

    static let initial: DexSpriteFacing = .front

    var toggled: DexSpriteFacing { self == .front ? .back : .front }
    var isBack: Bool { self == .back }

    func cacheKey(speciesID: Int, animated: Bool, shiny: Bool, form: PokemonForm?) -> String {
        SpriteStore.cacheKey(speciesID: speciesID, animated: animated, shiny: shiny, form: form, back: isBack)
    }

    /// `.back` only when it was asked for and the sprite exists; otherwise the front stands in.
    static func resolved(requested: DexSpriteFacing, backAvailable: Bool) -> DexSpriteFacing {
        requested == .back && backAvailable ? .back : .front
    }
}
