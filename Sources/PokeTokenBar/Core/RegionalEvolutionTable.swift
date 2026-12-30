import Foundation

// Regional evolution rows of Pokédex #1-1025 (the data of issue #84). Data only, no logic (RegionalEvolutions.swift reads it).
//
// Source: PokéAPI, fetched 2026-12-18. Regenerate by re-running this procedure (generator: gen84/gen.py outside the repository):
// evolution-chain/{id} for every chain (540); walk each node's evolves_to[] and keep, per evolution_details[] entry whose
// required_pokemon_form, evolved_pokemon_form or region is regional (-alola, -galar, -hisui, -paldea, and Basculin's white-striped
// form), a row (from -> to, both in 1...1025) with that entry's form fields:
//   requiredForm = required_pokemon_form (the individual's form at `from`; nil when it is the species' usual form)
//   evolvedForm  = evolved_pokemon_form (the regional form the evolved species shows; Basculegion's male/female is decided by gender)
//   region       = region (the hidden origin region the individual must carry: Pikachu, Exeggcute, ... a PokéAPI row for the region)
// and a rule from the trigger and its other conditions:
//   - use-item with a use item (the 21 of #65 plus galarica-cuff / galarica-wreath) and no time of day      -> .item
//   - level-up with a held razor-fang / razor-claw / oval-stone (time of day kept)                          -> .heldLevelUp
//   - level-up with min_level and nothing else                                                              -> .level
//   - level-up with min_happiness (160) / min_level + time_of_day / known_move                              -> .hidden (friendship,
//       night, move: the level of the move is the latest main-series level-up learn level, Barb Barrage Lv.28, Mimic Lv.32 as plain)
//   - trade (Graveler-Alola -> Golem-Alola)                                                                 -> tradeTable
// Left out: use-move / strong-style-move twins of Barb Barrage, the use-item twin of Sneasler's held Razor Claw, and every row whose three form fields are cosmetic (Vivillon, Alcremie, Gourgeist, ...).
// Hisuian Sliggoo -> Goodra is written by hand with the plain row's app condition (D67).
// The three D24 rows are written by hand: their PokéAPI triggers are battle events (three critical hits, taking damage,
// recoil damage), so the app counts usage instead (#84, D24 / D43 / D46). Rows of one species are ordered by evolved species number.

private let alola = PokemonForm("alola"), galar = PokemonForm("galar"), hisui = PokemonForm("hisui")
private let paldea = PokemonForm("paldea"), whiteStriped = PokemonForm("white-striped")

extension RegionalEvolutions {
    static let table: [Int: [RegionalEvolution]] = [
        19: [RegionalEvolution(to: 20, rule: .hidden(HiddenEvolution(to: 20, minLevel: 20, timeOfDay: .night)), requiredForm: alola, evolvedForm: alola)],
        25: [RegionalEvolution(to: 26, rule: .item(.thunderStone), evolvedForm: alola, region: alola)],
        27: [RegionalEvolution(to: 28, rule: .item(.iceStone), requiredForm: alola, evolvedForm: alola)],
        37: [RegionalEvolution(to: 38, rule: .item(.iceStone), requiredForm: alola, evolvedForm: alola)],
        50: [RegionalEvolution(to: 51, rule: .level(26), requiredForm: alola, evolvedForm: alola)],
        52: [RegionalEvolution(to: 53, rule: .hidden(HiddenEvolution(to: 53, friendship: true)), requiredForm: alola, evolvedForm: alola), RegionalEvolution(to: 863, rule: .level(28), requiredForm: galar)],
        58: [RegionalEvolution(to: 59, rule: .item(.fireStone), requiredForm: hisui, evolvedForm: hisui)],
        74: [RegionalEvolution(to: 75, rule: .level(25), requiredForm: alola, evolvedForm: alola)],
        77: [RegionalEvolution(to: 78, rule: .level(40), requiredForm: galar, evolvedForm: galar)],
        79: [RegionalEvolution(to: 80, rule: .item(.galaricaCuff), requiredForm: galar, evolvedForm: galar), RegionalEvolution(to: 199, rule: .item(.galaricaWreath), requiredForm: galar, evolvedForm: galar)],
        83: [RegionalEvolution(to: 865, rule: .hidden(HiddenEvolution(to: 865, fullSegments: 3)), requiredForm: galar)],
        88: [RegionalEvolution(to: 89, rule: .level(38), requiredForm: alola, evolvedForm: alola)],
        100: [RegionalEvolution(to: 101, rule: .item(.leafStone), requiredForm: hisui, evolvedForm: hisui)],
        102: [RegionalEvolution(to: 103, rule: .item(.leafStone), evolvedForm: alola, region: alola)],
        104: [RegionalEvolution(to: 105, rule: .hidden(HiddenEvolution(to: 105, minLevel: 28, timeOfDay: .night)), evolvedForm: alola, region: alola)],
        109: [RegionalEvolution(to: 110, rule: .level(35), evolvedForm: galar, region: galar)],
        122: [RegionalEvolution(to: 866, rule: .level(42), requiredForm: galar)],
        155: [RegionalEvolution(to: 156, rule: .level(17), region: hisui)],
        156: [RegionalEvolution(to: 157, rule: .level(36), evolvedForm: hisui, region: hisui)],
        194: [RegionalEvolution(to: 980, rule: .level(20), requiredForm: paldea)],
        211: [RegionalEvolution(to: 904, rule: .hidden(HiddenEvolution(to: 904, minLevel: 28, move: "barb-barrage")), requiredForm: hisui)],
        215: [RegionalEvolution(to: 903, rule: .heldLevelUp(.razorClaw, .day), requiredForm: hisui)],
        222: [RegionalEvolution(to: 864, rule: .level(38), requiredForm: galar)],
        263: [RegionalEvolution(to: 264, rule: .level(20), requiredForm: galar, evolvedForm: galar)],
        264: [RegionalEvolution(to: 862, rule: .hidden(HiddenEvolution(to: 862, minLevel: 35, timeOfDay: .night)), requiredForm: galar)],
        439: [RegionalEvolution(to: 122, rule: .hidden(HiddenEvolution(to: 122, minLevel: 32, move: "mimic")), evolvedForm: galar, region: galar)],
        502: [RegionalEvolution(to: 503, rule: .level(36), evolvedForm: hisui, region: hisui)],
        548: [RegionalEvolution(to: 549, rule: .item(.sunStone), evolvedForm: hisui, region: hisui)],
        550: [RegionalEvolution(to: 902, rule: .hidden(HiddenEvolution(to: 902, partyReleases: 3)), requiredForm: whiteStriped)],
        554: [RegionalEvolution(to: 555, rule: .item(.iceStone), requiredForm: galar, evolvedForm: galar)],
        562: [RegionalEvolution(to: 867, rule: .hidden(HiddenEvolution(to: 867, fullWeeks: 1)), requiredForm: galar)],
        570: [RegionalEvolution(to: 571, rule: .level(30), requiredForm: hisui, evolvedForm: hisui)],
        627: [RegionalEvolution(to: 628, rule: .level(54), evolvedForm: hisui, region: hisui)],
        704: [RegionalEvolution(to: 705, rule: .level(40), evolvedForm: hisui, region: hisui)],
        705: [RegionalEvolution(to: 706, rule: .hidden(HiddenEvolution(to: 706, minLevel: 50, partyType: .water)), requiredForm: hisui, evolvedForm: hisui)],
        712: [RegionalEvolution(to: 713, rule: .level(37), evolvedForm: hisui, region: hisui)],
        723: [RegionalEvolution(to: 724, rule: .level(36), evolvedForm: hisui, region: hisui)],
    ]

    /// Trade evolutions of a regional form: from -> (evolved species, the form at `from`). Not applied by the app yet (trading arrives
    /// with local trade, a later piece); the evolution section lists them for that form only.
    static let tradeTable: [Int: [(to: Int, form: PokemonForm)]] = [
        75: [(to: 76, form: alola)],
    ]
}
