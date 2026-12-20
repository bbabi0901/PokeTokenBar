import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #82 (regional forms in the PokemonForm catalog).
//
// Ground truth below comes from PokeAPI (`pokemon-species/{id}.varieties[]` filtered by the suffixes
// -alola/-galar/-hisui/-paldea-*, then `pokemon/{pokemonID}` for the form id and types), fetched once with curl.
// Totem/cap varieties (raticate-totem-alola, pikachu-alola-cap) and Galarian Darmanitan Zen (10178) are not
// regional appearances of their own and are not required.
//
// New interface these tests assume (see report):
//   Core/PokemonForm.swift
//     extension PokemonForm {
//         var isRegional: Bool                                  // alola | galar | hisui | paldea* form values
//         static func regionalForms(speciesID: Int) -> [PokemonForm]   // catalog order, never the default
//         static func pokemonID(speciesID: Int, form: PokemonForm?) -> Int  // variety id of the resolved form, else speciesID
//     }
//     catalog: every regional form of #1...1025 as Entry(<value>, formID:, pokemonID:), the species default first.
//       values: "alola", "galar", "hisui", "paldea" (Wooper), "paldea-combat" / "paldea-blaze" / "paldea-aqua" (Tauros).
//     lines: a regional form of a later species (Ninetales #38, Linoone #264 ...) is carried by the individual of
//       the line's base like the existing Burmy/Wormadam forms.
//   UI/SpriteLoader.swift  SpriteStore.spriteURL / cacheKey: a regional form's animated AND static sprite use its
//       pokemonID (`.../animated/[back/][shiny/]10103.gif`, `.../[shiny/]10103.png`); cache keys differ per
//       form / shiny / back; the default keeps the old keys.
//   Core/PokeAPIClient.swift  protocol PokemonDetailProviding gains a REQUIREMENT
//       func pokemonDetails(speciesID: Int, form: PokemonForm?) async throws -> PokemonDetails
//       (a protocol-extension default forwards to pokemonDetails(speciesID:), so existing doubles still compile).
//   Core/CompanionStore.swift
//       func loadPokemonDetails(speciesID: Int, form: PokemonForm?) async
//       func pokemonDetails(speciesID: Int, form: PokemonForm?) -> PokemonDetails?   // per appearance, not per species
//       rollLineForm(baseID:): when the BASE species of the line has regional forms, 20% a regional form
//       (split evenly among them), 80% the default, regardless of what is collected; otherwise as before.
//   Core/HomePartyMenu.swift  HomePartyRow.types for a mon = details of (currentID, its form).

private let rfEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let spriteBase = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon"
private let gifBase = "\(spriteBase)/versions/generation-v/black-white/animated"

private struct Regional {
    let species: Int, value: String, pokemonID: Int, formID: Int
}
private func r(_ s: Int, _ v: String, _ p: Int, _ f: Int) -> Regional { Regional(species: s, value: v, pokemonID: p, formID: f) }

private let expectedRegionals: [Regional] = [
    r(19, "alola", 10091, 10193), r(20, "alola", 10092, 10194), r(26, "alola", 10100, 10202),
    r(27, "alola", 10101, 10203), r(28, "alola", 10102, 10204), r(37, "alola", 10103, 10205),
    r(38, "alola", 10104, 10206), r(50, "alola", 10105, 10207), r(51, "alola", 10106, 10208),
    r(52, "alola", 10107, 10209), r(52, "galar", 10161, 10320), r(53, "alola", 10108, 10210),
    r(58, "hisui", 10229, 10398), r(59, "hisui", 10230, 10399), r(74, "alola", 10109, 10211),
    r(75, "alola", 10110, 10212), r(76, "alola", 10111, 10213), r(77, "galar", 10162, 10321),
    r(78, "galar", 10163, 10322), r(79, "galar", 10164, 10323), r(80, "galar", 10165, 10324),
    r(83, "galar", 10166, 10325), r(88, "alola", 10112, 10214), r(89, "alola", 10113, 10215),
    r(100, "hisui", 10231, 10400), r(101, "hisui", 10232, 10401), r(103, "alola", 10114, 10216),
    r(105, "alola", 10115, 10217), r(110, "galar", 10167, 10326), r(122, "galar", 10168, 10327),
    r(128, "paldea-combat", 10250, 10419), r(128, "paldea-blaze", 10251, 10420), r(128, "paldea-aqua", 10252, 10421),
    r(144, "galar", 10169, 10328), r(145, "galar", 10170, 10329), r(146, "galar", 10171, 10330),
    r(157, "hisui", 10233, 10402), r(194, "paldea", 10253, 10422), r(199, "galar", 10172, 10331),
    r(211, "hisui", 10234, 10403), r(215, "hisui", 10235, 10404), r(222, "galar", 10173, 10332),
    r(263, "galar", 10174, 10333), r(264, "galar", 10175, 10334), r(503, "hisui", 10236, 10405),
    r(549, "hisui", 10237, 10406), r(554, "galar", 10176, 10335), r(555, "galar", 10177, 10336),
    r(562, "galar", 10179, 10338), r(570, "hisui", 10238, 10407), r(571, "hisui", 10239, 10408),
    r(618, "galar", 10180, 10339), r(628, "hisui", 10240, 10409), r(705, "hisui", 10241, 10410),
    r(706, "hisui", 10242, 10411), r(713, "hisui", 10243, 10412), r(724, "hisui", 10244, 10413),
]

private let alola = PokemonForm("alola"), galar = PokemonForm("galar"), hisui = PokemonForm("hisui")

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }

private let vulpixLine = EvoLine(baseID: 37, tree: node(37, [node(38)]), rarity: .common,
                                 names: [37: ["en": "Vulpix"], 38: ["en": "Ninetales"]])

private struct RFProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard baseSpeciesID == 37 else { throw URLError(.notConnectedToInternet) }
        return vulpixLine
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { throw URLError(.notConnectedToInternet) }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { throw URLError(.notConnectedToInternet) }
}

/// Answers by (species, form): the types differ per appearance, and every request is recorded.
private actor RFDetails: PokemonDetailProviding {
    private(set) var requests: [String] = []
    private static let types: [String: [String]] = [
        "37-default": ["fire"], "37-alola": ["ice"], "38-alola": ["ice", "fairy"], "77-galar": ["psychic"],
    ]
    static func key(_ speciesID: Int, _ form: PokemonForm?) -> String {
        "\(speciesID)-\((form?.isRegional ?? false) ? form!.rawValue : "default")"
    }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        try await pokemonDetails(speciesID: speciesID, form: nil)
    }
    func pokemonDetails(speciesID: Int, form: PokemonForm?) async throws -> PokemonDetails {
        let key = Self.key(speciesID, form)
        requests.append(key)
        guard let types = Self.types[key] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: key, height: 3, weight: 35, baseExperience: 51,
                              genderRate: 4, types: types, baseStats: ["hp": 30], abilities: [])
    }
}

/// Per-language names that depend on the resource, so a swapped resource shows.
private struct RFNames: PokemonNameProviding {
    func names(for resource: PokemonNameResource) async throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: AppLanguage.allCases.map {
            ($0.apiCodes[0], "\(resource.name)-\($0.rawValue)")
        })
    }
}

@MainActor
final class RegionalFormsScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("regional-forms-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state.json")
    }

    private func defaults() throws -> UserDefaults {
        let suite = "regional-forms-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        d.set(1.0, forKey: "growthDifficulty")
        addTeardownBlock { d.removePersistentDomain(forName: suite) }
        return d
    }

    private func store(_ state: CompanionState = CompanionState(), seed: UInt64 = 7,
                       details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        let file = try tempFile()
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: RFProvider(), detailProvider: details, clock: { rfEpoch }, fileURL: file,
                              rng: SeededRNG(seed: seed), dittoDisguiseRollingEnabled: false, defaults: try defaults())
    }

    private func party(_ mons: [String], rep: String, details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(mons.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        return try store(state, details: details)
    }

    /// A party slot with a one-line mon; `form` nil leaves the key out (a save written before forms).
    private func slot(_ id: String, base: Int, path: [Int], form: String?) -> String {
        let formField = form.map { #","form":"\#($0)""# } ?? ""
        return #"{"id":"\#(id)","mon":{"baseID":\#(base),"pathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count)\#(formField),"profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":0,"moves":[]}}}"#
    }

    private func dexEntry(_ species: Int, form: PokemonForm?) -> DexEntry {
        DexEntry(baseID: species, finalID: species, chainOrder: [species], rarity: .common, caughtAt: rfEpoch,
                 isShiny: false, nature: .brave, form: form)
    }

    /// 20 seeds x 500 draws = 10,000 hatch rolls of one line; "default" when the roll is the species default.
    private func tally(baseID: Int, state: CompanionState = CompanionState()) throws -> [String: Double] {
        var counts: [String: Int] = [:]
        for seed in UInt64(1)...20 {
            let s = try store(state, seed: seed)
            for _ in 0..<500 {
                let form = s.rollLineForm(baseID: baseID)
                let label = form.map { $0.isRegional ? $0.rawValue : "default" } ?? "none"
                counts[label, default: 0] += 1
            }
        }
        return counts.mapValues { Double($0) / 10_000 }
    }

    // MARK: AC1

    func test_Given_the_catalog_When_reading_each_regional_species_Then_every_PokeAPI_regional_form_is_there_with_its_pokemonID_and_formID() {
        for expected in expectedRegionals {
            let entries = PokemonForm.entries(speciesID: expected.species)
            let hit = entries.first { $0.pokemonID == expected.pokemonID }
            XCTAssertNotNil(hit, "#\(expected.species) \(expected.value) \(expected.pokemonID) missing")
            XCTAssertEqual(hit?.form.rawValue, expected.value, "#\(expected.species) \(expected.pokemonID)")
            XCTAssertEqual(hit?.formID, expected.formID, "#\(expected.species) \(expected.value)")
            XCTAssertEqual(hit?.form.isRegional, true)
            XCTAssertEqual(entries.first?.form.isRegional, false, "#\(expected.species) lists its default first")
        }
    }

    func test_Given_the_sample_species_When_reading_the_catalog_Then_the_issue_forms_and_pokemonIDs_are_there() {
        func regional(_ id: Int) -> [String: Int?] {
            Dictionary(uniqueKeysWithValues: PokemonForm.entries(speciesID: id).filter { $0.form.isRegional }
                .map { ($0.form.rawValue, $0.pokemonID) })
        }
        XCTAssertEqual(regional(37), ["alola": 10103])
        XCTAssertEqual(regional(52), ["alola": 10107, "galar": 10161])
        XCTAssertEqual(regional(77), ["galar": 10162])
        XCTAssertEqual(regional(58), ["hisui": 10229])
        XCTAssertEqual(regional(128), ["paldea-combat": 10250, "paldea-blaze": 10251, "paldea-aqua": 10252])
        XCTAssertEqual(regional(194), ["paldea": 10253])
        XCTAssertEqual(Set(PokemonForm.regionalForms(speciesID: 52)), [alola, galar])
        XCTAssertEqual(PokemonForm.regionalForms(speciesID: 128).count, 3)
    }

    func test_Given_the_whole_catalog_When_listing_regional_forms_Then_nothing_outside_1_to_1025_and_no_mega_gmax_or_primal() {
        let expectedIDs = Set(expectedRegionals.map(\.pokemonID))
        var found = Set<Int>()
        for (species, entries) in PokemonForm.catalog {
            XCTAssertTrue((1...1025).contains(species), "#\(species) is outside the Pokédex range")
            for entry in entries {
                for banned in ["mega", "gmax", "primal"] {
                    XCTAssertFalse(entry.form.rawValue.contains(banned), "#\(species) \(entry.form.rawValue)")
                }
                if entry.form.isRegional, let id = entry.pokemonID { found.insert(id) }
            }
        }
        XCTAssertTrue(expectedIDs.isSubset(of: found), "missing \(expectedIDs.subtracting(found).sorted())")
        XCTAssertTrue(found.subtracting(expectedIDs).isSubset(of: [10178]),
                      "unexpected regional ids \(found.subtracting(expectedIDs).sorted())")
    }

    func test_Given_Charizard_When_reading_the_catalog_Then_it_has_no_regional_form_and_no_mega_or_gigantamax_sprite() {
        XCTAssertEqual(PokemonForm.regionalForms(speciesID: 6), [])
        XCTAssertTrue(PokemonForm.forms(speciesID: 6).isEmpty)
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 6, form: nil), 6)
        XCTAssertFalse(PokemonForm("sky").isRegional)
        XCTAssertFalse(PokemonForm("a").isRegional)
        XCTAssertFalse(PokemonForm("normal").isRegional)
        XCTAssertTrue(alola.isRegional && galar.isRegional && hisui.isRegional)
        XCTAssertTrue(PokemonForm("paldea-aqua").isRegional && PokemonForm("paldea").isRegional)
    }

    func test_Given_a_line_with_a_regional_evolution_When_asking_the_later_species_Then_it_carries_the_form_too() {
        XCTAssertTrue(PokemonForm.lineForms(baseID: 37).contains(alola))
        XCTAssertTrue(PokemonForm.forms(speciesID: 38).contains(alola))
        XCTAssertEqual(PokemonForm.resolved(speciesID: 38, form: alola), alola)
        XCTAssertEqual(PokemonForm.resolved(speciesID: 264, form: galar), galar)
        XCTAssertEqual(PokemonForm.resolved(speciesID: 263, form: galar), galar)
    }

    // MARK: AC2

    func test_Given_10000_Vulpix_hatch_rolls_When_counting_Then_alola_is_19_to_21_percent_and_the_rest_default() throws {
        let t = try tally(baseID: 37)
        XCTAssertEqual(t["alola"] ?? 0, 0.20, accuracy: 0.01)
        XCTAssertEqual(t["default"] ?? 0, 0.80, accuracy: 0.01)
        XCTAssertNil(t["none"])
    }

    func test_Given_10000_Meowth_hatch_rolls_When_counting_Then_alola_and_galar_are_each_9_to_11_percent() throws {
        let t = try tally(baseID: 52)
        XCTAssertEqual(t["alola"] ?? 0, 0.10, accuracy: 0.01)
        XCTAssertEqual(t["galar"] ?? 0, 0.10, accuracy: 0.01)
        XCTAssertEqual(t["default"] ?? 0, 0.80, accuracy: 0.01)
    }

    func test_Given_10000_Tauros_hatch_rolls_When_counting_Then_the_20_percent_is_split_evenly_over_the_three_breeds() throws {
        let t = try tally(baseID: 128)
        for breed in ["paldea-combat", "paldea-blaze", "paldea-aqua"] {
            XCTAssertEqual(t[breed] ?? 0, 0.20 / 3, accuracy: 0.011, breed)
        }
        XCTAssertEqual(t["default"] ?? 0, 0.80, accuracy: 0.01)
    }

    func test_Given_Vulpix_already_collected_in_both_forms_When_rolling_Then_it_is_still_20_percent() throws {
        var state = CompanionState()
        state.dex = [dexEntry(37, form: alola), dexEntry(37, form: PokemonForm.forms(speciesID: 37)[0])]
        let t = try tally(baseID: 37, state: state)
        XCTAssertEqual(t["alola"] ?? 0, 0.20, accuracy: 0.01)
    }

    func test_Given_lines_without_a_regional_base_When_rolling_Then_it_is_never_regional() throws {
        // Bulbasaur: no forms. Exeggcute/Cubone/Cyndaquil/Oshawott: a later species has the regional form, the base does not.
        for base in [1, 102, 104, 155, 501] {
            let t = try tally(baseID: base)
            XCTAssertEqual(t.keys.filter { $0 != "none" && $0 != "default" }, [], "base \(base): \(t)")
        }
        XCTAssertEqual(try tally(baseID: 1), ["none": 1.0])
    }

    func test_Given_a_line_with_only_non_regional_forms_When_rolling_Then_the_existing_rule_still_applies() throws {
        // Burmy: Plant/Sandy/Trash, uncollected forms equally likely.
        let t = try tally(baseID: 412)
        XCTAssertEqual(t["default"] ?? 0, 1.0, accuracy: 0.0001, "no regional value may appear: \(t)")
        var seen = Set<PokemonForm>()
        let s = try store(seed: 3)
        for _ in 0..<200 { seen.insert(s.rollLineForm(baseID: 412)!) }
        XCTAssertEqual(seen, Set(PokemonForm.lineForms(baseID: 412)))
    }

    func test_Given_150_seeds_When_hatching_Vulpix_Then_some_become_alola_and_the_individual_keeps_it() async throws {
        var alolans = 0
        for seed in UInt64(1)...150 {
            let s = try store(seed: seed)
            await s.hatch(baseID: 37)
            let form = try XCTUnwrap(s.state.active?.form, "seed \(seed)")
            XCTAssertTrue(PokemonForm.lineForms(baseID: 37).contains(form))
            if form == alola {
                alolans += 1
                XCTAssertEqual(s.currentForm, alola)
            }
        }
        XCTAssertTrue((12...55).contains(alolans), "expected about 30 of 150, got \(alolans)")
    }

    // MARK: AC3

    func test_Given_Alolan_Vulpix_When_requesting_sprites_Then_front_back_and_shiny_use_pokemonID_10103() {
        func url(animated: Bool, shiny: Bool, back: Bool) -> String {
            SpriteStore.spriteURL(speciesID: 37, animated: animated, shiny: shiny, form: alola, back: back).absoluteString
        }
        XCTAssertEqual(url(animated: true, shiny: false, back: false), "\(gifBase)/10103.gif")
        XCTAssertEqual(url(animated: true, shiny: false, back: true), "\(gifBase)/back/10103.gif")
        XCTAssertEqual(url(animated: true, shiny: true, back: false), "\(gifBase)/shiny/10103.gif")
        XCTAssertEqual(url(animated: true, shiny: true, back: true), "\(gifBase)/back/shiny/10103.gif")
        XCTAssertEqual(url(animated: false, shiny: false, back: false), "\(spriteBase)/10103.png")
        XCTAssertEqual(url(animated: false, shiny: true, back: false), "\(spriteBase)/shiny/10103.png")
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 37, form: alola), 10103)
        // The default Vulpix keeps its plain sprite.
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 37, animated: true, shiny: false, form: nil).absoluteString,
                       "\(gifBase)/37.gif")
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 37, form: nil), 37)
    }

    func test_Given_different_regional_forms_When_requesting_sprites_Then_each_uses_its_own_pokemonID() {
        func gif(_ species: Int, _ form: PokemonForm) -> String {
            SpriteStore.spriteURL(speciesID: species, animated: true, shiny: false, form: form).absoluteString
        }
        XCTAssertEqual(gif(52, alola), "\(gifBase)/10107.gif")
        XCTAssertEqual(gif(52, galar), "\(gifBase)/10161.gif")
        XCTAssertEqual(gif(77, galar), "\(gifBase)/10162.gif")
        XCTAssertEqual(gif(58, hisui), "\(gifBase)/10229.gif")
        XCTAssertEqual(gif(128, PokemonForm("paldea-blaze")), "\(gifBase)/10251.gif")
        XCTAssertEqual(gif(194, PokemonForm("paldea")), "\(gifBase)/10253.gif")
    }

    func test_Given_a_regional_form_When_building_cache_keys_Then_form_shiny_and_facing_never_collide_and_default_keeps_its_key() {
        func key(_ form: PokemonForm?, shiny: Bool = false, back: Bool = false, animated: Bool = true) -> String {
            SpriteStore.cacheKey(speciesID: 37, animated: animated, shiny: shiny, form: form, back: back)
        }
        let keys = [key(nil), key(alola), key(alola, shiny: true), key(alola, back: true),
                    key(alola, shiny: true, back: true), key(alola, animated: false), key(nil, shiny: true), key(nil, back: true)]
        XCTAssertEqual(Set(keys).count, keys.count, "\(keys)")
        XCTAssertEqual(key(nil), "37-a")
        XCTAssertEqual(key(nil, back: true), "37-back-a")
    }

    func test_Given_Alolan_Vulpix_line_When_the_individual_is_Ninetales_Then_it_draws_Alolan_Ninetales() {
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 38, animated: true, shiny: false, form: alola).absoluteString,
                       "\(gifBase)/10104.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 38, animated: true, shiny: true, form: alola, back: true).absoluteString,
                       "\(gifBase)/back/shiny/10104.gif")
    }

    func test_Given_Galarian_Zigzagoon_When_it_is_Linoone_Then_it_draws_Galarian_Linoone() throws {
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 264, animated: true, shiny: false, form: galar).absoluteString,
                       "\(gifBase)/10175.gif")
        let s = try party([slot("zig", base: 263, path: [263], form: "galar"),
                           slot("lin", base: 263, path: [263, 264], form: "galar")], rep: "zig")
        let rows = HomePartyMenu.rows(store: s)
        let lin = try XCTUnwrap(rows.first { $0.slotID == "lin" })
        XCTAssertEqual(lin.speciesID, 264)
        XCTAssertEqual(lin.form, galar)
        XCTAssertEqual(HomePartyMenu.lead(store: s).form, galar)
        XCTAssertEqual(HomePartyMenu.lead(store: s).speciesID, 263)
    }

    // MARK: AC4

    func test_Given_party_mons_in_different_forms_When_details_load_Then_each_row_shows_the_types_of_its_own_appearance() async throws {
        let details = RFDetails()
        let s = try party([slot("alo", base: 37, path: [37], form: "alola"),
                           slot("def", base: 37, path: [37], form: nil),
                           slot("nin", base: 37, path: [37, 38], form: "alola"),
                           slot("gal", base: 77, path: [77], form: "galar")], rep: "alo", details: details)
        for mon in s.state.party.compactMap(\.mon) {
            await s.loadPokemonDetails(speciesID: mon.currentID, form: mon.form)
        }
        XCTAssertEqual(HomePartyMenu.lead(store: s).types, ["ice"], "Alolan Vulpix")
        let rows = HomePartyMenu.rows(store: s)
        func types(_ id: String) -> [String]? { rows.first { $0.slotID == id }?.types }
        XCTAssertEqual(types("def"), ["fire"], "a plain Vulpix must not borrow the Alolan types")
        XCTAssertEqual(types("nin"), ["ice", "fairy"])
        XCTAssertEqual(types("gal"), ["psychic"])
        XCTAssertEqual(HomePartyMenu.lead(store: s).stripeType, .ice)
        let asked = await details.requests
        XCTAssertEqual(Set(asked), ["37-alola", "37-default", "38-alola", "77-galar"])
        XCTAssertEqual(s.pokemonDetails(speciesID: 37, form: alola)?.types, ["ice"])
        XCTAssertEqual(s.pokemonDetails(speciesID: 37, form: nil)?.types, ["fire"])
    }

    func test_Given_the_form_name_resources_When_labelling_each_language_Then_the_alolan_name_comes_from_the_alolan_form_resource() async throws {
        let alolaResource = try XCTUnwrap(PokemonForm.nameResource(speciesID: 37, form: alola))
        XCTAssertEqual(alolaResource, PokemonNameResource(kind: .pokemonForm, name: "10205"))
        XCTAssertEqual(PokemonForm.nameResource(speciesID: 52, form: galar),
                       PokemonNameResource(kind: .pokemonForm, name: "10320"))
        XCTAssertEqual(PokemonForm.nameResource(speciesID: 52, form: alola),
                       PokemonNameResource(kind: .pokemonForm, name: "10209"))
        XCTAssertTrue(PokemonForm.nameResources(speciesID: 37).contains(alolaResource))

        let store = PokemonNameDisplayStore()
        let defaultResource = try XCTUnwrap(PokemonForm.nameResource(speciesID: 37, form: PokemonForm.forms(speciesID: 37)[0]))
        for resource in [alolaResource, defaultResource] {
            let loaded = await store.load(resource, provider: RFNames())
            XCTAssertTrue(loaded)
        }
        for language in AppLanguage.allCases {
            let label = PokemonForm.label(speciesID: 37, form: alola, language: language, names: store)
            XCTAssertEqual(label, "10205-\(language.rawValue)", "\(language)")
            let shown = PokemonForm.displayName("Vulpix", speciesID: 37, form: alola, label: label)
            XCTAssertTrue(shown.contains("10205-\(language.rawValue)") && shown.hasPrefix("Vulpix"), shown)
        }
    }

    func test_Given_a_failing_details_fetch_When_loading_an_alolan_mon_Then_types_stay_empty_without_a_crash() async throws {
        let s = try party([slot("alo", base: 37, path: [37], form: "alola")], rep: "alo", details: RFDetails())
            await s.loadPokemonDetails(speciesID: 50, form: alola)   // unknown to the fake: throws
        XCTAssertNil(s.pokemonDetails(speciesID: 50, form: alola))
        XCTAssertEqual(HomePartyMenu.lead(store: s).types, [])
    }

    // MARK: AC5

    func test_Given_no_Alolan_Vulpix_When_opening_the_dex_detail_Then_the_form_is_listed_but_not_recorded_and_owning_it_records_the_slot() throws {
        let defaultForm = PokemonForm.forms(speciesID: 37)[0]
        XCTAssertTrue(PokemonForm.forms(speciesID: 37).contains(alola), "the picker lists it before it is owned")

        var plain = CompanionState()
        plain.dex = [dexEntry(37, form: defaultForm)]
        let before = try store(plain)
        XCTAssertEqual(before.formSpecies(speciesID: 37).map(\.form), [defaultForm])
        XCTAssertEqual(plain.collectedForms(speciesID: 37), [defaultForm])

        var owned = plain
        owned.dex.append(dexEntry(37, form: alola))
        let after = try store(owned)
        XCTAssertEqual(Set(after.formSpecies(speciesID: 37).map(\.form)), [defaultForm, alola])
        XCTAssertEqual(owned.collectedForms(speciesID: 37), [defaultForm, alola])
        XCTAssertEqual(after.dexSpecies.filter { $0.id == 37 }.count, 1, "the main dex keeps one cell per species")
    }

    func test_Given_only_an_Aqua_Breed_Tauros_When_opening_the_dex_detail_Then_only_that_breed_slot_is_recorded() throws {
        let aqua = PokemonForm("paldea-aqua")
        XCTAssertTrue(Set(PokemonForm.forms(speciesID: 128)).isSuperset(of: [PokemonForm("paldea-combat"), PokemonForm("paldea-blaze"), aqua]))
        var state = CompanionState()
        state.dex = [dexEntry(128, form: aqua)]
        XCTAssertEqual(state.collectedForms(speciesID: 128), [aqua])
        XCTAssertEqual(try store(state).formSpecies(speciesID: 128).map(\.form), [aqua])
    }

    // MARK: AC6

    func test_Given_a_save_without_a_form_When_loading_Vulpix_Then_it_is_the_default_form_and_draws_the_plain_sprite() throws {
        let s = try party([slot("old", base: 37, path: [37], form: nil)], rep: "old")
        let mon = try XCTUnwrap(s.state.party.first?.mon)
        let form = PokemonForm.resolved(speciesID: 37, form: mon.form)
        XCTAssertEqual(form.map { PokemonForm.isDefault($0, speciesID: 37) }, true)
        XCTAssertEqual(form?.isRegional, false)
        XCTAssertEqual(HomePartyMenu.lead(store: s).form?.isRegional, false)
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 37, animated: true, shiny: false, form: form).absoluteString,
                       "\(gifBase)/37.gif")
    }

    func test_Given_an_unknown_form_value_atlantis_When_loading_Then_it_opens_as_the_default_form_without_a_crash() throws {
        let s = try party([slot("atl", base: 37, path: [37], form: "atlantis"),
                           slot("atl2", base: 77, path: [77, 78], form: "atlantis")], rep: "atl")
        for mon in s.state.party.compactMap(\.mon) {
            XCTAssertNotEqual(mon.form?.rawValue, "atlantis")
            let resolved = PokemonForm.resolved(speciesID: mon.currentID, form: mon.form)
            XCTAssertEqual(resolved.map { PokemonForm.isDefault($0, speciesID: mon.currentID) }, true)
            XCTAssertEqual(PokemonForm.pokemonID(speciesID: mon.currentID, form: mon.form), mon.currentID)
        }
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 37, animated: true, shiny: false,
                                             form: PokemonForm("atlantis")).absoluteString, "\(gifBase)/37.gif")
        XCTAssertEqual(SpriteStore.cacheKey(speciesID: 37, animated: true, shiny: false, form: PokemonForm("atlantis")),
                       SpriteStore.cacheKey(speciesID: 37, animated: true, shiny: false))
        _ = HomePartyMenu.rows(store: s)   // building every row must not trap
    }

    func test_Given_Galarian_Meowth_evolved_to_Persian_When_drawing_Then_Persian_has_no_galar_form_and_uses_the_default_sprite() throws {
        XCTAssertNil(PokemonForm.resolved(speciesID: 53, form: galar) .flatMap { $0.isRegional ? $0 : nil },
                     "Persian only has the Alolan form")
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 53, form: galar), 53)
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 53, animated: true, shiny: false, form: galar).absoluteString,
                       "\(gifBase)/53.gif")
        let s = try party([slot("per", base: 52, path: [52, 53], form: "galar")], rep: "per")
        let row = HomePartyMenu.lead(store: s)
        XCTAssertEqual(row.speciesID, 53)
        XCTAssertNotEqual(row.form, galar)
        XCTAssertEqual(row.form?.isRegional, false)
        // The same individual as Meowth still draws the Galarian sprite.
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 52, animated: true, shiny: false, form: galar).absoluteString,
                       "\(gifBase)/10161.gif")
    }
}
