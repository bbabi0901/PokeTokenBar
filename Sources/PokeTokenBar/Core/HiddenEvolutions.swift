import Foundation

/// The six groups a hidden evolution condition hides behind: the detail view shows one hint line per group (#68, D18).
enum HiddenEvolutionCategory: CaseIterable, Sendable {
    case friendship, timeOfDay, move, party, genderStats, special

    func hint(_ language: AppLanguage) -> String {
        let l = L(language)
        switch self {
        case .friendship: return l.hintFriendship
        case .timeOfDay: return l.hintTimeOfDay
        case .move: return l.hintMove
        case .party: return l.hintParty
        case .genderStats: return l.hintGenderStats
        case .special: return l.hintSpecial
        }
    }
}

/// Physical Attack against Defense of the individual (Tyrogue).
enum StatsComparison: Sendable {
    case attackGreater, defenseGreater, equal
}

/// One evolution that needs more than a level, an item or a trade. Every condition present must hold.
struct HiddenEvolution: Equatable, Sendable {
    var to: Int
    /// Level-up threshold. For a move row: the level the species learns the move (latest main-series generation).
    var minLevel: Int? = nil
    /// Friendship 6 or more.
    var friendship = false
    var timeOfDay: EvolutionTimeOfDay? = nil
    /// PokéAPI move name, e.g. "mimic".
    var move: String? = nil
    /// Another party individual of this species.
    var partySpecies: Int? = nil
    /// Another party individual with this type.
    var partyType: PokemonType? = nil
    var gender: PokemonGender? = nil
    var stats: StatsComparison? = nil
    /// The extra Shedinja edge: spawns in an empty party slot when the main Nincada edge fires.
    var shed = false
    /// Releases of the evolving species itself (save-wide) needed (Bisharp, #70).
    var releasedCount: Int? = nil
    /// Five-hour segments as the representative with tokens used (Stantler).
    var usageSegments: Int? = nil
    /// Five-hour segments as the representative with at least half of the limit used (Primeape).
    var heavySegments: Int? = nil
    /// Needs the Peat Block on a full-moon night (Ursaring); never a level-up condition.
    var peatBlock = false
    /// Five-hour segments as the representative that reached 100% of the limit (Sirfetch'd, #84).
    var fullSegments: Int? = nil
    /// Weekly limit hits as the representative (Runerigus).
    var fullWeeks: Int? = nil
    /// Other individuals released while this one is in the party (Basculegion).
    var partyReleases: Int? = nil

    static let friendshipNeeded = 6
    static let friendshipMax = 10

    /// Which hint hides this row.
    var category: HiddenEvolutionCategory {
        if releasedCount != nil || usageSegments != nil || heavySegments != nil || peatBlock
            || fullSegments != nil || fullWeeks != nil || partyReleases != nil { return .special }
        if friendship { return .friendship }
        if move != nil { return .move }
        if partySpecies != nil || partyType != nil || shed { return .party }
        if gender != nil || stats != nil { return .genderStats }
        return .timeOfDay
    }

    /// The revealed condition, one short line.
    func conditionText(_ language: AppLanguage) -> String {
        let l = L(language)
        var parts: [String] = []
        if let minLevel, move == nil { parts.append("Lv.\(minLevel)") }
        if friendship { parts.append(l.condFriendship(Self.friendshipNeeded)) }
        if let move { parts.append(l.condMove(PokemonNameLocalization.identifier(move), level: minLevel ?? 0)) }
        if let timeOfDay { parts.append(timeOfDay == .day ? l.condDay : l.condNight) }
        if let partySpecies { parts.append(l.condPartySpecies(l.speciesLabel(partySpecies))) }
        if let partyType { parts.append(l.condPartyType(SpeciesTypes.menuName(of: partyType, language: language))) }
        if let gender, gender != .genderless { parts.append(gender == .female ? l.condFemale : l.condMale) }
        if let stats { parts.append(l.condStats(stats)) }
        if shed { parts.append(l.condShed) }
        if let releasedCount { parts.append(l.condReleased(releasedCount)) }
        if let usageSegments { parts.append(l.condUsageSegments(usageSegments)) }
        if let heavySegments { parts.append(l.condHeavySegments(heavySegments)) }
        if peatBlock { parts.append(l.condPeatBlock) }
        if let fullSegments { parts.append(l.condFullSegments(fullSegments)) }
        if let fullWeeks { parts.append(l.condFullWeeks(fullWeeks)) }
        if let partyReleases { parts.append(l.condPartyReleases(partyReleases)) }
        return parts.joined(separator: " · ")
    }
}

enum HiddenEvolutions {
    static func edges(from number: Int) -> [HiddenEvolution] { table[number] ?? [] }
    static func tradeTargets(from number: Int) -> [Int] { tradeTable[number] ?? [] }
}
