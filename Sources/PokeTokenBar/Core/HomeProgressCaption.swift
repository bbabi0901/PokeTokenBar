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

/// Notes under the bag's Rare Candy stepper.
enum CandyPreview {
    static func notes(for plan: CompanionStore.RareCandyUsePlan, l: L) -> [String] {
        var notes: [String] = []
        if plan.graduates { notes.append(l.candyReachesLimit) }
        if plan.discardedXP > 0 {
            notes.append(l.candyDiscardedXP(TokenFormatter.compact(plan.discardedXP)))
        } else if plan.evolves && !plan.graduates {
            notes.append(l.candyCarryoverXP(TokenFormatter.compact(plan.carryoverXP)))
        }
        return notes
    }
}
