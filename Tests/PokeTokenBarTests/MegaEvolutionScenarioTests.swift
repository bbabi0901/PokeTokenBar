import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #86 (Mega Evolution: one stone per mega form, free toggle, Primal Reversion, Z-A megas).
// Decisions D6, D7, D22, D36, D47 in docs/fork/v2-design.md.
//
// Ground truth comes from PokeAPI, fetched once with curl (2026-12-21):
//   `pokemon?limit=2000` names ending -mega / -mega-x / -mega-y / -mega-z / -primal -> exactly 99;
//   `pokemon/{name}` -> id (= pokemonID), `species.url` (species id), `forms[0]` (= formID, the `pokemon-form`
//   that holds the localized names) and the types; `item?limit=3000` + `item/{stone}` -> stone names and the
//   ko / en / ja / es / fr / de names used below; `pokemon-form/10134` -> Mega Charizard X names.
//
// Facts the data forced (the issue text could be read two ways; these tests follow PokeAPI):
//   * PokeAPI has ONE item for the species that split by look: `meowsticite` (male and female mega),
//     `magearnite` (both Magearna megas), `tatsugirinite` (all three Tatsugiri megas). So a stone is not
//     one-per-form there: it is owned once, and the individual's own look / gender picks which mega it becomes.
//   * Mega Rayquaza (384) has no stone item in PokeAPI (it uses Dragon Ascent). Its stone is NOT asserted here.
//
// New interface these tests assume (see report):
//   Core/MegaEvolutions.swift
//     struct MegaStone: Hashable, Sendable {
//         let itemName: String                       // PokeAPI item name = inventory key = sprite name
//         init(_ itemName: String)
//         var basePrice: Int                         // 2_500_000_000 (D22); the shop multiplies by the shop difficulty
//         var spriteName: String                     // == itemName (sprites/items/<name>.png)
//         func displayName(_ language: AppLanguage) -> String   // PokeAPI names; pt / ru fall back to English
//     }
//     struct MegaEntry: Equatable, Sendable {
//         let speciesID: Int                         // the base species of the individual
//         let value: String                          // species-relative PokeAPI suffix: "mega", "mega-x", "mega-z", "primal",
//                                                    // "male-mega", "female-mega", "curly-mega", "droopy-mega", "stretchy-mega", "original-mega"
//         let pokemonID: Int                         // PokeAPI `pokemon` variety (sprites, details, types)
//         let formID: Int                            // PokeAPI `pokemon-form` (localized names)
//         let stone: MegaStone?                      // nil only where PokeAPI has no item (Rayquaza)
//         let baseForm: PokemonForm?                 // look the individual must have: Tatsugiri curly/droopy/stretchy, Magearna "original"; else nil
//         let gender: PokemonGender?                 // Meowstic male / female; else nil
//         // (no custom init: the memberwise one, in this field order)
//     }
//     enum MegaEvolutions {
//         static let catalog: [MegaEntry]            // the 99 entries
//         static let stones: [MegaStone]             // distinct stones of the catalog (94)
//         static func entries(speciesID: Int) -> [MegaEntry]   // PokeAPI variety order (X before Y)
//         static func entry(pokemonID: Int) -> MegaEntry?
//         static func entry(speciesID: Int, value: String) -> MegaEntry?
//         static func groupTitle(_ language: AppLanguage) -> String    // shop / bag group, en "Mega Stones"
//         static func ownedText(_ language: AppLanguage) -> String     // bag label, en "Owned"
//         static func nameResource(_ entry: MegaEntry) -> PokemonNameResource   // kind .megaForm, name String(formID)
//         @MainActor static func label(_ entry: MegaEntry, language: AppLanguage, names: PokemonNameDisplayStore) -> String
//     }
//   Core/PokemonNameLocalization.swift  PokemonNameResource.Kind gains `megaForm` ("pokemon-form-mega", path "pokemon-form"):
//       per language the `names` entry, else the `form_names` entry (ko "메가리자몽X" lives only in form_names; de's form_names
//       says "Mega-Form" while its names says "Mega-Glurak X"), else English.
//   Core/CompanionModel.swift
//     MonState.mega: String?                       // MegaEntry.value, saved with the individual (key "mega"); absent in old saves
//     MonState.megaEntry: MegaEntry?               // what `mega` names for this individual's species / look / gender; nil for unknown or foreign values
//     CompanionState.megaOptions(forIndividual id: String) -> [MegaEntry]   // stone owned (inventory[itemName] > 0), entry fits the
//                                                  // individual, individual not mega now; catalog order
//     ShopEntry.megaStone(MegaStone)
//   Core/CompanionStore.swift (extension)
//     func ownsMegaStone(_ stone: MegaStone) -> Bool
//     func price(of stone: MegaStone) -> Int; func canBuy(_ stone: MegaStone) -> Bool; @discardableResult func buy(_ stone: MegaStone) -> Bool
//     (price(of: ShopEntry) answers .megaStone too)
//     var bagMegaStones: [MegaStone]               // owned stones, catalog order
//     func canMegaEvolve(_ instanceID: String, to entry: MegaEntry) -> Bool
//     @discardableResult func megaEvolve(_ instanceID: String, to entry: MegaEntry) -> Bool   // false = nothing changed
//     @discardableResult func revertMega(_ instanceID: String) -> Bool
//     func loadMegaDetails(_ entry: MegaEntry) async; func megaDetails(_ entry: MegaEntry) -> PokemonDetails?
//     shopEntries / shopEntries(for: .evolutionItems): `.megaStone(s)` for each unowned stone with a base species the Pokedex owns
//     (`state.ownsSpecies`); never under .basic.
//   Core/PokeAPIClient.swift  PokemonDetailProviding gains the REQUIREMENT
//       func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails
//       (a protocol-extension default forwards to pokemonDetails(speciesID:) so older doubles compile)
//   Core/PartyStrip.swift / Core/BoxGrid.swift
//     PartyStripAction.Kind and BoxGridAction.Kind (stay Hashable) gain `megaEvolve(Int)` (the entry's pokemonID; one action per
//     option, so X and Y both owned give two) and `revertMega`. A mega individual gets revertMega and no megaEvolve. The
//     controllers' perform(_:) runs them through the store. (The representative has no action row today; unchanged.)
//   Core/HomePartyMenu.swift  HomePartyRow.mega: String?  (the valid MonState.megaEntry value, else nil); speciesID stays the
//     base species; `types` of a mega row = megaDetails of its entry.
//   Core/Localization.swift  L.partyMegaEvolve (en "Mega Evolve"), L.partyRevertMega (en "Revert"): button titles of both action rows.
//   UI/SpriteLoader.swift  SpriteStore.spriteURL(... back:, mega: String? = nil) and cacheKey(... back:, mega: String? = nil):
//     a valid mega value of the species uses the entry's pokemonID for gif and png, front / back / shiny; unknown or foreign values
//     draw the plain species; cache keys differ per mega / shiny / back, plain keys are unchanged.
//   UI/ShopView.swift / BagView.swift  the [Evolution Items] tab shows a group titled `MegaEvolutions.groupTitle` above the
//     others: shop rows for `.megaStone` entries, bag rows for `bagMegaStones`.
//   Megas stay out of PokemonForm (PokemonForm.catalog, rollLineForm never produce a mega value).

private let megaEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let megaBillion = 1_000_000_000
private let spriteBase = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon"
private let gifBase = "\(spriteBase)/versions/generation-v/black-white/animated"

private struct Row {
    let species: Int, value: String, pokemonID: Int, formID: Int, types: [String], stone: String?
}
private func m(_ s: Int, _ v: String, _ p: Int, _ f: Int, _ t: [String], _ stone: String?) -> Row {
    Row(species: s, value: v, pokemonID: p, formID: f, types: t, stone: stone)
}

/// All 99 PokeAPI mega / primal varieties of #1...1025.
private let expectedRows: [Row] = [
    m(3, "mega", 10033, 10133, ["grass","poison"], "venusaurite"),
    m(6, "mega-x", 10034, 10134, ["fire","dragon"], "charizardite-x"),
    m(6, "mega-y", 10035, 10135, ["fire","flying"], "charizardite-y"),
    m(9, "mega", 10036, 10136, ["water"], "blastoisinite"),
    m(15, "mega", 10090, 10192, ["bug","poison"], "beedrillite"),
    m(18, "mega", 10073, 10175, ["normal","flying"], "pidgeotite"),
    m(26, "mega-x", 10304, 10529, ["electric"], "raichunite-x"),
    m(26, "mega-y", 10305, 10530, ["electric"], "raichunite-y"),
    m(36, "mega", 10278, 10503, ["fairy","flying"], "clefablite"),
    m(65, "mega", 10037, 10137, ["psychic"], "alakazite"),
    m(71, "mega", 10279, 10504, ["grass","poison"], "victreebelite"),
    m(80, "mega", 10071, 10173, ["water","psychic"], "slowbronite"),
    m(94, "mega", 10038, 10138, ["ghost","poison"], "gengarite"),
    m(115, "mega", 10039, 10139, ["normal"], "kangaskhanite"),
    m(121, "mega", 10280, 10505, ["water","psychic"], "starminite"),
    m(127, "mega", 10040, 10140, ["bug","flying"], "pinsirite"),
    m(130, "mega", 10041, 10141, ["water","dark"], "gyaradosite"),
    m(142, "mega", 10042, 10142, ["rock","flying"], "aerodactylite"),
    m(149, "mega", 10281, 10506, ["dragon","flying"], "dragoninite"),
    m(150, "mega-x", 10043, 10143, ["psychic","fighting"], "mewtwonite-x"),
    m(150, "mega-y", 10044, 10144, ["psychic"], "mewtwonite-y"),
    m(154, "mega", 10282, 10507, ["grass","fairy"], "meganiumite"),
    m(160, "mega", 10283, 10508, ["water","dragon"], "feraligite"),
    m(181, "mega", 10045, 10145, ["electric","dragon"], "ampharosite"),
    m(208, "mega", 10072, 10174, ["steel","ground"], "steelixite"),
    m(212, "mega", 10046, 10146, ["bug","steel"], "scizorite"),
    m(214, "mega", 10047, 10147, ["bug","fighting"], "heracronite"),
    m(227, "mega", 10284, 10509, ["steel","flying"], "skarmorite"),
    m(229, "mega", 10048, 10148, ["dark","fire"], "houndoominite"),
    m(248, "mega", 10049, 10149, ["rock","dark"], "tyranitarite"),
    m(254, "mega", 10065, 10167, ["grass","dragon"], "sceptilite"),
    m(257, "mega", 10050, 10150, ["fire","fighting"], "blazikenite"),
    m(260, "mega", 10064, 10166, ["water","ground"], "swampertite"),
    m(282, "mega", 10051, 10151, ["psychic","fairy"], "gardevoirite"),
    m(302, "mega", 10066, 10168, ["dark","ghost"], "sablenite"),
    m(303, "mega", 10052, 10152, ["steel","fairy"], "mawilite"),
    m(306, "mega", 10053, 10153, ["steel"], "aggronite"),
    m(308, "mega", 10054, 10154, ["fighting","psychic"], "medichamite"),
    m(310, "mega", 10055, 10155, ["electric"], "manectite"),
    m(319, "mega", 10070, 10172, ["water","dark"], "sharpedonite"),
    m(323, "mega", 10087, 10189, ["fire","ground"], "cameruptite"),
    m(334, "mega", 10067, 10169, ["dragon","fairy"], "altarianite"),
    m(354, "mega", 10056, 10156, ["ghost"], "banettite"),
    m(358, "mega", 10306, 10531, ["psychic","steel"], "chimechite"),
    m(359, "mega", 10057, 10157, ["dark"], "absolite"),
    m(359, "mega-z", 10307, 10532, ["dark","ghost"], "absolite-z"),
    m(362, "mega", 10074, 10176, ["ice"], "glalitite"),
    m(373, "mega", 10089, 10191, ["dragon","flying"], "salamencite"),
    m(376, "mega", 10076, 10178, ["steel","psychic"], "metagrossite"),
    m(380, "mega", 10062, 10164, ["dragon","psychic"], "latiasite"),
    m(381, "mega", 10063, 10165, ["dragon","psychic"], "latiosite"),
    m(382, "primal", 10077, 10179, ["water"], "blue-orb"),
    m(383, "primal", 10078, 10180, ["ground","fire"], "red-orb"),
    m(384, "mega", 10079, 10181, ["dragon","flying"], nil),
    m(398, "mega", 10308, 10533, ["fighting","flying"], "staraptite"),
    m(428, "mega", 10088, 10190, ["normal","fighting"], "lopunnite"),
    m(445, "mega", 10058, 10158, ["dragon","ground"], "garchompite"),
    m(445, "mega-z", 10309, 10534, ["dragon"], "garchompite-z"),
    m(448, "mega", 10059, 10159, ["fighting","steel"], "lucarionite"),
    m(448, "mega-z", 10310, 10535, ["fighting","steel"], "lucarionite-z"),
    m(460, "mega", 10060, 10160, ["grass","ice"], "abomasite"),
    m(475, "mega", 10068, 10170, ["psychic","fighting"], "galladite"),
    m(478, "mega", 10285, 10510, ["ice","ghost"], "froslassite"),
    m(485, "mega", 10311, 10536, ["fire","steel"], "heatranite"),
    m(491, "mega", 10312, 10537, ["dark"], "darkranite"),
    m(500, "mega", 10286, 10511, ["fire","fighting"], "emboarite"),
    m(530, "mega", 10287, 10512, ["ground","steel"], "excadrite"),
    m(531, "mega", 10069, 10171, ["normal","fairy"], "audinite"),
    m(545, "mega", 10288, 10513, ["bug","poison"], "scolipite"),
    m(560, "mega", 10289, 10514, ["dark","fighting"], "scraftinite"),
    m(604, "mega", 10290, 10515, ["electric"], "eelektrossite"),
    m(609, "mega", 10291, 10516, ["ghost","fire"], "chandelurite"),
    m(623, "mega", 10313, 10538, ["ground","ghost"], "golurkite"),
    m(652, "mega", 10292, 10517, ["grass","fighting"], "chesnaughtite"),
    m(655, "mega", 10293, 10518, ["fire","psychic"], "delphoxite"),
    m(658, "mega", 10294, 10519, ["water","dark"], "greninjite"),
    m(668, "mega", 10295, 10520, ["fire","normal"], "pyroarite"),
    m(670, "mega", 10296, 10521, ["fairy"], "floettite"),
    m(678, "male-mega", 10314, 10539, ["psychic"], "meowsticite"),
    m(678, "female-mega", 10326, 10554, ["psychic"], "meowsticite"),
    m(687, "mega", 10297, 10522, ["dark","psychic"], "malamarite"),
    m(689, "mega", 10298, 10523, ["rock","fighting"], "barbaracite"),
    m(691, "mega", 10299, 10524, ["poison","dragon"], "dragalgite"),
    m(701, "mega", 10300, 10525, ["fighting","flying"], "hawluchanite"),
    m(718, "mega", 10301, 10526, ["dragon","ground"], "zygardite"),
    m(719, "mega", 10075, 10177, ["rock","fairy"], "diancite"),
    m(740, "mega", 10315, 10540, ["fighting","ice"], "crabominite"),
    m(768, "mega", 10316, 10541, ["bug","steel"], "golisopite"),
    m(780, "mega", 10302, 10527, ["normal","dragon"], "drampanite"),
    m(801, "mega", 10317, 10542, ["steel","fairy"], "magearnite"),
    m(801, "original-mega", 10318, 10543, ["steel","fairy"], "magearnite"),
    m(807, "mega", 10319, 10544, ["electric"], "zeraorite"),
    m(870, "mega", 10303, 10528, ["fighting"], "falinksite"),
    m(952, "mega", 10320, 10545, ["grass","fire"], "scovillainite"),
    m(970, "mega", 10321, 10546, ["rock","poison"], "glimmoranite"),
    m(978, "curly-mega", 10322, 10547, ["dragon","water"], "tatsugirinite"),
    m(978, "droopy-mega", 10323, 10548, ["dragon","water"], "tatsugirinite"),
    m(978, "stretchy-mega", 10324, 10549, ["dragon","water"], "tatsugirinite"),
    m(998, "mega", 10325, 10550, ["dragon","ice"], "baxcalibrite"),
]

private func entry(_ pokemonID: Int, file: StaticString = #filePath, line: UInt = #line) throws -> MegaEntry {
    try XCTUnwrap(MegaEvolutions.entry(pokemonID: pokemonID), "no mega entry \(pokemonID)", file: file, line: line)
}

private let zardX = MegaStone("charizardite-x"), zardY = MegaStone("charizardite-y")

// MARK: Fakes

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }

private let lines: [Int: EvoLine] = [
    4: EvoLine(baseID: 4, tree: node(4, [node(5, [node(6)])]), rarity: .common,
               names: [4: ["en": "Charmander"], 5: ["en": "Charmeleon"], 6: ["en": "Charizard"]]),
    382: EvoLine(baseID: 382, tree: node(382), rarity: .common, names: [382: ["en": "Kyogre"]]),
    383: EvoLine(baseID: 383, tree: node(383), rarity: .common, names: [383: ["en": "Groudon"]]),
    669: EvoLine(baseID: 669, tree: node(669, [node(670, [node(671)])]), rarity: .common,
                 names: [669: ["en": "Flabebe"], 670: ["en": "Floette"], 671: ["en": "Florges"]]),
]

private struct MegaProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let line = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Answers by argument: the species and each mega variety have their own types; every request is recorded.
private actor MegaDetails: PokemonDetailProviding {
    private(set) var requests: [String] = []
    private static let speciesTypes: [Int: [String]] = [6: ["fire", "flying"], 150: ["psychic"], 25: ["electric"]]
    private static let megaTypes: [Int: [String]] = Dictionary(uniqueKeysWithValues: expectedRows.map { ($0.pokemonID, $0.types) })

    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        requests.append("species:\(speciesID)")
        guard let types = Self.speciesTypes[speciesID] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: "s\(speciesID)", height: 17, weight: 905, baseExperience: 240,
                              genderRate: 1, types: types, baseStats: ["hp": 78], abilities: [])
    }

    func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
        requests.append("mega:\(megaPokemonID)")
        guard let types = Self.megaTypes[megaPokemonID] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: "m\(megaPokemonID)", height: 17, weight: 905, baseExperience: 240,
                              genderRate: 1, types: types, baseStats: ["hp": 78], abilities: [])
    }
}

/// Every request fails: nothing may reach the network.
private struct OfflineDetails: PokemonDetailProviding {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
    func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
}

/// PokeAPI `pokemon-form/10134` as the name client decodes it (real languages and texts, trimmed).
private func megaFormServer() -> @Sendable (URL) async throws -> Data {
    { url in
        func entries(_ byCode: [String: String]) -> String {
            byCode.map { #"{"language":{"name":"\#($0.key)"},"name":"\#($0.value)"}"# }.joined(separator: ",")
        }
        guard url.lastPathComponent == "10134", url.path.contains("pokemon-form") else { throw URLError(.fileDoesNotExist) }
        let names = entries(["fr": "Méga-Dracaufeu X", "de": "Mega-Glurak X", "en": "Mega Charizard X"])
        let formNames = entries(["ja-hrkt": "メガリザードンＸ", "ko": "메가리자몽X", "fr": "Méga-Dracaufeu X", "de": "Mega-Form",
                                 "es": "Mega-Charizard X", "en": "Mega Charizard X", "ja": "メガリザードンＸ"])
        return Data(#"{"names":[\#(names)],"form_names":[\#(formNames)]}"#.utf8)
    }
}

@MainActor
final class MegaEvolutionScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func mon(_ id: String, base: Int, path: [Int]? = nil, form: String? = nil, gender: PokemonGender? = nil,
                     mega: String? = nil, shiny: Bool = false) -> MonState {
        let path = path ?? [base]
        var m = MonState(baseID: base, pathIDs: path, plannedPathIDs: path, stageIndex: path.count - 1, usedAtStage: 0,
                         rarity: .common, totalForms: path.count, isShiny: shiny, form: form.map { PokemonForm($0) })
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.gender = gender
        m.profile?.experienceTokens = 0
        m.mega = mega
        return m
    }

    private func dexEntry(_ chain: [Int]) -> DexEntry {
        DexEntry(baseID: chain[0], finalID: chain.last!, chainOrder: chain, rarity: .common, caughtAt: megaEpoch)
    }

    /// A Pikachu representative "rep", `party` after it, `box` in the first box.
    private func makeState(party: [MonState] = [], box: [MonState] = [], inventory: [String: Int] = [:],
                           dex: [DexEntry] = [], used: Int = 0, rep: MonState? = nil) -> CompanionState {
        var state = CompanionState()
        state.language = .en
        state.usedSinceInstall = used
        state.inventory = inventory
        state.dex = dex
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
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mega-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let suite = "mega-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(1.0, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return (dir.appendingPathComponent("companion-state.json"), defaults)
    }

    private func open(file: URL, defaults: UserDefaults, seed: UInt64 = 7,
                      details: (any PokemonDetailProviding)? = nil) -> CompanionStore {
        CompanionStore(provider: MegaProvider(), detailProvider: details, clock: { megaEpoch }, fileURL: file,
                       rng: SeededRNG(seed: seed), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func store(_ state: CompanionState, details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        let (file, defaults) = try fileAndDefaults()
        try JSONEncoder().encode(state).write(to: file)
        return open(file: file, defaults: defaults, details: details)
    }

    private func kinds(_ actions: [PartyStripAction]) -> [PartyStripAction.Kind] { actions.map(\.kind) }
    private func boxKinds(_ actions: [BoxGridAction]) -> [BoxGridAction.Kind] { actions.map(\.kind) }

    // MARK: AC1 catalog

    func test_Given_the_catalog_When_reading_every_PokeAPI_mega_and_primal_Then_all_99_are_there_with_species_value_ids_and_stone() throws {
        XCTAssertEqual(expectedRows.count, 99)
        XCTAssertEqual(MegaEvolutions.catalog.count, 99)
        XCTAssertEqual(Set(MegaEvolutions.catalog.map(\.pokemonID)).count, 99, "every variety once")
        for row in expectedRows {
            let e = try entry(row.pokemonID)
            XCTAssertEqual(e.speciesID, row.species, "\(row.pokemonID)")
            XCTAssertEqual(e.value, row.value, "\(row.pokemonID)")
            XCTAssertEqual(e.formID, row.formID, "\(row.pokemonID)")
            XCTAssertTrue((1...1025).contains(e.speciesID), "\(row.pokemonID) outside the Pokedex range")
            if row.species != 384 { XCTAssertEqual(e.stone?.itemName, row.stone, "\(row.pokemonID) \(row.value)") }
            XCTAssertEqual(MegaEvolutions.entry(speciesID: row.species, value: row.value)?.pokemonID, row.pokemonID)
        }
        XCTAssertEqual(Set(MegaEvolutions.catalog.map(\.speciesID)), Set(expectedRows.map(\.species)))
    }

    func test_Given_Charizard_When_reading_its_entries_Then_mega_x_10034_and_mega_y_10035_with_Charizardite_X_and_Y() throws {
        let entries = MegaEvolutions.entries(speciesID: 6)
        XCTAssertEqual(entries.map(\.pokemonID), [10034, 10035])
        XCTAssertEqual(entries.map(\.value), ["mega-x", "mega-y"])
        XCTAssertEqual(entries.map(\.stone), [zardX, zardY])
        XCTAssertEqual(zardX.displayName(.en), "Charizardite X")
        XCTAssertEqual(zardY.displayName(.en), "Charizardite Y")
        XCTAssertEqual(zardX.displayName(.ko), "리자몽나이트X")
        XCTAssertEqual(MegaEvolutions.entries(speciesID: 25), [], "Pikachu has no mega")
    }

    func test_Given_Kyogre_and_Groudon_When_reading_the_catalog_Then_they_are_primal_with_Blue_and_Red_Orb() throws {
        let kyogre = try XCTUnwrap(MegaEvolutions.entries(speciesID: 382).first)
        XCTAssertEqual([kyogre.value, "\(kyogre.pokemonID)", kyogre.stone?.itemName ?? ""], ["primal", "10077", "blue-orb"])
        let groudon = try XCTUnwrap(MegaEvolutions.entries(speciesID: 383).first)
        XCTAssertEqual([groudon.value, "\(groudon.pokemonID)", groudon.stone?.itemName ?? ""], ["primal", "10078", "red-orb"])
        XCTAssertEqual(MegaStone("blue-orb").displayName(.ko), "쪽빛구슬")
        XCTAssertEqual(MegaStone("red-orb").displayName(.en), "Red Orb")
    }

    func test_Given_species_with_two_looks_When_reading_the_catalog_Then_each_mega_is_bound_to_its_gender_or_look() throws {
        let male = try entry(10314), female = try entry(10326)
        XCTAssertEqual([male.gender, female.gender], [.male, .female])
        XCTAssertEqual(male.speciesID, 678)
        XCTAssertEqual(male.stone, female.stone, "PokeAPI has one item, meowsticite")
        XCTAssertEqual(Set(MegaEvolutions.entries(speciesID: 678).map(\.pokemonID)), [10314, 10326])
        XCTAssertEqual([try entry(10322), try entry(10323), try entry(10324)].map(\.baseForm),
                       [PokemonForm("curly"), PokemonForm("droopy"), PokemonForm("stretchy")])
        XCTAssertEqual(try entry(10318).baseForm, PokemonForm("original"))
        XCTAssertNil(try entry(10317).baseForm, "the plain Magearna's mega")
        XCTAssertNil(try entry(10034).baseForm)
        XCTAssertNil(try entry(10034).gender)
    }

    func test_Given_the_Z_samples_and_the_Z_A_newcomers_When_reading_the_catalog_Then_they_are_there() throws {
        for species in [359, 445, 448] {
            XCTAssertEqual(MegaEvolutions.entries(speciesID: species).map(\.value), ["mega", "mega-z"], "#\(species)")
        }
        XCTAssertEqual(MegaEvolutions.entries(speciesID: 359).last?.stone, MegaStone("absolite-z"))
        XCTAssertEqual(MegaStone("absolite-z").displayName(.ko), "앱솔나이트Z")
        XCTAssertEqual(MegaEvolutions.entries(speciesID: 26).map(\.pokemonID), [10304, 10305])
        XCTAssertEqual(MegaEvolutions.entries(speciesID: 150).map(\.pokemonID), [10043, 10044])
        XCTAssertEqual([36, 121, 149].map { MegaEvolutions.entries(speciesID: $0).first?.pokemonID }, [10278, 10280, 10281],
                       "Mega Clefable, Starmie, Dragonite")
        XCTAssertEqual(MegaStone("meowsticite").displayName(.ko), "냐오닉스나이트")
    }

    func test_Given_the_stones_When_reading_names_price_and_sprite_Then_8_languages_resolve_and_pt_ru_fall_back_to_English() {
        XCTAssertEqual(MegaEvolutions.stones.count, 94)
        XCTAssertEqual(Set(MegaEvolutions.stones.map(\.itemName)), Set(expectedRows.compactMap(\.stone)))
        let expected: [AppLanguage: String] = [.ko: "리자몽나이트X", .en: "Charizardite X", .ja: "リザードナイトＸ", .es: "Charizardita X",
                                               .fr: "Dracaufite X", .de: "Gluraknit X", .pt: "Charizardite X", .ru: "Charizardite X"]
        for language in AppLanguage.allCases { XCTAssertEqual(zardX.displayName(language), expected[language], "\(language)") }
        XCTAssertEqual(zardX.basePrice, 2_500_000_000)
        XCTAssertEqual(zardX.spriteName, "charizardite-x")
        for language in AppLanguage.allCases {
            XCTAssertFalse(MegaEvolutions.groupTitle(language).isEmpty, "\(language)")
            XCTAssertFalse(MegaEvolutions.ownedText(language).isEmpty, "\(language)")
        }
        XCTAssertEqual(MegaEvolutions.groupTitle(.en), "Mega Stones")
        XCTAssertNotEqual(MegaEvolutions.groupTitle(.en), MegaEvolutions.groupTitle(.ko))
    }

    func test_Given_the_form_catalog_When_listing_forms_Then_no_mega_or_primal_value_is_a_PokemonForm() {
        let values = Set(MegaEvolutions.catalog.map(\.value))
        for (species, entries) in PokemonForm.catalog {
            for e in entries { XCTAssertFalse(values.contains(e.form.rawValue), "#\(species) \(e.form.rawValue)") }
        }
        XCTAssertEqual(PokemonForm.forms(speciesID: 6), [])
    }

    // MARK: AC2 shop

    func test_Given_no_Charizard_in_the_Pokedex_When_listing_the_shop_Then_no_mega_stone_shows() throws {
        let s = try store(makeState(used: 30 * megaBillion))
        XCTAssertEqual(Set(s.shopEntries(for: .evolutionItems)), Set(EvolutionItem.allCases.map { ShopEntry.evolutionItem($0) } + [.maxSoup]))
        XCTAssertFalse(s.shopEntries.contains(.megaStone(zardX)))
        XCTAssertFalse(s.shopEntries.contains(.megaStone(MegaStone("raichunite-x"))), "a Pikachu is not a Raichu")
    }

    func test_Given_Charizard_registered_When_listing_the_shop_Then_only_its_two_stones_join_the_Evolution_tab() throws {
        let s = try store(makeState(dex: [dexEntry([4, 5, 6])], used: 30 * megaBillion))
        let evolution = Set(EvolutionItem.allCases.map { ShopEntry.evolutionItem($0) } + [.maxSoup])
        XCTAssertEqual(Set(s.shopEntries(for: .evolutionItems)), evolution.union([.megaStone(zardX), .megaStone(zardY)]))
        XCTAssertFalse(s.shopEntries(for: .basic).contains(.megaStone(zardX)))
        XCTAssertFalse(s.shopEntries(for: .evolutionItems).contains(.megaStone(MegaStone("venusaurite"))))
    }

    func test_Given_Charizard_registered_and_3B_tokens_When_buying_Charizardite_X_Then_5_hundred_million_remain_X_leaves_the_shop_Y_stays_and_the_bag_holds_X() throws {
        let s = try store(makeState(dex: [dexEntry([4, 5, 6])], used: 3 * megaBillion))
        XCTAssertEqual(s.price(of: zardX), 2_500_000_000)
        XCTAssertEqual(s.price(of: ShopEntry.megaStone(zardX)), 2_500_000_000)
        XCTAssertTrue(s.canBuy(zardX))
        XCTAssertTrue(s.buy(zardX))
        XCTAssertEqual(s.availableTokens, 500_000_000)
        XCTAssertTrue(s.ownsMegaStone(zardX))
        XCTAssertFalse(s.ownsMegaStone(zardY))
        XCTAssertFalse(s.shopEntries(for: .evolutionItems).contains(.megaStone(zardX)))
        XCTAssertTrue(s.shopEntries(for: .evolutionItems).contains(.megaStone(zardY)))
        XCTAssertEqual(s.bagMegaStones, [zardX])
        XCTAssertEqual(s.state.inventory["charizardite-x"], 1)
        XCTAssertFalse(s.buy(zardX), "one purchase per stone")
        XCTAssertEqual(s.availableTokens, 500_000_000)
        XCTAssertEqual(s.state.inventory["charizardite-x"], 1)
    }

    func test_Given_Charizard_registered_and_2B_tokens_When_buying_Then_it_fails_and_nothing_changes() throws {
        let s = try store(makeState(dex: [dexEntry([4, 5, 6])], used: 2 * megaBillion))
        XCTAssertFalse(s.canBuy(zardX))
        XCTAssertFalse(s.buy(zardX))
        XCTAssertEqual(s.availableTokens, 2 * megaBillion)
        XCTAssertFalse(s.ownsMegaStone(zardX))
        XCTAssertEqual(s.bagMegaStones, [])
        XCTAssertTrue(s.shopEntries(for: .evolutionItems).contains(.megaStone(zardX)))
        XCTAssertTrue(try store(makeState(dex: [dexEntry([4, 5, 6])], used: 2_500_000_000)).canBuy(zardX), "exactly the price")
    }

    func test_Given_shop_difficulty_2_When_reading_the_price_Then_it_is_25B_times_2() throws {
        let s = try store(makeState(dex: [dexEntry([4, 5, 6])], used: 4 * megaBillion))
        s.setShopDifficulty(2)
        XCTAssertEqual(s.price(of: zardX), 5_000_000_000)
        XCTAssertFalse(s.canBuy(zardX))
        XCTAssertFalse(s.buy(zardX))
        XCTAssertEqual(s.availableTokens, 4 * megaBillion)
    }

    // MARK: AC3 actions

    func test_Given_Charizardite_X_owned_and_a_party_Charizard_When_reading_the_action_row_Then_Mega_Evolve_X_shows_and_not_Y_or_Revert() throws {
        let state = makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: ["charizardite-x": 1])
        let k = kinds(PartyStrip.actions(for: "zard", in: state))
        XCTAssertTrue(k.contains(.megaEvolve(10034)))
        XCTAssertFalse(k.contains(.megaEvolve(10035)), "Y needs its own stone")
        XCTAssertFalse(k.contains(.revertMega))
        XCTAssertEqual(state.megaOptions(forIndividual: "zard").map(\.pokemonID), [10034])
        XCTAssertTrue(k.contains(.makeRepresentative) && k.contains(.release), "the usual actions stay")
    }

    func test_Given_both_Charizard_stones_When_reading_the_action_row_Then_both_buttons_show_in_X_then_Y_order() throws {
        let state = makeState(party: [mon("zard", base: 4, path: [4, 5, 6])],
                              inventory: ["charizardite-x": 1, "charizardite-y": 1])
        XCTAssertEqual(state.megaOptions(forIndividual: "zard").map(\.pokemonID), [10034, 10035])
        let k = kinds(PartyStrip.actions(for: "zard", in: state))
        XCTAssertTrue(k.contains(.megaEvolve(10034)) && k.contains(.megaEvolve(10035)))
    }

    func test_Given_no_stone_or_another_species_stone_When_reading_the_action_row_Then_there_is_no_mega_button() throws {
        let none = makeState(party: [mon("zard", base: 4, path: [4, 5, 6])])
        let other = makeState(party: [mon("zard", base: 4, path: [4, 5, 6]), mon("pika", base: 25)],
                              inventory: ["venusaurite": 1, "raichunite-x": 1])
        for state in [none, other] {
            for id in ["zard", "pika"] where state.party.contains(where: { $0.id == id }) {
                let k = kinds(PartyStrip.actions(for: id, in: state))
                XCTAssertFalse(k.contains(.megaEvolve(10034)) || k.contains(.megaEvolve(10033)) || k.contains(.megaEvolve(10304)), id)
                XCTAssertFalse(k.contains(.revertMega), id)
            }
            XCTAssertEqual(state.megaOptions(forIndividual: "zard"), [])
        }
    }

    func test_Given_Charizardite_X_When_pressing_Mega_Evolve_then_Revert_in_the_party_Then_the_mon_becomes_Mega_Charizard_X_and_back() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: ["charizardite-x": 1]))
        let controller = PartyStripController(store: s)
        controller.select("zard")
        controller.perform(.megaEvolve(10034))
        XCTAssertEqual(s.state.individual(id: "zard")?.mega, "mega-x")
        XCTAssertEqual(s.state.individual(id: "zard")?.megaEntry?.pokemonID, 10034)
        XCTAssertEqual(s.state.individual(id: "zard")?.currentID, 6, "the species is unchanged")
        let k = kinds(PartyStrip.actions(for: "zard", in: s.state))
        XCTAssertTrue(k.contains(.revertMega))
        XCTAssertFalse(k.contains(where: { if case .megaEvolve = $0 { true } else { false } }), "a mega only offers Revert")
        if controller.selectedSlotID != "zard" { controller.select("zard") }
        controller.perform(.revertMega)
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
        XCTAssertEqual(s.state.individual(id: "zard")?.currentID, 6)
        XCTAssertTrue(kinds(PartyStrip.actions(for: "zard", in: s.state)).contains(.megaEvolve(10034)))
    }

    func test_Given_only_Charizardite_X_When_asking_for_Mega_Charizard_Y_Then_it_cannot_and_X_still_works() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: ["charizardite-x": 1]))
        XCTAssertFalse(s.canMegaEvolve("zard", to: try entry(10035)))
        XCTAssertFalse(s.megaEvolve("zard", to: try entry(10035)))
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
        XCTAssertTrue(s.canMegaEvolve("zard", to: try entry(10034)))
        XCTAssertTrue(s.megaEvolve("zard", to: try entry(10034)))
        XCTAssertEqual(s.state.individual(id: "zard")?.mega, "mega-x")
    }

    func test_Given_Charizardite_Y_When_pressing_Mega_Evolve_in_the_box_Then_the_boxed_Charizard_becomes_Mega_Charizard_Y() throws {
        let s = try store(makeState(box: [mon("boxed", base: 4, path: [4, 5, 6])], inventory: ["charizardite-y": 1]))
        XCTAssertEqual(boxKinds(BoxGrid.actions(for: "boxed", in: s.state)).filter { $0 == .megaEvolve(10035) }.count, 1)
        XCTAssertFalse(boxKinds(BoxGrid.actions(for: "boxed", in: s.state)).contains(.megaEvolve(10034)))
        let controller = BoxController(store: s)
        controller.select("boxed")
        controller.perform(.megaEvolve(10035))
        XCTAssertEqual(s.state.individual(id: "boxed")?.mega, "mega-y")
        XCTAssertTrue(boxKinds(BoxGrid.actions(for: "boxed", in: s.state)).contains(.revertMega))
        if controller.selectedSlotID != "boxed" { controller.select("boxed") }
        controller.perform(.revertMega)
        XCTAssertNil(s.state.individual(id: "boxed")?.mega)
    }

    func test_Given_Kyogre_with_the_Blue_Orb_When_toggling_Then_it_goes_primal_and_back_for_free() throws {
        let s = try store(makeState(party: [mon("kyo", base: 382)], inventory: ["blue-orb": 1], used: 0))
        let before = s.availableTokens
        XCTAssertTrue(s.megaEvolve("kyo", to: try entry(10077)))
        XCTAssertEqual(s.state.individual(id: "kyo")?.mega, "primal")
        XCTAssertTrue(s.revertMega("kyo"))
        XCTAssertTrue(s.megaEvolve("kyo", to: try entry(10077)), "no limit on toggles")
        XCTAssertEqual(s.availableTokens, before, "toggling costs nothing")
        XCTAssertEqual(s.state.inventory["blue-orb"], 1, "the stone is never consumed")
    }

    func test_Given_Meowstic_of_each_gender_and_the_one_stone_When_reading_actions_Then_each_gets_only_its_own_mega() throws {
        let state = makeState(party: [mon("he", base: 677, path: [677, 678], gender: .male),
                                      mon("she", base: 677, path: [677, 678], gender: .female)],
                              inventory: ["meowsticite": 1])
        let he = kinds(PartyStrip.actions(for: "he", in: state)), she = kinds(PartyStrip.actions(for: "she", in: state))
        XCTAssertTrue(he.contains(.megaEvolve(10314)))
        XCTAssertFalse(he.contains(.megaEvolve(10326)))
        XCTAssertTrue(she.contains(.megaEvolve(10326)))
        XCTAssertFalse(she.contains(.megaEvolve(10314)))
    }

    func test_Given_Tatsugiri_looks_and_Magearna_looks_When_reading_actions_Then_each_individual_gets_its_own_mega() throws {
        let state = makeState(party: [mon("c", base: 978, form: "curly"), mon("d", base: 978, form: "droopy"),
                                      mon("s", base: 978, form: "stretchy"),
                                      mon("mo", base: 801, form: "original"), mon("mp", base: 801)],
                              inventory: ["tatsugirinite": 1, "magearnite": 1])
        func offered(_ id: String) -> [Int] { state.megaOptions(forIndividual: id).map(\.pokemonID) }
        XCTAssertEqual(offered("c"), [10322])
        XCTAssertEqual(offered("d"), [10323])
        XCTAssertEqual(offered("s"), [10324])
        XCTAssertEqual(offered("mo"), [10318])
        XCTAssertEqual(offered("mp"), [10317])
    }

    // MARK: AC4 look, details and persistence

    func test_Given_Mega_Charizard_X_When_requesting_sprites_Then_front_back_and_shiny_use_pokemonID_10034_and_plain_keys_are_unchanged() {
        func gif(shiny: Bool = false, back: Bool = false, mega: String?) -> String {
            SpriteStore.spriteURL(speciesID: 6, animated: true, shiny: shiny, form: nil, back: back, mega: mega).absoluteString
        }
        XCTAssertEqual(gif(mega: "mega-x"), "\(gifBase)/10034.gif")
        XCTAssertEqual(gif(back: true, mega: "mega-x"), "\(gifBase)/back/10034.gif")
        XCTAssertEqual(gif(shiny: true, mega: "mega-x"), "\(gifBase)/shiny/10034.gif")
        XCTAssertEqual(gif(shiny: true, back: true, mega: "mega-x"), "\(gifBase)/back/shiny/10034.gif")
        XCTAssertEqual(gif(mega: "mega-y"), "\(gifBase)/10035.gif")
        XCTAssertEqual(gif(mega: nil), "\(gifBase)/6.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 6, animated: false, shiny: true, mega: "mega-x").absoluteString,
                       "\(spriteBase)/shiny/10034.png")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 678, animated: true, shiny: false, mega: "female-mega").absoluteString,
                       "\(gifBase)/10326.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 382, animated: true, shiny: false, mega: "primal").absoluteString,
                       "\(gifBase)/10077.gif")
        func key(shiny: Bool = false, back: Bool = false, animated: Bool = true, mega: String? = nil) -> String {
            SpriteStore.cacheKey(speciesID: 6, animated: animated, shiny: shiny, form: nil, back: back, mega: mega)
        }
        let keys = [key(), key(mega: "mega-x"), key(mega: "mega-y"), key(shiny: true, mega: "mega-x"), key(back: true, mega: "mega-x"),
                    key(shiny: true, back: true, mega: "mega-x"), key(animated: false, mega: "mega-x"), key(shiny: true), key(back: true)]
        XCTAssertEqual(Set(keys).count, keys.count, "\(keys)")
        XCTAssertEqual(key(), "6-a")
        XCTAssertEqual(key(back: true), "6-back-a")
    }

    func test_Given_a_party_with_a_mega_and_a_plain_Charizard_When_details_load_Then_each_row_shows_its_own_types_and_asks_the_right_variety() async throws {
        let details = MegaDetails()
        let s = try store(makeState(party: [mon("x", base: 4, path: [4, 5, 6], mega: "mega-x"),
                                            mon("plain", base: 4, path: [4, 5, 6]),
                                            mon("mew", base: 150, mega: "mega-y")]), details: details)
        await s.loadMegaDetails(try entry(10034))
        await s.loadMegaDetails(try entry(10044))
        await s.loadPokemonDetails(speciesID: 6, form: nil)
        await s.loadPokemonDetails(speciesID: 150, form: nil)
        let rows = HomePartyMenu.rows(store: s)
        func row(_ id: String) throws -> HomePartyRow { try XCTUnwrap(rows.first { $0.slotID == id }) }
        XCTAssertEqual(try row("x").types, ["fire", "dragon"])
        XCTAssertEqual(try row("x").mega, "mega-x")
        XCTAssertEqual(try row("x").speciesID, 6)
        XCTAssertEqual(try row("plain").types, ["fire", "flying"], "a plain Charizard must not borrow the mega types")
        XCTAssertNil(try row("plain").mega)
        XCTAssertEqual(try row("mew").mega, "mega-y")
        let asked = await details.requests
        XCTAssertTrue(asked.contains("mega:10034") && asked.contains("mega:10044"), "\(asked)")
        XCTAssertFalse(asked.contains("mega:10035") || asked.contains("mega:10043"), "the other variety is never asked: \(asked)")
        XCTAssertEqual(s.megaDetails(try entry(10034))?.types, ["fire", "dragon"])
        XCTAssertNil(s.megaDetails(try entry(10035)), "never loaded")
    }

    func test_Given_every_catalog_entry_When_loading_its_details_Then_the_types_are_those_of_its_own_PokeAPI_variety() async throws {
        let s = try store(makeState(), details: MegaDetails())
        for row in expectedRows {
            let e = try entry(row.pokemonID)
            await s.loadMegaDetails(e)
            XCTAssertEqual(s.megaDetails(e)?.types, row.types, "\(row.pokemonID) \(row.value)")
        }
    }

    func test_Given_a_failing_mega_details_fetch_When_loading_Then_types_stay_empty_without_a_crash() async throws {
        let s = try store(makeState(party: [mon("odd", base: 6, mega: "mega-x")]), details: OfflineDetails())
        await s.loadMegaDetails(try entry(10034))
        XCTAssertNil(s.megaDetails(try entry(10034)))
        XCTAssertEqual(HomePartyMenu.rows(store: s).first { $0.slotID == "odd" }?.types, [])
    }

    func test_Given_PokeAPI_form_names_When_labelling_Mega_Charizard_X_in_each_language_Then_names_win_over_form_names_and_gaps_fall_back_to_English() async throws {
        let client = PokemonNameClient(directory: nil, fetch: megaFormServer())
        let names = PokemonNameDisplayStore()
        let resource = MegaEvolutions.nameResource(try entry(10034))
        XCTAssertEqual(resource.name, "10134")
        XCTAssertEqual(resource.kind, .megaForm)
        XCTAssertNotEqual(MegaEvolutions.nameResource(try entry(10035)), resource)
        let loaded = await names.load(resource, provider: client)
        XCTAssertTrue(loaded)
        let expected: [AppLanguage: String] = [
            .en: "Mega Charizard X", .ko: "메가리자몽X", .ja: "メガリザードンＸ", .es: "Mega-Charizard X",
            .fr: "Méga-Dracaufeu X", .de: "Mega-Glurak X", .pt: "Mega Charizard X", .ru: "Mega Charizard X",
        ]
        for language in AppLanguage.allCases {
            XCTAssertEqual(MegaEvolutions.label(try entry(10034), language: language, names: names), expected[language], "\(language)")
        }
    }

    func test_Given_a_mega_state_When_the_save_is_opened_again_Then_the_mega_state_is_still_there() throws {
        let (file, defaults) = try fileAndDefaults()
        try JSONEncoder().encode(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: ["charizardite-x": 1])).write(to: file)
        let first = open(file: file, defaults: defaults)
        XCTAssertTrue(first.megaEvolve("zard", to: try entry(10034)))
        let again = open(file: file, defaults: defaults)
        XCTAssertEqual(again.state.individual(id: "zard")?.mega, "mega-x")
        XCTAssertEqual(again.state.individual(id: "zard")?.megaEntry?.pokemonID, 10034)
        XCTAssertEqual(HomePartyMenu.rows(store: again).first { $0.slotID == "zard" }?.mega, "mega-x")
        XCTAssertTrue(again.revertMega("zard"))
        XCTAssertNil(open(file: file, defaults: defaults).state.individual(id: "zard")?.mega)
    }

    // MARK: AC5 growth, evolution, hatching

    func test_Given_a_mega_representative_When_100M_tokens_arrive_Then_experience_and_level_grow_like_a_plain_one_and_the_species_stays() throws {
        let mega = try store(makeState(rep: mon("rep", base: 4, path: [4, 5, 6], mega: "mega-x")))
        let plain = try store(makeState(rep: mon("rep", base: 4, path: [4, 5, 6])))
        XCTAssertEqual(mega.state.active?.profile?.level, 5)
        mega.applyUsage(100_000_000)
        plain.applyUsage(100_000_000)
        XCTAssertEqual(mega.state.active?.profile?.experienceTokens, 100_000_000)
        XCTAssertEqual(mega.state.active?.profile?.level, 7, "100M at 39M per level: Lv.5 + 2")
        XCTAssertEqual(mega.state.active?.profile?.level, plain.state.active?.profile?.level)
        XCTAssertEqual(mega.state.active?.currentID, 6)
        XCTAssertEqual(mega.state.active?.mega, "mega-x", "growth never reverts it")
    }

    func test_Given_hatch_rolls_of_mega_capable_lines_When_rolling_Then_no_mega_value_ever_comes_out() throws {
        let megaValues = Set(MegaEvolutions.catalog.map(\.value))
        for base in [4, 382, 383, 677, 977, 978, 801] {
            for seed in UInt64(1)...5 {
                let (file, defaults) = try fileAndDefaults()
                try JSONEncoder().encode(makeState()).write(to: file)
                let s = open(file: file, defaults: defaults, seed: seed)
                for _ in 0..<200 {
                    if let form = s.rollLineForm(baseID: base) { XCTAssertFalse(megaValues.contains(form.rawValue), "base \(base): \(form)") }
                }
            }
            XCTAssertTrue(PokemonForm.lineForms(baseID: base).allSatisfy { !megaValues.contains($0.rawValue) }, "base \(base)")
        }
    }

    func test_Given_hatching_Charmander_Kyogre_and_Groudon_When_the_egg_opens_Then_the_individual_is_never_mega() async throws {
        for base in [4, 382, 383] {
            for seed in UInt64(1)...10 {
                let (file, defaults) = try fileAndDefaults()
                let json = #"{"installBaselineSet":true,"usedSinceInstall":0,"spentTokens":0,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"dex":[],"collectedFinals":[]}"#
                try Data(json.utf8).write(to: file)
                let s = open(file: file, defaults: defaults, seed: seed)
                await s.hatch(baseID: base)
                XCTAssertEqual(s.state.active?.baseID, base)
                XCTAssertNil(s.state.active?.mega, "base \(base) seed \(seed)")
            }
        }
    }

    // MARK: AC6 failure paths

    func test_Given_no_stone_When_calling_Mega_Evolve_directly_Then_it_fails_and_the_mon_is_unchanged() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])]))
        XCTAssertFalse(s.canMegaEvolve("zard", to: try entry(10034)))
        XCTAssertFalse(s.megaEvolve("zard", to: try entry(10034)))
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
        XCTAssertFalse(s.revertMega("zard"), "nothing to revert")
        XCTAssertNil(s.state.individual(id: "zard")?.mega)
    }

    func test_Given_the_wrong_species_or_an_egg_or_a_stranger_id_When_calling_Mega_Evolve_directly_Then_it_fails() throws {
        let s = try store(makeState(party: [mon("pika", base: 25)], inventory: ["charizardite-x": 1, "venusaurite": 1]))
        XCTAssertFalse(s.megaEvolve("pika", to: try entry(10034)), "a Pikachu is not a Charizard")
        XCTAssertFalse(s.megaEvolve("pika", to: try entry(10033)), "and the stone must match the entry")
        XCTAssertFalse(s.megaEvolve("nobody", to: try entry(10034)))
        XCTAssertNil(s.state.individual(id: "pika")?.mega)
    }

    func test_Given_a_female_Meowstic_and_male_mega_When_calling_Mega_Evolve_directly_Then_it_fails_and_no_male_button_shows() throws {
        let s = try store(makeState(party: [mon("she", base: 677, path: [677, 678], gender: .female),
                                            mon("he", base: 677, path: [677, 678], gender: .male)],
                                    inventory: ["meowsticite": 1]))
        XCTAssertFalse(s.canMegaEvolve("she", to: try entry(10314)))
        XCTAssertFalse(s.megaEvolve("she", to: try entry(10314)))
        XCTAssertNil(s.state.individual(id: "she")?.mega)
        XCTAssertFalse(kinds(PartyStrip.actions(for: "she", in: s.state)).contains(.megaEvolve(10314)))
        XCTAssertFalse(s.megaEvolve("he", to: try entry(10326)), "and the male cannot take the female mega")
        XCTAssertTrue(s.megaEvolve("she", to: try entry(10326)))
        XCTAssertEqual(s.state.individual(id: "she")?.mega, "female-mega")
    }

    func test_Given_a_Tatsugiri_of_the_wrong_look_When_calling_Mega_Evolve_directly_Then_it_fails() throws {
        let s = try store(makeState(party: [mon("d", base: 978, form: "droopy")], inventory: ["tatsugirinite": 1]))
        XCTAssertFalse(s.megaEvolve("d", to: try entry(10322)))
        XCTAssertFalse(s.megaEvolve("d", to: try entry(10324)))
        XCTAssertNil(s.state.individual(id: "d")?.mega)
        XCTAssertTrue(s.megaEvolve("d", to: try entry(10323)))
    }

    func test_Given_saved_mega_values_mega_q_and_a_value_of_another_species_When_opening_Then_the_mons_show_their_original_look_without_a_crash() throws {
        let state = makeState(party: [mon("q", base: 4, path: [4, 5, 6], mega: "mega-q"),
                                      mon("pika", base: 25, mega: "mega-x"),
                                      mon("she", base: 677, path: [677, 678], gender: .female, mega: "male-mega")],
                              inventory: ["charizardite-x": 1])
        let s = try store(state)
        for id in ["q", "pika", "she"] { XCTAssertNil(s.state.individual(id: id)?.megaEntry, id) }
        let rows = HomePartyMenu.rows(store: s)
        for id in ["q", "pika", "she"] { XCTAssertNil(rows.first { $0.slotID == id }?.mega, id) }
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 6, animated: true, shiny: false, mega: "mega-q").absoluteString, "\(gifBase)/6.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: true, shiny: false, mega: "mega-x").absoluteString, "\(gifBase)/25.gif")
        XCTAssertEqual(SpriteStore.cacheKey(speciesID: 6, animated: true, shiny: false, form: nil, back: false, mega: "mega-q"),
                       SpriteStore.cacheKey(speciesID: 6, animated: true, shiny: false))
        // The broken value is simply "not mega": the stone still offers the real mega, and nothing offers a revert.
        let k = kinds(PartyStrip.actions(for: "q", in: s.state))
        XCTAssertTrue(k.contains(.megaEvolve(10034)))
        XCTAssertFalse(k.contains(.revertMega))
        XCTAssertTrue(s.megaEvolve("q", to: try entry(10034)))
        XCTAssertEqual(s.state.individual(id: "q")?.mega, "mega-x")
    }

    func test_Given_a_save_written_before_mega_evolution_When_opening_Then_nothing_is_mega_and_everything_else_is_unchanged() throws {
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":7,"spentTokens":3,"party":[{"id":"old","mon":{"baseID":4,"pathIDs":[4,5,6],"stageIndex":2,"usedAtStage":0,"rarity":"common","totalForms":3,"profile":{"instanceID":"old","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":0,"moves":[]}}}],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"old","dex":[]}"#
        let (file, defaults) = try fileAndDefaults()
        try Data(json.utf8).write(to: file)
        let s = open(file: file, defaults: defaults)
        let old = try XCTUnwrap(s.state.individual(id: "old"))
        XCTAssertNil(old.mega)
        XCTAssertNil(old.megaEntry)
        XCTAssertEqual([old.currentID, old.profile?.level ?? 0, s.state.usedSinceInstall, s.state.spentTokens], [6, 20, 7, 3])
        XCTAssertEqual(HomePartyMenu.lead(store: s).speciesID, 6)
        XCTAssertNil(HomePartyMenu.lead(store: s).mega)
        XCTAssertEqual(s.state.inventory, [:])
    }

    // MARK: Rework round 1

    /// Waits until the store has loaded the representative's evolution line (the name needs it).
    private func lineLoaded(_ s: CompanionStore) async throws {
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<100 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(s.currentLine)
    }

    // D47: a mega belongs to the species' own form only.
    func test_Given_Alolan_Raichu_and_Galarian_Slowbro_with_their_stones_When_reading_options_and_calling_Mega_Evolve_Then_they_fail_while_the_plain_ones_can() throws {
        let state = makeState(party: [mon("alo", base: 172, path: [172, 25, 26], form: "alola"),
                                      mon("pr", base: 172, path: [172, 25, 26]),
                                      mon("gal", base: 79, path: [79, 80], form: "galar"),
                                      mon("ps", base: 79, path: [79, 80])],
                              inventory: ["raichunite-x": 1, "raichunite-y": 1, "slowbronite": 1])
        XCTAssertEqual(state.individual(id: "alo")?.form, PokemonForm("alola"), "the fixture really is Alolan")
        XCTAssertEqual(state.individual(id: "gal")?.form, PokemonForm("galar"), "the fixture really is Galarian")
        let s = try store(state)
        for id in ["alo", "gal"] {
            XCTAssertEqual(s.state.megaOptions(forIndividual: id), [], id)
            XCTAssertTrue(kinds(PartyStrip.actions(for: id, in: s.state)).filter(\.isMega).isEmpty, id)
        }
        for pokemonID in [10304, 10305] {
            XCTAssertFalse(s.canMegaEvolve("alo", to: try entry(pokemonID)))
            XCTAssertFalse(s.megaEvolve("alo", to: try entry(pokemonID)))
        }
        XCTAssertFalse(s.megaEvolve("gal", to: try entry(10071)))
        XCTAssertNil(s.state.individual(id: "alo")?.mega)
        XCTAssertNil(s.state.individual(id: "gal")?.mega)
        XCTAssertEqual(s.state.megaOptions(forIndividual: "pr").map(\.pokemonID), [10304, 10305])
        XCTAssertEqual(s.state.megaOptions(forIndividual: "ps").map(\.pokemonID), [10071])
        XCTAssertTrue(s.megaEvolve("ps", to: try entry(10071)))
    }

    // AC4: a mega shows its own name and look wherever the individual is drawn.
    func test_Given_a_mega_and_a_plain_Charizard_When_reading_party_and_box_models_Then_the_mega_has_its_mega_name_and_sprite_look() throws {
        let state = makeState(party: [mon("m", base: 4, path: [4, 5, 6], mega: "mega-x"), mon("p", base: 4, path: [4, 5, 6])],
                              box: [mon("bm", base: 4, path: [4, 5, 6], mega: "mega-y"), mon("bp", base: 4, path: [4, 5, 6])])
        let x = try entry(10034), y = try entry(10035)
        let partyNames = ["m", "p"].map { id in PartyStrip.displayName(for: state.party.first { $0.id == id }!, language: .en) }
        XCTAssertEqual(partyNames[0], MegaEvolutions.label(x, language: .en))
        XCTAssertNotEqual(partyNames[0], partyNames[1], "the plain one keeps its own name")
        XCTAssertEqual(BoxGrid.displayName(for: "bm", in: state, language: .en), MegaEvolutions.label(y, language: .en))
        XCTAssertNotEqual(BoxGrid.displayName(for: "bm", in: state, language: .en), BoxGrid.displayName(for: "bp", in: state, language: .en))
        XCTAssertNotEqual(MegaEvolutions.label(x, language: .en), MegaEvolutions.label(y, language: .en))
        let party = PartyStrip.cells(for: state)
        XCTAssertEqual(party[1].kind, .mon(speciesID: 6, isShiny: false, form: PokemonForm.megaLook("mega-x")))
        XCTAssertEqual(party[2].kind, .mon(speciesID: 6, isShiny: false, form: nil))
        let box = BoxGrid.cells(forBoxAt: 0, in: state)
        XCTAssertEqual(box[0].kind, .mon(speciesID: 6, isShiny: false, form: PokemonForm.megaLook("mega-y")))
        XCTAssertEqual(box[1].kind, .mon(speciesID: 6, isShiny: false, form: nil))
    }

    func test_Given_a_representative_Charizard_When_it_Mega_Evolves_Then_the_title_and_menu_bar_subject_show_the_mega_and_Revert_restores_them() async throws {
        let s = try store(makeState(party: [], inventory: ["charizardite-x": 1], rep: mon("rep", base: 4, path: [4, 5, 6])))
        try await lineLoaded(s)
        let plainName = s.displayName
        XCTAssertNil(s.representativeSubject.form)
        XCTAssertTrue(s.megaEvolve("rep", to: try entry(10034)))
        XCTAssertEqual(s.displayName, MegaEvolutions.label(try entry(10034), language: .en))
        XCTAssertNotEqual(s.displayName, plainName)
        XCTAssertEqual(s.currentSpriteForm, PokemonForm.megaLook("mega-x"))
        XCTAssertEqual(s.representativeSubject.form, PokemonForm.megaLook("mega-x"))
        XCTAssertEqual(s.representativeSubject.speciesID, 6)
        XCTAssertTrue(s.revertMega("rep"))
        XCTAssertEqual(s.displayName, plainName)
        XCTAssertNil(s.representativeSubject.form)
    }

    // AC5: no evolution while mega (the player reverts first).
    func test_Given_a_mega_Floette_with_a_Shiny_Stone_When_using_it_Then_it_is_ineligible_fails_and_nothing_changes_until_Revert() async throws {
        let s = try store(makeState(party: [mon("fl", base: 669, path: [669, 670], mega: "mega")],
                                    inventory: ["shiny-stone": 1, "floettite": 1]))
        XCTAssertEqual(s.state.individual(id: "fl")?.megaEntry?.pokemonID, 10296, "the fixture really is mega")
        XCTAssertEqual(s.itemTargets(for: .shinyStone).first { $0.instanceID == "fl" }?.isEligible, false)
        XCTAssertFalse(s.canUseItem(.shinyStone, on: "fl"))
        let used = await s.useItem(.shinyStone, on: "fl")
        XCTAssertFalse(used)
        XCTAssertEqual(s.state.inventory["shiny-stone"], 1)
        XCTAssertEqual(s.state.individual(id: "fl")?.currentID, 670)
        XCTAssertEqual(s.state.individual(id: "fl")?.mega, "mega")

        XCTAssertTrue(s.revertMega("fl"))
        XCTAssertEqual(s.itemTargets(for: .shinyStone).first { $0.instanceID == "fl" }?.isEligible, true)
        let after = await s.useItem(.shinyStone, on: "fl")
        XCTAssertTrue(after)
        XCTAssertEqual(s.state.individual(id: "fl")?.currentID, 671)
        XCTAssertEqual(s.state.inventory["shiny-stone"], 0)
        XCTAssertNil(s.state.individual(id: "fl")?.mega)
    }

    // Mega -> another mega goes through Revert.
    func test_Given_Mega_Charizard_X_and_both_stones_When_calling_Mega_Evolve_to_Y_Then_it_fails_and_after_Revert_Y_works() throws {
        let s = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])],
                                    inventory: ["charizardite-x": 1, "charizardite-y": 1]))
        XCTAssertTrue(s.megaEvolve("zard", to: try entry(10034)))
        XCTAssertFalse(s.canMegaEvolve("zard", to: try entry(10035)))
        XCTAssertFalse(s.megaEvolve("zard", to: try entry(10035)))
        XCTAssertEqual(s.state.individual(id: "zard")?.mega, "mega-x")
        XCTAssertEqual(kinds(PartyStrip.actions(for: "zard", in: s.state)).filter(\.isMega), [.revertMega])
        XCTAssertTrue(s.revertMega("zard"))
        XCTAssertTrue(s.megaEvolve("zard", to: try entry(10035)))
        XCTAssertEqual(s.state.individual(id: "zard")?.mega, "mega-y")
    }

    // Primal Reversion wording.
    func test_Given_Kyogre_Groudon_and_Charizard_When_reading_the_action_titles_Then_primal_says_Primal_Reversion_and_Charizard_says_Mega_Evolve_X() throws {
        let state = makeState(party: [mon("kyo", base: 382), mon("gro", base: 383), mon("zard", base: 4, path: [4, 5, 6])],
                              inventory: ["blue-orb": 1, "red-orb": 1, "charizardite-x": 1])
        func title(_ id: String, _ language: AppLanguage) throws -> String {
            let kind = try XCTUnwrap(kinds(PartyStrip.actions(for: id, in: state)).first { $0.isMega })
            guard case .megaEvolve(let pokemonID) = kind else { throw XCTSkip("not a mega button") }
            return MegaEvolutions.buttonTitle(pokemonID: pokemonID, language: language)
        }
        XCTAssertEqual(try title("kyo", .en), "Primal Reversion")
        XCTAssertEqual(try title("gro", .en), "Primal Reversion")
        XCTAssertEqual(try title("kyo", .ko), "원시회귀")
        XCTAssertEqual(try title("gro", .ko), "원시회귀")
        XCTAssertEqual(try title("zard", .en), "Mega Evolve X")
        XCTAssertEqual(try title("zard", .ko), "\(L(.ko).partyMegaEvolve) X")
        XCTAssertEqual(L(.en).partyRevertMega, "Revert", "Revert keeps its wording")
    }

    func test_Given_a_representative_Kyogre_and_Charizard_When_they_toggle_Then_the_notice_says_primal_for_Kyogre_and_Mega_Evolved_for_Charizard() throws {
        for (language, primalWord, megaWord) in [(AppLanguage.en, "Primal", "Mega Evolved"), (.ko, "원시회귀", "메가진화")] {
            var kyogre = makeState(inventory: ["blue-orb": 1], rep: mon("rep", base: 382))
            kyogre.language = language
            let k = try store(kyogre)
            XCTAssertTrue(k.megaEvolve("rep", to: try entry(10077)))
            let text = try XCTUnwrap(k.latestEvent?.text)
            XCTAssertTrue(text.contains(primalWord), "\(language): \(text)")
            XCTAssertFalse(text.contains(megaWord), "\(language): \(text)")

            var zard = makeState(inventory: ["charizardite-x": 1], rep: mon("rep", base: 4, path: [4, 5, 6]))
            zard.language = language
            let z = try store(zard)
            XCTAssertTrue(z.megaEvolve("rep", to: try entry(10034)))
            XCTAssertTrue(try XCTUnwrap(z.latestEvent?.text).contains(megaWord))
        }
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

    /// Fixed 2x capture, OCR'd; polls up to 8 s until every anchor is read (one anchor can pass on a half-drawn frame).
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
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mega-sp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return SpriteStore(directory: dir)
    }

    func test_Given_a_selected_party_Charizard_When_the_action_row_is_rendered_Then_Mega_Evolve_shows_only_with_the_stone_and_Revert_only_while_mega() async throws {
        let en = L(.en)
        // With the stone: [Mega Evolve] next to the usual [To box].
        let withStone = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])], inventory: ["charizardite-x": 1]))
        let c1 = PartyStripController(store: withStone)
        c1.select("zard")
        let host1 = mount(HomePartyMenuView(store: withStone, controller: c1, eggImminent: false, spriteStore: try sprites()) { EmptyView() })
        let text1 = try await screenText(host1, anchors: [en.partySendToBox, "Mega Evolve"])
        XCTAssertFalse(text1.localizedCaseInsensitiveContains("Revert"), text1)

        // Mega: [Revert] replaces it.
        let isMega = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6], mega: "mega-x")], inventory: ["charizardite-x": 1]))
        let c2 = PartyStripController(store: isMega)
        c2.select("zard")
        let host2 = mount(HomePartyMenuView(store: isMega, controller: c2, eggImminent: false, spriteStore: try sprites()) { EmptyView() })
        let text2 = try await screenText(host2, anchors: [en.partySendToBox, "Revert"])
        XCTAssertFalse(text2.localizedCaseInsensitiveContains("Mega Evolve"), text2)

        // No stone: neither button.
        let none = try store(makeState(party: [mon("zard", base: 4, path: [4, 5, 6])]))
        let c3 = PartyStripController(store: none)
        c3.select("zard")
        let host3 = mount(HomePartyMenuView(store: none, controller: c3, eggImminent: false, spriteStore: try sprites()) { EmptyView() })
        let text3 = try await screenText(host3, anchors: [en.partySendToBox])
        XCTAssertFalse(text3.localizedCaseInsensitiveContains("Mega"), text3)
        XCTAssertFalse(text3.localizedCaseInsensitiveContains("Revert"), text3)
    }

    func test_Given_Charizard_registered_When_the_shop_Evolution_tab_and_the_bag_are_rendered_Then_the_Mega_Stones_group_shows_Charizardite_and_no_other_species_stone() async throws {
        let shop = try store(makeState(dex: [dexEntry([4, 5, 6])], used: 30 * megaBillion))
        let shopHost = mount(ShopView(store: shop, nav: PopoverNavigation(), initialTab: .evolutionItems), height: 900)
        let shopText = try await screenText(shopHost, anchors: ["Evolution", MegaEvolutions.groupTitle(.en), "Charizardite"])
        XCTAssertFalse(shopText.localizedCaseInsensitiveContains("Venusaurite"), shopText)

        let bag = try store(makeState(inventory: ["charizardite-x": 1]))
        let bagHost = mount(BagView(store: bag, nav: PopoverNavigation(), initialTab: .evolutionItems))
        let bagText = try await screenText(bagHost, anchors: ["Evolution", MegaEvolutions.groupTitle(.en), "Charizardite X"])
        XCTAssertFalse(bagText.localizedCaseInsensitiveContains("Charizardite Y"), bagText)
    }
}

