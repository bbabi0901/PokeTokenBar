import Foundation

/// The line under the home progress bar. Final forms never "graduate": they grow toward a limit.
enum HomeProgressCaption: Equatable {
    case toNextEvolution(Int), toGrowthLimit(Int), fullyGrown, egg

    @MainActor
    static func make(store: CompanionStore) -> HomeProgressCaption {
        if store.isEgg { return .egg }
        if !store.isFinalStage { return .toNextEvolution(store.tokensToNext) }
        return store.tokensToNext > 0 ? .toGrowthLimit(store.tokensToNext) : .fullyGrown
    }

    func text(_ l: L) -> String? {
        switch self {
        case .toNextEvolution(let n): l.toNextEvolution(TokenFormatter.compact(n))
        case .toGrowthLimit(let n): l.toGrowthLimit(TokenFormatter.compact(n))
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
