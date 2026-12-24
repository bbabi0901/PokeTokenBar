import Foundation

extension CompanionStore {
    /// One tick of Pokérus (#115): accumulate today's tokens flag and judge the days that ended. Only the party is touched.
    func advancePokerus(todayDate: String, tokensUsedNow: Bool) {
        var random = pokerusRandom
        let accumulating = state.pokerusDate.map { PokerusAccumulation(day: $0, tokensUsed: state.pokerusTokensUsed) }
        let result = Pokerus.advance(party: state.party, representativeIndex: state.representativeIndex, accumulating: accumulating,
                                     today: todayDate, tokensUsedNow: tokensUsedNow, random: &random)
        pokerusRandom = random
        mutateState {
            $0.party = result.party
            $0.pokerusDate = result.accumulating.day
            $0.pokerusTokensUsed = result.accumulating.tokensUsed
        }
        if !result.events.isEmpty { onPokerusEvents?(result.events) }
    }
}
