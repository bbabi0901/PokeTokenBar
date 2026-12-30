// Hidden-condition evolutions of Pokédex #1-1025 and the trade evolutions (the data of issue #68). Data only, no logic.
//
// Source: PokéAPI, fetched 2026-12-18. Regenerate by re-running this procedure:
// evolution-chain/{id} for every chain (540); walk each node's evolves_to[] and keep, per evolution_details[] entry, an edge
// (from -> to, both in 1...1025) by trigger:
//   - trigger == level-up, no held_item, none of location / min_beauty / turn_upside_down / min_steps / needs_overworld_rain /
//     needs_multiplayer / min_damage_taken / trade_species / allowed_natures, time_of_day not dusk:
//       min_happiness            -> friendship (time_of_day kept: Espeon day, Umbreon night, Budew, Riolu, Chingling, Snom)
//       known_move_type fairy    -> friendship + a Fairy type in the party (Sylveon, D24; the min_affection twin collapses into it)
//       known_move               -> minLevel = the level-up level of that move in the species' learnset (pokemon/{id}), taken from the
//                                   latest main-series version group that has it (Legends titles left out), at least 2 (a move known from
//                                   Lv.1 evolves on the first level-up). Girafarig (twin-beam) and Dunsparce (hyper-drill) are fixed at
//                                   Lv.32 (D24). Dipplin -> Hydrapple (dragon-cheer) has no level-up learn level (TM only) and
//                                   is fixed at Lv.32 like them (D42).
//       party_species            -> partySpecies (Mantyke: Remoraid)
//       party_type + min_level   -> partyType (Pancham: dark)
//       relative_physical_stats  -> stats (1 attack > defense, -1 defense > attack, 0 equal; Tyrogue)
//       gender + min_level       -> gender (1 female, 2 male). Both genders at one level only pick the evolved form (Meowstic,
//                                   Oinkologne): that is a plain level evolution (SpeciesGrowth), not a row here.
//       time_of_day + min_level  -> timeOfDay (day / night; Rockruff keeps its day and night rows, both to #745)
//   - By hand (D67): Rockruff's rows name the look they give, plus a dusk row that only the evolution section shows.
//   - trigger == shed (Nincada -> Shedinja): minLevel 20, shed (the extra individual; the main edge is Ninjask's plain level row).
//   - trigger == trade (any held_item / trade_species): the trade table below (the detail view's "Trade" rows).
// Left out: item / held-item rows (ItemEvolutionTable), plain level rows (SpeciesGrowth), every row whose required_pokemon_form,
// evolved_pokemon_form or region is regional (-alola, -galar, -hisui, -paldea), edges into regional-only evolutions (#862-867,
// #899-904, #980) and the D24 species of
// later pieces (Duraludon), Basculin (recoil damage). The four special rows (#70, D24 / D43: Bisharp, Stantler, Primeape, Ursaring)
// are written by hand: their conditions are not in PokéAPI. So are the D67 rows (#686, #705, #808,
// #922, #946, #953, #963, #999; their real conditions cannot happen in the app). Edges of one species are ordered by evolved species number.

extension HiddenEvolutions {
    static let table: [Int: [HiddenEvolution]] = [
        42: [HiddenEvolution(to: 169, friendship: true)],
        57: [HiddenEvolution(to: 979, heavySegments: 10)],
        108: [HiddenEvolution(to: 463, minLevel: 6, move: "rollout")],
        113: [HiddenEvolution(to: 242, friendship: true)],
        114: [HiddenEvolution(to: 465, minLevel: 24, move: "ancient-power")],
        133: [HiddenEvolution(to: 196, friendship: true, timeOfDay: .day), HiddenEvolution(to: 197, friendship: true, timeOfDay: .night), HiddenEvolution(to: 700, friendship: true, partyType: .fairy)],
        172: [HiddenEvolution(to: 25, friendship: true)],
        173: [HiddenEvolution(to: 35, friendship: true)],
        174: [HiddenEvolution(to: 39, friendship: true)],
        175: [HiddenEvolution(to: 176, friendship: true)],
        190: [HiddenEvolution(to: 424, minLevel: 32, move: "double-hit")],
        193: [HiddenEvolution(to: 469, minLevel: 33, move: "ancient-power")],
        203: [HiddenEvolution(to: 981, minLevel: 32, move: "twin-beam")],
        206: [HiddenEvolution(to: 982, minLevel: 32, move: "hyper-drill")],
        217: [HiddenEvolution(to: 901, peatBlock: true)],
        221: [HiddenEvolution(to: 473, minLevel: 2, move: "ancient-power")],
        234: [HiddenEvolution(to: 899, usageSegments: 10)],
        236: [HiddenEvolution(to: 106, minLevel: 20, stats: .attackGreater), HiddenEvolution(to: 107, minLevel: 20, stats: .defenseGreater), HiddenEvolution(to: 237, minLevel: 20, stats: .equal)],
        290: [HiddenEvolution(to: 292, minLevel: 20, shed: true)],
        298: [HiddenEvolution(to: 183, friendship: true)],
        406: [HiddenEvolution(to: 315, friendship: true, timeOfDay: .day)],
        412: [HiddenEvolution(to: 413, minLevel: 20, gender: .female), HiddenEvolution(to: 414, minLevel: 20, gender: .male)],
        415: [HiddenEvolution(to: 416, minLevel: 21, gender: .female)],
        427: [HiddenEvolution(to: 428, friendship: true)],
        433: [HiddenEvolution(to: 358, friendship: true, timeOfDay: .night)],
        438: [HiddenEvolution(to: 185, minLevel: 16, move: "mimic")],
        439: [HiddenEvolution(to: 122, minLevel: 32, move: "mimic")],
        446: [HiddenEvolution(to: 143, friendship: true)],
        447: [HiddenEvolution(to: 448, friendship: true, timeOfDay: .day)],
        458: [HiddenEvolution(to: 226, partySpecies: 223)],
        527: [HiddenEvolution(to: 528, friendship: true)],
        541: [HiddenEvolution(to: 542, friendship: true)],
        625: [HiddenEvolution(to: 983, releasedCount: 3)],
        674: [HiddenEvolution(to: 675, minLevel: 32, partyType: .dark)],
        686: [HiddenEvolution(to: 687, minLevel: 30, timeOfDay: .night)],
        696: [HiddenEvolution(to: 697, minLevel: 39, timeOfDay: .day)],
        698: [HiddenEvolution(to: 699, minLevel: 39, timeOfDay: .night)],
        705: [HiddenEvolution(to: 706, minLevel: 50, partyType: .water)],
        734: [HiddenEvolution(to: 735, minLevel: 20, timeOfDay: .day)],
        744: [HiddenEvolution(to: 745, minLevel: 25, timeOfDay: .day, evolvedForm: PokemonForm("midday")),
              HiddenEvolution(to: 745, minLevel: 25, timeOfDay: .night, evolvedForm: PokemonForm("midnight")),
              HiddenEvolution(to: 745, minLevel: 25, timeOfDay: .dusk, evolvedForm: PokemonForm("dusk"))],
        753: [HiddenEvolution(to: 754, minLevel: 34, timeOfDay: .day)],
        757: [HiddenEvolution(to: 758, minLevel: 33, gender: .female)],
        762: [HiddenEvolution(to: 763, minLevel: 28, move: "stomp")],
        772: [HiddenEvolution(to: 773, friendship: true)],
        803: [HiddenEvolution(to: 804, minLevel: 2, move: "dragon-pulse")],
        808: [HiddenEvolution(to: 809, usageSegments: 10)],
        852: [HiddenEvolution(to: 853, minLevel: 35, move: "taunt")],
        872: [HiddenEvolution(to: 873, friendship: true, timeOfDay: .night)],
        922: [HiddenEvolution(to: 923, usageSegments: 3)],
        946: [HiddenEvolution(to: 947, usageSegments: 3)],
        953: [HiddenEvolution(to: 954, usageSegments: 3)],
        963: [HiddenEvolution(to: 964, minLevel: 38, partySpecies: 963)],
        971: [HiddenEvolution(to: 972, minLevel: 30, timeOfDay: .night)],
        999: [HiddenEvolution(to: 1000, leadTokens: 999_000_000)],
        1011: [HiddenEvolution(to: 1019, minLevel: 32, move: "dragon-cheer")],
    ]

    /// Trade evolutions: from -> evolved species (#1-1025). Applied on arrival by `TradeReceive.swift` (#94), which
    /// keeps the conditions (held item, partner species) of the rows it evolves; the evolution section lists every row.
    static let tradeTable: [Int: [Int]] = [
        61: [186],
        64: [65],
        67: [68],
        75: [76],
        79: [199],
        93: [94],
        95: [208],
        112: [464],
        117: [230],
        123: [212],
        125: [466],
        126: [467],
        137: [233],
        233: [474],
        349: [350],
        356: [477],
        366: [367, 368],
        525: [526],
        533: [534],
        588: [589],
        616: [617],
        682: [683],
        684: [685],
        708: [709],
        710: [711],
    ]
}
