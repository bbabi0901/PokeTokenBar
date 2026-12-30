// Item evolutions of Pokédex #1-1025 (the data of issue #65). Data only, no logic.
//
// Source: PokéAPI, fetched 2026-12-18. Regenerate by re-running this procedure:
// evolution-chain/{id} for every chain (540); walk each node's evolves_to[] and keep, per evolution_details[] entry, an edge
// (from -> to, both in 1...1025) when either:
//   - trigger == use-item and item is one of the 24 use items (fire/water/thunder/leaf/moon/sun/shiny/dusk/dawn/ice stone,
//     tart/sweet/syrupy apple, cracked/chipped pot, auspicious/malicious armor, metal alloy, unremarkable/masterpiece teacup,
//     black augurite, strawberry sweet, scroll of darkness / waters; the last three are written by hand, D67) and time_of_day is empty; the row keeps its gender (1 = female, 2 = male) when present, or
//   - trigger == level-up and held_item is razor-fang, razor-claw or oval-stone; the row keeps its time_of_day (day / night).
// Left out: trade-only and trade-plus-item rows (metal coat, protector, electirizer, ...), linking cord, peat block, Galarica
// items, Legends: Arceus use-item twins of the held rows, and every row whose required_pokemon_form or
// evolved_pokemon_form is a regional form (-alola, -galar, -hisui, -paldea): Alolan Sandslash and Ninetales (Ice Stone), Hisuian
// Electrode, Sneasler, Galarian Darmanitan, and the regional twins of Raichu, Exeggutor, Arcanine and Lilligant (the regular
// row of those species is kept, so the stone gives the regular form, D41).
// Duplicate rows (Floette's colors, Pikachu's regional twin) collapse into one; Sinistea's two pots and Poltchageist's two
// teacups stay one row per item. Edges of one species are ordered by evolved species number, then item name.

extension ItemEvolutions {
    static let table: [Int: [ItemEvolution]] = [
        25: [ItemEvolution(to: 26, item: .thunderStone)],
        30: [ItemEvolution(to: 31, item: .moonStone)],
        33: [ItemEvolution(to: 34, item: .moonStone)],
        35: [ItemEvolution(to: 36, item: .moonStone)],
        37: [ItemEvolution(to: 38, item: .fireStone)],
        39: [ItemEvolution(to: 40, item: .moonStone)],
        44: [ItemEvolution(to: 45, item: .leafStone), ItemEvolution(to: 182, item: .sunStone)],
        58: [ItemEvolution(to: 59, item: .fireStone)],
        61: [ItemEvolution(to: 62, item: .waterStone)],
        70: [ItemEvolution(to: 71, item: .leafStone)],
        82: [ItemEvolution(to: 462, item: .thunderStone)],
        90: [ItemEvolution(to: 91, item: .waterStone)],
        102: [ItemEvolution(to: 103, item: .leafStone)],
        120: [ItemEvolution(to: 121, item: .waterStone)],
        123: [ItemEvolution(to: 900, item: .blackAugurite)],
        133: [ItemEvolution(to: 134, item: .waterStone), ItemEvolution(to: 135, item: .thunderStone), ItemEvolution(to: 136, item: .fireStone), ItemEvolution(to: 470, item: .leafStone), ItemEvolution(to: 471, item: .iceStone)],
        176: [ItemEvolution(to: 468, item: .shinyStone)],
        191: [ItemEvolution(to: 192, item: .sunStone)],
        198: [ItemEvolution(to: 430, item: .duskStone)],
        200: [ItemEvolution(to: 429, item: .duskStone)],
        207: [ItemEvolution(to: 472, item: .razorFang, timeOfDay: .night)],
        215: [ItemEvolution(to: 461, item: .razorClaw, timeOfDay: .night)],
        271: [ItemEvolution(to: 272, item: .waterStone)],
        274: [ItemEvolution(to: 275, item: .leafStone)],
        281: [ItemEvolution(to: 475, item: .dawnStone, gender: .male)],
        299: [ItemEvolution(to: 476, item: .thunderStone)],
        300: [ItemEvolution(to: 301, item: .moonStone)],
        315: [ItemEvolution(to: 407, item: .shinyStone)],
        361: [ItemEvolution(to: 478, item: .dawnStone, gender: .female)],
        440: [ItemEvolution(to: 113, item: .ovalStone, timeOfDay: .day)],
        511: [ItemEvolution(to: 512, item: .leafStone)],
        513: [ItemEvolution(to: 514, item: .fireStone)],
        515: [ItemEvolution(to: 516, item: .waterStone)],
        517: [ItemEvolution(to: 518, item: .moonStone)],
        546: [ItemEvolution(to: 547, item: .sunStone)],
        548: [ItemEvolution(to: 549, item: .sunStone)],
        572: [ItemEvolution(to: 573, item: .shinyStone)],
        603: [ItemEvolution(to: 604, item: .thunderStone)],
        608: [ItemEvolution(to: 609, item: .duskStone)],
        670: [ItemEvolution(to: 671, item: .shinyStone)],
        680: [ItemEvolution(to: 681, item: .duskStone)],
        694: [ItemEvolution(to: 695, item: .sunStone)],
        737: [ItemEvolution(to: 738, item: .thunderStone)],
        739: [ItemEvolution(to: 740, item: .iceStone)],
        840: [ItemEvolution(to: 841, item: .tartApple), ItemEvolution(to: 842, item: .sweetApple), ItemEvolution(to: 1011, item: .syrupyApple)],
        854: [ItemEvolution(to: 855, item: .chippedPot), ItemEvolution(to: 855, item: .crackedPot)],
        868: [ItemEvolution(to: 869, item: .strawberrySweet)],
        884: [ItemEvolution(to: 1018, item: .metalAlloy)],
        891: [ItemEvolution(to: 892, item: .scrollOfDarkness, evolvedForm: PokemonForm("single-strike")), ItemEvolution(to: 892, item: .scrollOfWaters, evolvedForm: PokemonForm("rapid-strike"))],
        935: [ItemEvolution(to: 936, item: .auspiciousArmor), ItemEvolution(to: 937, item: .maliciousArmor)],
        938: [ItemEvolution(to: 939, item: .thunderStone)],
        951: [ItemEvolution(to: 952, item: .fireStone)],
        974: [ItemEvolution(to: 975, item: .iceStone)],
        1012: [ItemEvolution(to: 1013, item: .masterpieceTeacup), ItemEvolution(to: 1013, item: .unremarkableTeacup)],
    ]
}
