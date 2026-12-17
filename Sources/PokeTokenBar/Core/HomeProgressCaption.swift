import Foundation

/// The line under the home progress bar. Individuals never graduate: they grow by level toward Lv.100.
enum HomeProgressCaption: Equatable {
    case toNextEvolution(level: Int, tokens: Int), toMaxLevel(Int), fullyGrown, egg

    @MainActor
    static func make(store: CompanionStore) -> HomeProgressCaption {
        guard !store.isEgg, let mon = store.state.active else { return .egg }
        if store.level(of: mon) >= PokemonBalance.maxLevel { return .fullyGrown }
        if let level = store.nextLevelEvolutionLevel(of: mon) {
            return .toNextEvolution(level: level, tokens: store.tokens(toLevel: level, of: mon))
        }
        return .toMaxLevel(store.tokens(toLevel: PokemonBalance.maxLevel, of: mon))
    }

    func text(_ l: L) -> String? {
        switch self {
        case .toNextEvolution(let level, let n): l.toLevelEvolution(level, TokenFormatter.compact(n))
        case .toMaxLevel(let n): l.toMaxLevel(TokenFormatter.compact(n))
        case .fullyGrown: l.fullyGrown
        case .egg: nil
        }
    }
}
