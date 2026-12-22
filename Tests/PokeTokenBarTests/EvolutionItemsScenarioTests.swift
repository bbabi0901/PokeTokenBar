import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #65 (evolution items: stones and use items, held level-up items, Everstone, give / take back; D8, D18, D22, D23, D41).
// Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/EvolutionItems.swift
//     enum EvolutionItemRole { case use, heldLevelUp, preventsEvolution }
//     enum EvolutionItem: String, Codable, Sendable, CaseIterable, Hashable   // rawValue = PokeAPI item name, which is also the inventory key
//       cases (raw): fireStone "fire-stone", waterStone, thunderStone, leafStone, moonStone, sunStone, shinyStone, duskStone, dawnStone,
//         iceStone, tartApple "tart-apple", sweetApple, syrupyApple, crackedPot "cracked-pot", chippedPot "chipped-pot",
//         auspiciousArmor "auspicious-armor", maliciousArmor, metalAlloy "metal-alloy", unremarkableTeacup, masterpieceTeacup,
//         blackAugurite "black-augurite", razorFang "razor-fang", razorClaw "razor-claw", ovalStone "oval-stone", everstone "everstone"
//       var role: EvolutionItemRole              // 21 use items, 3 held level-up items, everstone = .preventsEvolution
//       var basePrice: Int                       // difficulty 1.0: use items and everstone 1_500_000_000, held level-up items 2_000_000_000
//       func displayName(_ language: AppLanguage) -> String   // PokeAPI item name; English fallback
//     enum EvolutionTimeOfDay { case day, night }                      // day = local 06:00..<18:00
//     struct ItemEvolution: Equatable, Sendable { let to: Int; let item: EvolutionItem; let gender: PokemonGender?; let timeOfDay: EvolutionTimeOfDay? }
//     enum ItemEvolutions { static let table: [Int: [ItemEvolution]]   // from species id -> edges (use and held level-up only)
//                           static func edges(from: Int) -> [ItemEvolution] }
//   Core/CompanionModel.swift
//     ShopEntry.evolutionItem(EvolutionItem)   // new case
//     MonState.heldItem: EvolutionItem?        // save key "heldItem" (raw item name); absent / unknown / non-string -> nil (lenient decode)
//   Core/CompanionStore.swift (an extension is fine)
//     func itemCount(_ item: EvolutionItem) -> Int          // state.inventory[item.rawValue] ?? 0
//     func price(of item: EvolutionItem) -> Int             // basePrice x shop difficulty
//     func canBuy(_ item: EvolutionItem) -> Bool            // wallet >= price (several may be owned)
//     func buy(_ item: EvolutionItem) -> Bool               // spends tokens, inventory +1; failure changes nothing
//     shopEntries                                           // contains .evolutionItem(x) for every EvolutionItem, always; ascending by price(of: ShopEntry)
//     struct ItemTarget: Equatable { let instanceID: String; let isEligible: Bool }
//     func itemTargets(for item: EvolutionItem) -> [ItemTarget]    // party then box individuals (never eggs); isEligible = canUse (role .use) or holdable (other roles)
//     func canUseItem(_ item: EvolutionItem, on instanceID: String) -> Bool   // owns >= 1, role .use, target is an individual (party or box)
//                                                                             // not holding everstone, an edge for its current species whose gender matches
//     func useItem(_ item: EvolutionItem, on instanceID: String) async -> Bool
//         // evolves at once (any level), inventory -1, path re-planned from the new species, `fireCelebration`/notification as a level evolution
//         // (a non-representative target never writes `latestEvent`; the representative does). Failure changes nothing.
//     func giveItem(_ item: EvolutionItem, to instanceID: String) -> Bool    // role .heldLevelUp / .preventsEvolution; owns >= 1; party or box individual, not an egg;
//                                                                             // a previously held item returns to the bag; persists
//     func takeBackItem(from instanceID: String) -> Bool                     // false when nothing is held; item returns to the bag
//     func heldItem(of instanceID: String) -> EvolutionItem?
//   Level evolution (`evolveByLevel` and the Exp. Share path) additionally: everstone blocks it (the checked level still advances, nothing is consumed);
//   a held level-up item evolves the REPRESENTATIVE on a level-up (or, at Lv.100, on the next update) when the clock time of day matches, then is removed
//   (not returned to the bag). Non-representatives never evolve through a held item.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let billion = 1_000_000_000

// MARK: Fixtures

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let lines: [Int: EvoLine] = [
    1: line(1, node(1, [node(2, [node(3)])])),
    4: line(4, node(4, [node(5, [node(6)])])),
    7: line(7, node(7, [node(8, [node(9)])])),
    172: line(172, node(172, [node(25, [node(26)])])),
    133: line(133, node(133, [node(134), node(135), node(136), node(196), node(197), node(470), node(471), node(700)])),
    43: line(43, node(43, [node(44, [node(45), node(182)])])),
    280: line(280, node(280, [node(281, [node(282), node(475)])])),
    361: line(361, node(361, [node(362), node(478)])),
    854: line(854, node(854, [node(855)])),
    840: line(840, node(840, [node(841), node(842), node(1011)])),
    935: line(935, node(935, [node(936), node(937)])),
    215: line(215, node(215, [node(461), node(903)])),
    207: line(207, node(207, [node(472)])),
    440: line(440, node(440, [node(113, [node(242)])])),
]

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private final class ClockBox: @unchecked Sendable { var date = epoch }

private func at(_ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
}

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
/// Raw tokens that take an individual of `species` from `level` to `level + 1` exactly.
private func oneLevel(_ level: Int, _ species: Int) -> Int { start(level + 1, species) - start(level, species) }

/// Individual at the start of `level` (profile level derives from the experience). `held`: raw "heldItem" value (nil = key absent).
private func monBody(_ id: String, path: [Int], planned: [Int]? = nil, level: Int, gender: String = "male", held: String? = nil) -> String {
    let planned = planned ?? path
    let exp = start(level, path.last!)
    let heldKey = held.map { #","heldItem":\#($0)"# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest"\#(heldKey),"profile":{"instanceID":"\#(id)","seed":42,"gender":"\#(gender)","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func mon(_ id: String, path: [Int], planned: [Int]? = nil, level: Int, gender: String = "male", held: String? = nil) -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, planned: planned, level: level, gender: gender, held: held))}"#
}
private func egg(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }

private func save(party: [String], rep: String, boxMons: [String] = [], boxEggs: [String] = [],
                  inventory: [String: Int] = [:], used: Int = 0, expShare: Bool = false) -> String {
    var inv = inventory
    if expShare { inv["expShare"] = 1 }
    let invJSON = inv.sorted { $0.key < $1.key }.map { #""\#($0.key)":\#($0.value)"# }.joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[\#(boxEggs.joined(separator: ","))]}],"representativeID":"\#(rep)","dex":[],"inventory":{\#(invJSON)}\#(expShare ? #","expShareEnabled":true"# : "")}"#
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

@MainActor
final class EvolutionItemsScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("evo-items-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func launch(file: URL, clock: ClockBox = ClockBox(), shopDifficulty: Double? = nil) throws -> CompanionStore {
        let suite = "evo-items-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let shopDifficulty { defaults.set(shopDifficulty, forKey: "shopDifficulty") }
        return CompanionStore(provider: Provider(), clock: { clock.date }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, clock: ClockBox = ClockBox(), shopDifficulty: Double? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try launch(file: file, clock: clock, shopDifficulty: shopDifficulty), file)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["t": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    /// One zero-token tick so the representative's line loads, then waits for it.
    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
    }

    /// Time for a "does not happen" assertion to have had its chance.
    private func quiet() async { try? await Task.sleep(nanoseconds: 150_000_000) }

    private func party(_ s: CompanionStore, _ i: Int) -> MonState? { s.state.party[i].mon }
    private func boxed(_ s: CompanionStore, _ i: Int = 0) -> MonState? { s.state.boxes[0].mons[i] }

    // MARK: AC1 — shop

    func test_Given_2BTokens_When_BuyingAThunderStone_Then500MLeftAndOneInTheBagAndItPersists() throws {
        let f = try open(save(party: [mon("a", path: [4], level: 5)], rep: "a", used: 2 * billion))
        let s = f.store
        XCTAssertEqual(EvolutionItem.thunderStone.basePrice, 1_500_000_000)
        XCTAssertEqual(s.price(of: EvolutionItem.thunderStone), 1_500_000_000)
        XCTAssertTrue(s.canBuy(EvolutionItem.thunderStone))
        XCTAssertTrue(s.buy(EvolutionItem.thunderStone))
        XCTAssertEqual(s.availableTokens, 500_000_000)
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 1)
        XCTAssertEqual(s.itemCount(EvolutionItem.fireStone), 0, "a different item is untouched")
        let reopened = try launch(file: f.file)
        XCTAssertEqual(reopened.itemCount(EvolutionItem.thunderStone), 1)
        XCTAssertEqual(reopened.availableTokens, 500_000_000)
    }

    func test_Given_ShopDifficultyHalf_When_ReadingPrices_ThenStoneIs750MClawIs1BAndEverstoneIs750M() throws {
        let f = try open(save(party: [mon("a", path: [4], level: 5)], rep: "a", used: 1 * billion), shopDifficulty: 0.5)
        let s = f.store
        XCTAssertEqual(s.price(of: EvolutionItem.thunderStone), 750_000_000)
        XCTAssertEqual(s.price(of: EvolutionItem.razorClaw), 1 * billion)
        XCTAssertEqual(s.price(of: EvolutionItem.everstone), 750_000_000)
        XCTAssertEqual(EvolutionItem.razorClaw.basePrice, 2 * billion)
        XCTAssertEqual(EvolutionItem.everstone.basePrice, 1_500_000_000)
        XCTAssertTrue(s.buy(EvolutionItem.razorClaw))
        XCTAssertEqual(s.availableTokens, 0)
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 1)
    }

    func test_Given_14BTokens_When_BuyingAThunderStone_ThenItFailsAndTheTokensStay() throws {
        let f = try open(save(party: [mon("a", path: [4], level: 5)], rep: "a", used: 1_400_000_000))
        let s = f.store
        XCTAssertFalse(s.canBuy(EvolutionItem.thunderStone))
        XCTAssertFalse(s.buy(EvolutionItem.thunderStone))
        XCTAssertEqual(s.availableTokens, 1_400_000_000)
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 0)
        XCTAssertFalse(s.buy(EvolutionItem.razorClaw), "the 2B claw is out of reach too")
        XCTAssertEqual(s.availableTokens, 1_400_000_000)
    }

    func test_Given_4BTokens_When_BuyingTwoThunderStonesAndThenAThird_ThenTwoOwned1BLeftAndTheThirdFails() throws {
        let f = try open(save(party: [mon("a", path: [4], level: 5)], rep: "a", used: 4 * billion))
        let s = f.store
        XCTAssertTrue(s.buy(EvolutionItem.thunderStone))
        XCTAssertTrue(s.shopEntries.contains(.evolutionItem(.thunderStone)), "still for sale: use items stack")
        XCTAssertTrue(s.buy(EvolutionItem.thunderStone))
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 2)
        XCTAssertEqual(s.availableTokens, 1 * billion)
        XCTAssertFalse(s.buy(EvolutionItem.thunderStone))
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 2)
    }

    func test_Given_AnyWallet_When_ReadingTheShop_ThenEveryEvolutionItemIsListedAscendingByPriceAlongsideTheOldGoods() throws {
        let f = try open(save(party: [mon("a", path: [4], level: 5)], rep: "a"), shopDifficulty: 2)
        let s = f.store
        let listed = Set(s.shopEntries.compactMap { entry -> EvolutionItem? in
            if case .evolutionItem(let item) = entry { return item } else { return nil }
        })
        XCTAssertEqual(listed, Set(EvolutionItem.allCases))
        XCTAssertTrue(s.shopEntries.contains(.egg(nil)))
        XCTAssertTrue(s.shopEntries.contains(.item(.shinyCharm)))
        XCTAssertTrue(s.shopEntries.contains(.item(.expShare)))
        let prices = s.shopEntries.map { s.price(of: $0) }
        XCTAssertEqual(prices, prices.sorted(), "ascending by price")
        XCTAssertEqual(s.price(of: ShopEntry.evolutionItem(.razorFang)), 4 * billion, "the entry price follows the shop difficulty")
    }

    func test_Given_TheItemList_When_Listed_ThenItIsExactlyTheFortyTwoNamedItemsAndNoLinkingCord() {
        let expected: Set<String> = [
            "fire-stone", "water-stone", "thunder-stone", "leaf-stone", "moon-stone", "sun-stone", "shiny-stone", "dusk-stone",
            "dawn-stone", "ice-stone", "tart-apple", "sweet-apple", "syrupy-apple", "cracked-pot", "chipped-pot",
            "auspicious-armor", "malicious-armor", "metal-alloy", "unremarkable-teacup", "masterpiece-teacup", "black-augurite",
            "razor-fang", "razor-claw", "oval-stone", "everstone", "peat-block", "galarica-cuff", "galarica-wreath",   // #70 adds the Peat Block, #84 the two Galarica items
            "kings-rock", "metal-coat", "protector", "dragon-scale", "electirizer", "magmarizer", "up-grade", "dubious-disc",
            "prism-scale", "reaper-cloth", "deep-sea-tooth", "deep-sea-scale", "sachet", "whipped-dream"]   // #94: the 14 distinct held items of the 16 category C trade evolutions
        XCTAssertEqual(Set(EvolutionItem.allCases.map(\.rawValue)), expected)
        XCTAssertEqual(EvolutionItem.allCases.count, 42)
        for banned in ["linking-cord"] {
            XCTAssertNil(EvolutionItem(rawValue: banned), banned)
        }
        XCTAssertEqual(EvolutionItem.allCases.filter { $0.role == .use }.count, 24)
        XCTAssertEqual(Set(EvolutionItem.allCases.filter { $0.role == .heldLevelUp }), [.razorFang, .razorClaw, .ovalStone])
        XCTAssertEqual(EvolutionItem.allCases.filter { $0.role == .preventsEvolution }, [.everstone])
    }

    func test_Given_Languages_When_ReadingAnItemName_ThenEnglishAndKoreanAreRealAndEveryLanguageHasOne() {
        XCTAssertEqual(EvolutionItem.thunderStone.displayName(.en), "Thunder Stone")
        XCTAssertEqual(EvolutionItem.thunderStone.displayName(.ko), "천둥의돌")
        XCTAssertEqual(EvolutionItem.everstone.displayName(.ko), "변함없는돌")
        for item in EvolutionItem.allCases {
            for language in AppLanguage.allCases {
                XCTAssertFalse(item.displayName(language).isEmpty, "\(item) \(language)")
            }
        }
    }

    // MARK: AC2 — using a use item

    func test_Given_PartyPikachuLv5AndTwoThunderStones_When_UsingOne_ThenRaichuAtOnceAndOneStoneLeftAndTheLevelIsUntouched() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pika", path: [172, 25], planned: [172, 25, 26], level: 5)],
                              rep: "bulb", inventory: ["thunder-stone": 2]))
        let s = f.store
        let ok = await s.useItem(.thunderStone, on: "pika")
        XCTAssertTrue(ok)
        XCTAssertEqual(party(s, 1)?.currentID, 26)
        XCTAssertEqual(party(s, 1)?.pathIDs, [172, 25, 26])
        XCTAssertEqual(party(s, 1)?.stageIndex, 2)
        XCTAssertEqual(party(s, 1)?.profile?.level, 5, "no level or token condition (D8)")
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 1)
        XCTAssertEqual(party(s, 0)?.currentID, 1, "nobody else changes")
        let reopened = try launch(file: f.file)
        XCTAssertEqual(reopened.state.party[1].mon?.currentID, 26, "the evolution is saved")
        XCTAssertEqual(reopened.itemCount(EvolutionItem.thunderStone), 1)
    }

    func test_Given_BoxedGloomLv10AndALeafStone_When_Using_ThenVileplumeAndTheStoneIsGone() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8)], rep: "bulb",
                              boxMons: [monBody("gloom", path: [43, 44], planned: [43, 44, 182], level: 10)], inventory: ["leaf-stone": 1]))
        let s = f.store
        let ok = await s.useItem(.leafStone, on: "gloom")
        XCTAssertTrue(ok)
        XCTAssertEqual(boxed(s)?.currentID, 45)
        XCTAssertEqual(boxed(s)?.plannedPathIDs, [43, 44, 45], "the path is planned again from the new species, not the old Bellossom plan")
        XCTAssertEqual(boxed(s)?.profile?.level, 10)
        XCTAssertEqual(s.itemCount(EvolutionItem.leafStone), 0)
        XCTAssertEqual(s.state.party.count, 1, "the box stays a box")
    }

    func test_Given_GloomAndASunStone_When_Using_ThenBellossomNotVileplume() async throws {
        let f = try open(save(party: [mon("gloom", path: [43, 44], planned: [43, 44, 45], level: 10)], rep: "gloom", inventory: ["sun-stone": 1, "leaf-stone": 1]))
        let s = f.store
        let ok = await s.useItem(.sunStone, on: "gloom")
        XCTAssertTrue(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 182)
        XCTAssertEqual(s.itemCount(EvolutionItem.sunStone), 0)
        XCTAssertEqual(s.itemCount(EvolutionItem.leafStone), 1, "only the used item is consumed")
    }

    func test_Given_RepresentativeSinisteaAndACrackedPot_When_Using_ThenPolteageistAndThePetBubbleHearsOfIt() async throws {
        let f = try open(save(party: [mon("tea", path: [854], level: 10)], rep: "tea", inventory: ["cracked-pot": 1]))
        let s = f.store
        await settle(s)
        let before = s.latestEvent?.seq ?? 0
        let ok = await s.useItem(.crackedPot, on: "tea")
        XCTAssertTrue(ok)
        XCTAssertEqual(s.state.active?.currentID, 855)
        XCTAssertEqual(s.itemCount(EvolutionItem.crackedPot), 0)
        XCTAssertGreaterThan(s.latestEvent?.seq ?? 0, before, "the representative's evolution reaches the pet like a level evolution")
    }

    func test_Given_ANonRepresentativePikachu_When_ItEvolvesByStone_ThenThePetBubbleIsNotTouched() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pika", path: [172, 25], level: 5)],
                              rep: "bulb", inventory: ["thunder-stone": 1]))
        let s = f.store
        await settle(s)
        let before = s.latestEvent?.seq ?? 0
        let ok = await s.useItem(.thunderStone, on: "pika")
        XCTAssertTrue(ok)
        XCTAssertEqual(party(s, 1)?.currentID, 26)
        XCTAssertEqual(s.latestEvent?.seq ?? 0, before, "same as #64: shared evolutions do not feed the pet bubble")
        XCTAssertEqual(s.state.active?.currentID, 1, "the subject stays the representative")
    }

    func test_Given_ThreeApplinsAndThreeDifferentApples_When_UsingEach_ThenEachBecomesItsOwnForm() async throws {
        let f = try open(save(
            party: [mon("a1", path: [840], level: 10), mon("a2", path: [840], level: 10), mon("a3", path: [840], level: 10)], rep: "a1",
            inventory: ["tart-apple": 1, "sweet-apple": 1, "syrupy-apple": 1]))
        let s = f.store
        let r1 = await s.useItem(.tartApple, on: "a1")
        let r2 = await s.useItem(.sweetApple, on: "a2")
        let r3 = await s.useItem(.syrupyApple, on: "a3")
        XCTAssertTrue(r1 && r2 && r3)
        XCTAssertEqual(party(s, 0)?.currentID, 841)
        XCTAssertEqual(party(s, 1)?.currentID, 842)
        XCTAssertEqual(party(s, 2)?.currentID, 1011)
    }

    func test_Given_TwoCharcadetsAndBothArmors_When_UsingEach_ThenArmarougeAndCeruledge() async throws {
        let f = try open(save(party: [mon("c1", path: [935], level: 10), mon("c2", path: [935], level: 10)], rep: "c1",
                              inventory: ["auspicious-armor": 1, "malicious-armor": 1]))
        let s = f.store
        let first = await s.useItem(.auspiciousArmor, on: "c1")
        let second = await s.useItem(.maliciousArmor, on: "c2")
        XCTAssertTrue(first && second)
        XCTAssertEqual(party(s, 0)?.currentID, 936)
        XCTAssertEqual(party(s, 1)?.currentID, 937)
    }

    // MARK: AC3 — the item picks the branch

    func test_Given_EeveesWhosePlannedPathIsFlareon_When_UsingWaterThunderFireLeafAndIceStones_Then134_135_136_470_471() async throws {
        let eevee = { (id: String) in monBody(id, path: [133], planned: [133, 136], level: 10) }
        let f = try open(save(
            party: [mon("e1", path: [133], planned: [133, 136], level: 10), mon("e2", path: [133], planned: [133, 136], level: 10)],
            rep: "e1", boxMons: [eevee("e3"), eevee("e4"), eevee("e5")],
            inventory: ["water-stone": 1, "thunder-stone": 1, "fire-stone": 1, "leaf-stone": 1, "ice-stone": 1]))
        let s = f.store
        let ok1 = await s.useItem(.waterStone, on: "e1")
        let ok2 = await s.useItem(.thunderStone, on: "e2")
        let ok3 = await s.useItem(.fireStone, on: "e3")
        let ok4 = await s.useItem(.leafStone, on: "e4")
        let ok5 = await s.useItem(.iceStone, on: "e5")
        XCTAssertTrue(ok1 && ok2 && ok3 && ok4 && ok5)
        XCTAssertEqual(party(s, 0)?.currentID, 134, "the chosen stone overrides the hatch-time plan (Flareon)")
        XCTAssertEqual(party(s, 0)?.plannedPathIDs, [133, 134], "later path is planned from the new species")
        XCTAssertEqual(party(s, 1)?.currentID, 135)
        XCTAssertEqual(boxed(s, 0)?.currentID, 136)
        XCTAssertEqual(boxed(s, 1)?.currentID, 470)
        XCTAssertEqual(boxed(s, 2)?.currentID, 471)
    }

    func test_Given_AnEeveeAndAMoonStone_When_Using_ThenItFailsAndTheStoneStays() async throws {
        let f = try open(save(party: [mon("e1", path: [133], level: 10)], rep: "e1", inventory: ["moon-stone": 1]))
        let s = f.store
        XCTAssertFalse(s.canUseItem(.moonStone, on: "e1"))
        let ok = await s.useItem(.moonStone, on: "e1")
        XCTAssertFalse(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 133)
        XCTAssertEqual(s.itemCount(EvolutionItem.moonStone), 1)
    }

    func test_Given_AFemaleKirliaAndADawnStone_When_Using_ThenItCannotBeUsedAndTheStoneStays() async throws {
        let f = try open(save(party: [mon("k", path: [280, 281], level: 20, gender: "female")], rep: "k", inventory: ["dawn-stone": 1]))
        let s = f.store
        XCTAssertFalse(s.canUseItem(.dawnStone, on: "k"))
        XCTAssertEqual(s.itemTargets(for: .dawnStone), [ItemTarget(instanceID: "k", isEligible: false)])
        let ok = await s.useItem(.dawnStone, on: "k")
        XCTAssertFalse(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 281)
        XCTAssertEqual(s.itemCount(EvolutionItem.dawnStone), 1)
    }

    func test_Given_AMaleKirliaAndADawnStone_When_Using_ThenGallade() async throws {
        let f = try open(save(party: [mon("k", path: [280, 281], level: 20, gender: "male")], rep: "k", inventory: ["dawn-stone": 1]))
        let s = f.store
        XCTAssertTrue(s.canUseItem(.dawnStone, on: "k"))
        let ok = await s.useItem(.dawnStone, on: "k")
        XCTAssertTrue(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 475)
        XCTAssertEqual(s.itemCount(EvolutionItem.dawnStone), 0)
    }

    func test_Given_AFemaleAndAMaleSnorunt_When_UsingADawnStoneOnEach_ThenOnlyTheFemaleBecomesFroslass() async throws {
        let f = try open(save(party: [mon("f", path: [361], level: 20, gender: "female"), mon("m", path: [361], level: 20, gender: "male")],
                              rep: "f", inventory: ["dawn-stone": 2]))
        let s = f.store
        let male = await s.useItem(.dawnStone, on: "m")
        XCTAssertFalse(male)
        XCTAssertEqual(s.itemCount(EvolutionItem.dawnStone), 2)
        let female = await s.useItem(.dawnStone, on: "f")
        XCTAssertTrue(female)
        XCTAssertEqual(party(s, 0)?.currentID, 478)
        XCTAssertEqual(party(s, 1)?.currentID, 361)
        XCTAssertEqual(s.itemCount(EvolutionItem.dawnStone), 1)
    }

    // MARK: AC4 — held level-up items

    func test_Given_RepresentativeSneaselHoldingARazorClawAtNight22_When_ItLevelsUp_ThenWeavileAndTheClawIsGone() async throws {
        let clock = ClockBox(); clock.date = at(22)
        let f = try open(save(party: [mon("sn", path: [215], level: 24, held: #""razor-claw""#)], rep: "sn"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, oneLevel(24, 215))
        let evolved = await waitUntil { s.state.active?.currentID == 461 }
        XCTAssertTrue(evolved)
        XCTAssertNil(s.heldItem(of: "sn"), "consumed")
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 0, "not returned to the bag")
        XCTAssertEqual(s.state.active?.profile?.level, 25)
        let reopened = try launch(file: f.file, clock: clock)
        XCTAssertNil(reopened.heldItem(of: "sn"))
    }

    func test_Given_RepresentativeSneaselHoldingARazorClawAtDay10_When_ItLevelsUp_ThenItStaysSneaselAndKeepsTheClaw() async throws {
        let clock = ClockBox(); clock.date = at(10)
        let f = try open(save(party: [mon("sn", path: [215], level: 24, held: #""razor-claw""#)], rep: "sn"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, oneLevel(24, 215))
        XCTAssertEqual(s.state.active?.profile?.level, 25)
        await quiet()
        XCTAssertEqual(s.state.active?.currentID, 215)
        XCTAssertEqual(s.heldItem(of: "sn"), .razorClaw)
    }

    func test_Given_RepresentativeGligarWithARazorFangAtNight_When_ItLevelsUp_ThenGliscor() async throws {
        let clock = ClockBox(); clock.date = at(23)
        let f = try open(save(party: [mon("gl", path: [207], level: 30, held: #""razor-fang""#)], rep: "gl"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, oneLevel(30, 207))
        let evolved = await waitUntil { s.state.active?.currentID == 472 }
        XCTAssertTrue(evolved)
        XCTAssertNil(s.heldItem(of: "gl"))
    }

    func test_Given_RepresentativeHappinyWithAnOvalStone_When_ItLevelsUpAtDay10AndAtNight_ThenChanseyOnlyByDay() async throws {
        let dayClock = ClockBox(); dayClock.date = at(10)
        let day = try open(save(party: [mon("hp", path: [440], level: 10, held: #""oval-stone""#)], rep: "hp"), clock: dayClock)
        await settle(day.store)
        push(day.store, oneLevel(10, 440))
        let evolved = await waitUntil { day.store.state.active?.currentID == 113 }
        XCTAssertTrue(evolved)
        XCTAssertNil(day.store.heldItem(of: "hp"))

        let nightClock = ClockBox(); nightClock.date = at(22)
        let night = try open(save(party: [mon("hp", path: [440], level: 10, held: #""oval-stone""#)], rep: "hp"), clock: nightClock)
        await settle(night.store)
        push(night.store, oneLevel(10, 440))
        await quiet()
        XCTAssertEqual(night.store.state.active?.currentID, 440)
        XCTAssertEqual(night.store.heldItem(of: "hp"), .ovalStone)
    }

    func test_Given_HappinyWithAnOvalStone_When_TheClockIs0559_0600_1759_1800_Then_DayIsSixToEighteen() async throws {
        for (h, m, evolves) in [(5, 59, false), (6, 0, true), (17, 59, true), (18, 0, false)] {
            let clock = ClockBox(); clock.date = at(h, m)
            let f = try open(save(party: [mon("hp", path: [440], level: 10, held: #""oval-stone""#)], rep: "hp"), clock: clock)
            await settle(f.store)
            push(f.store, oneLevel(10, 440))
            if evolves {
                let ok = await waitUntil { f.store.state.active?.currentID == 113 }
                XCTAssertTrue(ok, "\(h):\(m)")
            } else {
                await quiet()
                XCTAssertEqual(f.store.state.active?.currentID, 440, "\(h):\(m)")
            }
        }
    }

    func test_Given_SneaselHoldingTheWrongItemAtNight_When_ItLevelsUp_ThenItStays() async throws {
        let clock = ClockBox(); clock.date = at(22)
        let f = try open(save(party: [mon("sn", path: [215], level: 24, held: #""razor-fang""#)], rep: "sn"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, oneLevel(24, 215))
        await quiet()
        XCTAssertEqual(s.state.active?.currentID, 215)
        XCTAssertEqual(s.heldItem(of: "sn"), .razorFang)
    }

    func test_Given_RepresentativeSneaselWithAClawAtNightAndNoLevelUp_When_TokensArrive_ThenItStaysUntilTheLevelUp() async throws {
        let clock = ClockBox(); clock.date = at(22)
        let f = try open(save(party: [mon("sn", path: [215], level: 24, held: #""razor-claw""#)], rep: "sn"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 1)
        await quiet()
        XCTAssertEqual(s.state.active?.profile?.level, 24)
        XCTAssertEqual(s.state.active?.currentID, 215, "no level-up, no evolution")
        XCTAssertEqual(s.heldItem(of: "sn"), .razorClaw)
        push(s, oneLevel(24, 215))
        let evolved = await waitUntil { s.state.active?.currentID == 461 }
        XCTAssertTrue(evolved)
    }

    func test_Given_ANonRepresentativeSneaselWithAClawAtNightLevelledByTheExpShare_When_ItLevelsUp_ThenItStaysAndKeepsTheClaw() async throws {
        let clock = ClockBox(); clock.date = at(22)
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("sn", path: [215], level: 24, held: #""razor-claw""#)],
                              rep: "bulb", expShare: true), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(24, 215))
        XCTAssertEqual(party(s, 1)?.profile?.level, 25, "it did level up through the share")
        await quiet()
        XCTAssertEqual(party(s, 1)?.currentID, 215)
        XCTAssertEqual(s.heldItem(of: "sn"), .razorClaw)
    }

    func test_Given_RepresentativeLv100SneaselWithAClaw_When_TokensArriveByDayThenByNight_ThenItEvolvesOnTheFirstNightUpdate() async throws {
        let clock = ClockBox(); clock.date = at(10)
        let f = try open(save(party: [mon("sn", path: [215], level: 100, held: #""razor-claw""#)], rep: "sn"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 5)
        await quiet()
        XCTAssertEqual(s.state.active?.currentID, 215, "day: not yet")
        clock.date = at(22)
        push(s, 10)
        let evolved = await waitUntil { s.state.active?.currentID == 461 }
        XCTAssertTrue(evolved, "Lv.100 evolves at the next update whose time of day fits")
        XCTAssertNil(s.heldItem(of: "sn"))
    }

    // MARK: AC5 — Everstone

    func test_Given_RepresentativeCharmanderLv15HoldingAnEverstone_When_ItReachesLv16_ThenItStaysAndKeepsTheStoneUntilTakenBackAndLevelledAgain() async throws {
        let f = try open(save(party: [mon("ch", path: [4], level: 15, held: #""everstone""#)], rep: "ch"))
        let s = f.store
        await settle(s)
        push(s, oneLevel(15, 4))
        XCTAssertEqual(s.state.active?.profile?.level, 16)
        await quiet()
        XCTAssertEqual(s.state.active?.currentID, 4, "Lv.16 would evolve it without the stone")
        XCTAssertEqual(s.heldItem(of: "ch"), .everstone)
        XCTAssertEqual(s.itemCount(EvolutionItem.everstone), 0)

        XCTAssertTrue(s.takeBackItem(from: "ch"))
        XCTAssertEqual(s.itemCount(EvolutionItem.everstone), 1)
        await quiet()
        XCTAssertEqual(s.state.active?.currentID, 4, "taking it back does not evolve by itself")
        push(s, oneLevel(15, 4) + oneLevel(16, 4))
        let evolved = await waitUntil { s.state.active?.currentID == 5 }
        XCTAssertTrue(evolved, "the next level-up evolves")
    }

    func test_Given_ANonRepresentativeCharmanderLv15WithAnEverstoneAndTheExpShare_When_ItReachesLv16_ThenItStays() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("ch", path: [4], level: 15, held: #""everstone""#)],
                              rep: "bulb", expShare: true))
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(15, 4))
        XCTAssertEqual(party(s, 1)?.profile?.level, 16)
        await quiet()
        XCTAssertEqual(party(s, 1)?.currentID, 4)
        XCTAssertEqual(s.heldItem(of: "ch"), .everstone)
    }

    func test_Given_PikachuHoldingAnEverstoneAndAThunderStone_When_Using_ThenItFailsAndNothingChanges() async throws {
        let f = try open(save(party: [mon("pika", path: [172, 25], level: 5, held: #""everstone""#)], rep: "pika", inventory: ["thunder-stone": 1]))
        let s = f.store
        XCTAssertFalse(s.canUseItem(.thunderStone, on: "pika"))
        XCTAssertEqual(s.itemTargets(for: .thunderStone), [ItemTarget(instanceID: "pika", isEligible: false)])
        let ok = await s.useItem(.thunderStone, on: "pika")
        XCTAssertFalse(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 25)
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 1)
        XCTAssertEqual(s.heldItem(of: "pika"), .everstone, "the stone stays")
    }

    // MARK: AC6 — give and take back

    func test_Given_OneEverstoneAndOneRazorClaw_When_GivingTheStoneThenTheClawThenTakingBack_Then_TheBagAndTheMonAgreeAtEveryStepAndAfterReopening() throws {
        let f = try open(save(party: [mon("ch", path: [4], level: 5)], rep: "ch", inventory: ["everstone": 1, "razor-claw": 1]))
        let s = f.store
        XCTAssertTrue(s.giveItem(.everstone, to: "ch"))
        XCTAssertEqual(s.heldItem(of: "ch"), .everstone)
        XCTAssertEqual(s.itemCount(EvolutionItem.everstone), 0)
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 1)

        XCTAssertTrue(s.giveItem(.razorClaw, to: "ch"))
        XCTAssertEqual(s.heldItem(of: "ch"), .razorClaw, "one item per individual")
        XCTAssertEqual(s.itemCount(EvolutionItem.everstone), 1, "the replaced item goes back to the bag")
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 0)
        let mid = try launch(file: f.file)
        XCTAssertEqual(mid.heldItem(of: "ch"), .razorClaw)
        XCTAssertEqual(mid.itemCount(EvolutionItem.everstone), 1)

        XCTAssertTrue(s.takeBackItem(from: "ch"))
        XCTAssertNil(s.heldItem(of: "ch"))
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 1)
        XCTAssertEqual(s.itemCount(EvolutionItem.everstone), 1)
        let after = try launch(file: f.file)
        XCTAssertNil(after.heldItem(of: "ch"))
        XCTAssertEqual(after.itemCount(EvolutionItem.razorClaw), 1)
        XCTAssertEqual(after.itemCount(EvolutionItem.everstone), 1)
    }

    func test_Given_ABoxedIndividualAndAPartyOne_When_GivingDifferentItems_ThenEachHoldsItsOwn() throws {
        let f = try open(save(party: [mon("ch", path: [4], level: 5)], rep: "ch", boxMons: [monBody("sq", path: [7], level: 5)],
                              inventory: ["everstone": 1, "oval-stone": 1]))
        let s = f.store
        XCTAssertTrue(s.giveItem(.everstone, to: "sq"))
        XCTAssertTrue(s.giveItem(.ovalStone, to: "ch"))
        XCTAssertEqual(s.heldItem(of: "sq"), .everstone)
        XCTAssertEqual(s.heldItem(of: "ch"), .ovalStone)
        XCTAssertEqual(boxed(s)?.heldItem, .everstone)
    }

    func test_Given_NoClawInTheBagAndAClawAlreadyGivenAway_When_GivingToAnotherOrWhenNothingIsHeld_ThenFailuresChangeNothing() throws {
        let f = try open(save(party: [mon("ch", path: [4], level: 5), mon("sq", path: [7], level: 5)], rep: "ch", inventory: ["razor-claw": 1]))
        let s = f.store
        XCTAssertTrue(s.giveItem(.razorClaw, to: "ch"))
        XCTAssertFalse(s.giveItem(.razorClaw, to: "sq"), "none left in the bag")
        XCTAssertNil(s.heldItem(of: "sq"))
        XCTAssertEqual(s.heldItem(of: "ch"), .razorClaw)
        XCTAssertFalse(s.takeBackItem(from: "sq"), "nothing to take back")
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 0)
        XCTAssertFalse(s.giveItem(.razorClaw, to: "nobody"))
        XCTAssertFalse(s.takeBackItem(from: "nobody"))
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 0)
    }

    // MARK: AC7 — failure paths

    func test_Given_SquirtleAndAFireStone_When_Using_ThenItFailsAndTheStoneIsStillThere() async throws {
        let f = try open(save(party: [mon("sq", path: [7], level: 10)], rep: "sq", inventory: ["fire-stone": 1]))
        let s = f.store
        XCTAssertFalse(s.canUseItem(.fireStone, on: "sq"))
        let ok = await s.useItem(.fireStone, on: "sq")
        XCTAssertFalse(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 7)
        XCTAssertEqual(s.itemCount(EvolutionItem.fireStone), 1)
    }

    func test_Given_Eggs_When_ListingTargetsUsingOrGiving_Then_TheyAreNotTargetsAndDirectCallsFail() async throws {
        let f = try open(save(party: [mon("pika", path: [172, 25], level: 5), egg("egg1")], rep: "pika", boxEggs: [egg("egg2")],
                              inventory: ["thunder-stone": 1, "razor-claw": 1]))
        let s = f.store
        XCTAssertEqual(s.itemTargets(for: .thunderStone).map(\.instanceID), ["pika"])
        XCTAssertEqual(s.itemTargets(for: .razorClaw).map(\.instanceID), ["pika"])
        let usedParty = await s.useItem(.thunderStone, on: "egg1")
        let usedBox = await s.useItem(.thunderStone, on: "egg2")
        XCTAssertFalse(usedParty || usedBox)
        XCTAssertFalse(s.giveItem(.razorClaw, to: "egg1"))
        XCTAssertFalse(s.giveItem(.razorClaw, to: "egg2"))
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 1)
        XCTAssertEqual(s.itemCount(EvolutionItem.razorClaw), 1)
        XCTAssertEqual(s.state.party[1].egg?.usage, 0, "the egg is as it was")
    }

    func test_Given_NoThunderStoneInTheBag_When_UsingOnPikachu_ThenItFails() async throws {
        let f = try open(save(party: [mon("pika", path: [172, 25], level: 5)], rep: "pika", inventory: ["thunder-stone": 0, "fire-stone": 3]))
        let s = f.store
        XCTAssertFalse(s.canUseItem(.thunderStone, on: "pika"))
        let ok = await s.useItem(.thunderStone, on: "pika")
        XCTAssertFalse(ok)
        XCTAssertEqual(party(s, 0)?.currentID, 25)
        XCTAssertEqual(s.itemCount(EvolutionItem.thunderStone), 0, "the count does not go negative")
        XCTAssertEqual(s.itemCount(EvolutionItem.fireStone), 3)
    }

    func test_Given_APikachuAGloomAndASquirtle_When_ListingTargetsForEachItem_Then_OnlyTheMonsWithThatEvolutionAreEligible() throws {
        let f = try open(save(party: [mon("pika", path: [172, 25], level: 5), mon("sq", path: [7], level: 5)], rep: "pika",
                              boxMons: [monBody("gloom", path: [43, 44], level: 10)],
                              inventory: ["thunder-stone": 1, "leaf-stone": 1, "razor-claw": 1]))
        let s = f.store
        func eligible(_ item: EvolutionItem) -> Set<String> { Set(s.itemTargets(for: item).filter(\.isEligible).map(\.instanceID)) }
        XCTAssertEqual(s.itemTargets(for: .thunderStone).map(\.instanceID), ["pika", "sq", "gloom"], "party then box")
        XCTAssertEqual(eligible(.thunderStone), ["pika"])
        XCTAssertEqual(eligible(.leafStone), ["gloom"])
        XCTAssertEqual(eligible(.fireStone), [])
        XCTAssertEqual(eligible(.razorClaw), ["pika", "sq", "gloom"], "anyone can hold a held item")
    }

    func test_Given_ASaveWhoseHeldItemIsBananaOrExtreme_When_Opening_ThenNoneAndNoCrashAndTheBagIsUntouched() throws {
        let junk = [#""banana""#, #"123456789012345678901234567890"#, #"{"a":[1,2]}"#, #""""#, #""\#(String(repeating: "x", count: 10_000))""#, "-1", "null"]
        for raw in junk {
            let f = try open(save(party: [mon("ch", path: [4], level: 5, held: raw)], rep: "ch",
                                  boxMons: [monBody("sq", path: [7], level: 5, held: raw)], inventory: ["razor-claw": 2]))
            XCTAssertNil(f.store.heldItem(of: "ch"), raw.prefix(20).description)
            XCTAssertNil(f.store.heldItem(of: "sq"))
            XCTAssertEqual(f.store.itemCount(EvolutionItem.razorClaw), 2, "unknown names are dropped, not returned to the bag")
            XCTAssertEqual(f.store.state.party.count, 1)
        }
    }

    func test_Given_AnImportedSaveWithAUnknownHeldItem_When_DecodingAndApplying_ThenNoneAndTheMonIsIntact() throws {
        let json = save(party: [mon("ch", path: [4], level: 5, held: #""banana""#)], rep: "ch", inventory: ["everstone": 1])
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        let data = try SaveTransfer.encode(state: state, appVersion: "t", deviceName: "t", now: epoch)
        let envelope = try SaveTransfer.decode(data)
        XCTAssertNil(envelope.state.party[0].mon?.heldItem)
        let store = try launch(file: try tempDir().appendingPathComponent("companion-state.json"))
        try store.applySave(envelope, todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertNil(store.heldItem(of: "ch"))
        XCTAssertEqual(store.itemCount(EvolutionItem.everstone), 1)
        XCTAssertEqual(store.state.party[0].mon?.currentID, 4)
    }

    func test_Given_AnOlderSaveWithoutAHeldItemKey_When_Opening_ThenItOpensAndEvolvesByLevelAsBefore() async throws {
        let f = try open(save(party: [mon("ch", path: [4], level: 15)], rep: "ch"))
        let s = f.store
        XCTAssertNil(s.heldItem(of: "ch"))
        XCTAssertEqual(s.state.party.count, 1)
        await settle(s)
        push(s, oneLevel(15, 4))
        let evolved = await waitUntil { s.state.active?.currentID == 5 }
        XCTAssertTrue(evolved)
    }

    // MARK: Data table

    private func has(_ from: Int, _ to: Int, _ item: EvolutionItem, gender: PokemonGender? = nil, time: EvolutionTimeOfDay? = nil) -> Bool {
        ItemEvolutions.edges(from: from).contains(ItemEvolution(to: to, item: item, gender: gender, timeOfDay: time))
    }

    func test_Given_TheTable_When_SpotCheckingStonesAndUseItems_Then_RowsMatchPokeAPI() {
        XCTAssertTrue(has(25, 26, .thunderStone))
        XCTAssertEqual(ItemEvolutions.edges(from: 25).count, 1, "Pikachu: only Raichu")
        XCTAssertTrue(has(133, 134, .waterStone)); XCTAssertTrue(has(133, 135, .thunderStone)); XCTAssertTrue(has(133, 136, .fireStone))
        XCTAssertTrue(has(133, 470, .leafStone)); XCTAssertTrue(has(133, 471, .iceStone))
        XCTAssertEqual(Set(ItemEvolutions.edges(from: 133).map(\.to)), [134, 135, 136, 470, 471], "no friendship or move branches")
        XCTAssertTrue(has(44, 45, .leafStone)); XCTAssertTrue(has(44, 182, .sunStone))
        XCTAssertTrue(has(281, 475, .dawnStone, gender: .male))
        XCTAssertTrue(has(361, 478, .dawnStone, gender: .female))
        XCTAssertTrue(has(854, 855, .crackedPot))
        XCTAssertTrue(has(840, 841, .tartApple)); XCTAssertTrue(has(840, 842, .sweetApple)); XCTAssertTrue(has(840, 1011, .syrupyApple))
        XCTAssertTrue(has(935, 936, .auspiciousArmor)); XCTAssertTrue(has(935, 937, .maliciousArmor))
        XCTAssertTrue(has(123, 900, .blackAugurite))
        XCTAssertTrue(has(884, 1018, .metalAlloy))
        XCTAssertTrue(has(35, 36, .moonStone)); XCTAssertTrue(has(176, 468, .shinyStone)); XCTAssertTrue(has(198, 430, .duskStone))
    }

    func test_Given_TheTable_When_SpotCheckingHeldLevelUpRows_Then_ItemAndTimeOfDayMatch() {
        XCTAssertTrue(has(215, 461, .razorClaw, time: .night))
        XCTAssertTrue(has(207, 472, .razorFang, time: .night))
        XCTAssertTrue(has(440, 113, .ovalStone, time: .day))
    }

    func test_Given_TheTable_When_CheckingScope_Then_NoTradeNoPeatBlockNoLinkingCordNoRegionalOnlyAndNoEverstoneRows() {
        let all = ItemEvolutions.table.flatMap { from, edges in edges.map { (from, $0) } }
        XCTAssertFalse(all.isEmpty)
        for (from, edge) in all {
            XCTAssertTrue((1...1025).contains(from) && (1...1025).contains(edge.to), "\(from) -> \(edge.to) is in the #1025 range")
            XCTAssertNotEqual(edge.item.role, .preventsEvolution)
            XCTAssertEqual(edge.timeOfDay != nil, edge.item.role == .heldLevelUp, "only held level-up items carry a time of day: \(edge)")
            if edge.gender != nil { XCTAssertEqual(edge.item, .dawnStone, "only the dawn-stone rows are gender-gated: \(edge)") }
        }
        // Rows that exist only by trade, peat block, linking cord or a regional item are not here.
        XCTAssertTrue(ItemEvolutions.edges(from: 95).isEmpty, "Onix -> Steelix is metal-coat + trade")
        XCTAssertTrue(ItemEvolutions.edges(from: 112).isEmpty, "Rhydon -> Rhyperior is protector + trade")
        XCTAssertTrue(ItemEvolutions.edges(from: 217).isEmpty, "Ursaring -> Ursaluna is the peat block")
        XCTAssertTrue(ItemEvolutions.edges(from: 79).isEmpty, "Slowpoke -> Slowking is trade / Galarica wreath")
        XCTAssertTrue(ItemEvolutions.edges(from: 64).isEmpty, "Kadabra -> Alakazam is trade / linking cord")
        XCTAssertEqual(ItemEvolutions.edges(from: 123).map(\.to), [900], "Scyther: Kleavor only, Scizor needs a trade")
        XCTAssertEqual(ItemEvolutions.edges(from: 61).map(\.to), [62], "Poliwhirl: Poliwrath by stone, Politoed needs a trade")
        for item in EvolutionItem.allCases where item.role == .use && item != .peatBlock && item != .galaricaCuff && item != .galaricaWreath {   // the Peat Block is moon-gated (#70), the Galarica items live in RegionalEvolutions (#84)
            XCTAssertTrue(all.contains { $0.1.item == item }, "\(item) has at least one row")
        }
    }
}
