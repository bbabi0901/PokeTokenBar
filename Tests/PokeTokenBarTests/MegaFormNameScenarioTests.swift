import Foundation
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #152 (Mega / Primal / Gigantamax names in the app language).
// Measured through the callers, so no new signature is needed to compile:
// PartyStrip / BoxGrid (home, box, trade), SpecialEntry (Pokédex), CompanionStore.displayName and the notification sink.
// All name fixtures are hand-written. They go into `PokemonNameDisplayStore.shared` and are cleared after each test.

private struct FixedNames: PokemonNameProviding {
    let value: [String: String]
    func names(for resource: PokemonNameResource) async throws -> [String: String] { value }
}

private struct OneLineProvider: PokeProviding {
    let speciesID: Int
    let names: [String: String]
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard baseSpeciesID == speciesID else { throw URLError(.notConnectedToInternet) }
        return EvoLine(baseID: speciesID, tree: EvoNode(speciesID: speciesID, children: []), rarity: .common,
                       names: [speciesID: names])
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private final class SentNotifications { var bodies: [String] = [] }

private let speciesNames: [Int: [String: String]] = [
    6: ["en": "Charizard", "ko": "리자몽", "es": "Charizard", "de": "Glurak", "ja": "リザードン"],
    25: ["en": "Pikachu", "ko": "피카츄", "es": "Pikachu", "ja": "ピカチュウ"],
    26: ["en": "Raichu", "ko": "라이츄", "es": "Raichu", "de": "Raichu", "ja": "ライチュウ"],
    36: ["en": "Clefable", "ko": "픽시", "es": "Clefable", "de": "Pixi"],
    359: ["en": "Absol", "ko": "앱솔", "es": "Absol", "de": "Absol"],
    382: ["en": "Kyogre", "ko": "가이오가", "es": "Kyogre", "ja": "カイオーガ"],
    383: ["en": "Groudon", "ko": "그란돈", "es": "Groudon", "ja": "グラードン"],
    670: ["en": "Floette", "ko": "플라엣테"],
    678: ["en": "Meowstic", "ko": "냐오닉스"],
    801: ["en": "Magearna", "ko": "마기아나"],
    849: ["en": "Toxtricity", "ja": "ストリンダー"],
    978: ["en": "Tatsugiri", "ko": "싸리용"],
]

@MainActor
final class MegaFormNameScenarioTests: XCTestCase {

    // MARK: helpers

    private func load(_ resource: PokemonNameResource, _ names: [String: String]) async {
        let loaded = await PokemonNameDisplayStore.shared.load(resource, provider: FixedNames(value: names))
        XCTAssertTrue(loaded)
        addTeardownBlock { _ = await PokemonNameDisplayStore.shared.load(resource, provider: FixedNames(value: [:])) }
    }

    private func mega(_ speciesID: Int, _ value: String) throws -> MegaEntry {
        try XCTUnwrap(MegaEvolutions.entry(speciesID: speciesID, value: value))
    }

    private func gmax(_ speciesID: Int) throws -> GigantamaxEntry {
        try XCTUnwrap(Gigantamax.entries(speciesID: speciesID).first)
    }

    private func loadMega(_ speciesID: Int, _ value: String, _ names: [String: String]) async throws {
        await load(MegaEvolutions.nameResource(try mega(speciesID, value)), names)
    }

    private func mon(_ species: Int, id: String = "m", mega: String? = nil, gmax: String? = nil, form: String? = nil,
                     gender: PokemonGender? = nil, named: Bool = true, from: Int? = nil) -> MonState {
        let path = (from.map { [$0] } ?? []) + [species]
        var m = MonState(baseID: path[0], pathIDs: path, plannedPathIDs: path, stageIndex: path.count - 1, usedAtStage: 0,
                         rarity: .common, totalForms: path.count, isShiny: false, form: form.map { PokemonForm($0) })
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.gender = gender
        m.mega = mega
        // D66: a mega individual holds its stone.
        m.megaStone = mega.flatMap { MegaEvolutions.entry(speciesID: species, value: $0)?.stone?.itemName }
        m.gmax = gmax
        if named { m.names = speciesNames[species].map { [species: $0] } }
        return m
    }

    private func shown(_ m: MonState, _ language: AppLanguage) -> String {
        if m.mega != nil { XCTAssertNotNil(m.megaEntry, "the fixture really is mega") }
        if m.gmax != nil { XCTAssertNotNil(m.gmaxEntry, "the fixture really is gmax") }
        return PartyStrip.displayName(for: PartySlot(id: "m", mon: m), language: language)
    }

    private func store(rep: MonState, language: AppLanguage, inventory: [String: Int] = [:]) throws -> CompanionStore {
        var state = CompanionState()
        state.language = language
        state.inventory = inventory
        state.party = [PartySlot(id: "m", mon: rep)]
        state.representativeID = "m"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mega-name-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = "mega-name-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
            defaults.removePersistentDomain(forName: suite)
        }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: OneLineProvider(speciesID: rep.currentID, names: speciesNames[rep.currentID] ?? [:]),
                              clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    // MARK: AC1 word + species name

    func test_Given_Mega_Raichu_X_without_ko_es_de_names_When_shown_Then_the_word_and_species_name_make_it_and_ja_en_stay_PokeAPI() async throws {
        try await loadMega(26, "mega-x", ["en": "Mega Raichu X", "ja": "メガライチュウＸ"])
        let raichu = mon(26, mega: "mega-x")
        XCTAssertEqual(shown(raichu, .ko), "메가라이츄X")
        XCTAssertEqual(shown(raichu, .es), "Mega-Raichu X")
        XCTAssertEqual(shown(raichu, .de), "Mega-Raichu X")
        XCTAssertEqual(shown(raichu, .ja), "メガライチュウＸ")
        XCTAssertEqual(shown(raichu, .en), "Mega Raichu X")
    }

    func test_Given_Mega_Raichu_Y_without_a_ko_name_When_shown_in_Korean_Then_the_letter_is_Y() async throws {
        try await loadMega(26, "mega-y", ["en": "Mega Raichu Y"])
        XCTAssertEqual(shown(mon(26, mega: "mega-y"), .ko), "메가라이츄Y")
    }

    func test_Given_Mega_Absol_Z_without_local_names_When_shown_Then_it_ends_with_Z() async throws {
        try await loadMega(359, "mega-z", ["en": "Mega Absol Z"])
        let absol = mon(359, mega: "mega-z")
        XCTAssertEqual(shown(absol, .ko), "메가앱솔Z")
        XCTAssertEqual(shown(absol, .es), "Mega-Absol Z")
        XCTAssertEqual(shown(absol, .de), "Mega-Absol Z")
    }

    func test_Given_Mega_Clefable_without_local_names_When_shown_Then_there_is_no_letter_and_German_uses_the_German_species_name() async throws {
        try await loadMega(36, "mega", ["en": "Mega Clefable"])
        let clefable = mon(36, mega: "mega")
        XCTAssertEqual(shown(clefable, .ko), "메가픽시")
        XCTAssertEqual(shown(clefable, .es), "Mega-Clefable")
        XCTAssertEqual(shown(clefable, .de), "Mega-Pixi")
    }

    // The own names are invented spellings that composing from the species name could never give.
    func test_Given_Mega_Charizard_X_with_own_names_unlike_the_composed_ones_When_shown_Then_they_are_used_as_is() async throws {
        try await loadMega(6, "mega-x", ["en": "Mega Charizard X", "ko": "메가리자몽 고유X", "es": "Charizard Mega Propio X",
                                         "de": "Eigen-Mega-Glurak X"])
        for named in [true, false] {
            let zard = mon(6, mega: "mega-x", named: named)
            XCTAssertEqual(shown(zard, .ko), "메가리자몽 고유X", "species named: \(named)")
            XCTAssertEqual(shown(zard, .es), "Charizard Mega Propio X", "species named: \(named)")
            XCTAssertEqual(shown(zard, .de), "Eigen-Mega-Glurak X", "species named: \(named)")
        }
    }

    func test_Given_Gigantamax_forms_with_own_fr_and_de_names_When_shown_with_a_known_species_name_Then_they_are_used_as_is() async throws {
        await load(Gigantamax.nameResource(try gmax(6)), ["en": "Gigantamax Charizard", "fr": "Dracaufeu Forme Inventée"])
        await load(Gigantamax.nameResource(try gmax(25)), ["en": "Gigantamax Pikachu", "de": "Erfundenes-Riesen-Pikachu"])
        XCTAssertEqual(shown(mon(6, gmax: try gmax(6).value), .fr), "Dracaufeu Forme Inventée")
        XCTAssertEqual(shown(mon(25, gmax: try gmax(25).value), .de), "Erfundenes-Riesen-Pikachu")
    }

    func test_Given_the_male_and_female_Meowstic_megas_When_shown_in_Korean_Then_no_gender_word_leaks_in() async throws {
        try await loadMega(678, "male-mega", ["en": "Mega Meowstic"])
        try await loadMega(678, "female-mega", ["en": "Mega Meowstic"])
        XCTAssertEqual(shown(mon(678, mega: "male-mega", gender: .male), .ko), "메가냐오닉스")
        XCTAssertEqual(shown(mon(678, mega: "female-mega", gender: .female), .ko), "메가냐오닉스")
    }

    func test_Given_Mega_Floette_and_original_Magearna_When_shown_in_Korean_Then_only_the_word_and_species_name_show() async throws {
        try await loadMega(670, "mega", ["en": "Mega Floette"])
        try await loadMega(801, "original-mega", ["en": "Mega Magearna"])
        XCTAssertEqual(shown(mon(670, mega: "mega"), .ko), "메가플라엣테")
        XCTAssertEqual(shown(mon(801, mega: "original-mega", form: "original"), .ko), "메가마기아나")
    }

    func test_Given_the_three_Tatsugiri_megas_When_shown_in_Korean_Then_no_look_word_leaks_in() async throws {
        for look in ["curly", "droopy", "stretchy"] {
            try await loadMega(978, "\(look)-mega", ["en": "Mega Tatsugiri"])
            XCTAssertEqual(shown(mon(978, mega: "\(look)-mega", form: look), .ko), "메가싸리용", look)
        }
    }

    // MARK: AC2 Primal

    func test_Given_Primal_Kyogre_with_only_bare_form_names_When_shown_Then_ko_ja_es_name_the_species_as_primal() async throws {
        try await loadMega(382, "primal", ["en": "Primal Kyogre", "ko": "원시회귀의 모습", "ja": "ゲンシカイキのすがた", "es": "Forma primigenia"])
        let kyogre = mon(382, mega: "primal")
        XCTAssertEqual(shown(kyogre, .ko), "원시가이오가")
        XCTAssertEqual(shown(kyogre, .ja), "ゲンシカイオーガ")
        XCTAssertEqual(shown(kyogre, .es), "Kyogre Primigenio")
        XCTAssertEqual(shown(kyogre, .en), "Primal Kyogre")
    }

    func test_Given_Primal_Groudon_with_only_bare_form_names_When_shown_Then_ko_ja_es_name_the_species_as_primal() async throws {
        try await loadMega(383, "primal", ["en": "Primal Groudon", "ko": "원시회귀의 모습", "ja": "ゲンシカイキのすがた", "es": "Forma primigenia"])
        let groudon = mon(383, mega: "primal")
        XCTAssertEqual(shown(groudon, .ko), "원시그란돈")
        XCTAssertEqual(shown(groudon, .ja), "ゲンシグラードン")
        XCTAssertEqual(shown(groudon, .es), "Groudon Primigenio")
        XCTAssertEqual(shown(groudon, .en), "Primal Groudon")
    }

    // MARK: AC3 Gigantamax in Spanish

    func test_Given_Gigantamax_forms_without_es_names_When_shown_in_Spanish_Then_species_name_then_Gigamax() async throws {
        await load(Gigantamax.nameResource(try gmax(6)), ["en": "Gigantamax Charizard", "de": "Gigadynamax-Glurak"])
        await load(Gigantamax.nameResource(try gmax(25)), ["en": "Gigantamax Pikachu"])
        XCTAssertEqual(shown(mon(6, gmax: try gmax(6).value), .es), "Charizard Gigamax")
        XCTAssertEqual(shown(mon(25, gmax: try gmax(25).value), .es), "Pikachu Gigamax")
    }

    // MARK: Japanese Gigantamax (PokéAPI has only a form name there)

    /// Through the real client, so `form_names` is merged the way the app does it.
    private func loadFormNameOnly(_ entry: GigantamaxEntry, code: String, formName: String, english: String) async {
        let resource = Gigantamax.nameResource(entry)
        let client = PokemonNameClient(directory: nil, fetch: { url in
            guard url.lastPathComponent == resource.name else { throw URLError(.badServerResponse) }
            return try JSONSerialization.data(withJSONObject: [
                "form_names": [["language": ["name": code], "name": formName]],
                "names": [["language": ["name": "en"], "name": english]],
            ])
        })
        let loaded = await PokemonNameDisplayStore.shared.load(resource, provider: client)
        XCTAssertTrue(loaded)
        addTeardownBlock { _ = await PokemonNameDisplayStore.shared.load(resource, provider: FixedNames(value: [:])) }
    }

    func test_Given_Japanese_Gigantamax_values_that_are_only_a_form_name_When_two_species_are_shown_Then_each_names_its_species() async throws {
        await loadFormNameOnly(try gmax(6), code: "ja-Hrkt", formName: "つくりもののすがた", english: "Gigantamax Charizard")
        await loadFormNameOnly(try gmax(25), code: "ja", formName: "つくりもののすがた", english: "Gigantamax Pikachu")
        let zard = shown(mon(6, gmax: try gmax(6).value), .ja)
        let pika = shown(mon(25, gmax: try gmax(25).value), .ja)
        XCTAssertEqual(zard, "キョダイマックスリザードン")
        XCTAssertEqual(pika, "キョダイマックスピカチュウ")
        XCTAssertNotEqual(zard, pika)
    }

    func test_Given_both_Toxtricity_looks_with_only_a_Japanese_form_name_When_shown_Then_both_name_the_species() async throws {
        let entries = Gigantamax.entries(speciesID: 849)
        XCTAssertEqual(entries.count, 2)
        for entry in entries {
            let look = try XCTUnwrap(entry.baseForm).rawValue
            await loadFormNameOnly(entry, code: "ja-Hrkt", formName: "つくりもの\(look)", english: "Gigantamax Toxtricity")
            XCTAssertEqual(shown(mon(849, gmax: entry.value, form: look, from: 848), .ja), "キョダイマックスストリンダー", look)
        }
    }

    // MARK: AC4 failure paths

    func test_Given_no_species_name_but_loaded_form_names_When_shown_Then_the_English_name_is_shown() async throws {
        try await loadMega(26, "mega-x", ["en": "Mega Raichu X"])
        try await loadMega(382, "primal", ["en": "Primal Kyogre", "ko": "원시회귀의 모습"])
        await load(Gigantamax.nameResource(try gmax(6)), ["en": "Gigantamax Charizard"])
        for language in [AppLanguage.ko, .es, .de] {
            XCTAssertEqual(shown(mon(26, mega: "mega-x", named: false), language), "Mega Raichu X", "\(language)")
        }
        XCTAssertEqual(shown(mon(382, mega: "primal", named: false), .ko), "Primal Kyogre")
        XCTAssertEqual(shown(mon(6, gmax: try gmax(6).value, named: false), .ko), "Gigantamax Charizard")
        XCTAssertEqual(shown(mon(6, gmax: try gmax(6).value, named: false), .es), "Gigantamax Charizard")
    }

    func test_Given_nothing_loaded_When_shown_in_Korean_Then_the_identifier_is_shown() async throws {
        try await loadMega(26, "mega-x", [:])
        XCTAssertEqual(shown(mon(26, mega: "mega-x", named: false), .ko), "Mega X")
    }

    func test_Given_the_Pokedex_species_name_is_only_a_number_When_labelling_the_mega_slot_Then_the_English_name_is_shown() async throws {
        try await loadMega(26, "mega-x", ["en": "Mega Raichu X"])
        let label = SpecialEntry.mega(try mega(26, "mega-x")).label(language: .ko, speciesName: "#26")
        XCTAssertEqual(label, "Mega Raichu X")
    }

    // MARK: AC5 every place uses the same rule

    func test_Given_boxed_mega_and_gmax_individuals_When_the_box_names_them_Then_it_uses_the_same_rule() async throws {
        try await loadMega(359, "mega-z", ["en": "Mega Absol Z"])
        await load(Gigantamax.nameResource(try gmax(25)), ["en": "Gigantamax Pikachu"])
        var state = CompanionState()
        var box = Box()
        box.mons = [mon(359, id: "a", mega: "mega-z"), mon(25, id: "p", gmax: try gmax(25).value)]
        state.boxes = [box]
        XCTAssertEqual(BoxGrid.displayName(for: "a", in: state, language: .ko), "메가앱솔Z")
        XCTAssertEqual(BoxGrid.displayName(for: "p", in: state, language: .es), "Pikachu Gigamax")
    }

    func test_Given_the_Pokedex_slots_of_mega_primal_and_gmax_When_labelled_Then_they_use_the_same_rule() async throws {
        try await loadMega(36, "mega", ["en": "Mega Clefable"])
        try await loadMega(383, "primal", ["en": "Primal Groudon", "ko": "원시회귀의 모습"])
        await load(Gigantamax.nameResource(try gmax(6)), ["en": "Gigantamax Charizard"])
        XCTAssertEqual(SpecialEntry.mega(try mega(36, "mega")).label(language: .ko, speciesName: "픽시"), "메가픽시")
        XCTAssertEqual(SpecialEntry.mega(try mega(36, "mega")).label(language: .de, speciesName: "Pixi"), "Mega-Pixi")
        XCTAssertEqual(SpecialEntry.mega(try mega(383, "primal")).label(language: .ko, speciesName: "그란돈"), "원시그란돈")
        XCTAssertEqual(SpecialEntry.gmax(try gmax(6)).label(language: .es, speciesName: "Charizard"), "Charizard Gigamax")
    }

    func test_Given_a_mega_representative_When_the_home_title_is_read_Then_it_uses_the_same_rule() async throws {
        try await loadMega(26, "mega-x", ["en": "Mega Raichu X"])
        let s = try store(rep: mon(26, mega: "mega-x"), language: .ko)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<100 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(s.currentLine)
        XCTAssertEqual(s.displayName, "메가라이츄X")
    }

    func test_Given_a_Korean_player_When_Raichu_Mega_Evolves_and_reverts_Then_both_notifications_say_the_Korean_mega_name() async throws {
        try await loadMega(26, "mega-x", ["en": "Mega Raichu X"])
        let s = try store(rep: mon(26), language: .ko, inventory: ["raichunite-x": 1])
        XCTAssertTrue(s.giveMegaStone(MegaStone("raichunite-x"), to: "m"))
        let sent = SentNotifications()
        s.companionNotificationSink = { _, body in sent.bodies.append(body) }
        XCTAssertTrue(s.megaEvolve("m", to: try mega(26, "mega-x")))
        XCTAssertTrue(s.revertMega("m"))
        XCTAssertEqual(sent.bodies.count, 2)
        for body in sent.bodies {
            XCTAssertTrue(body.contains("메가라이츄X"), body)
            XCTAssertFalse(body.contains("Mega"), body)
        }
    }
}
