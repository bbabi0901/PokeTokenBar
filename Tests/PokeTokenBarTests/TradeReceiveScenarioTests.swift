import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #94 (trade core: apply a received individual, 23 trade evolutions, trade held items; epic #93; D8, D26, D28, D41, §5.4).
// Saves are raw JSON literals in today's on-disk shape so the Given does not drift with the implementation. A received individual arrives as
// the JSON of a `PartySlot` ({"id":..,"mon":{..}} or {"id":..,"egg":{..}}), the shape the save already uses. Scratch files live in the temp dir only.
//
// Data checked against docs/fork/data/special-evolutions.json and HiddenEvolutionTable.tradeTable:
//   D51 (owner-approved AC amendment, 27 rows): B gains Phantump 708->709 and Pumpkaboo 710->711 (9), C gains Spritzee 682->683 sachet and Swirlix 684->685 whipped-dream (16).
//   B (7): Kadabra 64->65, Machoke 67->68, Graveler 75->76, Alolan Graveler 75->76 (alola), Haunter 93->94, Boldore 525->526, Gurdurr 533->534.
//   C (14, held item): Poliwhirl 61->186 kings-rock, Slowpoke 79->199 kings-rock, Onix 95->208 metal-coat, Rhydon 112->464 protector,
//   Seadra 117->230 dragon-scale, Scyther 123->212 metal-coat, Electabuzz 125->466 electirizer, Magmar 126->467 magmarizer, Porygon 137->233 up-grade,
//   Porygon2 233->474 dubious-disc, Feebas 349->350 prism-scale, Dusclops 356->477 reaper-cloth, Clamperl 366->367 deep-sea-tooth, Clamperl 366->368 deep-sea-scale.
//   D (2): Karrablast 588->589 with a Shelmet (616) as the partner's species, Shelmet 616->617 with a Karrablast (588).
//   The 16 C rows use 14 distinct items (kings-rock and metal-coat serve two rows each; D51 adds sachet and whipped-dream).
//
// Interface these tests assume (new; see report). Everything from #61 / #65 / #68 / #84 / #86 / #88 stays as it is.
//   Core/EvolutionItems.swift
//     EvolutionItemRole gains `case heldTrade`: held through a trade, evolves the individual that receives it, then disappears. Never consumed otherwise.
//     EvolutionItem gains 14 cases (the 12 below plus sachet "sachet" and whippedDream "whipped-dream") (rawValue = PokeAPI item name = spriteName), role .heldTrade, basePrice 1_000_000_000 (D56 held items):
//       kingsRock "kings-rock", metalCoat "metal-coat", protector "protector", dragonScale "dragon-scale", electirizer "electirizer",
//       magmarizer "magmarizer", upGrade "up-grade", dubiousDisc "dubious-disc", prismScale "prism-scale", reaperCloth "reaper-cloth",
//       deepSeaTooth "deep-sea-tooth", deepSeaScale "deep-sea-scale"      // displayName en: King's Rock, Metal Coat, Protector, Dragon Scale,
//       // Electirizer, Magmarizer, Up-Grade, Dubious Disc, Prism Scale, Reaper Cloth, Deep Sea Tooth, Deep Sea Scale; every language non-empty
//   Core/ShopBagTabs.swift
//     EvolutionItemGroup gains `case trade` (order: useItems, heldLevelUp, trade, other): items = role .heldTrade; title non-empty and distinct in all 8 languages.
//   Core/TradeReceive.swift  (extension of CompanionStore + the two types)
//     enum TradeRejection: Equatable, Sendable { case duplicateID, boxFull, unknownSpecies, corrupt, lineUnavailable }
//     lineUnavailable: the individual IS a trade-evolution candidate (rules say it would evolve now) but its evolution line could not be fetched: rejected before the save is touched.
//     Non-candidates (Pikachu, an Everstone holder, a wrong partner, eggs) arrive even when the line fetch fails.
//     enum TradeReceiveResult: Equatable, Sendable {
//         case received(instanceID: String, evolvedTo: Int?)   // evolvedTo = the species it became on arrival, nil = no trade evolution (eggs too)
//         case rejected(TradeRejection)
//     }
//     extension CompanionStore {
//         func canReceiveTrade() -> Bool                       // true when some box has a free cell (individuals and eggs share the 30 cells)
//         func receiveTraded(_ slot: Data, partnerSpeciesID: Int?) async -> TradeReceiveResult
//     }
//     Rejected = the state, the in-memory model and the save file are untouched, no crash. Check order is free, but: undecodable / empty / profile-less
//     data -> .corrupt; any species outside 1...1025 in baseID / pathIDs -> .unknownSpecies; an instance id already owned (party or boxes) -> .duplicateID;
//     no free cell in any box -> .boxFull.
//     Accepted: appended to the first box with room (mons, or eggs for an egg), friendship 0, mega and gmax nil, trade evolution applied as the rules say
//     (B at once; C when the held item matches, then heldItem nil; D when partnerSpeciesID is the partner; never with an Everstone), saved.

private let billion = 1_000_000_000

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
/// The real PokeAPI trees of the lines the scenarios receive.
private let lines: [Int: EvoLine] = [
    1: line(1, node(1, [node(2, [node(3)])])),
    60: line(60, node(60, [node(61, [node(62), node(186)])])),
    63: line(63, node(63, [node(64, [node(65)])])),
    66: line(66, node(66, [node(67, [node(68)])])),
    74: line(74, node(74, [node(75, [node(76)])])),
    79: line(79, node(79, [node(80), node(199)])),
    92: line(92, node(92, [node(93, [node(94)])])),
    95: line(95, node(95, [node(208)])),
    111: line(111, node(111, [node(112, [node(464)])])),
    116: line(116, node(116, [node(117, [node(230)])])),
    123: line(123, node(123, [node(212), node(900)])),
    137: line(137, node(137, [node(233, [node(474)])])),
    172: line(172, node(172, [node(25, [node(26)])])),
    239: line(239, node(239, [node(125, [node(466)])])),
    240: line(240, node(240, [node(126, [node(467)])])),
    349: line(349, node(349, [node(350)])),
    355: line(355, node(355, [node(356, [node(477)])])),
    366: line(366, node(366, [node(367), node(368)])),
    524: line(524, node(524, [node(525, [node(526)])])),
    532: line(532, node(532, [node(533, [node(534)])])),
    588: line(588, node(588, [node(589)])),
    616: line(616, node(616, [node(617)])),
    682: line(682, node(682, [node(683)])),
    684: line(684, node(684, [node(685)])),
    708: line(708, node(708, [node(709)])),
    710: line(710, node(710, [node(711)])),
]

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct Provider: PokeProviding {
    var missing: Set<Int> = []
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard !missing.contains(baseSpeciesID), let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// MARK: Fixtures

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}

private struct Look {
    var level = 40
    var shiny = false
    var nature = "hardy"
    var form: String?
    var held: String?
    var friendship = 0
    var mega: String?
    var gmax: String?
    var gender = "male"
}

/// Individual JSON as stored in a box (`MonState`); `slot` wraps it as a party cell / received slot.
/// The profile numbers are deliberately lopsided (every IV differs) so a swapped field shows.
private func monBody(_ id: String, path: [Int], planned: [Int]? = nil, _ look: Look = Look()) -> String {
    let planned = planned ?? path
    let exp = start(look.level, path.last!)
    func key(_ name: String, _ value: String?) -> String { value.map { #","\#(name)":\#($0)"# } ?? "" }
    let extra = key("form", look.form.map { #""\#($0)""# }) + key("heldItem", look.held.map { #""\#($0)""# })
        + key("mega", look.mega.map { #""\#($0)""# }) + key("gmax", look.gmax.map { #""\#($0)""# })
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(look.shiny),"nature":"\#(look.nature)","friendship":\#(look.friendship)\#(extra),"profile":{"instanceID":"\#(id)","seed":4242,"gender":"\#(look.gender)","ivs":{"hp":31,"attack":7,"defense":19,"specialAttack":2,"specialDefense":28,"speed":13},"abilitySlot":3,"abilityName":"static","abilityIsHidden":true,"level":\#(look.level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(look.level),"moves":[]}}"#
}
private func slot(_ id: String, path: [Int], planned: [Int]? = nil, _ look: Look = Look()) -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, planned: planned, look))}"#
}
private func eggSlot(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }
private func filler(_ id: String) -> String { monBody(id, path: [1], Look(level: 5)) }
private func fillers(_ prefix: String, _ count: Int) -> [String] { (0..<count).map { filler("\(prefix)\($0)") } }

/// `boxes`: each box's individuals, then its eggs. The party holds the representative "me".
private func save(boxes: [(mons: [String], eggs: [String])] = [([], [])], used: Int = 0) -> String {
    let boxJSON = boxes.map { #"{"mons":[\#($0.mons.joined(separator: ","))],"eggs":[\#($0.eggs.joined(separator: ","))]}"# }.joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(slot("me", path: [1], Look(level: 5)))],"boxes":[\#(boxJSON)],"representativeID":"me","dex":[],"inventory":{},"friendshipDate":"d1","candyFeatureSeeded":true}"#
}

@MainActor
final class TradeReceiveScenarioTests: XCTestCase {
    // MARK: Plumbing

    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-receive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state.json")
    }

    private func launch(file: URL, shopDifficulty: Double? = nil, missing: Set<Int> = []) throws -> CompanionStore {
        let suite = "trade-receive-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let shopDifficulty { defaults.set(shopDifficulty, forKey: "shopDifficulty") }
        defaults.set(1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(missing: missing), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, shopDifficulty: Double? = nil, missing: Set<Int> = []) throws -> (store: CompanionStore, file: URL) {
        let file = try tempFile()
        try Data(json.utf8).write(to: file)
        return (try launch(file: file, shopDifficulty: shopDifficulty, missing: missing), file)
    }

    private func receive(_ s: CompanionStore, _ slotJSON: String, partner: Int? = nil) async -> TradeReceiveResult {
        await s.receiveTraded(Data(slotJSON.utf8), partnerSpeciesID: partner)
    }

    private func mon(_ s: CompanionStore, _ id: String) -> MonState? { s.state.individual(id: id) }
    private func boxIDs(_ s: CompanionStore, _ box: Int) -> [String?] { s.state.boxes[box].mons.map { $0.profile?.instanceID } }

    /// A rejected receive leaves the file bytes and the box contents exactly as they were.
    private func assertRejected(_ json: String, _ expected: TradeRejection, data: Data? = nil, partner: Int? = nil, missing: Set<Int> = [],
                                file: StaticString = #filePath, line: UInt = #line) async throws {
        let f = try open(json, missing: missing)
        let before = try Data(contentsOf: f.file)
        let owned = f.store.state.boxes.map(\.filled)
        let result = await f.store.receiveTraded(data ?? Data(), partnerSpeciesID: partner)
        XCTAssertEqual(result, .rejected(expected), file: file, line: line)
        XCTAssertEqual(try Data(contentsOf: f.file), before, "the save file is byte for byte the same", file: file, line: line)
        XCTAssertEqual(f.store.state.boxes.map(\.filled), owned, file: file, line: line)
        let reopened = try launch(file: f.file, missing: missing)
        XCTAssertEqual(reopened.state.boxes.map(\.filled), owned, file: file, line: line)
    }

    private func receivedAs(_ path: [Int], planned: [Int]? = nil, _ look: Look = Look(), partner: Int? = nil, missing: Set<Int> = []) async throws
        -> (result: TradeReceiveResult, mon: MonState?, store: CompanionStore) {
        let f = try open(save(), missing: missing)
        let result = await receive(f.store, slot("rx", path: path, planned: planned, look), partner: partner)
        return (result, mon(f.store, "rx"), f.store)
    }

    // MARK: AC1 — placed in the first free cell, attributes kept, friendship 0, registered

    func test_Given_AShinyLv40TimidPikachuWithHighFriendshipAndBoxCellOneTaken_When_Received_Then_ItSitsInCellTwoWithEveryAttributeKeptFriendshipZeroAndRegistered() async throws {
        let f = try open(save(boxes: [([filler("pre")], [])]))
        let look = Look(level: 40, shiny: true, nature: "timid", form: nil, held: nil, friendship: 9, gender: "female")
        let result = await receive(f.store, slot("rx", path: [172, 25], planned: [172, 25, 26], look), partner: 1)
        XCTAssertEqual(result, .received(instanceID: "rx", evolvedTo: nil))
        XCTAssertEqual(boxIDs(f.store, 0), ["pre", "rx"], "cell 2 of box 1")
        let m = try XCTUnwrap(mon(f.store, "rx"))
        XCTAssertEqual(m.currentID, 25)
        XCTAssertEqual(m.pathIDs, [172, 25])
        XCTAssertEqual(m.profile?.level, 40)
        XCTAssertTrue(m.isShiny)
        XCTAssertEqual(m.nature, .timid)
        XCTAssertEqual(m.profile?.ivs, PokemonIVs(hp: 31, attack: 7, defense: 19, specialAttack: 2, specialDefense: 28, speed: 13))
        XCTAssertEqual(m.profile?.abilityIsHidden, true)
        XCTAssertEqual(m.profile?.abilityName, "static")
        XCTAssertEqual(m.profile?.gender, .female)
        XCTAssertEqual(m.profile?.experienceTokens, start(40, 25))
        XCTAssertEqual(m.friendship, 0)
        XCTAssertTrue(f.store.dexSpecies.map(\.id).contains(25))
        XCTAssertTrue(f.store.dexSpecies.map(\.id).contains(172))
        let reopened = try launch(file: f.file)
        XCTAssertEqual(reopened.state.individual(id: "rx")?.friendship, 0, "the receive is saved")
        XCTAssertEqual(reopened.state.individual(id: "rx")?.nature, .timid)
    }

    func test_Given_AFullFirstBoxOfIndividualsAndAnEgg_When_Received_Then_ItGoesToTheFirstCellOfTheNextBox() async throws {
        let f = try open(save(boxes: [(fillers("a", 29), [eggSlot("egg-a")]), ([], [])]))
        XCTAssertTrue(f.store.canReceiveTrade())
        let result = await receive(f.store, slot("rx", path: [1], Look(level: 12)))
        XCTAssertEqual(result, .received(instanceID: "rx", evolvedTo: nil))
        XCTAssertEqual(f.store.state.boxes[0].filled, 30)
        XCTAssertEqual(boxIDs(f.store, 1), ["rx"])
    }

    func test_Given_AFirstBoxWithAHoleAfterARelease_When_ReceivedTwice_Then_BothFillTheFirstBoxInOrder() async throws {
        let f = try open(save(boxes: [(fillers("a", 3), []), (fillers("b", 2), [])]))
        _ = await receive(f.store, slot("rx1", path: [1], Look(level: 6)))
        _ = await receive(f.store, slot("rx2", path: [1], Look(level: 7)))
        XCTAssertEqual(boxIDs(f.store, 0), ["a0", "a1", "a2", "rx1", "rx2"])
        XCTAssertEqual(boxIDs(f.store, 1), ["b0", "b1"])
    }

    // MARK: Egg received

    func test_Given_AnEgg_When_Received_Then_ItIsBoxedAsAnEggAndNothingEvolvesOrIsRegisteredAsASpecies() async throws {
        let f = try open(save())
        let result = await receive(f.store, eggSlot("egg-rx"), partner: 616)
        XCTAssertEqual(result, .received(instanceID: "egg-rx", evolvedTo: nil))
        XCTAssertEqual(f.store.state.boxes[0].eggs.map(\.id), ["egg-rx"])
        XCTAssertTrue(f.store.state.boxes[0].eggs[0].mon == nil)
        XCTAssertEqual(f.store.state.boxes[0].mons.count, 0)
    }

    // MARK: AC2 — category B (7 rows)

    func test_Given_AKadabra_When_Received_Then_AlakazamAndAlakazamIsInTheDex() async throws {
        let r = try await receivedAs([63, 64], planned: [63, 64, 65], Look(level: 36, friendship: 7))
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: 65))
        XCTAssertEqual(r.mon?.currentID, 65)
        XCTAssertEqual(r.mon?.pathIDs, [63, 64, 65])
        XCTAssertEqual(r.mon?.profile?.level, 36)
        XCTAssertEqual(r.mon?.friendship, 0)
        XCTAssertTrue(r.store.dexSpecies.map(\.id).contains(65))
    }

    func test_Given_EachOfTheNineCategoryBIndividuals_When_Received_Then_EachBecomesItsOwnEvolution() async throws {
        let rows: [(path: [Int], planned: [Int], form: String?, to: Int)] = [
            ([63, 64], [63, 64, 65], nil, 65),     // Kadabra -> Alakazam
            ([66, 67], [66, 67, 68], nil, 68),     // Machoke -> Machamp
            ([74, 75], [74, 75, 76], nil, 76),     // Graveler -> Golem
            ([74, 75], [74, 75, 76], "alola", 76), // Alolan Graveler -> Alolan Golem
            ([92, 93], [92, 93, 94], nil, 94),     // Haunter -> Gengar
            ([524, 525], [524, 525, 526], nil, 526), // Boldore -> Gigalith
            ([532, 533], [532, 533, 534], nil, 534), // Gurdurr -> Conkeldurr
            ([708], [708, 709], nil, 709),         // Phantump -> Trevenant (D51)
            ([710], [710, 711], nil, 711),         // Pumpkaboo -> Gourgeist (D51)
        ]
        for row in rows {
            let r = try await receivedAs(row.path, planned: row.planned, Look(form: row.form))
            XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: row.to), "\(row.path) \(row.form ?? "")")
            XCTAssertEqual(r.mon?.currentID, row.to, "\(row.path) \(row.form ?? "")")
            XCTAssertEqual(r.mon?.pathIDs, row.path + [row.to])
            XCTAssertTrue(r.store.dexSpecies.map(\.id).contains(row.to), "the evolved species is registered: \(row.to)")
        }
    }

    func test_Given_AnAlolanGraveler_When_Received_Then_AlolanGolemKeepingTheRegionalForm() async throws {
        let r = try await receivedAs([74, 75], planned: [74, 75, 76], Look(form: "alola"))
        XCTAssertEqual(r.mon?.currentID, 76)
        XCTAssertEqual(r.mon?.form, PokemonForm("alola"))
        XCTAssertEqual(PokemonForm.resolved(speciesID: 76, form: r.mon?.form)?.isRegional, true)
    }

    func test_Given_APlainGraveler_When_Received_Then_GolemWithoutARegionalForm() async throws {
        let r = try await receivedAs([74, 75], planned: [74, 75, 76], Look(form: nil))
        XCTAssertEqual(r.mon?.currentID, 76)
        XCTAssertNil(r.mon?.form)
    }

    func test_Given_AMachokeAndAPartnerSpecies_When_Received_Then_AnyPartnerSpeciesStillEvolvesIt() async throws {
        let r = try await receivedAs([66, 67], planned: [66, 67, 68], partner: 25)
        XCTAssertEqual(r.mon?.currentID, 68)
    }

    func test_Given_AMachampAlreadyEvolved_When_Received_Then_ItStaysMachamp() async throws {
        let r = try await receivedAs([66, 67, 68])
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: nil))
        XCTAssertEqual(r.mon?.currentID, 68)
    }

    // MARK: AC3 — category C (14 rows)

    private typealias CRow = (path: [Int], planned: [Int]?, item: EvolutionItem, to: Int)
    private let cRows: [CRow] = [
        ([60, 61], nil, .kingsRock, 186),      // Poliwhirl -> Politoed
        ([79], nil, .kingsRock, 199),          // Slowpoke -> Slowking
        ([95], nil, .metalCoat, 208),          // Onix -> Steelix
        ([111, 112], nil, .protector, 464),    // Rhydon -> Rhyperior
        ([116, 117], nil, .dragonScale, 230),  // Seadra -> Kingdra
        ([123], nil, .metalCoat, 212),         // Scyther -> Scizor
        ([239, 125], nil, .electirizer, 466),  // Electabuzz -> Electivire
        ([240, 126], nil, .magmarizer, 467),   // Magmar -> Magmortar
        ([137], nil, .upGrade, 233),           // Porygon -> Porygon2
        ([137, 233], nil, .dubiousDisc, 474),  // Porygon2 -> Porygon-Z
        ([349], nil, .prismScale, 350),        // Feebas -> Milotic
        ([355, 356], nil, .reaperCloth, 477),  // Dusclops -> Dusknoir
        ([366], [366, 367], .deepSeaTooth, 367),  // Clamperl -> Huntail
        ([366], [366, 367], .deepSeaScale, 368),  // Clamperl -> Gorebyss (its plan pointed at the other branch)
        ([682], nil, .sachet, 683),            // Spritzee -> Aromatisse (D51)
        ([684], nil, .whippedDream, 685),      // Swirlix -> Slurpuff (D51)
    ]

    func test_Given_AnOnixHoldingAMetalCoat_When_Received_Then_SteelixAndTheItemIsGoneEverywhere() async throws {
        let r = try await receivedAs([95], Look(held: "metal-coat"))
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: 208))
        XCTAssertEqual(r.mon?.currentID, 208)
        XCTAssertNil(r.mon?.heldItem)
        XCTAssertEqual(r.store.itemCount(.metalCoat), 0, "the item vanished, it did not go back to the bag")
        XCTAssertTrue(r.store.holders(of: .metalCoat).isEmpty)
    }

    func test_Given_AnOnixWithNoItem_When_Received_Then_ItStaysOnix() async throws {
        let r = try await receivedAs([95])
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: nil))
        XCTAssertEqual(r.mon?.currentID, 95)
        XCTAssertNil(r.mon?.heldItem)
    }

    func test_Given_AnOnixHoldingADragonScale_When_Received_Then_ItStaysOnixAndKeepsTheScale() async throws {
        let r = try await receivedAs([95], Look(held: "dragon-scale"))
        XCTAssertEqual(r.mon?.currentID, 95)
        XCTAssertEqual(r.mon?.heldItem, .dragonScale)
    }

    func test_Given_AClamperlHoldingTheDeepSeaTooth_When_Received_Then_Huntail() async throws {
        let r = try await receivedAs([366], Look(held: "deep-sea-tooth"))
        XCTAssertEqual(r.mon?.currentID, 367)
        XCTAssertNil(r.mon?.heldItem)
    }

    func test_Given_AClamperlHoldingTheDeepSeaScale_When_Received_Then_GorebyssNotHuntail() async throws {
        let r = try await receivedAs([366], Look(held: "deep-sea-scale"))
        XCTAssertEqual(r.mon?.currentID, 368)
        XCTAssertEqual(r.mon?.pathIDs, [366, 368])
        XCTAssertNil(r.mon?.heldItem)
    }

    func test_Given_AllSixteenCategoryCRowsWithTheirOwnItem_When_Received_Then_EachEvolvesToItsOwnTargetAndLosesTheItem() async throws {
        XCTAssertEqual(cRows.count, 16)
        XCTAssertEqual(Set(cRows.map(\.to)).count, 16, "sixteen different outputs (R14)")
        for row in cRows {
            let r = try await receivedAs(row.path, planned: row.planned, Look(held: row.item.rawValue))
            XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: row.to), "\(row.path) + \(row.item)")
            XCTAssertEqual(r.mon?.currentID, row.to, "\(row.path) + \(row.item)")
            XCTAssertEqual(r.mon?.pathIDs, row.path + [row.to], "\(row.path) + \(row.item)")
            XCTAssertNil(r.mon?.heldItem, "\(row.path) + \(row.item)")
            XCTAssertTrue(r.store.dexSpecies.map(\.id).contains(row.to), "registered: \(row.to)")
        }
    }

    func test_Given_AllSixteenCategoryCRowsWithNoItemOrTheWrongOne_When_Received_Then_NoneEvolvesAndTheWrongItemStays() async throws {
        for row in cRows {
            let bare = try await receivedAs(row.path, planned: row.planned)
            XCTAssertEqual(bare.mon?.currentID, row.path.last, "no item: \(row.path)")
            XCTAssertNil(bare.mon?.heldItem)
            let wrong: EvolutionItem = row.item == .metalCoat ? .kingsRock : .metalCoat
            let held = try await receivedAs(row.path, planned: row.planned, Look(held: wrong.rawValue))
            XCTAssertEqual(held.result, .received(instanceID: "rx", evolvedTo: nil), "\(row.path) + \(wrong)")
            XCTAssertEqual(held.mon?.currentID, row.path.last, "\(row.path) + \(wrong)")
            XCTAssertEqual(held.mon?.heldItem, wrong, "the wrong item stays held")
        }
    }

    func test_Given_APikachuHoldingAMetalCoat_When_Received_Then_ItStaysPikachuHoldingTheCoat() async throws {
        let r = try await receivedAs([172, 25], planned: [172, 25, 26], Look(held: "metal-coat"))
        XCTAssertEqual(r.mon?.currentID, 25)
        XCTAssertEqual(r.mon?.heldItem, .metalCoat)
    }

    func test_Given_AGalarianSlowpokeHoldingAKingsRock_When_Received_Then_ItStaysSlowpokeBecauseARegionalFormUsesOnlyItsOwnRows() async throws {
        let r = try await receivedAs([79], Look(form: "galar", held: "kings-rock"))
        XCTAssertEqual(r.mon?.currentID, 79)
        XCTAssertEqual(r.mon?.heldItem, .kingsRock)
    }

    // MARK: AC4 — category D (2 rows)

    func test_Given_AKarrablastAndThePartnerOfferedAShelmet_When_Received_Then_Escavalier() async throws {
        let r = try await receivedAs([588], partner: 616)
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: 589))
        XCTAssertEqual(r.mon?.currentID, 589)
    }

    func test_Given_AKarrablastAndThePartnerOfferedAPikachu_When_Received_Then_ItStaysKarrablast() async throws {
        let r = try await receivedAs([588], partner: 25)
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: nil))
        XCTAssertEqual(r.mon?.currentID, 588)
    }

    func test_Given_AShelmetAndThePartnerOfferedAKarrablast_When_Received_Then_Accelgor() async throws {
        let r = try await receivedAs([616], partner: 588)
        XCTAssertEqual(r.mon?.currentID, 617)
    }

    func test_Given_AShelmetAndThePartnerOfferedAShelmetOrNothingKnown_When_Received_Then_ItStaysShelmet() async throws {
        for partner in [616, nil] as [Int?] {
            let r = try await receivedAs([616], partner: partner)
            XCTAssertEqual(r.mon?.currentID, 616, "partner \(String(describing: partner))")
        }
        let wrongWay = try await receivedAs([588], partner: 588)
        XCTAssertEqual(wrongWay.mon?.currentID, 588)
    }

    // MARK: AC5 — Everstone, mega and gmax

    func test_Given_AnEverstoneHeldKadabraOrKarrablast_When_Received_Then_NeitherEvolvesAndTheStoneStays() async throws {
        let b = try await receivedAs([63, 64], planned: [63, 64, 65], Look(held: "everstone"))
        XCTAssertEqual(b.mon?.currentID, 64)
        XCTAssertEqual(b.mon?.heldItem, .everstone)
        let d = try await receivedAs([588], Look(held: "everstone"), partner: 616)
        XCTAssertEqual(d.mon?.currentID, 588)
        XCTAssertEqual(d.mon?.heldItem, .everstone)
    }

    func test_Given_AnEverstoneHeldHaunterAndAnotherWithout_When_Received_Then_OnlyTheOneWithoutBecomesGengar() async throws {
        let stone = try await receivedAs([92, 93], planned: [92, 93, 94], Look(held: "everstone"))
        let free = try await receivedAs([92, 93], planned: [92, 93, 94])
        XCTAssertEqual(stone.mon?.currentID, 93)
        XCTAssertEqual(free.mon?.currentID, 94)
    }

    func test_Given_AMegaGengar_When_Received_Then_ItArrivesInItsPlainForm() async throws {
        let r = try await receivedAs([92, 93, 94], Look(mega: "mega"))
        XCTAssertEqual(r.result, .received(instanceID: "rx", evolvedTo: nil))
        XCTAssertEqual(r.mon?.currentID, 94)
        XCTAssertNil(r.mon?.mega)
        XCTAssertNil(r.mon?.megaEntry)
    }

    func test_Given_AGigantamaxMachamp_When_Received_Then_ItArrivesInItsPlainForm() async throws {
        let r = try await receivedAs([66, 67, 68], Look(gmax: "gmax"))
        XCTAssertEqual(r.mon?.currentID, 68)
        XCTAssertNil(r.mon?.gmax)
        XCTAssertNil(r.mon?.gmaxEntry)
    }

    // MARK: AC6 — the trade items in the shop and the bag

    private let tradeItems: [EvolutionItem] = [.kingsRock, .metalCoat, .protector, .dragonScale, .electirizer, .magmarizer,
                                               .upGrade, .dubiousDisc, .prismScale, .reaperCloth, .deepSeaTooth, .deepSeaScale, .sachet, .whippedDream]

    func test_Given_TheFourteenTradeItems_When_Read_Then_RolesNamesAndPricesFollowTheHeldItemRule() throws {
        XCTAssertEqual(tradeItems.map(\.rawValue), ["kings-rock", "metal-coat", "protector", "dragon-scale", "electirizer", "magmarizer",
                                                     "up-grade", "dubious-disc", "prism-scale", "reaper-cloth", "deep-sea-tooth", "deep-sea-scale", "sachet", "whipped-dream"])
        XCTAssertEqual(Set(tradeItems.map { $0.displayName(.en) }).count, 14)
        XCTAssertEqual(EvolutionItem.sachet.displayName(.en), "Sachet")
        XCTAssertEqual(EvolutionItem.whippedDream.displayName(.en), "Whipped Dream")
        XCTAssertEqual(EvolutionItem.metalCoat.displayName(.en), "Metal Coat")
        XCTAssertEqual(EvolutionItem.kingsRock.displayName(.en), "King's Rock")
        XCTAssertEqual(EvolutionItem.deepSeaScale.displayName(.en), "Deep Sea Scale")
        XCTAssertEqual(EvolutionItem.metalCoat.displayName(.ko), "금속코트")
        for item in tradeItems {
            XCTAssertEqual(item.role, .heldTrade, "\(item)")
            XCTAssertEqual(item.basePrice, 1 * billion, "\(item)")
            XCTAssertEqual(item.spriteName, item.rawValue)
            for language in AppLanguage.allCases { XCTAssertFalse(item.displayName(language).isEmpty, "\(item) \(language)") }
        }
        XCTAssertEqual(EvolutionItemGroup.trade.items, tradeItems.sorted { EvolutionItem.allCases.firstIndex(of: $0)! < EvolutionItem.allCases.firstIndex(of: $1)! })
        XCTAssertEqual(Set(EvolutionItemGroup.trade.items), Set(tradeItems))
    }

    func test_Given_TheShop_When_ListingTheEvolutionTab_Then_AllFourteenSitInTheTradeGroupAfterTheHeldLevelUpGroup() throws {
        let s = try open(save()).store
        let entries = s.shopEntries(for: .evolutionItems)
        for item in tradeItems { XCTAssertTrue(entries.contains(.evolutionItem(item)), "\(item)") }
        XCTAssertFalse(s.shopEntries(for: .basic).contains(.evolutionItem(.metalCoat)))
        let sections = s.shopEvolutionSections()
        XCTAssertEqual(sections.map(\.group), [.stones, .useItems, .heldLevelUp, .trade, .other])
        XCTAssertEqual(Set(try XCTUnwrap(sections.first { $0.group == .trade }).items), Set(tradeItems))
        XCTAssertFalse(sections.first { $0.group == .heldLevelUp }?.items.contains(.metalCoat) ?? true)
    }

    func test_Given_ShopDifficultyTwoAndFiveBillionTokens_When_BuyingAMetalCoatTwice_Then_ThePriceIsTwoBillionAndTheThirdBuyFails() throws {
        let f = try open(save(used: 5 * billion), shopDifficulty: 2)
        let s = f.store
        XCTAssertEqual(s.price(of: .metalCoat), 2 * billion)
        XCTAssertEqual(s.price(of: ShopEntry.evolutionItem(.kingsRock)), 2 * billion)
        XCTAssertTrue(s.buy(EvolutionItem.metalCoat))
        XCTAssertTrue(s.buy(EvolutionItem.metalCoat), "several can be owned")
        XCTAssertEqual(s.itemCount(.metalCoat), 2)
        XCTAssertEqual(s.availableTokens, 1 * billion)
        XCTAssertFalse(s.buy(EvolutionItem.metalCoat), "the wallet decides")
        XCTAssertEqual(s.itemCount(.metalCoat), 2)
        XCTAssertEqual(s.availableTokens, 1 * billion)
    }

    func test_Given_AMetalCoatBought_When_SeeingTheBagAndGivingItToAnOnix_Then_TheBagListsItUnderTradeAndTheOnixHoldsIt() async throws {
        let f = try open(save(boxes: [([monBody("onix", path: [95], Look(level: 30))], [])], used: 4 * billion))
        let s = f.store
        XCTAssertTrue(s.buy(EvolutionItem.metalCoat))
        XCTAssertEqual(s.itemCount(.metalCoat), 1)
        XCTAssertEqual(s.bagEvolutionSections(), [EvolutionItemSection(group: .trade, items: [.metalCoat])])
        XCTAssertTrue(s.itemTargets(for: .metalCoat).contains(ItemTarget(instanceID: "onix", isEligible: true)))
        XCTAssertTrue(s.giveItem(.metalCoat, to: "onix"))
        XCTAssertEqual(s.heldItem(of: "onix"), .metalCoat)
        XCTAssertEqual(s.itemCount(.metalCoat), 0)
        XCTAssertEqual(s.holders(of: .metalCoat), ["onix"])
        XCTAssertEqual(s.bagEvolutionSections(), [EvolutionItemSection(group: .trade, items: [.metalCoat])], "still listed while out on loan")
        XCTAssertTrue(s.takeBackItem(from: "onix"))
        XCTAssertEqual(s.itemCount(.metalCoat), 1)
        XCTAssertFalse(s.canUseItem(.metalCoat, on: "onix"), "a trade item is held, never used from the bag")
        let reopened = try launch(file: f.file)
        XCTAssertEqual(reopened.itemCount(.metalCoat), 1)
    }

    func test_Given_TooFewTokens_When_BuyingATradeItem_Then_NothingChanges() throws {
        let s = try open(save(used: 900_000_000)).store
        XCTAssertFalse(s.canBuy(EvolutionItem.protector))
        XCTAssertFalse(s.buy(EvolutionItem.protector))
        XCTAssertEqual(s.itemCount(.protector), 0)
        XCTAssertEqual(s.availableTokens, 900_000_000)
    }

    // MARK: AC7 — rejections leave the save untouched

    func test_Given_ASameIdInTheBox_When_Received_Then_RejectedAsDuplicateAndTheSaveBytesAreTheSame() async throws {
        try await assertRejected(save(boxes: [([filler("dup")], [])]), .duplicateID, data: Data(slot("dup", path: [63, 64], Look(level: 30)).utf8))
    }

    func test_Given_ASameIdInTheParty_When_Received_Then_RejectedAsDuplicate() async throws {
        try await assertRejected(save(), .duplicateID, data: Data(slot("me", path: [66, 67], Look(level: 30)).utf8))
    }

    func test_Given_AllTenBoxesFull_When_AskedAndReceived_Then_CannotReceiveAndRejectedAsBoxFullWithTheSaveUnchanged() async throws {
        let boxes = (0..<10).map { (mons: fillers("b\($0)-", 30), eggs: [String]()) }
        let json = save(boxes: boxes)
        let f = try open(json)
        XCTAssertFalse(f.store.canReceiveTrade())
        try await assertRejected(json, .boxFull, data: Data(slot("rx", path: [63, 64], Look(level: 30)).utf8))
    }

    func test_Given_FullBoxesOfEggsAndIndividualsMixed_When_Received_Then_RejectedAsBoxFull() async throws {
        let boxes = (0..<10).map { i in (mons: fillers("b\(i)-", 20), eggs: (0..<10).map { eggSlot("egg-\(i)-\($0)") }) }
        try await assertRejected(save(boxes: boxes), .boxFull, data: Data(eggSlot("egg-new").utf8))
    }

    func test_Given_OneFreeCellInTheLastBox_When_AskedAndReceivedTwice_Then_TheFirstIsAcceptedAndTheSecondRejected() async throws {
        var boxes = (0..<9).map { (mons: fillers("b\($0)-", 30), eggs: [String]()) }
        boxes.append((mons: fillers("last-", 29), eggs: []))
        let f = try open(save(boxes: boxes))
        XCTAssertTrue(f.store.canReceiveTrade())
        let first = await receive(f.store, slot("rx1", path: [63, 64], planned: [63, 64, 65], Look(level: 30)))
        XCTAssertEqual(first, .received(instanceID: "rx1", evolvedTo: 65))
        XCTAssertEqual(boxIDs(f.store, 9).last, "rx1")
        XCTAssertFalse(f.store.canReceiveTrade())
        let before = try Data(contentsOf: f.file)
        let second = await receive(f.store, slot("rx2", path: [1], Look(level: 6)))
        XCTAssertEqual(second, .rejected(.boxFull))
        XCTAssertEqual(try Data(contentsOf: f.file), before)
    }

    func test_Given_ASpeciesIdOutsideThePokedex_When_Received_Then_RejectedAsUnknownWithoutACrashAndTheSaveIsTheSame() async throws {
        for bad in [99999, 0, 1026, -5] {
            try await assertRejected(save(), .unknownSpecies, data: Data(slot("rx", path: [bad], Look(level: 30)).utf8))
        }
        try await assertRejected(save(), .unknownSpecies, data: Data(slot("rx", path: [63, 64, 99999], Look(level: 30)).utf8))
    }

    func test_Given_BrokenIndividualData_When_Received_Then_RejectedAsCorruptWithoutACrashAndTheSaveIsTheSame() async throws {
        let whole = slot("rx", path: [63, 64], Look(level: 30))
        let noProfile = #"{"id":"rx","mon":{"baseID":63,"pathIDs":[63,64],"plannedPathIDs":[63,64],"stageIndex":1,"usedAtStage":0,"rarity":"common","totalForms":2}}"#
        let bad: [Data] = [Data(), Data("not json at all".utf8), Data(whole.prefix(whole.count / 2).utf8), Data([0xff, 0xfe, 0x00, 0x01]),
                           Data(#"{"id":"rx"}"#.utf8), Data(noProfile.utf8)]
        for data in bad {
            try await assertRejected(save(), .corrupt, data: data)
        }
    }

    func test_Given_ARejectedReceiveThenAGoodOne_When_Received_Then_TheRejectionLeftNoTraceAndTheGoodOneLands() async throws {
        let f = try open(save())
        let bad = await f.store.receiveTraded(Data("garbage".utf8), partnerSpeciesID: nil)
        XCTAssertEqual(bad, .rejected(.corrupt))
        let good = await receive(f.store, slot("rx", path: [92, 93], planned: [92, 93, 94], Look(level: 22)))
        XCTAssertEqual(good, .received(instanceID: "rx", evolvedTo: 94))
        XCTAssertEqual(boxIDs(f.store, 0), ["rx"])
        let again = await receive(f.store, slot("rx", path: [92, 93], planned: [92, 93, 94], Look(level: 22)))
        XCTAssertEqual(again, .rejected(.duplicateID), "the same individual cannot arrive twice")
        XCTAssertEqual(boxIDs(f.store, 0), ["rx"])
    }
    // MARK: D51 — Gen 6 rows

    func test_Given_ASpritzeeOrSwirlixWithoutTheirItem_When_Received_Then_NeitherEvolves() async throws {
        let bareSpritzee = try await receivedAs([682])
        let bareSwirlix = try await receivedAs([684])
        let crossed = try await receivedAs([682], Look(held: "whipped-dream"))   // the other row's item
        let crossed2 = try await receivedAs([684], Look(held: "sachet"))
        XCTAssertEqual(bareSpritzee.mon?.currentID, 682)
        XCTAssertEqual(bareSwirlix.mon?.currentID, 684)
        XCTAssertEqual(crossed.mon?.currentID, 682)
        XCTAssertEqual(crossed.mon?.heldItem, .whippedDream)
        XCTAssertEqual(crossed2.mon?.currentID, 684)
        XCTAssertEqual(crossed2.mon?.heldItem, .sachet)
    }

    // MARK: Line fetch failure (reviewer)

    func test_Given_AKadabraAndNoLineForItsFamily_When_Received_Then_RejectedAsLineUnavailableAndTheSaveIsTheSame() async throws {
        try await assertRejected(save(), .lineUnavailable, data: Data(slot("rx", path: [63, 64], planned: [63, 64, 65]).utf8), missing: [63])
    }

    func test_Given_EveryCandidateKindAndNoLine_When_Received_Then_EachIsRejectedAsLineUnavailable() async throws {
        try await assertRejected(save(), .lineUnavailable, data: Data(slot("rx", path: [95], Look(held: "metal-coat")).utf8), missing: [95])
        try await assertRejected(save(), .lineUnavailable, data: Data(slot("rx", path: [588]).utf8), partner: 616, missing: [588])
        try await assertRejected(save(), .lineUnavailable, data: Data(slot("rx", path: [682], Look(held: "sachet")).utf8), missing: [682])
    }

    func test_Given_NonCandidatesAndNoLine_When_Received_Then_TheyStillArrive() async throws {
        let pikachu = try await receivedAs([172, 25], planned: [172, 25, 26], Look(held: "metal-coat"), missing: [172])
        XCTAssertEqual(pikachu.result, .received(instanceID: "rx", evolvedTo: nil))
        let stone = try await receivedAs([63, 64], planned: [63, 64, 65], Look(held: "everstone"), missing: [63])
        XCTAssertEqual(stone.mon?.currentID, 64)
        let wrongPartner = try await receivedAs([588], partner: 25, missing: [588])
        XCTAssertEqual(wrongPartner.mon?.currentID, 588)
        let noItem = try await receivedAs([95], missing: [95])
        XCTAssertEqual(noItem.mon?.currentID, 95)
        let f = try open(save(), missing: [1])
        let egg = await receive(f.store, eggSlot("egg-rx"))
        XCTAssertEqual(egg, .received(instanceID: "egg-rx", evolvedTo: nil))
    }

    // MARK: Species outside the 27 rules never evolve (qa)

    func test_Given_APikachuHoldingEachTradeItemAndEitherDPartner_When_Received_Then_ItNeverEvolves() async throws {
        for item in tradeItems {
            for partner in [588, 616] {
                let r = try await receivedAs([172, 25], planned: [172, 25, 26], Look(held: item.rawValue), partner: partner)
                XCTAssertEqual(r.mon?.currentID, 25, "\(item) / \(partner)")
                XCTAssertEqual(r.mon?.heldItem, item)
            }
        }
    }

    // MARK: Category B keeps a held item (qa)

    func test_Given_AKadabraHoldingAnOvalStone_When_Received_Then_AlakazamStillHoldingTheOvalStone() async throws {
        let r = try await receivedAs([63, 64], planned: [63, 64, 65], Look(held: "oval-stone"))
        XCTAssertEqual(r.mon?.currentID, 65)
        XCTAssertEqual(r.mon?.heldItem, .ovalStone)
        let coat = try await receivedAs([92, 93], planned: [92, 93, 94], Look(held: "metal-coat"))
        XCTAssertEqual(coat.mon?.currentID, 94)
        XCTAssertEqual(coat.mon?.heldItem, .metalCoat)
    }

    // MARK: Duplicates (qa)

    func test_Given_TwoReceivesOfTheSameIdStartedTogether_When_BothFinish_Then_OneIsReceivedAndTheOtherIsADuplicate() async throws {
        let f = try open(save())
        let data = Data(slot("twin", path: [63, 64], planned: [63, 64, 65], Look(level: 30)).utf8)
        async let a = f.store.receiveTraded(data, partnerSpeciesID: nil)
        async let b = f.store.receiveTraded(data, partnerSpeciesID: nil)
        let results = await [a, b]
        XCTAssertEqual(results.filter { $0 == .received(instanceID: "twin", evolvedTo: 65) }.count, 1)
        XCTAssertEqual(results.filter { $0 == .rejected(.duplicateID) }.count, 1)
        XCTAssertEqual(f.store.state.boxes.flatMap(\.mons).filter { $0.profile?.instanceID == "twin" }.count, 1)
    }

    func test_Given_ABoxEggWithTheSameIdAsTheIncomingIndividual_When_Received_Then_RejectedAsDuplicate() async throws {
        try await assertRejected(save(boxes: [([], [eggSlot("same-id")])]), .duplicateID, data: Data(slot("same-id", path: [1], Look(level: 5)).utf8))
    }

    // MARK: Sanitizer path (qa)

    func test_Given_AnEmptyInstanceIdOrASlotIdThatDisagreesWithTheProfile_When_Received_Then_RejectedAsCorrupt() async throws {
        let empty = slot("", path: [1], Look(level: 5))
        try await assertRejected(save(), .corrupt, data: Data(empty.utf8))
        let mismatch = slot("outer", path: [1], Look(level: 5)).replacingOccurrences(of: #""instanceID":"outer""#, with: #""instanceID":"inner""#)
        XCTAssertTrue(mismatch.contains("inner"))
        try await assertRejected(save(), .corrupt, data: Data(mismatch.utf8))
    }

    func test_Given_AnEggWithAnOutOfRangeHatchSpecies_When_Received_Then_RejectedAsUnknownSpecies() async throws {
        for bad in [99999, 0, 1026] {
            let egg = #"{"id":"egg-bad","egg":{"usage":0,"pendingHatchID":\#(bad)}}"#
            try await assertRejected(save(), .unknownSpecies, data: Data(egg.utf8))
        }
    }

    func test_Given_AbsurdCountersAndTotalForms_When_Received_Then_TheyAreStoredSanitizedNotRaw() async throws {
        let raw = slot("big", path: [172, 25], planned: [172, 25, 26], Look(level: 30))
            .replacingOccurrences(of: #""totalForms":3"#, with: #""totalForms":900,"usageSegments":9000000000000000000,"heavySegments":-5,"partyReleases":9000000000000000000"#)
        XCTAssertTrue(raw.contains("9000000000000000000"))
        let f = try open(save())
        let result = await receive(f.store, raw)
        XCTAssertEqual(result, .received(instanceID: "big", evolvedTo: nil))
        let m = try XCTUnwrap(mon(f.store, "big"))
        XCTAssertLessThanOrEqual(m.totalForms, 12)
        XCTAssertLessThanOrEqual(m.usageSegments, SaveTransfer.maxTokenValue)
        XCTAssertLessThanOrEqual(m.partyReleases, SaveTransfer.maxTokenValue)
        XCTAssertGreaterThanOrEqual(m.heavySegments, 0)
        let reopened = try launch(file: f.file)
        XCTAssertLessThanOrEqual(reopened.state.individual(id: "big")?.totalForms ?? 99, 12)
    }

    // MARK: Localization (qa)

    func test_Given_AllEightLanguages_When_ReadingTheTradeGroupTitleAndDescription_Then_NonEmptyAndDistinctFromTheOtherGroups() throws {
        XCTAssertEqual(EvolutionItemGroup.trade.title(.en), "Trade")
        for language in AppLanguage.allCases {
            let l = L(language)
            let title = EvolutionItemGroup.trade.title(language)
            XCTAssertFalse(title.isEmpty, "\(language)")
            for other in EvolutionItemGroup.allCases where other != .trade {
                XCTAssertNotEqual(title, other.title(language), "\(language) \(other)")
            }
            let held = l.evolutionItemDescription(.metalCoat)
            XCTAssertFalse(held.isEmpty, "\(language)")
            XCTAssertNotEqual(held, l.evolutionItemDescription(.razorFang), "\(language)")
            XCTAssertNotEqual(held, l.evolutionItemDescription(.fireStone), "\(language)")
            XCTAssertNotEqual(held, l.evolutionItemDescription(.everstone), "\(language)")
            for item in tradeItems { XCTAssertFalse(l.evolutionItemDescription(item).isEmpty, "\(item) \(language)") }
        }
    }

    // MARK: Lv.100 final trade evolution (reviewer minor)

    func test_Given_ALv100DusclopsWithAReaperClothAndALv40One_When_Received_Then_OnlyTheFirstRecordsItsFinalInCollectedFinals() async throws {
        let max = try await receivedAs([355, 356], Look(level: PokemonBalance.maxLevel, held: "reaper-cloth"))
        XCTAssertEqual(max.mon?.currentID, 477)
        XCTAssertTrue(max.store.state.collectedFinals.contains("355:477"))
        let low = try await receivedAs([355, 356], Look(level: 40, held: "reaper-cloth"))
        XCTAssertEqual(low.mon?.currentID, 477)
        XCTAssertFalse(low.store.state.collectedFinals.contains("355:477"))
    }
}
