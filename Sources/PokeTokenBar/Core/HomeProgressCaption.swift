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

/// Notes under the bag's Rare Candy stepper. Only the discarded-XP note is a warning (an irreversible loss).
enum CandyPreview {
    struct Line: Equatable {
        let text: String
        let isWarning: Bool
    }

    static func lines(for plan: CompanionStore.RareCandyUsePlan, l: L) -> [Line] {
        var lines: [Line] = []
        if plan.graduates { lines.append(Line(text: l.candyReachesLimit, isWarning: false)) }
        if plan.discardedXP > 0 {
            lines.append(Line(text: l.candyDiscardedXP(TokenFormatter.compact(plan.discardedXP)), isWarning: true))
        } else if plan.evolves && !plan.graduates {
            lines.append(Line(text: l.candyCarryoverXP(TokenFormatter.compact(plan.carryoverXP)), isWarning: false))
        }
        return lines
    }

    static func notes(for plan: CompanionStore.RareCandyUsePlan, l: L) -> [String] {
        lines(for: plan, l: l).map(\.text)
    }
}
