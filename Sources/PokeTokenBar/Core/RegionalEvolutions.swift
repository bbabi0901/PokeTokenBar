import Foundation

// Regional evolutions (#84, D14 / D18 / D24 / D41 / D46): the rows only a regional individual (or one with a hidden origin region)
// takes, and the rule that picks which rows one individual evolves by. The rows themselves are in `RegionalEvolutionTable.swift`.

enum RegionalEvolutionRule: Equatable, Sendable {
    /// A plain level evolution (the shape of `SpeciesGrowth.levelEvolutions`).
    case level(Int)
    /// A use item from the bag.
    case item(EvolutionItem)
    /// A held level-up item, with the time of day its row needs.
    case heldLevelUp(EvolutionItem, EvolutionTimeOfDay?)
    /// Every other condition; `HiddenEvolution.to` equals the row's `to`.
    case hidden(HiddenEvolution)
}

struct RegionalEvolution: Equatable, Sendable {
    var to: Int
    var rule: RegionalEvolutionRule
    /// The individual's form AT `from` (a regional form, or Basculin's white-striped). Nil: any.
    var requiredForm: PokemonForm? = nil
    /// The regional form the evolved species shows. Nil: the form resolves like it does for any other evolution.
    var evolvedForm: PokemonForm? = nil
    /// The hidden origin region the individual must carry (Pikachu, Exeggcute: alola).
    var region: PokemonForm? = nil
}

enum RegionalEvolutions {
    static func edges(from number: Int) -> [RegionalEvolution] { table[number] ?? [] }
    static func tradeTargets(from number: Int, form: PokemonForm) -> [Int] {
        (tradeTable[number] ?? []).filter { $0.form == form }.map(\.to)
    }

    static let whiteStriped = PokemonForm("white-striped")
    static let basculegionSpecies = 902
}

/// Everything one individual can evolve by at its current species: the plain rows or the regional ones, never both.
struct EvolutionRules: Sendable {
    var levels: [LevelEvolution] = []
    var items: [ItemEvolution] = []
    var hidden: [HiddenEvolution] = []
    var trades: [Int] = []

    /// Species this individual can become from here, by any kind of row.
    var targets: Set<Int> {
        Set(levels.map(\.to) + items.map(\.to) + hidden.map(\.to) + trades)
    }
}

extension RegionalEvolutions {
    /// The regional form an individual shows at `speciesID` (white-striped Basculin counts), nil for a plain one.
    static func regionalForm(speciesID: Int, form: PokemonForm?) -> PokemonForm? {
        PokemonForm.resolved(speciesID: speciesID, form: form).flatMap { $0.isRegional ? $0 : nil }
    }

    /// The rows the individual evolves by at `speciesID`.
    /// - A regional individual uses ONLY the rows whose `requiredForm` is its form: no plain row, no plain trade row.
    /// - Any other individual uses the plain rows, never a row with a `requiredForm`. A row with a `region` applies when the
    ///   individual's (hidden origin) form is that region and takes the place of the plain row to the same species.
    static func rules(speciesID: Int, form: PokemonForm?) -> EvolutionRules {
        let regional = regionalForm(speciesID: speciesID, form: form)
        let applicable = edges(from: speciesID).filter { row in
            if let regional { return row.requiredForm == regional }
            guard let region = row.region, row.requiredForm == nil else { return false }
            return form == region
        }
        var rules: EvolutionRules
        if let regional {
            rules = EvolutionRules(trades: tradeTargets(from: speciesID, form: regional))
        } else {
            let replaced = Set(applicable.map(\.to))
            rules = EvolutionRules(
                levels: SpeciesGrowth.levelEvolutions(from: speciesID).filter { !replaced.contains($0.to) },
                items: ItemEvolutions.edges(from: speciesID).filter { !replaced.contains($0.to) },
                hidden: HiddenEvolutions.edges(from: speciesID).filter { !replaced.contains($0.to) },
                trades: HiddenEvolutions.tradeTargets(from: speciesID).filter { !replaced.contains($0) })
        }
        for row in applicable {
            switch row.rule {
            case .level(let n): rules.levels.append(LevelEvolution(to: row.to, minLevel: n))
            case .item(let item): rules.items.append(ItemEvolution(to: row.to, item: item))
            case .heldLevelUp(let item, let time): rules.items.append(ItemEvolution(to: row.to, item: item, timeOfDay: time))
            case .hidden(let hidden): rules.hidden.append(hidden)
            }
        }
        return rules
    }

    static func rules(for mon: MonState) -> EvolutionRules { rules(speciesID: mon.currentID, form: mon.form) }

    /// The children an individual of `form` can take from `speciesID`, in the order given. A plain individual never gets a
    /// regional-only target (Perrserker, Sirfetch'd, ...). A regional one only the targets its rows reach; when its rows
    /// reach none of the children (a gap in the data) all of them stay, so its plan is not wrecked.
    static func takeable(_ children: [Int], from speciesID: Int, form: PokemonForm?) -> [Int] {
        let reachable = rules(speciesID: speciesID, form: form).targets
        if regionalForm(speciesID: speciesID, form: form) != nil {
            let reached = children.filter(reachable.contains)
            return reached.isEmpty ? children : reached
        }
        let regionalOnly = Set(edges(from: speciesID).filter { $0.requiredForm != nil }.map(\.to))
        return children.filter { !regionalOnly.contains($0) || reachable.contains($0) }
    }
}

extension MonState {
    /// A white-striped Basculin becomes Basculegion of its gender; every other form carries on (and resolves per species).
    mutating func adoptFormOfEvolution(to speciesID: Int) {
        mega = nil   // safety net: no evolution happens while mega or gmax (D47, D48), and neither outlives its species
        gmax = nil
        guard form == RegionalEvolutions.whiteStriped, speciesID == RegionalEvolutions.basculegionSpecies else { return }
        form = PokemonForm(profile?.gender == .female ? "female" : "male")
    }
}
