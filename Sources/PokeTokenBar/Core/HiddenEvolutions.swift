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
    /// Tokens used while the individual was the representative (Gimmighoul, D67).
    var leadTokens: Int? = nil
    /// The look this row gives, for species whose rows differ only in that (Lycanroc, D67).
    var evolvedForm: PokemonForm? = nil

    static let friendshipNeeded = 6
    static let friendshipMax = 10

    /// Which hint hides this row.
    var category: HiddenEvolutionCategory {
        if releasedCount != nil || usageSegments != nil || heavySegments != nil || peatBlock
            || fullSegments != nil || fullWeeks != nil || partyReleases != nil
            || leadTokens != nil { return .special }
        if friendship { return .friendship }
        if move != nil { return .move }
        if partySpecies != nil || partyType != nil || shed { return .party }
        if gender != nil || stats != nil { return .genderStats }
        return .timeOfDay
    }

    /// The PokéAPI name of `move`, for the view that shows the condition to request.
    var moveNameResource: PokemonNameResource? { move.map { PokemonNameResource(kind: .move, name: $0) } }

    /// The loaded name in the app language, else `HiddenEvolutions.moveNames`, else English.
    @MainActor
    private func moveName(_ move: String, _ language: AppLanguage) -> String {
        let loaded = moveNameResource.flatMap { PokemonNameDisplayStore.shared.names[$0] }
        return language.apiCodes.lazy.compactMap { loaded?[$0] }.first
            ?? HiddenEvolutions.moveNames[move]?[language]
            ?? loaded?["en"] ?? PokemonNameLocalization.identifier(move)
    }

    /// The revealed condition, one short line.
    @MainActor
    func conditionText(_ language: AppLanguage) -> String {
        let l = L(language)
        var parts: [String] = []
        if let minLevel, move == nil { parts.append("Lv.\(minLevel)") }
        if friendship { parts.append(l.condFriendship(Self.friendshipNeeded)) }
        if let move { parts.append(l.condMove(moveName(move, language), level: minLevel ?? 0)) }
        switch timeOfDay {
        case .day: parts.append(evolvedForm == nil ? l.condDay : l.condDayBeforeDusk)   // Midday ends where Dusk starts
        case .night: parts.append(l.condNight)
        case .dusk: parts.append(l.condDusk)
        case nil: break
        }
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
        if let leadTokens { parts.append(l.condLeadTokens(TokenFormatter.compact(leadTokens))) }
        return parts.joined(separator: " · ")
    }
}

enum HiddenEvolutions {
    static func edges(from number: Int) -> [HiddenEvolution] { table[number] ?? [] }
    static func tradeTargets(from number: Int) -> [Int] { tradeTable[number] ?? [] }

    /// The move conditions' names until PokéAPI's are loaded, copied from `/move/<name>` (#155). It has no pt / ru names,
    /// and English is the identifier.
    static let moveNames: [String: [AppLanguage: String]] = [
        "ancient-power": [.ko: "원시의힘", .ja: "げんしのちから", .es: "Poder Pasado", .fr: "Pouvoir Antique", .de: "Antik-Kraft"],
        "barb-barrage": [.ko: "독침천발", .ja: "どくばりセンボン", .es: "Mil Púas Tóxicas", .fr: "Multitoxik", .de: "Giftstachelregen"],
        "double-hit": [.ko: "더블어택", .ja: "ダブルアタック", .es: "Doble Golpe", .fr: "Coup Double", .de: "Doppelschlag"],
        "dragon-cheer": [.ko: "드래곤옐", .ja: "ドラゴンエール", .es: "Bramido Dragón", .fr: "Cri Draconique", .de: "Drachenschrei"],
        "dragon-pulse": [.ko: "용의파동", .ja: "りゅうのはどう", .es: "Pulso Dragón", .fr: "Draco-Choc", .de: "Drachenpuls"],
        "hyper-drill": [.ko: "하이퍼드릴", .ja: "ハイパードリル", .es: "Hipertaladro", .fr: "Hyperceuse", .de: "Hyperbohrer"],
        "mimic": [.ko: "흉내내기", .ja: "ものまね", .es: "Mimético", .fr: "Copie", .de: "Mimikry"],
        "rollout": [.ko: "구르기", .ja: "ころがる", .es: "Rodar", .fr: "Roulade", .de: "Walzer"],
        "stomp": [.ko: "짓밟기", .ja: "ふみつけ", .es: "Pisotón", .fr: "Écrasement", .de: "Stampfer"],
        "taunt": [.ko: "도발", .ja: "ちょうはつ", .es: "Mofa", .fr: "Provoc", .de: "Verhöhner"],
        "twin-beam": [.ko: "트윈빔", .ja: "ツインビーム", .es: "Láser Doble", .fr: "Double Laser", .de: "Doppelstrahl"],
    ]
}
