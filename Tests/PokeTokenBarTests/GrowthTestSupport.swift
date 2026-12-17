import XCTest
@testable import PokeTokenBar

/// Shared helpers for the unit tests of level growth (#59). Not a scenario file: the scenarios spell their numbers out.
@MainActor
extension CompanionStore {
    /// Tokens still needed for the representative's next level-up evolution, or for Lv.100 when it has none left.
    var tokensToNextStage: Int {
        guard let mon = state.active else { return 0 }
        return tokens(toLevel: nextLevelEvolutionLevel(of: mon) ?? PokemonBalance.maxLevel, of: mon)
    }

    /// Tokens still needed for Lv.100.
    var tokensToMaxLevel: Int {
        state.active.map { tokens(toLevel: PokemonBalance.maxLevel, of: $0) } ?? 0
    }

    var activeLevel: Int? { state.active?.profile?.level }
}
