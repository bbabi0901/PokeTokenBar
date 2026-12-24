/// Which Pokérus mark a cell, a row or a card shows (#117, D58). nil = none: no status, or an egg.
enum PokerusMark: Equatable, Sendable {
    case infected, cured

    static func of(_ status: PokerusStatus?, isEgg: Bool = false) -> PokerusMark? {
        guard !isEgg, let status else { return nil }
        switch status {
        case .infected: return .infected
        case .cured: return .cured
        }
    }
}
