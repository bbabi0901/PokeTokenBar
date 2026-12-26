import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #88 (Gigantamax: Max Soup toggle, 34 forms, exclusive with Mega).
// Decisions D6, D7, D22, D36, D47, D48 in docs/fork/v2-design.md.
//
// Ground truth comes from PokeAPI, fetched once with curl (2026-12-21):
//   `pokemon?limit=2000` names ending -gmax -> exactly 34; `pokemon/{name}` -> id (= pokemonID), `species.url`
//   (species id), `forms[0]` (= formID, the `pokemon-form` holding the localized names) and the types;
//   `pokemon-form/10365` -> Gigantamax Charizard names (en / fr / de only; ko and ja have no full name there).
//   Form-split species: toxtricity-amped-gmax 10219 / toxtricity-low-key-gmax 10228 (pokemon 849 / 10184, forms 849 / 10343),
//   urshifu-single-strike-gmax 10226 / urshifu-rapid-strike-gmax 10227 (pokemon 892 / 10191, forms 892 / 10360).
//
// New interface these tests assume (see report):
//   Core/Gigantamax.swift
//     struct GigantamaxEntry: Equatable, Sendable {
//         let speciesID: Int            // the base species of the individual
//         let value: String             // species-relative PokeAPI suffix, saved as MonState.gmax: "gmax", "amped-gmax", "rapid-strike-gmax"
//         let pokemonID: Int            // PokeAPI `pokemon` variety (sprites, details, types)
//         let formID: Int               // PokeAPI `pokemon-form` (localized names)
//         let baseForm: PokemonForm?    // look the individual must have (Toxtricity amped / low-key, Urshifu single-strike / rapid-strike); else nil
//         // (no custom init: the memberwise one, in this field order)
//     }
//     enum Gigantamax {
//         static let catalog: [GigantamaxEntry]                            // the 34 entries, PokeAPI order
//         static func entries(speciesID: Int) -> [GigantamaxEntry]
//         static func entry(pokemonID: Int) -> GigantamaxEntry?
//         static func entry(speciesID: Int, value: String) -> GigantamaxEntry?
//         static let soupItemName: String                                  // "max-soup" = the inventory key
//         static let soupBasePrice: Int                                    // 1_250_000_000 (D56)
//         static let soupSpriteName: String                                // "max-mushrooms" (PokeAPI item sprite)
//         static func soupName(_ language: AppLanguage) -> String          // 8 languages written by hand: en "Max Soup", ko "다이스프", ja "ダイスープ"
//         static func nameResource(_ entry: GigantamaxEntry) -> PokemonNameResource   // kind .gmaxForm ("pokemon-form-gmax", path "pokemon-form"), name String(formID)
//         @MainActor static func label(_ entry: GigantamaxEntry, language: AppLanguage, names: PokemonNameDisplayStore = .shared) -> String
//     }
//   Core/PokemonForm.swift  catalog gains the split looks: 849 [amped (formID 849), low-key (10343, pokemonID 10184)],
//     892 [single-strike (892), rapid-strike (10360, pokemonID 10191)]; lineForms(baseID: 848 / 891) carry them (Toxel / Kubfu lines).
//     PokemonForm.gmaxLook(_ value: String) -> PokemonForm   // like megaLook: travels through the sprite loaders in the `form` slot, never saved
//     PokemonForm.assetName / staticAssetName answer the entry's pokemonID for a gmax look.
//   Core/CompanionModel.swift
//     MonState.gmax: String?                    // GigantamaxEntry.value, saved with the individual (key "gmax"); absent in old saves
//     MonState.gmaxEntry: GigantamaxEntry?      // what `gmax` names for this individual's species / look; nil for unknown or foreign values
//     CompanionState.gmaxSeen: Set<Int>         // pokemonIDs of the gmax forms an individual has been in (Pokédex slot), key "gmaxSeen"
//     CompanionState.maxSoupCount: Int          // inventory[Gigantamax.soupItemName] ?? 0
//     CompanionState.gigantamaxOption(forIndividual id: String) -> GigantamaxEntry?
//         // non-nil only if soup >= 1, the individual is not gmax, not mega, its species / look has an entry and it is not a regional form
//     CompanionState.megaOptions(forIndividual:) returns [] while the individual is gmax
//     ShopEntry.maxSoup                          // always in shopEntries(for: .evolutionItems) (no Pokédex condition), never under .basic
//   Core/Gigantamax store extension (CompanionStore)
//     var maxSoupCount: Int; var maxSoupPrice: Int; var canBuyMaxSoup: Bool; @discardableResult func buyMaxSoup() -> Bool
//     (price(of: ShopEntry.maxSoup) answers it too; several can be owned, only the wallet decides)
//     func canGigantamax(_ instanceID: String, to entry: GigantamaxEntry) -> Bool
//     @discardableResult func gigantamax(_ instanceID: String, to entry: GigantamaxEntry) -> Bool   // consumes 1 soup; false = nothing changed
//     @discardableResult func revertGigantamax(_ instanceID: String) -> Bool                        // consumes 1 soup; false (soup 0 / not gmax) = nothing changed
//     func loadGigantamaxDetails(_ entry: GigantamaxEntry) async; func gigantamaxDetails(_ entry: GigantamaxEntry) -> PokemonDetails?
//     gigantamax() inserts entry.pokemonID into state.gmaxSeen; revert never removes it.
//     megaEvolve(_:to:) fails while the individual is gmax; item evolution fails while gmax (itemTargets isEligible false).
//   Core/PokeAPIClient.swift  PokemonDetailProviding gains the REQUIREMENT
//       func pokemonDetails(gmaxPokemonID: Int, speciesID: Int) async throws -> PokemonDetails   (protocol-extension default forwards to speciesID)
//   Core/PartyStrip.swift / Core/BoxGrid.swift  Kind gains `gigantamax` and `revertGigantamax` (stay Hashable). A plain eligible individual
//     gets `gigantamax` only while soup >= 1; a gmax individual gets `revertGigantamax` only while soup >= 1 (and no mega buttons);
//     with soup 0 neither shows. The controllers' perform(_:) runs them through the store.
//   Core/HomePartyMenu.swift  HomePartyRow.gmax: String? (the valid MonState.gmaxEntry value, else nil); types of a gmax row = gigantamaxDetails.
//   Core/Localization.swift  L.partyGigantamax (en "Gigantamax"); the revert button reuses the "Revert" wording (en "Revert").
//   UI/SpriteLoader.swift  SpriteStore.spriteURL(... back:, mega: String? = nil, gmax: String? = nil) and cacheKey(... gmax:): a valid gmax value
//     of the species uses the entry's pokemonID for gif and png, front / back / shiny; unknown or foreign values draw the plain species.
//   UI/ShopView.swift / BagView.swift  the [Evolution Items] tab shows "Max Soup" in the Other group (shop row; bag row with count while >= 1).
//   Existing Tests/PokeTokenBarTests/SaveTransferTests.swift lists save fields by kind ("megaSeen" is progress): `gmaxSeen` belongs there too.
//   Not asserted (visual): a large sprite (Corviknight gmax 247x144) fitting its box cell; the ko / ja composed name ("거다이맥스 리자몽")
//     because PokeAPI has no ko / ja full name for the gmax forms (labels there are only asserted non-empty).

private let gmaxEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let gBillion = 1_000_000_000
private let gSpriteBase = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon"
private let gGifBase = "\(gSpriteBase)/versions/generation-v/black-white/animated"

private struct GRow {
    let species: Int, value: String, pokemonID: Int, formID: Int, types: [String], baseForm: String?
}
private func g(_ s: Int, _ v: String, _ p: Int, _ f: Int, _ t: [String], _ base: String?) -> GRow {
    GRow(species: s, value: v, pokemonID: p, formID: f, types: t, baseForm: base)
}

/// All 34 PokeAPI -gmax varieties.
private let gmaxRows: [GRow] = [
    g(3, "gmax", 10195, 10364, ["grass","poison"], nil),
    g(6, "gmax", 10196, 10365, ["fire","flying"], nil),
    g(9, "gmax", 10197, 10366, ["water"], nil),
    g(12, "gmax", 10198, 10367, ["bug","flying"], nil),
    g(25, "gmax", 10199, 10368, ["electric"], nil),
    g(52, "gmax", 10200, 10369, ["normal"], nil),
    g(68, "gmax", 10201, 10370, ["fighting"], nil),
    g(94, "gmax", 10202, 10371, ["ghost","poison"], nil),
    g(99, "gmax", 10203, 10372, ["water"], nil),
    g(131, "gmax", 10204, 10373, ["water","ice"], nil),
    g(133, "gmax", 10205, 10374, ["normal"], nil),
    g(143, "gmax", 10206, 10375, ["normal"], nil),
    g(569, "gmax", 10207, 10376, ["poison"], nil),
    g(809, "gmax", 10208, 10377, ["steel"], nil),
    g(812, "gmax", 10209, 10378, ["grass"], nil),
    g(815, "gmax", 10210, 10379, ["fire"], nil),
    g(818, "gmax", 10211, 10380, ["water"], nil),
    g(823, "gmax", 10212, 10381, ["flying","steel"], nil),
    g(826, "gmax", 10213, 10382, ["bug","psychic"], nil),
    g(834, "gmax", 10214, 10383, ["water","rock"], nil),
    g(839, "gmax", 10215, 10384, ["rock","fire"], nil),
    g(841, "gmax", 10216, 10385, ["grass","dragon"], nil),
    g(842, "gmax", 10217, 10386, ["grass","dragon"], nil),
    g(844, "gmax", 10218, 10387, ["ground"], nil),
    g(849, "amped-gmax", 10219, 10388, ["electric","poison"], "amped"),
    g(849, "low-key-gmax", 10228, 10397, ["electric","poison"], "low-key"),
    g(851, "gmax", 10220, 10389, ["fire","bug"], nil),
    g(858, "gmax", 10221, 10390, ["psychic","fairy"], nil),
    g(861, "gmax", 10222, 10391, ["dark","fairy"], nil),
    g(869, "gmax", 10223, 10392, ["fairy"], nil),
    g(879, "gmax", 10224, 10393, ["steel"], nil),
    g(884, "gmax", 10225, 10394, ["steel","dragon"], nil),
    g(892, "single-strike-gmax", 10226, 10395, ["fighting","dark"], "single-strike"),
    g(892, "rapid-strike-gmax", 10227, 10396, ["fighting","water"], "rapid-strike"),
]

private func gentry(_ pokemonID: Int, file: StaticString = #filePath, line: UInt = #line) throws -> GigantamaxEntry {
    try XCTUnwrap(Gigantamax.entry(pokemonID: pokemonID), "no gmax entry \(pokemonID)", file: file, line: line)
}

private func mentry(_ pokemonID: Int, file: StaticString = #filePath, line: UInt = #line) throws -> MegaEntry {
    try XCTUnwrap(MegaEvolutions.entry(pokemonID: pokemonID), "no mega entry \(pokemonID)", file: file, line: line)
}

private let soup = "max-soup"

// MARK: Fakes

private func gnode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }

private let glines: [Int: EvoLine] = [
    4: EvoLine(baseID: 4, tree: gnode(4, [gnode(5, [gnode(6)])]), rarity: .common,
               names: [4: ["en": "Charmander"], 5: ["en": "Charmeleon"], 6: ["en": "Charizard"]]),
    52: EvoLine(baseID: 52, tree: gnode(52, [gnode(53)]), rarity: .common, names: [52: ["en": "Meowth"], 53: ["en": "Persian"]]),
    848: EvoLine(baseID: 848, tree: gnode(848, [gnode(849)]), rarity: .common,
                 names: [848: ["en": "Toxel"], 849: ["en": "Toxtricity"]]),
    133: EvoLine(baseID: 133, tree: gnode(133, [gnode(134), gnode(135), gnode(136)]), rarity: .common,
                 names: [133: ["en": "Eevee"], 134: ["en": "Vaporeon"], 135: ["en": "Jolteon"], 136: ["en": "Flareon"]]),
]

private struct GmaxProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let line = glines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Answers by argument: the species and each gmax variety have their own types; every request is recorded.
private actor GmaxDetails: PokemonDetailProviding {
    private(set) var requests: [String] = []
    private static let speciesTypes: [Int: [String]] = [6: ["fire", "flying"], 892: ["fighting"], 25: ["electric"]]
    private static let gmaxTypes: [Int: [String]] = Dictionary(uniqueKeysWithValues: gmaxRows.map { ($0.pokemonID, $0.types) })

    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        requests.append("species:\(speciesID)")
        guard let types = Self.speciesTypes[speciesID] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: "s\(speciesID)", height: 17, weight: 905, baseExperience: 240,
                              genderRate: 1, types: types, baseStats: ["hp": 78], abilities: [])
    }

    func pokemonDetails(gmaxPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
        requests.append("gmax:\(gmaxPokemonID)")
        guard let types = Self.gmaxTypes[gmaxPokemonID] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: "g\(gmaxPokemonID)", height: 17, weight: 905, baseExperience: 240,
                              genderRate: 1, types: types, baseStats: ["hp": 78], abilities: [])
    }
}

private struct GmaxOfflineDetails: PokemonDetailProviding {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
    func pokemonDetails(gmaxPokemonID: Int, speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
}

/// PokeAPI `pokemon-form/10365` as the name client decodes it (real languages and texts, trimmed).
private func gmaxFormServer() -> @Sendable (URL) async throws -> Data {
    { url in
        func entries(_ byCode: [String: String]) -> String {
            byCode.map { #"{"language":{"name":"\#($0.key)"},"name":"\#($0.value)"}"# }.joined(separator: ",")
        }
        guard url.lastPathComponent == "10365", url.path.contains("pokemon-form") else { throw URLError(.fileDoesNotExist) }
        let names = entries(["fr": "Dracaufeu Gigamax", "de": "Gigadynamax-Glurak", "en": "Gigantamax Charizard"])
        let formNames = entries(["ja-hrkt": "キョダイマックスのすがた", "fr": "Forme Gigamax", "de": "Gigadynamax-Form",
                                 "en": "Gigantamax Form", "ja": "キョダイマックスのすがた"])
        return Data(#"{"names":[\#(names)],"form_names":[\#(formNames)]}"#.utf8)
    }
}

@MainActor
final class GigantamaxScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func mon(_ id: String, base: Int, path: [Int]? = nil, planned: [Int]? = nil, form: String? = nil, gmax: String? = nil,
                     mega: String? = nil, shiny: Bool = false, level: Int? = nil) -> MonState {
        let path = path ?? [base]
        var m = MonState(baseID: base, pathIDs: path, plannedPathIDs: planned ?? path, stageIndex: path.count - 1, usedAtStage: 0,
                         rarity: .common, totalForms: path.count, isShiny: shiny, form: form.map { PokemonForm($0) })
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.experienceTokens = 0
        if let level {
            m.profile?.level = level
            m.profile?.experienceTokens = tokensAt(level: level, species: path.last!)
        }
        m.gmax = gmax
        m.mega = mega
        return m
    }

    /// A Pikachu representative "rep", `party` after it, `box` in the first box.
    private func makeState(party: [MonState] = [], box: [MonState] = [], inventory: [String: Int] = [:],
                           used: Int = 0, rep: MonState? = nil) -> CompanionState {
        var state = CompanionState()
        state.language = .en
        state.usedSinceInstall = used
        state.inventory = inventory
        let lead = rep ?? mon("rep", base: 25)
        state.party = [PartySlot(id: lead.profile!.instanceID, mon: lead)]
            + party.map { PartySlot(id: $0.profile!.instanceID, mon: $0) }
        state.representativeID = lead.profile!.instanceID
        var b = Box()
        b.mons = box
        state.boxes = [b]
        return state
    }

    private func fileAndDefaults() throws -> (URL, UserDefaults) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gmax-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let suite = "gmax-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(1.0, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return (dir.appendingPathComponent("companion-state.json"), defaults)
    }

    private func open(file: URL, defaults: UserDefaults, seed: UInt64 = 7,
                      details: (any PokemonDetailProviding)? = nil) -> CompanionStore {
        CompanionStore(provider: GmaxProvider(), detailProvider: details, clock: { gmaxEpoch }, fileURL: file,
                       rng: SeededRNG(seed: seed), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func store(_ state: CompanionState, details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        let (file, defaults) = try fileAndDefaults()
        try JSONEncoder().encode(state).write(to: file)
        return open(file: file, defaults: defaults, details: details)
    }

    private func boxKinds(_ actions: [BoxGridAction]) -> [BoxGridAction.Kind] { actions.map(\.kind) }
    private func partyKinds(_ id: String, _ state: CompanionState) -> [PartyStripAction.Kind] {
        PartyStrip.actions(for: id, in: state).map(\.kind)
    }

    private func isMegaKind(_ k: PartyStripAction.Kind) -> Bool { if case .megaEvolve = k { true } else { k == .revertMega } }

    // MARK: AC1 catalog

    func test_Given_the_catalog_When_reading_every_PokeAPI_gmax_variety_Then_all_34_are_there_with_species_value_ids_and_look() throws {
        XCTAssertEqual(gmaxRows.count, 34)
        XCTAssertEqual(Gigantamax.catalog.count, 34)
        XCTAssertEqual(Set(Gigantamax.catalog.map(\.pokemonID)).count, 34, "every variety once")
        XCTAssertEqual(Set(Gigantamax.catalog.map(\.formID)).count, 34)
        for row in gmaxRows {
            let e = try gentry(row.pokemonID)
            XCTAssertEqual(e.speciesID, row.species, "\(row.pokemonID)")
            XCTAssertEqual(e.value, row.value, "\(row.pokemonID)")
            XCTAssertEqual(e.formID, row.formID, "\(row.pokemonID)")
            XCTAssertEqual(e.baseForm, row.baseForm.map { PokemonForm($0) }, "\(row.pokemonID)")
            XCTAssertEqual(Gigantamax.entry(speciesID: row.species, value: row.value), e)
            XCTAssertTrue(Gigantamax.entries(speciesID: row.species).contains(e))
            XCTAssertTrue((1...1025).contains(e.speciesID), "no species outside #1025")
        }
        XCTAssertNil(Gigantamax.entry(speciesID: 6, value: "gmax-q"))
        XCTAssertNil(Gigantamax.entry(speciesID: 25, value: "amped-gmax"))
        XCTAssertNil(Gigantamax.entry(pokemonID: 10034), "a mega is not a gmax")
        XCTAssertEqual(Gigantamax.entries(speciesID: 445), [], "Garchomp has no gmax")
    }

    func test_Given_Charizard_Pikachu_Eevee_and_Corviknight_When_reading_the_catalog_Then_each_has_its_own_variety_id() throws {
        XCTAssertEqual(try XCTUnwrap(Gigantamax.entry(speciesID: 6, value: "gmax")).pokemonID, 10196)
        XCTAssertEqual(try XCTUnwrap(Gigantamax.entry(speciesID: 25, value: "gmax")).pokemonID, 10199)
        XCTAssertEqual(try XCTUnwrap(Gigantamax.entry(speciesID: 133, value: "gmax")).pokemonID, 10205)
        XCTAssertEqual(try XCTUnwrap(Gigantamax.entry(speciesID: 823, value: "gmax")).pokemonID, 10212)
        XCTAssertNil(try XCTUnwrap(Gigantamax.entry(speciesID: 6, value: "gmax")).baseForm)
    }

    func test_Given_Toxtricity_and_Urshifu_When_reading_the_catalog_Then_each_gmax_is_bound_to_its_own_look() throws {
        XCTAssertEqual(Gigantamax.entries(speciesID: 849).map(\.pokemonID), [10219, 10228])
        XCTAssertEqual(Gigantamax.entries(speciesID: 849).map(\.baseForm), [PokemonForm("amped"), PokemonForm("low-key")])
        XCTAssertEqual(Gigantamax.entries(speciesID: 892).map(\.pokemonID), [10226, 10227])
        XCTAssertEqual(Gigantamax.entries(speciesID: 892).map(\.baseForm), [PokemonForm("single-strike"), PokemonForm("rapid-strike")])
        XCTAssertEqual(Gigantamax.entries(speciesID: 849).map(\.formID), [10388, 10397])
        XCTAssertEqual(Gigantamax.entries(speciesID: 892).map(\.formID), [10395, 10396])
    }

    func test_Given_the_form_catalog_When_listing_Toxtricity_and_Urshifu_forms_Then_the_split_looks_exist_and_no_gmax_value_is_a_PokemonForm() {
        XCTAssertEqual(PokemonForm.forms(speciesID: 849), [PokemonForm("amped"), PokemonForm("low-key")])
        XCTAssertEqual(PokemonForm.forms(speciesID: 892), [PokemonForm("single-strike"), PokemonForm("rapid-strike")])
        XCTAssertEqual(PokemonForm.entries(speciesID: 849).map(\.formID), [849, 10343])
        XCTAssertEqual(PokemonForm.entries(speciesID: 849).map(\.pokemonID), [nil, 10184])
        XCTAssertEqual(PokemonForm.entries(speciesID: 892).map(\.formID), [892, 10360])
        XCTAssertEqual(PokemonForm.entries(speciesID: 892).map(\.pokemonID), [nil, 10191])
        XCTAssertTrue(PokemonForm.lineForms(baseID: 848).contains(PokemonForm("low-key")), "the Toxel line carries them")
        XCTAssertTrue(PokemonForm.lineForms(baseID: 891).contains(PokemonForm("rapid-strike")), "the Kubfu line carries them")
        let values = Set(Gigantamax.catalog.map(\.value))
        XCTAssertTrue(PokemonForm.catalog.values.joined().allSatisfy { !values.contains($0.form.rawValue) })
    }

    func test_Given_the_Max_Soup_When_reading_name_price_and_sprite_Then_8_languages_resolve_and_the_icon_is_max_mushrooms() {
        XCTAssertEqual(Gigantamax.soupItemName, "max-soup")
        XCTAssertEqual(Gigantamax.soupBasePrice, 1_250_000_000)
        XCTAssertEqual(Gigantamax.soupSpriteName, "max-mushrooms")
        XCTAssertEqual(Gigantamax.soupName(.en), "Max Soup")
        XCTAssertEqual(Gigantamax.soupName(.ko), "다이스프")
        XCTAssertEqual(Gigantamax.soupName(.ja), "ダイスープ")
        for language in AppLanguage.allCases { XCTAssertFalse(Gigantamax.soupName(language).isEmpty, "\(language)") }
        XCTAssertNotEqual(Gigantamax.soupName(.en), Gigantamax.soupName(.ko))
        XCTAssertNotEqual(Gigantamax.soupName(.ja), Gigantamax.soupName(.ko))
    }

    // MARK: AC2 shop

    func test_Given_an_empty_Pokedex_When_listing_the_shop_Then_Max_Soup_is_in_the_Evolution_tab_and_not_in_Basic() throws {
        let s = try store(makeState(used: 30 * gBillion))
        XCTAssertTrue(s.shopEntries(for: .evolutionItems).contains(.maxSoup))
        XCTAssertFalse(s.shopEntries(for: .basic).contains(.maxSoup))
        XCTAssertEqual(s.maxSoupCount, 0)
    }

    func test_Given_3B_tokens_When_buying_Max_Soup_Then_it_costs_1_25B_and_a_second_fits_but_a_third_does_not() throws {
        let s = try store(makeState(used: 3 * gBillion))
        XCTAssertEqual(s.maxSoupPrice, 1_250_000_000)
        XCTAssertEqual(s.price(of: ShopEntry.maxSoup), 1_250_000_000)
        XCTAssertTrue(s.canBuyMaxSoup)
        XCTAssertTrue(s.buyMaxSoup())
        XCTAssertEqual(s.availableTokens, 1_750_000_000)
        XCTAssertEqual(s.maxSoupCount, 1)
        XCTAssertEqual(s.state.inventory[soup], 1)
        XCTAssertTrue(s.buyMaxSoup(), "a consumable stacks while the wallet covers it")
        XCTAssertEqual(s.availableTokens, 500_000_000)
        XCTAssertFalse(s.buyMaxSoup(), "500M is short of the 1.25B price")
        XCTAssertEqual(s.maxSoupCount, 2)
        XCTAssertEqual(s.availableTokens, 500_000_000)
    }

    func test_Given_5B_tokens_When_buying_Max_Soup_three_times_Then_it_stacks_to_3_and_the_shop_still_sells_it() throws {
        let s = try store(makeState(used: 5 * gBillion))
        for _ in 0..<3 { XCTAssertTrue(s.buyMaxSoup()) }
        XCTAssertEqual(s.maxSoupCount, 3)
        XCTAssertEqual(s.availableTokens, 5 * gBillion - 3 * 1_250_000_000)
        XCTAssertTrue(s.shopEntries(for: .evolutionItems).contains(.maxSoup), "a consumable never leaves the shop")
        XCTAssertTrue(s.buyMaxSoup())
        XCTAssertEqual(s.maxSoupCount, 4)
        XCTAssertEqual(s.availableTokens, 0)
        XCTAssertFalse(s.canBuyMaxSoup)
    }

    func test_Given_1B_tokens_When_buying_Max_Soup_Then_it_fails_and_nothing_changes_and_exactly_the_price_works() throws {
        let s = try store(makeState(used: 1 * gBillion))
        XCTAssertFalse(s.canBuyMaxSoup)
        XCTAssertFalse(s.buyMaxSoup())
        XCTAssertEqual(s.availableTokens, 1 * gBillion)
        XCTAssertEqual(s.maxSoupCount, 0)
        XCTAssertTrue(s.shopEntries(for: .evolutionItems).contains(.maxSoup))
        let exact = try store(makeState(used: 1_250_000_000))
        XCTAssertTrue(exact.canBuyMaxSoup)
        XCTAssertTrue(exact.buyMaxSoup())
        XCTAssertEqual(exact.availableTokens, 0)
    }

    func test_Given_shop_difficulty_2_When_reading_the_Max_Soup_price_Then_it_is_1_25B_times_2() throws {
        let s = try store(makeState(used: 2 * gBillion))
        s.setShopDifficulty(2)
        XCTAssertEqual(s.maxSoupPrice, 2_500_000_000)
        XCTAssertEqual(s.price(of: ShopEntry.maxSoup), 2_500_000_000)
        XCTAssertFalse(s.canBuyMaxSoup)
        XCTAssertFalse(s.buyMaxSoup())
        XCTAssertEqual(s.availableTokens, 2 * gBillion)
        let rich = try store(makeState(used: 3 * gBillion))
        rich.setShopDifficulty(2)
        XCTAssertTrue(rich.buyMaxSoup())
        XCTAssertEqual(rich.availableTokens, 500_000_000)
    }

    // MARK: AC3 action row and toggle

    func test_Given_2_soups_and_a_party_Charizard_When_reading_the_action_row_Then_Gigantamax_shows_and_not_Revert_or_Mega() throws {
        let state = makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: [soup: 2])
        let k = partyKinds("zard", state)
        XCTAssertTrue(k.contains(.gigantamax))
        XCTAssertFalse(k.contains(.revertGigantamax))
        XCTAssertEqual(state.gigantamaxOption(forIndividual: "zard")?.pokemonID, 10196)
        XCTAssertTrue(k.contains(.makeRepresentative) && k.contains(.release), "the usual actions stay")
    }

    func test_Given_2_soups_When_pressing_Gigantamax_then_Revert_in_the_party_Then_the_mon_changes_and_changes_back_using_one_soup_each_time() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: [soup: 2]))
        let controller = PartyStripController(store: s)
        controller.select("zard")
        controller.perform(.gigantamax)
        XCTAssertEqual(s.state.individual(id: "zard")?.gmax, "gmax")
        XCTAssertEqual(s.state.individual(id: "zard")?.gmaxEntry?.pokemonID, 10196)
        XCTAssertEqual(s.state.individual(id: "zard")?.currentID, 6, "the species is unchanged")
        XCTAssertEqual(s.maxSoupCount, 1)
        let k = partyKinds("zard", s.state)
        XCTAssertTrue(k.contains(.revertGigantamax))
        XCTAssertFalse(k.contains(.gigantamax), "a gmax only offers Revert")
        if controller.selectedSlotID != "zard" { controller.select("zard") }
        controller.perform(.revertGigantamax)
        XCTAssertNil(s.state.individual(id: "zard")?.gmax)
        XCTAssertEqual(s.state.individual(id: "zard")?.currentID, 6)
        XCTAssertEqual(s.maxSoupCount, 0, "reverting costs a soup too (D7)")
        XCTAssertFalse(partyKinds("zard", s.state).contains(.gigantamax), "soup 0: no button")
    }

    func test_Given_a_boxed_Pikachu_and_1_soup_When_pressing_Gigantamax_in_the_box_Then_it_becomes_gmax_Pikachu_and_the_soup_is_gone() throws {
        let s = try store(makeState(box: [mon("boxed", base: 172, path: [172, 25])], inventory: [soup: 1]))
        XCTAssertEqual(boxKinds(BoxGrid.actions(for: "boxed", in: s.state)).filter { $0 == .gigantamax }.count, 1)
        let controller = BoxController(store: s)
        controller.select("boxed")
        controller.perform(.gigantamax)
        XCTAssertEqual(s.state.individual(id: "boxed")?.gmax, "gmax")
        XCTAssertEqual(s.state.individual(id: "boxed")?.gmaxEntry?.pokemonID, 10199)
        XCTAssertEqual(s.maxSoupCount, 0)
        XCTAssertFalse(boxKinds(BoxGrid.actions(for: "boxed", in: s.state)).contains(.revertGigantamax), "soup 0: no Revert either")
        XCTAssertFalse(boxKinds(BoxGrid.actions(for: "boxed", in: s.state)).contains(.gigantamax))
    }

    func test_Given_a_boxed_gmax_Pikachu_and_1_soup_When_pressing_Revert_in_the_box_Then_it_is_plain_again() throws {
        let s = try store(makeState(box: [mon("boxed", base: 172, path: [172, 25], gmax: "gmax")], inventory: [soup: 1]))
        let k = boxKinds(BoxGrid.actions(for: "boxed", in: s.state))
        XCTAssertTrue(k.contains(.revertGigantamax))
        XCTAssertFalse(k.contains(.gigantamax))
        let controller = BoxController(store: s)
        controller.select("boxed")
        controller.perform(.revertGigantamax)
        XCTAssertNil(s.state.individual(id: "boxed")?.gmax)
        XCTAssertEqual(s.maxSoupCount, 0)
    }

    func test_Given_3_soups_When_toggling_on_off_on_Then_each_press_costs_one_and_the_fourth_fails() throws {
        let s = try store(makeState(party: [mon("e", base: 133)], inventory: [soup: 3]))
        let eevee = try gentry(10205)
        XCTAssertTrue(s.gigantamax("e", to: eevee))
        XCTAssertEqual(s.maxSoupCount, 2)
        XCTAssertTrue(s.revertGigantamax("e"))
        XCTAssertEqual(s.maxSoupCount, 1)
        XCTAssertTrue(s.gigantamax("e", to: eevee))
        XCTAssertEqual(s.maxSoupCount, 0)
        XCTAssertEqual(s.state.individual(id: "e")?.gmax, "gmax")
        XCTAssertFalse(s.revertGigantamax("e"), "no soup left to turn back")
        XCTAssertEqual(s.state.individual(id: "e")?.gmax, "gmax")
        XCTAssertEqual(s.maxSoupCount, 0)
    }

    func test_Given_no_soup_When_reading_the_action_rows_Then_there_is_no_Gigantamax_or_Revert_button_and_a_gmax_mon_stays_gmax() throws {
        let plain = makeState(party: [mon("zard", base: 4, path: [4, 5, 6])])
        let isGmax = makeState(party: [mon("zard", base: 4, path: [4, 5, 6], gmax: "gmax")],
                               box: [mon("bz", base: 4, path: [4, 5, 6], gmax: "gmax")])
        for state in [plain, isGmax] {
            let k = partyKinds("zard", state)
            XCTAssertFalse(k.contains(.gigantamax) || k.contains(.revertGigantamax), "\(k)")
            XCTAssertNil(state.gigantamaxOption(forIndividual: "zard"))
        }
        XCTAssertFalse(boxKinds(BoxGrid.actions(for: "bz", in: isGmax)).contains(.revertGigantamax))
        let s = try store(isGmax)
        XCTAssertEqual(s.state.individual(id: "zard")?.gmax, "gmax", "soup 0 leaves a gmax individual as it is")
        XCTAssertEqual(s.state.individual(id: "zard")?.gmaxEntry?.pokemonID, 10196)
    }

    func test_Given_a_Charizard_Charizardite_X_and_soup_When_reading_the_action_row_Then_both_the_Mega_and_the_Gigantamax_buttons_show() throws {
        let state = makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: [soup: 1, "charizardite-x": 1])
        let k = partyKinds("zard", state)
        XCTAssertTrue(k.contains(.megaEvolve(10034)) && k.contains(.gigantamax))
    }

    // MARK: AC4 look

    func test_Given_Gigantamax_Charizard_When_requesting_sprites_Then_front_back_and_shiny_use_pokemonID_10196_and_plain_keys_are_unchanged() {
        func gif(shiny: Bool = false, back: Bool = false, gmax: String?) -> String {
            SpriteStore.spriteURL(speciesID: 6, animated: true, shiny: shiny, form: nil, back: back, gmax: gmax).absoluteString
        }
        XCTAssertEqual(gif(gmax: "gmax"), "\(gGifBase)/10196.gif")
        XCTAssertEqual(gif(back: true, gmax: "gmax"), "\(gGifBase)/back/10196.gif")
        XCTAssertEqual(gif(shiny: true, gmax: "gmax"), "\(gGifBase)/shiny/10196.gif")
        XCTAssertEqual(gif(shiny: true, back: true, gmax: "gmax"), "\(gGifBase)/back/shiny/10196.gif")
        XCTAssertEqual(gif(gmax: nil), "\(gGifBase)/6.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 6, animated: false, shiny: true, gmax: "gmax").absoluteString,
                       "\(gSpriteBase)/shiny/10196.png")
        // Other species ask for their own varieties.
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: true, shiny: false, gmax: "gmax").absoluteString, "\(gGifBase)/10199.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 823, animated: true, shiny: false, back: true, gmax: "gmax").absoluteString,
                       "\(gGifBase)/back/10212.gif")
        func key(shiny: Bool = false, back: Bool = false, animated: Bool = true, gmax: String? = nil) -> String {
            SpriteStore.cacheKey(speciesID: 6, animated: animated, shiny: shiny, form: nil, back: back, gmax: gmax)
        }
        let keys = [key(), key(gmax: "gmax"), key(shiny: true, gmax: "gmax"), key(back: true, gmax: "gmax"),
                    key(shiny: true, back: true, gmax: "gmax"), key(animated: false, gmax: "gmax"), key(shiny: true), key(back: true)]
        XCTAssertEqual(Set(keys).count, keys.count, "\(keys)")
        XCTAssertEqual(key(), "6-a")
        XCTAssertEqual(key(back: true), "6-back-a")
    }

    func test_Given_gmax_Toxtricity_and_Urshifu_of_each_look_When_requesting_sprites_Then_each_asks_for_its_own_variety() {
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 849, animated: true, shiny: false, gmax: "amped-gmax").absoluteString, "\(gGifBase)/10219.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 849, animated: true, shiny: false, gmax: "low-key-gmax").absoluteString, "\(gGifBase)/10228.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 892, animated: true, shiny: true, gmax: "single-strike-gmax").absoluteString,
                       "\(gGifBase)/shiny/10226.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 892, animated: true, shiny: true, gmax: "rapid-strike-gmax").absoluteString,
                       "\(gGifBase)/shiny/10227.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 892, animated: false, shiny: false, gmax: "rapid-strike-gmax").absoluteString,
                       "\(gSpriteBase)/10227.png")
        XCTAssertEqual(PokemonForm.assetName(speciesID: 6, form: PokemonForm.gmaxLook("gmax")), "10196")
        XCTAssertEqual(PokemonForm.staticAssetName(speciesID: 25, form: PokemonForm.gmaxLook("gmax")), "10199")
    }

    func test_Given_a_gmax_and_a_plain_Charizard_When_reading_party_and_box_models_Then_the_gmax_has_its_name_and_sprite_look() throws {
        let state = makeState(party: [mon("m", base: 4, path: [4, 5, 6], gmax: "gmax"), mon("p", base: 4, path: [4, 5, 6]),
                                      mon("sh", base: 172, path: [172, 25], gmax: "gmax", shiny: true)],
                              box: [mon("bm", base: 133, gmax: "gmax"), mon("bp", base: 133)])
        let zard = try gentry(10196), pika = try gentry(10199), eevee = try gentry(10205)
        func party(_ id: String) -> String { PartyStrip.displayName(for: state.party.first { $0.id == id }!, language: .en) }
        XCTAssertEqual(party("m"), Gigantamax.label(zard, language: .en))
        XCTAssertEqual(party("sh"), Gigantamax.label(pika, language: .en))
        XCTAssertNotEqual(party("m"), party("p"), "the plain one keeps its own name")
        XCTAssertNotEqual(party("m"), party("sh"))
        XCTAssertEqual(BoxGrid.displayName(for: "bm", in: state, language: .en), Gigantamax.label(eevee, language: .en))
        XCTAssertNotEqual(BoxGrid.displayName(for: "bm", in: state, language: .en), BoxGrid.displayName(for: "bp", in: state, language: .en))
        let cells = PartyStrip.cells(for: state)
        XCTAssertEqual(cells[1].kind, .mon(speciesID: 6, isShiny: false, form: PokemonForm.gmaxLook("gmax")))
        XCTAssertEqual(cells[2].kind, .mon(speciesID: 6, isShiny: false, form: nil))
        XCTAssertEqual(cells[3].kind, .mon(speciesID: 25, isShiny: true, form: PokemonForm.gmaxLook("gmax")))
        let box = BoxGrid.cells(forBoxAt: 0, in: state)
        XCTAssertEqual(box[0].kind, .mon(speciesID: 133, isShiny: false, form: PokemonForm.gmaxLook("gmax")))
        XCTAssertEqual(box[1].kind, .mon(speciesID: 133, isShiny: false, form: nil))
    }

    func test_Given_PokeAPI_form_names_When_labelling_Gigantamax_Charizard_Then_names_win_and_the_resource_is_its_own_form() async throws {
        let client = PokemonNameClient(directory: nil, fetch: gmaxFormServer())
        let names = PokemonNameDisplayStore()
        let resource = Gigantamax.nameResource(try gentry(10196))
        XCTAssertEqual(resource.name, "10365")
        XCTAssertEqual(resource.kind, .gmaxForm)
        XCTAssertNotEqual(Gigantamax.nameResource(try gentry(10199)), resource)
        let loaded = await names.load(resource, provider: client)
        XCTAssertTrue(loaded)
        let expected: [AppLanguage: String] = [.en: "Gigantamax Charizard", .fr: "Dracaufeu Gigamax", .de: "Gigadynamax-Glurak"]
        for (language, text) in expected {
            XCTAssertEqual(Gigantamax.label(try gentry(10196), language: language, names: names), text, "\(language)")
        }
        for language in AppLanguage.allCases {
            XCTAssertFalse(Gigantamax.label(try gentry(10196), language: language, names: names).isEmpty, "\(language)")
        }
        // Not loaded yet: never empty.
        XCTAssertFalse(Gigantamax.label(try gentry(10199), language: .en, names: names).isEmpty)
    }

    func test_Given_a_gmax_Urshifu_of_each_look_and_a_plain_Charizard_When_details_load_Then_each_row_shows_its_own_types_and_asks_the_right_variety() async throws {
        let details = GmaxDetails()
        let s = try store(makeState(party: [mon("single", base: 891, path: [891, 892], form: "single-strike", gmax: "single-strike-gmax"),
                                            mon("rapid", base: 891, path: [891, 892], form: "rapid-strike", gmax: "rapid-strike-gmax"),
                                            mon("plain", base: 4, path: [4, 5, 6]),
                                            mon("zg", base: 4, path: [4, 5, 6], gmax: "gmax")]), details: details)
        await s.loadGigantamaxDetails(try gentry(10226))
        await s.loadGigantamaxDetails(try gentry(10227))
        await s.loadGigantamaxDetails(try gentry(10196))
        await s.loadPokemonDetails(speciesID: 6, form: nil)
        let rows = HomePartyMenu.rows(store: s)
        func row(_ id: String) throws -> HomePartyRow { try XCTUnwrap(rows.first { $0.slotID == id }) }
        XCTAssertEqual(try row("single").types, ["fighting", "dark"])
        XCTAssertEqual(try row("rapid").types, ["fighting", "water"])
        XCTAssertEqual(try row("zg").types, ["fire", "flying"])
        XCTAssertEqual(try row("single").gmax, "single-strike-gmax")
        XCTAssertEqual(try row("rapid").gmax, "rapid-strike-gmax")
        XCTAssertEqual(try row("single").speciesID, 892)
        XCTAssertNil(try row("plain").gmax)
        XCTAssertEqual(try row("plain").types, ["fire", "flying"])
        let asked = await details.requests
        XCTAssertTrue(asked.contains("gmax:10226") && asked.contains("gmax:10227") && asked.contains("gmax:10196"), "\(asked)")
        XCTAssertFalse(asked.contains("gmax:10228") || asked.contains("gmax:10199"), "other varieties are never asked: \(asked)")
        XCTAssertEqual(s.gigantamaxDetails(try gentry(10226))?.types, ["fighting", "dark"])
        XCTAssertNil(s.gigantamaxDetails(try gentry(10228)), "never loaded")
    }

    func test_Given_every_catalog_entry_When_loading_its_details_Then_the_types_are_those_of_its_own_PokeAPI_variety() async throws {
        let s = try store(makeState(), details: GmaxDetails())
        for row in gmaxRows {
            let e = try gentry(row.pokemonID)
            await s.loadGigantamaxDetails(e)
            XCTAssertEqual(s.gigantamaxDetails(e)?.types, row.types, "\(row.pokemonID) \(row.value)")
        }
    }

    func test_Given_a_failing_gmax_details_fetch_When_loading_Then_types_stay_empty_without_a_crash() async throws {
        let s = try store(makeState(party: [mon("odd", base: 6, gmax: "gmax")]), details: GmaxOfflineDetails())
        await s.loadGigantamaxDetails(try gentry(10196))
        XCTAssertNil(s.gigantamaxDetails(try gentry(10196)))
        XCTAssertEqual(HomePartyMenu.rows(store: s).first { $0.slotID == "odd" }?.types, [])
    }

    func test_Given_a_gmax_state_When_the_save_is_opened_again_Then_the_gmax_state_the_soup_and_the_dex_slot_are_still_there() throws {
        let (file, defaults) = try fileAndDefaults()
        try JSONEncoder().encode(makeState(party: [mon("zard", base: 4, path: [4, 5, 6]), mon("pika", base: 172, path: [172, 25])],
                                           inventory: [soup: 3])).write(to: file)
        let first = open(file: file, defaults: defaults)
        XCTAssertTrue(first.gigantamax("zard", to: try gentry(10196)))
        let again = open(file: file, defaults: defaults)
        XCTAssertEqual(again.state.individual(id: "zard")?.gmax, "gmax")
        XCTAssertEqual(again.state.individual(id: "zard")?.gmaxEntry?.pokemonID, 10196)
        XCTAssertEqual(again.maxSoupCount, 2)
        XCTAssertEqual(again.state.gmaxSeen, [10196])
        XCTAssertEqual(HomePartyMenu.rows(store: again).first { $0.slotID == "zard" }?.gmax, "gmax")
        XCTAssertNil(HomePartyMenu.rows(store: again).first { $0.slotID == "pika" }?.gmax)
        XCTAssertTrue(again.revertGigantamax("zard"))
        let last = open(file: file, defaults: defaults)
        XCTAssertNil(last.state.individual(id: "zard")?.gmax)
        XCTAssertEqual(last.maxSoupCount, 1)
        XCTAssertEqual(last.state.gmaxSeen, [10196], "the Pokédex slot stays after reverting")
    }

    func test_Given_a_Charizard_and_Toxtricity_of_both_looks_When_two_Gigantamax_Then_only_their_own_Pokedex_slots_are_recorded() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6]), mon("low", base: 848, path: [848, 849], form: "low-key"),
                                            mon("amp", base: 848, path: [848, 849], form: "amped")], inventory: [soup: 3]))
        XCTAssertEqual(s.state.gmaxSeen, [])
        XCTAssertTrue(s.gigantamax("low", to: try gentry(10228)))
        XCTAssertEqual(s.state.gmaxSeen, [10228])
        XCTAssertTrue(s.gigantamax("zard", to: try gentry(10196)))
        XCTAssertEqual(s.state.gmaxSeen, [10228, 10196])
        XCTAssertFalse(s.state.gmaxSeen.contains(10219), "the amped slot is untouched")
        XCTAssertEqual(s.state.megaSeen, [], "a gmax never fills a mega slot")
    }

    func test_Given_a_representative_Charizard_When_it_Gigantamaxes_Then_the_title_and_menu_bar_subject_show_the_gmax_and_Revert_restores_them() async throws {
        let s = try store(makeState(party: [], inventory: [soup: 2], rep: mon("rep", base: 4, path: [4, 5, 6])))
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<100 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(s.currentLine)
        let plainName = s.displayName
        XCTAssertNil(s.representativeSubject.form)
        XCTAssertTrue(s.gigantamax("rep", to: try gentry(10196)))
        // displayName hands the line's species name to the label; with the shared name store not loaded (the live
        // name-file download is gated under swift test) the label composes identifier + that species name.
        XCTAssertEqual(s.displayName, Gigantamax.label(try gentry(10196), language: .en, speciesName: "Charizard"))
        XCTAssertNotEqual(s.displayName, plainName)
        XCTAssertEqual(s.currentSpriteForm, PokemonForm.gmaxLook("gmax"))
        XCTAssertEqual(s.representativeSubject.form, PokemonForm.gmaxLook("gmax"))
        XCTAssertEqual(s.representativeSubject.speciesID, 6)
        XCTAssertTrue(s.revertGigantamax("rep"))
        XCTAssertEqual(s.displayName, plainName)
        XCTAssertNil(s.representativeSubject.form)
    }

    // MARK: AC5 exclusivity, evolution, growth, hatching

    func test_Given_Mega_Charizard_X_and_soup_When_reading_options_and_calling_Gigantamax_Then_it_is_refused_until_Revert() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: [soup: 2, "charizardite-x": 1]))
        XCTAssertTrue(s.megaEvolve("zard", to: try mentry(10034)))
        XCTAssertNil(s.state.gigantamaxOption(forIndividual: "zard"))
        XCTAssertFalse(partyKinds("zard", s.state).contains(.gigantamax))
        XCTAssertFalse(s.canGigantamax("zard", to: try gentry(10196)))
        XCTAssertFalse(s.gigantamax("zard", to: try gentry(10196)))
        XCTAssertNil(s.state.individual(id: "zard")?.gmax)
        XCTAssertEqual(s.maxSoupCount, 2, "a refused call costs nothing")
        XCTAssertTrue(s.revertMega("zard"))
        XCTAssertTrue(partyKinds("zard", s.state).contains(.gigantamax))
        XCTAssertTrue(s.gigantamax("zard", to: try gentry(10196)))
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
    }

    func test_Given_Gigantamax_Charizard_and_Charizardite_X_When_reading_options_and_calling_Mega_Evolve_Then_it_is_refused_until_Revert() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6], gmax: "gmax")], inventory: [soup: 2, "charizardite-x": 1]))
        XCTAssertEqual(s.state.megaOptions(forIndividual: "zard"), [])
        XCTAssertTrue(partyKinds("zard", s.state).filter(isMegaKind).isEmpty, "no [Mega Evolve] on a gmax")
        XCTAssertFalse(s.canMegaEvolve("zard", to: try mentry(10034)))
        XCTAssertFalse(s.megaEvolve("zard", to: try mentry(10034)))
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
        XCTAssertEqual(s.state.individual(id: "zard")?.gmax, "gmax")
        XCTAssertTrue(s.revertGigantamax("zard"))
        XCTAssertEqual(s.state.megaOptions(forIndividual: "zard").map(\.pokemonID), [10034])
        XCTAssertTrue(s.megaEvolve("zard", to: try mentry(10034)))
        XCTAssertNil(s.state.individual(id: "zard")?.gmax)
    }

    func test_Given_a_gmax_Eevee_and_a_Water_Stone_When_using_it_Then_it_is_ineligible_fails_and_nothing_changes_until_Revert() async throws {
        let s = try store(makeState(party: [mon("ev", base: 133, gmax: "gmax")], inventory: [soup: 1, "water-stone": 1]))
        XCTAssertEqual(s.state.individual(id: "ev")?.gmaxEntry?.pokemonID, 10205, "the fixture really is gmax")
        XCTAssertEqual(s.itemTargets(for: .waterStone).first { $0.instanceID == "ev" }?.isEligible, false)
        XCTAssertFalse(s.canUseItem(.waterStone, on: "ev"))
        let used = await s.useItem(.waterStone, on: "ev")
        XCTAssertFalse(used)
        XCTAssertEqual(s.state.inventory["water-stone"], 1)
        XCTAssertEqual(s.state.individual(id: "ev")?.currentID, 133)
        XCTAssertEqual(s.state.individual(id: "ev")?.gmax, "gmax")

        XCTAssertTrue(s.revertGigantamax("ev"))
        XCTAssertEqual(s.itemTargets(for: .waterStone).first { $0.instanceID == "ev" }?.isEligible, true)
        let after = await s.useItem(.waterStone, on: "ev")
        XCTAssertTrue(after)
        XCTAssertEqual(s.state.individual(id: "ev")?.currentID, 134)
        XCTAssertEqual(s.state.inventory["water-stone"], 0)
        XCTAssertNil(s.state.individual(id: "ev")?.gmax)
    }

    func test_Given_a_gmax_representative_When_100M_tokens_arrive_Then_experience_and_level_grow_like_a_plain_one_and_the_species_stays() throws {
        let gmax = try store(makeState(rep: mon("rep", base: 4, path: [4, 5, 6], gmax: "gmax")))
        let plain = try store(makeState(rep: mon("rep", base: 4, path: [4, 5, 6])))
        XCTAssertEqual(gmax.state.active?.profile?.level, 5)
        gmax.applyUsage(100_000_000)
        plain.applyUsage(100_000_000)
        XCTAssertEqual(gmax.state.active?.profile?.experienceTokens, 100_000_000)
        XCTAssertEqual(gmax.state.active?.profile?.level, 7, "100M at 39M per level: Lv.5 + 2")
        XCTAssertEqual(gmax.state.active?.profile?.level, plain.state.active?.profile?.level)
        XCTAssertEqual(gmax.state.active?.currentID, 6)
        XCTAssertEqual(gmax.state.active?.gmax, "gmax", "growth never reverts it")
    }

    func test_Given_hatch_rolls_of_gmax_capable_lines_When_rolling_Then_no_gmax_value_ever_comes_out() throws {
        let gmaxValues = Set(Gigantamax.catalog.map(\.value))
        for base in [4, 133, 848, 891, 52] {
            for seed in UInt64(1)...5 {
                let (file, defaults) = try fileAndDefaults()
                try JSONEncoder().encode(makeState()).write(to: file)
                let s = open(file: file, defaults: defaults, seed: seed)
                for _ in 0..<200 {
                    if let form = s.rollLineForm(baseID: base) { XCTAssertFalse(gmaxValues.contains(form.rawValue), "base \(base): \(form)") }
                }
            }
            XCTAssertTrue(PokemonForm.lineForms(baseID: base).allSatisfy { !gmaxValues.contains($0.rawValue) }, "base \(base)")
        }
    }

    func test_Given_hatching_Charmander_Eevee_and_Toxel_When_the_egg_opens_Then_the_individual_is_never_gmax() async throws {
        for base in [4, 133, 848] {
            for seed in UInt64(1)...10 {
                let (file, defaults) = try fileAndDefaults()
                let json = #"{"installBaselineSet":true,"usedSinceInstall":0,"spentTokens":0,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"dex":[],"collectedFinals":[]}"#
                try Data(json.utf8).write(to: file)
                let s = open(file: file, defaults: defaults, seed: seed)
                await s.hatch(baseID: base)
                XCTAssertEqual(s.state.active?.baseID, base)
                XCTAssertNil(s.state.active?.gmax, "base \(base) seed \(seed)")
            }
        }
    }

    // MARK: AC6 failure paths

    func test_Given_no_soup_When_calling_Gigantamax_directly_Then_it_fails_and_the_mon_is_unchanged() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])]))
        XCTAssertFalse(s.canGigantamax("zard", to: try gentry(10196)))
        XCTAssertFalse(s.gigantamax("zard", to: try gentry(10196)))
        XCTAssertNil(s.state.individual(id: "zard")?.gmax)
        XCTAssertFalse(s.revertGigantamax("zard"), "nothing to revert")
        XCTAssertEqual(s.maxSoupCount, 0)
    }

    func test_Given_a_species_without_gmax_and_a_stranger_id_When_calling_Gigantamax_directly_Then_it_fails_and_costs_nothing() throws {
        let s = try store(makeState(party: [mon("chomp", base: 443, path: [443, 444, 445]), mon("pika", base: 172, path: [172, 25])],
                                    inventory: [soup: 2]))
        XCTAssertNil(s.state.gigantamaxOption(forIndividual: "chomp"))
        XCTAssertFalse(partyKinds("chomp", s.state).contains(.gigantamax))
        XCTAssertFalse(s.gigantamax("chomp", to: try gentry(10196)), "Garchomp is not a Charizard")
        XCTAssertFalse(s.gigantamax("pika", to: try gentry(10196)), "and a Pikachu cannot take Charizard's entry")
        XCTAssertFalse(s.gigantamax("nobody", to: try gentry(10196)))
        XCTAssertNil(s.state.individual(id: "chomp")?.gmax)
        XCTAssertNil(s.state.individual(id: "pika")?.gmax)
        XCTAssertEqual(s.maxSoupCount, 2)
        XCTAssertTrue(s.gigantamax("pika", to: try gentry(10199)), "its own entry works")
    }

    func test_Given_Pikachu_and_Raichu_with_soup_When_reading_options_Then_only_the_gmax_species_is_a_target() throws {
        let state = makeState(party: [mon("pika", base: 172, path: [172, 25]), mon("raichu", base: 172, path: [172, 25, 26])],
                              inventory: [soup: 1])
        XCTAssertEqual(state.gigantamaxOption(forIndividual: "pika")?.pokemonID, 10199)
        XCTAssertNil(state.gigantamaxOption(forIndividual: "raichu"), "Raichu has no gmax")
        XCTAssertFalse(partyKinds("raichu", state).contains(.gigantamax))
    }

    func test_Given_Galarian_and_Alolan_Meowth_with_soup_When_reading_options_and_calling_Gigantamax_Then_they_fail_while_the_plain_one_can() throws {
        let state = makeState(party: [mon("gal", base: 52, form: "galar"), mon("alo", base: 52, form: "alola"), mon("pl", base: 52)],
                              inventory: [soup: 3])
        XCTAssertEqual(state.individual(id: "gal")?.form, PokemonForm("galar"), "the fixture really is Galarian")
        XCTAssertEqual(state.individual(id: "alo")?.form, PokemonForm("alola"))
        let s = try store(state)
        let meowth = try gentry(10200)
        for id in ["gal", "alo"] {
            XCTAssertNil(s.state.gigantamaxOption(forIndividual: id), id)
            XCTAssertFalse(partyKinds(id, s.state).contains(.gigantamax), id)
            XCTAssertFalse(s.canGigantamax(id, to: meowth), id)
            XCTAssertFalse(s.gigantamax(id, to: meowth), id)
            XCTAssertNil(s.state.individual(id: id)?.gmax, id)
        }
        XCTAssertEqual(s.maxSoupCount, 3)
        XCTAssertEqual(s.state.gigantamaxOption(forIndividual: "pl")?.pokemonID, 10200)
        XCTAssertTrue(s.gigantamax("pl", to: meowth))
        XCTAssertEqual(s.maxSoupCount, 2)
    }

    func test_Given_a_low_key_Toxtricity_and_a_Rapid_Strike_Urshifu_When_calling_the_other_look_directly_Then_it_fails_and_each_gets_only_its_own_option() throws {
        let state = makeState(party: [mon("low", base: 848, path: [848, 849], form: "low-key"),
                                      mon("amp", base: 848, path: [848, 849], form: "amped"),
                                      mon("dflt", base: 848, path: [848, 849]),
                                      mon("rapid", base: 891, path: [891, 892], form: "rapid-strike"),
                                      mon("single", base: 891, path: [891, 892], form: "single-strike")],
                              inventory: [soup: 6])
        let s = try store(state)
        XCTAssertEqual(s.state.gigantamaxOption(forIndividual: "low")?.pokemonID, 10228)
        XCTAssertEqual(s.state.gigantamaxOption(forIndividual: "amp")?.pokemonID, 10219)
        XCTAssertEqual(s.state.gigantamaxOption(forIndividual: "dflt")?.pokemonID, 10219, "no form = the default look = amped")
        XCTAssertEqual(s.state.gigantamaxOption(forIndividual: "rapid")?.pokemonID, 10227)
        XCTAssertEqual(s.state.gigantamaxOption(forIndividual: "single")?.pokemonID, 10226)
        XCTAssertFalse(s.canGigantamax("low", to: try gentry(10219)))
        XCTAssertFalse(s.gigantamax("low", to: try gentry(10219)), "Low Key cannot take the Amped gmax")
        XCTAssertFalse(s.gigantamax("amp", to: try gentry(10228)))
        XCTAssertFalse(s.gigantamax("rapid", to: try gentry(10226)))
        XCTAssertFalse(s.gigantamax("single", to: try gentry(10227)))
        XCTAssertFalse(s.gigantamax("low", to: try gentry(10227)), "and not another species' entry either")
        for id in ["low", "amp", "dflt", "rapid", "single"] { XCTAssertNil(s.state.individual(id: id)?.gmax, id) }
        XCTAssertEqual(s.maxSoupCount, 6, "refused calls cost nothing")
        XCTAssertTrue(s.gigantamax("low", to: try gentry(10228)))
        XCTAssertEqual(s.state.individual(id: "low")?.gmax, "low-key-gmax")
        XCTAssertTrue(s.gigantamax("rapid", to: try gentry(10227)))
        XCTAssertEqual(s.state.individual(id: "rapid")?.gmax, "rapid-strike-gmax")
        XCTAssertEqual(s.maxSoupCount, 4)
    }

    func test_Given_saved_gmax_values_gmax_q_and_values_of_another_species_or_look_When_opening_Then_the_mons_show_their_original_look_without_a_crash() throws {
        let state = makeState(party: [mon("q", base: 4, path: [4, 5, 6], gmax: "gmax-q"),
                                      mon("pika", base: 172, path: [172, 25], gmax: "amped-gmax"),
                                      mon("low", base: 848, path: [848, 849], form: "low-key", gmax: "amped-gmax"),
                                      mon("chomp", base: 443, path: [443, 444, 445], gmax: "gmax")],
                              inventory: [soup: 1])
        let s = try store(state)
        for id in ["q", "pika", "low", "chomp"] { XCTAssertNil(s.state.individual(id: id)?.gmaxEntry, id) }
        let rows = HomePartyMenu.rows(store: s)
        for id in ["q", "pika", "low", "chomp"] { XCTAssertNil(rows.first { $0.slotID == id }?.gmax, id) }
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 6, animated: true, shiny: false, gmax: "gmax-q").absoluteString, "\(gGifBase)/6.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: true, shiny: false, gmax: "amped-gmax").absoluteString, "\(gGifBase)/25.gif")
        XCTAssertEqual(SpriteStore.cacheKey(speciesID: 6, animated: true, shiny: false, form: nil, back: false, gmax: "gmax-q"),
                       SpriteStore.cacheKey(speciesID: 6, animated: true, shiny: false))
        // The broken value is simply "not gmax": the soup still offers the real one, and nothing offers a revert.
        let k = partyKinds("q", s.state)
        XCTAssertTrue(k.contains(.gigantamax))
        XCTAssertFalse(k.contains(.revertGigantamax))
        XCTAssertEqual(PartyStrip.cells(for: s.state)[1].kind, .mon(speciesID: 6, isShiny: false, form: nil))
        XCTAssertTrue(s.gigantamax("q", to: try gentry(10196)))
        XCTAssertEqual(s.state.individual(id: "q")?.gmax, "gmax")
    }

    func test_Given_a_save_written_before_gigantamax_When_opening_Then_nothing_is_gmax_and_everything_else_is_unchanged() throws {
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":7,"spentTokens":3,"party":[{"id":"old","mon":{"baseID":4,"pathIDs":[4,5,6],"stageIndex":2,"usedAtStage":0,"rarity":"common","totalForms":3,"profile":{"instanceID":"old","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":0,"moves":[]}}}],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"old","dex":[]}"#
        let (file, defaults) = try fileAndDefaults()
        try Data(json.utf8).write(to: file)
        let s = open(file: file, defaults: defaults)
        let old = try XCTUnwrap(s.state.individual(id: "old"))
        XCTAssertNil(old.gmax)
        XCTAssertNil(old.gmaxEntry)
        XCTAssertEqual(s.state.gmaxSeen, [])
        XCTAssertEqual(s.maxSoupCount, 0)
        XCTAssertEqual([old.currentID, s.state.usedSinceInstall, s.state.spentTokens], [6, 7, 3])
        XCTAssertNil(HomePartyMenu.lead(store: s).gmax)
        XCTAssertEqual(s.state.inventory, [:])
    }

    // MARK: Rework: evolution paths, dex picker, box fit, import

    private func tokensAt(level: Int, species: Int) -> Int {
        PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
    }

    /// Enough raw tokens to carry a Lv.27 Meowth past Lv.28 whatever the growth multiplier.
    private var threeLevels: Int { tokensAt(level: 30, species: 52) - tokensAt(level: 27, species: 52) }

    private func waitFor(_ timeout: TimeInterval = 3, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func meowthRepresentative(gmax: String?) async throws -> CompanionStore {
        let s = try store(makeState(rep: mon("rep", base: 52, planned: [52, 53], gmax: gmax, level: 27)))
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        await waitFor { s.currentLine != nil }
        XCTAssertNotNil(s.currentLine)
        XCTAssertEqual(s.state.active?.profile?.level, 27, "the fixture really is Lv.27")
        return s
    }

    func test_Given_a_gmax_Meowth_and_a_plain_one_at_Lv27_When_a_level_up_passes_Lv28_Then_only_the_plain_one_evolves_to_Persian() async throws {
        let plain = try await meowthRepresentative(gmax: nil)
        plain.applyUsage(threeLevels)
        XCTAssertGreaterThanOrEqual(plain.state.active?.profile?.level ?? 0, 28)
        XCTAssertEqual(plain.state.active?.currentID, 53, "control: the same Given evolves without gmax")

        let gmax = try await meowthRepresentative(gmax: "gmax")
        gmax.applyUsage(threeLevels)
        XCTAssertGreaterThanOrEqual(gmax.state.active?.profile?.level ?? 0, 28, "the level-up itself happened")
        XCTAssertEqual(gmax.state.active?.currentID, 52, "a gmax does not evolve (D48)")
        XCTAssertEqual(gmax.state.active?.gmax, "gmax")
    }

    func test_Given_Exp_Share_and_a_gmax_party_Meowth_and_a_plain_one_at_Lv27_When_shared_experience_passes_Lv28_Then_only_the_plain_one_evolves() async throws {
        func shared(gmax: String?) async throws -> CompanionStore {
            var st = makeState(party: [mon("mew", base: 52, planned: [52, 53], gmax: gmax, level: 27)], inventory: ["expShare": 1],
                               rep: mon("rep", base: 4, path: [4, 5, 6]))
            st.expShareEnabled = true
            st.installBaselineSet = true
            st.lastDate = "d1"
            st.claimedTodayTokensByProvider = ["t": 0]
            let s = try store(st)
            s.update(todayTokensByProvider: ["t": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
            await waitFor { s.currentLine != nil }
            s.update(todayTokensByProvider: ["t": 2 * threeLevels], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
            await waitFor { (s.state.individual(id: "mew")?.profile?.level ?? 0) >= 28 }
            try await Task.sleep(for: .milliseconds(400))   // the evolution pass runs after the experience lands
            return s
        }
        let plain = try await shared(gmax: nil)
        XCTAssertGreaterThanOrEqual(plain.state.individual(id: "mew")?.profile?.level ?? 0, 28)
        XCTAssertEqual(plain.state.individual(id: "mew")?.currentID, 53, "control: the shared pass evolves it without gmax")

        let gmax = try await shared(gmax: "gmax")
        XCTAssertGreaterThanOrEqual(gmax.state.individual(id: "mew")?.profile?.level ?? 0, 28, "the shared experience landed")
        XCTAssertEqual(gmax.state.individual(id: "mew")?.currentID, 52, "a gmax does not evolve on shared experience either")
        XCTAssertEqual(gmax.state.individual(id: "mew")?.gmax, "gmax")
    }

    // The held level-up items (razor fang / claw, oval stone) have no edge from any species that has a gmax, so that
    // path cannot be reached with a gmax individual and is not tested here.

    func test_Given_seen_megas_and_gmax_When_listing_the_dex_slots_Then_megas_come_first_and_each_list_comes_from_its_own_seen_set() throws {
        var both = makeState()
        both.megaSeen = [10035, 10034]
        both.gmaxSeen = [10196]
        XCTAssertEqual(SpecialEntry.seen(speciesID: 6, in: both).map(\.pokemonID), [10034, 10035, 10196], "catalog order, megas then gmax")
        var gmaxOnly = makeState()
        gmaxOnly.gmaxSeen = [10196]
        XCTAssertEqual(SpecialEntry.seen(speciesID: 6, in: gmaxOnly).map(\.pokemonID), [10196])
        var megaOnly = makeState()
        megaOnly.megaSeen = [10034]
        XCTAssertEqual(SpecialEntry.seen(speciesID: 6, in: megaOnly).map(\.pokemonID), [10034])
        XCTAssertEqual(SpecialEntry.seen(speciesID: 25, in: both), [], "another species has no slots")
        var split = makeState()
        split.gmaxSeen = [10228]
        XCTAssertEqual(SpecialEntry.seen(speciesID: 849, in: split).map(\.pokemonID), [10228], "only the look that was seen")
        let gmax = SpecialEntry.gmax(try gentry(10196)), mega = SpecialEntry.mega(try mentry(10034))
        XCTAssertEqual(gmax.look, PokemonForm.gmaxLook("gmax"))
        XCTAssertNotEqual(gmax.look, PokemonForm.megaLook("gmax"))
        XCTAssertEqual(mega.look, PokemonForm.megaLook("mega-x"))
        XCTAssertEqual(gmax.nameResource, Gigantamax.nameResource(try gentry(10196)))
    }

    func test_Given_the_gmax_slot_When_loading_its_details_Then_the_gmax_variety_is_asked_and_its_own_types_come_back() async throws {
        let details = GmaxDetails()
        let s = try store(makeState(), details: details)
        let corviknight = SpecialEntry.gmax(try gentry(10212)), rapid = SpecialEntry.gmax(try gentry(10227))
        XCTAssertNil(s.details(of: corviknight), "not loaded yet")
        await s.loadDetails(of: corviknight)
        await s.loadDetails(of: rapid)
        XCTAssertEqual(s.details(of: corviknight)?.types, ["flying", "steel"])
        XCTAssertEqual(s.details(of: rapid)?.types, ["fighting", "water"])
        let asked = await details.requests
        XCTAssertTrue(asked.contains("gmax:10212") && asked.contains("gmax:10227"), "\(asked)")
        XCTAssertFalse(asked.contains { $0.hasPrefix("mega:") || $0.hasPrefix("species:") }, "never the mega or species lookup: \(asked)")
    }

    private func dexStore(gmaxSeen: Set<Int>, megaSeen: Set<Int> = [], details: GmaxDetails) throws -> CompanionStore {
        var st = makeState()
        st.dex = [DexEntry(baseID: 821, finalID: 823, chainOrder: [821, 822, 823], rarity: .common, caughtAt: gmaxEpoch)]
        st.gmaxSeen = gmaxSeen
        st.megaSeen = megaSeen
        return try store(st, details: details)
    }

    func test_Given_a_seen_gmax_Corviknight_When_the_Pokedex_page_is_rendered_Then_the_picker_loads_its_gmax_details_and_the_selected_slot_shows_its_types() async throws {
        let details = GmaxDetails()
        let s = try dexStore(gmaxSeen: [10212], details: details)
        let species = try XCTUnwrap(s.dexSpecies.first { $0.id == 823 })
        let spritesStore = try sprites()
        // The picker alone (nothing selected): the slot is there, so its details are requested.
        _ = mount(PokemonDetailView(store: s, species: species, onBack: {}, spriteStore: spritesStore), height: 700)
        var asked: [String] = []
        for _ in 0..<40 where !asked.contains("gmax:10212") {
            try await Task.sleep(for: .milliseconds(200))
            asked = await details.requests
        }
        XCTAssertTrue(asked.contains("gmax:10212"), "the picker asked the gmax variety: \(asked)")
        XCTAssertFalse(asked.contains { $0.hasPrefix("mega:") }, "\(asked)")
        // The gmax slot selected: its own types show (Steel is not a Rookidee-line type, and the species fetch fails here).
        let shown = mount(PokemonDetailView(store: s, species: species, onBack: {}, spriteStore: spritesStore, initialGmax: try gentry(10212)),
                          height: 700)
        let text = try await screenText(shown, anchors: ["Steel"])
        XCTAssertTrue(text.localizedCaseInsensitiveContains("Flying"), text)
    }

    func test_Given_only_a_seen_mega_and_no_gmax_When_the_Pokedex_page_is_rendered_Then_no_gmax_variety_is_asked() async throws {
        let details = GmaxDetails()
        var st = makeState()
        st.dex = [DexEntry(baseID: 4, finalID: 6, chainOrder: [4, 5, 6], rarity: .common, caughtAt: gmaxEpoch)]
        st.megaSeen = [10034]
        let s = try store(st, details: details)
        let species = try XCTUnwrap(s.dexSpecies.first { $0.id == 6 })
        _ = mount(PokemonDetailView(store: s, species: species, onBack: {}, spriteStore: try sprites()), height: 700)
        try await Task.sleep(for: .seconds(2))
        let asked = await details.requests
        XCTAssertFalse(asked.contains { $0.hasPrefix("gmax:") }, "a mega slot never asks a gmax variety: \(asked)")
    }

    private final class LayoutBox: @unchecked Sendable { var layout: BoxGridLayout? }

    func test_Given_a_gmax_Corviknight_with_a_247x144_sprite_When_the_box_is_rendered_Then_the_whole_sprite_is_visible_in_its_cell_with_its_aspect() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gmax-fit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let spriteStore = SpriteStore(directory: dir)
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        // A solid magenta 247x144 sprite under exactly the key the loader reads for the gmax look.
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 247, pixelsHigh: 144, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: 247, height: 144)
        for y in 0..<144 { for x in 0..<247 { rep.setColor(NSColor(deviceRed: 1, green: 0, blue: 1, alpha: 1), atX: x, y: y) } }
        let key = SpriteStore.cacheKey(speciesID: 823, animated: false, shiny: false, form: PokemonForm.gmaxLook("gmax"), back: false)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent("\(key).png"))

        let s = try store(makeState(box: [mon("c", base: 821, path: [821, 822, 823], gmax: "gmax")]))
        let collected = LayoutBox()
        let controller = BoxController(store: s)
        let host = mount(BoxGridView(store: s, controller: controller, spriteStore: spriteStore) { collected.layout = $0 }, height: 420)

        var box: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
        var cellRect = CGRect.zero
        for _ in 0..<16 where box == nil {
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            guard let cell = collected.layout?.cells.first else { continue }
            cellRect = cell
            let b = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = b.size
            host.cacheDisplay(in: b, to: bitmap)
            var found: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
            for y in Int(cell.minY * 2)..<min(bitmap.pixelsHigh, Int(cell.maxY * 2)) {
                for x in Int(cell.minX * 2)..<min(bitmap.pixelsWide, Int(cell.maxX * 2)) {
                    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.redComponent > 0.8, c.greenComponent < 0.3,
                          c.blueComponent > 0.8 else { continue }
                    found = found.map { (min($0.minX, x), max($0.maxX, x), min($0.minY, y), max($0.maxY, y)) } ?? (x, x, y, y)
                }
            }
            box = found
        }
        let seen = try XCTUnwrap(box, "the sprite never drew inside the first cell")
        let width = Double(seen.maxX - seen.minX + 1) / 2, height = Double(seen.maxY - seen.minY + 1) / 2
        XCTAssertEqual(cellRect.width, 60, accuracy: 0.5, "the fixture measured the 60pt cell (#90)")
        XCTAssertEqual(width / height, 247.0 / 144.0, accuracy: 0.15, "not clipped: the full 247x144 shape is visible (\(width) x \(height))")
        XCTAssertGreaterThan(width, 32, "still big enough to see")
        XCTAssertLessThanOrEqual(width, 54.5, "inside the 54pt sprite box (#90)")
        XCTAssertLessThanOrEqual(height, cellRect.height, "inside the cell")
    }

    func test_Given_a_gmax_individual_When_it_becomes_the_representative_Then_the_subject_and_sprite_form_carry_the_gmax_look() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6], gmax: "gmax"), mon("pika", base: 172, path: [172, 25], gmax: "gmax"),
                                            mon("plain", base: 4, path: [4, 5, 6])]))
        XCTAssertNil(s.representativeSubject.form)
        XCTAssertTrue(s.setRepresentative(slotID: "zard"))
        XCTAssertEqual(s.representativeSubject.speciesID, 6)
        XCTAssertEqual(s.representativeSubject.form, PokemonForm.gmaxLook("gmax"))
        XCTAssertEqual(s.currentSpriteForm, PokemonForm.gmaxLook("gmax"))
        XCTAssertTrue(s.setRepresentative(slotID: "pika"))
        XCTAssertEqual(s.representativeSubject.speciesID, 25)
        XCTAssertEqual(s.representativeSubject.form, PokemonForm.gmaxLook("gmax"))
        XCTAssertTrue(s.setRepresentative(slotID: "plain"))
        XCTAssertNil(s.representativeSubject.form, "a plain Charizard draws no special look")
        XCTAssertNil(s.currentSpriteForm)
    }

    func test_Given_an_imported_save_with_huge_soup_and_unknown_dex_slots_When_sanitizing_Then_the_count_is_bounded_and_only_catalog_ids_stay() {
        var huge = makeState(inventory: [soup: Int.max])
        huge.gmaxSeen = [10196, 10212, 99999, 10034, 0, -5]
        let cleaned = SaveTransfer.sanitized(huge)
        XCTAssertEqual(cleaned.inventory[soup], LegacyItemRefund.maxCount, "a soup count near Int.max would trap on the next purchase")
        XCTAssertEqual(cleaned.gmaxSeen, [10196, 10212], "unknown ids and a mega's id are dropped")
        XCTAssertEqual(SaveTransfer.sanitized(makeState(inventory: [soup: -4])).inventory[soup], 0)
        XCTAssertEqual(SaveTransfer.sanitized(makeState(inventory: [soup: 7])).inventory[soup], 7, "a sane count is untouched")
        XCTAssertNil(SaveTransfer.sanitized(makeState()).inventory[soup], "no soup key stays absent")
    }

    func test_Given_imported_individuals_with_both_mega_and_gmax_set_When_sanitizing_Then_mega_wins_and_gmax_is_cleared_everywhere() throws {
        let both = { (id: String, base: Int, path: [Int], mega: String) in self.mon(id, base: base, path: path, gmax: "gmax", mega: mega) }
        var st = makeState(party: [both("zard", 4, [4, 5, 6], "mega-x")], box: [both("boxed", 4, [4, 5, 6], "mega-y")],
                           rep: both("rep", 4, [4, 5, 6], "mega-x"))
        st.party.append(PartySlot(id: "only-gmax", mon: mon("only-gmax", base: 133, gmax: "gmax")))
        st.party.append(PartySlot(id: "only-mega", mon: mon("only-mega", base: 4, path: [4, 5, 6], mega: "mega-x")))
        let cleaned = SaveTransfer.sanitized(st)
        for id in ["zard", "boxed", "rep"] {
            let m = try XCTUnwrap(cleaned.individual(id: id), id)
            XCTAssertNotNil(m.megaEntry, "\(id): the mega stays")
            XCTAssertNil(m.gmax, "\(id): the gmax is cleared")
            XCTAssertNil(m.gmaxEntry, id)
        }
        XCTAssertEqual(cleaned.individual(id: "boxed")?.mega, "mega-y")
        XCTAssertEqual(cleaned.individual(id: "only-gmax")?.gmax, "gmax", "a lone gmax is untouched")
        XCTAssertEqual(cleaned.individual(id: "only-mega")?.mega, "mega-x", "a lone mega is untouched")
        // [Revert] on the cleaned individual leaves the plain look, not a gmax that cost no soup.
        let s = try store(cleaned)
        XCTAssertTrue(s.revertMega("zard"))
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
        XCTAssertNil(s.state.individual(id: "zard")?.gmax)
        XCTAssertEqual(s.maxSoupCount, 0)
    }

    // MARK: Rework 2: revert on a plain mon, pet subject, Home row fit

    private func stateBytes(_ s: CompanionStore) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(s.state)
    }

    func test_Given_soup_and_individuals_that_are_not_gmax_When_calling_Revert_directly_Then_it_fails_and_nothing_changes_not_even_an_event() throws {
        let s = try store(makeState(party: [mon("plain", base: 4, path: [4, 5, 6]), mon("mega", base: 4, path: [4, 5, 6], mega: "mega-x"),
                                            mon("bad", base: 4, path: [4, 5, 6], gmax: "gmax-q")],
                                    inventory: [soup: 2], rep: mon("rep", base: 4, path: [4, 5, 6])))
        let bytes = try stateBytes(s)
        let seq = s.latestEvent?.seq
        for id in ["plain", "mega", "bad", "rep", "nobody"] {
            XCTAssertFalse(s.revertGigantamax(id), id)
        }
        XCTAssertEqual(try stateBytes(s), bytes, "the whole state is untouched")
        XCTAssertEqual(s.maxSoupCount, 2)
        XCTAssertEqual(s.latestEvent?.seq, seq, "no notice for a refused revert")
        XCTAssertEqual(s.state.individual(id: "mega")?.mega, "mega-x")
    }

    private final class GClock: @unchecked Sendable { var date = gmaxEpoch }

    func test_Given_random_party_pet_mode_showing_a_gmax_party_mon_When_the_pet_subject_is_picked_Then_it_carries_the_gmax_look_and_a_plain_one_does_not() throws {
        let cases: [(base: Int, path: [Int], form: String?, gmax: String, species: Int)] = [
            (4, [4, 5, 6], nil, "gmax", 6),
            (891, [891, 892], "rapid-strike", "rapid-strike-gmax", 892),
        ]
        for c in cases {
            for isGmax in [true, false] {
                let (file, defaults) = try fileAndDefaults()
                let member = mon("member", base: c.base, path: c.path, form: c.form, gmax: isGmax ? c.gmax : nil)
                try JSONEncoder().encode(makeState(party: [member])).write(to: file)
                let clock = GClock()
                let s = CompanionStore(provider: GmaxProvider(), clock: { clock.date }, fileURL: file, rng: SeededRNG(seed: 7),
                                       dittoDisguiseRollingEnabled: false, defaults: defaults)
                s.petDisplayMode = .randomParty
                for _ in 0..<6 where s.petSlotID != "member" {
                    clock.date = clock.date.addingTimeInterval(PetSubjectPicker.defaultPeriod + 1)
                    s.refreshPetSubject()
                }
                XCTAssertEqual(s.petSlotID, "member", "the pet shows the non-representative member")
                XCTAssertEqual(s.petSubject.speciesID, c.species)
                if isGmax {
                    XCTAssertEqual(s.petSubject.form, PokemonForm.gmaxLook(c.gmax), "species \(c.species)")
                } else {
                    XCTAssertEqual(s.petSubject.form, PokemonForm.resolved(speciesID: c.species, form: c.form.map { PokemonForm($0) }),
                                   "a plain member keeps its ordinary form")
                    XCTAssertNil(s.petSubject.form?.gmaxValue)
                }
            }
        }
    }

    /// Writes a solid magenta 247x144 PNG under the static key of the gmax Corviknight look and returns the sprite store.
    private func seededGmaxCorviknight() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gmax-fit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 247, pixelsHigh: 144, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: 247, height: 144)
        for y in 0..<144 { for x in 0..<247 { rep.setColor(NSColor(deviceRed: 1, green: 0, blue: 1, alpha: 1), atX: x, y: y) } }
        let key = SpriteStore.cacheKey(speciesID: 823, animated: false, shiny: false, form: PokemonForm.gmaxLook("gmax"), back: false)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent("\(key).png"))
        return SpriteStore(directory: dir)
    }

    func test_Given_a_gmax_Corviknight_with_a_247x144_sprite_When_the_Home_party_is_rendered_Then_the_whole_sprite_sits_in_its_40pt_row_box_with_its_aspect() async throws {
        let spriteStore = try seededGmaxCorviknight()
        let s = try store(makeState(party: [mon("c", base: 821, path: [821, 822, 823], gmax: "gmax")]))
        let controller = PartyStripController(store: s)
        let host = mount(HomePartyMenuView(store: s, controller: controller, eggImminent: false, spriteStore: spriteStore) { EmptyView() },
                         height: 400)
        var box: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
        for _ in 0..<16 where box == nil {
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            let b = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = b.size
            host.cacheDisplay(in: b, to: bitmap)
            var found: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.redComponent > 0.8, c.greenComponent < 0.3,
                          c.blueComponent > 0.8 else { continue }
                    found = found.map { (min($0.minX, x), max($0.maxX, x), min($0.minY, y), max($0.maxY, y)) } ?? (x, x, y, y)
                }
            }
            box = found
        }
        let seen = try XCTUnwrap(box, "the sprite never drew in the Home party row")
        let width = Double(seen.maxX - seen.minX + 1) / 2, height = Double(seen.maxY - seen.minY + 1) / 2
        XCTAssertEqual(width / height, 247.0 / 144.0, accuracy: 0.15, "not clipped: the full 247x144 shape is visible (\(width) x \(height))")
        XCTAssertGreaterThan(width, 30, "still big enough to see")
        XCTAssertLessThanOrEqual(width, 40.5, "inside the 40pt row box (#90)")
        XCTAssertLessThanOrEqual(height, 40.5, "inside the 40pt row box (#90)")
    }

    // MARK: Rendered wiring

    private func mount<V: View>(_ view: V, width: CGFloat = PopoverMetrics.contentWidth, height: CGFloat = 520) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close() }
        return host
    }

    /// Fixed 2x capture, OCR'd; polls up to 8 s until every anchor is read.
    private func screenText(_ host: NSHostingView<AnyView>, anchors: [String],
                            file: StaticString = #filePath, line: UInt = #line) async throws -> String {
        var text = ""
        for _ in 0..<16 {
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            let b = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = b.size
            host.cacheDisplay(in: b, to: bitmap)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US"]
            let results = try TestOCR.perform(request, on: try XCTUnwrap(bitmap.cgImage))
            text = results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            if anchors.allSatisfy({ text.localizedCaseInsensitiveContains($0) }) { return text }
        }
        let missing = anchors.filter { !text.localizedCaseInsensitiveContains($0) }
        XCTFail("anchors never read: \(missing)\n\(text)", file: file, line: line)
        return text
    }

    private func sprites() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gmax-sp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return SpriteStore(directory: dir)
    }

    func test_Given_a_selected_party_Charizard_When_the_action_row_is_rendered_Then_Gigantamax_shows_only_with_soup_and_Revert_only_while_gmax() async throws {
        let en = L(.en)
        let withSoup = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: [soup: 1]))
        let c1 = PartyStripController(store: withSoup)
        c1.select("zard")
        let host1 = mount(HomePartyMenuView(store: withSoup, controller: c1, eggImminent: false, spriteStore: try sprites()) { EmptyView() })
        let text1 = try await screenText(host1, anchors: [en.partySendToBox, "Gigantamax"])
        XCTAssertFalse(text1.localizedCaseInsensitiveContains("Revert"), text1)

        let isGmax = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6], gmax: "gmax")], inventory: [soup: 1]))
        let c2 = PartyStripController(store: isGmax)
        c2.select("zard")
        let host2 = mount(HomePartyMenuView(store: isGmax, controller: c2, eggImminent: false, spriteStore: try sprites()) { EmptyView() })
        let text2 = try await screenText(host2, anchors: [en.partySendToBox, "Revert"])
        XCTAssertFalse(text2.localizedCaseInsensitiveContains("Mega Evolve"), text2)

        let none = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6], gmax: "gmax")]))
        let c3 = PartyStripController(store: none)
        c3.select("zard")
        let host3 = mount(HomePartyMenuView(store: none, controller: c3, eggImminent: false, spriteStore: try sprites()) { EmptyView() })
        let text3 = try await screenText(host3, anchors: [en.partySendToBox])
        XCTAssertFalse(text3.localizedCaseInsensitiveContains("Revert"), text3)
    }

    func test_Given_Max_Soup_for_sale_and_owned_When_the_shop_Evolution_tab_and_the_bag_are_rendered_Then_Max_Soup_shows_and_the_bag_hides_it_at_zero() async throws {
        let shop = try store(makeState(used: 30 * gBillion))
        // ShopView scrolls in a fixed 520pt viewport (Other is the last group), so render its Evolution list itself, tall.
        let shopHost = mount(ShopEvolutionList(store: shop), height: 2400)
        _ = try await screenText(shopHost, anchors: ["Max Soup"])

        let bag = try store(makeState(inventory: [soup: 2]))
        let bagHost = mount(BagView(store: bag, nav: PopoverNavigation(), initialTab: .evolutionItems))
        _ = try await screenText(bagHost, anchors: ["Evolution", "Max Soup"])

        let empty = try store(makeState())
        let emptyHost = mount(BagView(store: empty, nav: PopoverNavigation(), initialTab: .evolutionItems))
        let emptyText = try await screenText(emptyHost, anchors: ["Evolution"])
        XCTAssertFalse(emptyText.localizedCaseInsensitiveContains("Max Soup"), emptyText)
    }
}
