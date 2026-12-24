import XCTest
@testable import PokeTokenBar

// Scenario tests for #111 (D56): every shop base price is halved (the 1.5B goods become 1B).
//
// Interface used (all already exist; only the constants change):
//   ExpShare.price, ShinyCharm.price, FreshEgg.price, ExtraBox.price(forPurchased:), EvolutionItem.basePrice,
//   MegaStone.basePrice, Gigantamax.soupBasePrice, CompanionStore.price(of:) / extraBoxPrice / buy... / availableTokens,
//   LegacyItemRefund.mintPrice / rareCandyPrice, PokemonBalance.scaled(_:by:).

private let hpBillion = 1_000_000_000

private struct HPNoProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private let hpMon = #"{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2,3],"stageIndex":1,"usedAtStage":1200000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":{"instanceID":"p0","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1200000,"moves":[]}}"#

/// One priced good: its new base price (difficulty 1.0) and how to read, check and buy it.
@MainActor private struct HPGood {
    let name: String
    let basePrice: Int
    let price: (CompanionStore) -> Int
    let canBuy: (CompanionStore) -> Bool
    let buy: (CompanionStore) -> Bool
}

@MainActor private let hpZardX = MegaStone("charizardite-x")

@MainActor private let hpEgg = HPGood(name: "egg", basePrice: 500_000_000, price: { $0.price(of: ShopEntry.egg(nil)) },
                           canBuy: { $0.canBuyEgg(nil) }, buy: { $0.buyEgg(nil) })
@MainActor private let hpThunderStone = HPGood(name: "thunder stone (use item)", basePrice: 1_000_000_000,
                                    price: { $0.price(of: EvolutionItem.thunderStone) },
                                    canBuy: { $0.canBuy(EvolutionItem.thunderStone) }, buy: { $0.buy(EvolutionItem.thunderStone) })
@MainActor private let hpEverstone = HPGood(name: "everstone", basePrice: 1_000_000_000,
                                 price: { $0.price(of: EvolutionItem.everstone) },
                                 canBuy: { $0.canBuy(EvolutionItem.everstone) }, buy: { $0.buy(EvolutionItem.everstone) })
@MainActor private let hpRazorFang = HPGood(name: "razor fang (held level-up)", basePrice: 1_000_000_000,
                                 price: { $0.price(of: EvolutionItem.razorFang) },
                                 canBuy: { $0.canBuy(EvolutionItem.razorFang) }, buy: { $0.buy(EvolutionItem.razorFang) })
@MainActor private let hpKingsRock = HPGood(name: "king's rock (held trade)", basePrice: 1_000_000_000,
                                 price: { $0.price(of: EvolutionItem.kingsRock) },
                                 canBuy: { $0.canBuy(EvolutionItem.kingsRock) }, buy: { $0.buy(EvolutionItem.kingsRock) })
@MainActor private let hpPeatBlock = HPGood(name: "peat block", basePrice: 1_000_000_000,
                                 price: { $0.price(of: EvolutionItem.peatBlock) },
                                 canBuy: { $0.canBuy(EvolutionItem.peatBlock) }, buy: { $0.buy(EvolutionItem.peatBlock) })
@MainActor private let hpMegaStone = HPGood(name: "mega stone", basePrice: 1_250_000_000, price: { $0.price(of: hpZardX) },
                                 canBuy: { $0.canBuy(hpZardX) }, buy: { $0.buy(hpZardX) })
@MainActor private let hpMaxSoup = HPGood(name: "max soup", basePrice: 1_250_000_000, price: { $0.maxSoupPrice },
                               canBuy: { $0.canBuyMaxSoup }, buy: { $0.buyMaxSoup() })
@MainActor private let hpExpShare = HPGood(name: "exp share", basePrice: 1_500_000_000, price: { $0.price(of: ItemKind.expShare) ?? -1 },
                                canBuy: { $0.canBuy(.expShare) }, buy: { $0.buy(.expShare) })
@MainActor private let hpCharm = HPGood(name: "shiny charm", basePrice: 5_000_000_000, price: { $0.price(of: ItemKind.shinyCharm) ?? -1 },
                             canBuy: { $0.canBuy(.shinyCharm) }, buy: { $0.buy(.shinyCharm) })

@MainActor private let hpAllGoods = [hpEgg, hpThunderStone, hpEverstone, hpRazorFang, hpKingsRock, hpPeatBlock, hpMegaStone, hpMaxSoup, hpExpShare, hpCharm]
/// New base price of the 1st..9th extra box.
private let hpBoxPrices = [1_000_000_000, 1_250_000_000, 2_000_000_000, 3_000_000_000, 4_000_000_000,
                           5_000_000_000, 5_000_000_000, 5_000_000_000, 5_000_000_000]

@MainActor
final class ShopPriceHalvingScenarioTests: XCTestCase {
    private struct Opened { let store: CompanionStore; let file: URL; let defaults: UserDefaults }

    private func save(used: Int = 0, spent: Int = 0, boxes: Int = 1, inventory: String? = nil) throws -> Data {
        let inv = inventory.map { #","inventory":\#($0)"# } ?? ""
        let box = #"{"mons":[],"eggs":[]}"#
        let json = #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":\#(used),"spentTokens":\#(spent),"party":[{"id":"p0","mon":\#(hpMon)}],"boxes":[\#(Array(repeating: box, count: boxes).joined(separator: ","))],"representativeID":"p0"\#(inv)}"#
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        state.dex = [DexEntry(baseID: 4, finalID: 6, chainOrder: [4, 5, 6], rarity: .common, caughtAt: Date(timeIntervalSince1970: 1_700_000_000))]
        return try JSONEncoder().encode(state)
    }

    private func open(_ data: Data, difficulty: Double = 1.0, file existing: URL? = nil) throws -> Opened {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shop-price-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = existing ?? dir.appendingPathComponent("companion-state.json")
        if existing == nil { try data.write(to: file) }
        let suite = "shop-price-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(difficulty, forKey: "shopDifficulty")
        let store = CompanionStore(provider: HPNoProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        return Opened(store: store, file: file, defaults: defaults)
    }

    // MARK: AC1 — difficulty 1.0 prices, each good in its own Given

    private func assertPrice(_ good: HPGood, file: StaticString = #filePath, line: UInt = #line) throws {
        let s = try open(try save()).store
        XCTAssertEqual(good.price(s), good.basePrice, good.name, file: file, line: line)
    }

    func test_Given_Difficulty1_When_ReadingTheEggPrice_Then500M() throws {
        try assertPrice(hpEgg)
        XCTAssertEqual(FreshEgg.price, 500_000_000)
    }
    func test_Given_Difficulty1_When_ReadingAUseEvolutionItemPrice_Then1B() throws {
        try assertPrice(hpThunderStone)
        XCTAssertEqual(EvolutionItem.thunderStone.basePrice, 1_000_000_000)
    }
    func test_Given_Difficulty1_When_ReadingTheEverstonePrice_Then1B() throws {
        try assertPrice(hpEverstone)
        XCTAssertEqual(EvolutionItem.everstone.basePrice, 1_000_000_000)
    }
    func test_Given_Difficulty1_When_ReadingAHeldLevelUpItemPrice_Then1B() throws {
        try assertPrice(hpRazorFang)
        XCTAssertEqual(EvolutionItem.razorFang.basePrice, 1_000_000_000)
    }
    func test_Given_Difficulty1_When_ReadingAHeldTradeItemPrice_Then1B() throws {
        try assertPrice(hpKingsRock)
        XCTAssertEqual(EvolutionItem.kingsRock.basePrice, 1_000_000_000)
    }
    func test_Given_Difficulty1_When_ReadingThePeatBlockPrice_Then1B() throws {
        try assertPrice(hpPeatBlock)
        XCTAssertEqual(EvolutionItem.peatBlock.basePrice, 1_000_000_000)
    }
    func test_Given_Difficulty1_When_ReadingAMegaStonePrice_Then1_25B() throws {
        try assertPrice(hpMegaStone)
        XCTAssertEqual(hpZardX.basePrice, 1_250_000_000)
    }
    func test_Given_Difficulty1_When_ReadingTheMaxSoupPrice_Then1_25B() throws {
        try assertPrice(hpMaxSoup)
        XCTAssertEqual(Gigantamax.soupBasePrice, 1_250_000_000)
    }
    func test_Given_Difficulty1_When_ReadingTheExpSharePrice_Then1_5B() throws {
        try assertPrice(hpExpShare)
        XCTAssertEqual(ExpShare.price, 1_500_000_000)
    }
    func test_Given_Difficulty1_When_ReadingTheShinyCharmPrice_Then5B() throws {
        try assertPrice(hpCharm)
        XCTAssertEqual(ShinyCharm.price, 5_000_000_000)
    }

    func test_Given_Difficulty1_When_ReadingEachExtraBoxPrice_Then1st1B2nd1_25B3rd2B4th3B5th4B6thTo9th5B() throws {
        for (i, expected) in hpBoxPrices.enumerated() {
            let s = try open(try save(boxes: i + 1)).store   // i extra boxes already bought
            XCTAssertEqual(s.extraBoxPrice, expected, "extra box #\(i + 1)")
            XCTAssertEqual(ExtraBox.price(forPurchased: i), expected, "extra box #\(i + 1) table")
        }
    }

    // MARK: AC2 — the shop difficulty multiplies the new base price

    func test_Given_ShopDifficultyHalf_When_ReadingEveryPrice_Then_EachIsTheNewBasePriceTimesHalf() throws {
        for good in hpAllGoods {
            let s = try open(try save(), difficulty: 0.5).store
            XCTAssertEqual(good.price(s), PokemonBalance.scaled(good.basePrice, by: 0.5), good.name)
            XCTAssertEqual(good.price(s), good.basePrice / 2, good.name)
        }
    }

    func test_Given_ShopDifficultyTwo_When_ReadingEveryPrice_Then_EachIsTheNewBasePriceTimesTwo() throws {
        for good in hpAllGoods {
            let s = try open(try save(), difficulty: 2.0).store
            XCTAssertEqual(good.price(s), PokemonBalance.scaled(good.basePrice, by: 2.0), good.name)
            XCTAssertEqual(good.price(s), good.basePrice * 2, good.name)
        }
    }

    func test_Given_ShopDifficulty1_5_When_ReadingTheMegaStoneAndTheEgg_Then_ScaledFromTheNewBase() throws {
        let s = try open(try save(), difficulty: 1.5).store
        XCTAssertEqual(hpMegaStone.price(s), 1_875_000_000)
        XCTAssertEqual(hpEgg.price(s), 750_000_000)
    }

    func test_Given_ShopDifficultyTwo_When_ReadingEachExtraBoxPrice_Then_EachIsTheNewBasePriceTimesTwo() throws {
        for (i, base) in hpBoxPrices.enumerated() {
            let s = try open(try save(boxes: i + 1), difficulty: 2.0).store
            XCTAssertEqual(s.extraBoxPrice, PokemonBalance.scaled(base, by: 2.0), "extra box #\(i + 1)")
            XCTAssertEqual(s.extraBoxPrice, base * 2, "extra box #\(i + 1)")
        }
    }

    // MARK: AC3 — exactly the new price buys, and spentTokens rises by exactly that

    func test_Given_ExactlyTheNewPrice_When_Buying_Then_ItSucceedsAndSpentTokensRisesByThePrice() throws {
        for good in hpAllGoods {
            let prior = 7_000
            let o = try open(try save(used: good.basePrice + prior, spent: prior))
            XCTAssertTrue(good.canBuy(o.store), good.name)
            XCTAssertTrue(good.buy(o.store), good.name)
            XCTAssertEqual(o.store.state.spentTokens - prior, good.basePrice, good.name)
            XCTAssertEqual(o.store.availableTokens, 0, good.name)
        }
    }

    func test_Given_ExactlyTheNewPrice_When_BuyingEachExtraBox_Then_ItSucceedsAndSpentTokensRisesByThePrice() throws {
        for (i, price) in hpBoxPrices.enumerated() {
            let o = try open(try save(used: price, boxes: i + 1))
            XCTAssertTrue(o.store.canBuyExtraBox, "extra box #\(i + 1)")
            XCTAssertTrue(o.store.buyExtraBox(), "extra box #\(i + 1)")
            XCTAssertEqual(o.store.state.spentTokens, price, "extra box #\(i + 1)")
            XCTAssertEqual(o.store.state.boxes.count, i + 2)
        }
    }

    func test_Given_ShopDifficultyHalfAndExactlyTheScaledPrice_When_Buying_Then_SpentTokensRisesByTheScaledPrice() throws {
        for good in hpAllGoods {
            let scaled = good.basePrice / 2
            let o = try open(try save(used: scaled), difficulty: 0.5)
            XCTAssertTrue(good.buy(o.store), good.name)
            XCTAssertEqual(o.store.state.spentTokens, scaled, good.name)
        }
    }

    // MARK: AC4 — failure paths

    func test_Given_OneTokenShortOfTheNewPrice_When_Buying_Then_ItFailsAndTheSaveIsByteIdentical() throws {
        for good in hpAllGoods {
            let data = try save(used: good.basePrice - 1)
            let o = try open(data)
            let before = try Data(contentsOf: o.file)
            XCTAssertFalse(good.canBuy(o.store), good.name)
            XCTAssertFalse(good.buy(o.store), good.name)
            XCTAssertEqual(o.store.state.spentTokens, 0, good.name)
            XCTAssertEqual(o.store.availableTokens, good.basePrice - 1, good.name)
            XCTAssertEqual(try Data(contentsOf: o.file), before, "\(good.name): the save bytes are unchanged")
        }
    }

    func test_Given_OneTokenShortOfEachExtraBoxPrice_When_Buying_Then_ItFailsAndTheSaveIsByteIdentical() throws {
        for (i, price) in hpBoxPrices.enumerated() {
            let o = try open(try save(used: price - 1, boxes: i + 1))
            let before = try Data(contentsOf: o.file)
            XCTAssertFalse(o.store.canBuyExtraBox, "extra box #\(i + 1)")
            XCTAssertFalse(o.store.buyExtraBox(), "extra box #\(i + 1)")
            XCTAssertEqual(o.store.state.boxes.count, i + 1)
            XCTAssertEqual(try Data(contentsOf: o.file), before, "extra box #\(i + 1): the save bytes are unchanged")
        }
    }

    func test_Given_AnOldSaveWithMintsAndCandies_When_Opening_Then_TheRefundIs100MPerMintAnd500MPerCandy() throws {
        XCTAssertEqual(LegacyItemRefund.mintPrice, 100_000_000)
        XCTAssertEqual(LegacyItemRefund.rareCandyPrice, 500_000_000)
        let o = try open(try save(inventory: #"{"mint":2,"rareCandy":3}"#))
        XCTAssertEqual(o.store.availableTokens, 2 * 100_000_000 + 3 * 500_000_000)
        let half = try open(try save(inventory: #"{"mint":4,"rareCandy":1}"#), difficulty: 0.5)
        XCTAssertEqual(half.store.availableTokens, 4 * 50_000_000 + 1 * 250_000_000)
    }

    func test_Given_ASaveWithSpentTokensAndOwnedItems_When_OpeningAfterThePriceChange_Then_ValuesStayAsTheyWere() throws {
        let stone = EvolutionItem.thunderStone.rawValue
        let inventory = #"{"shinyCharm":1,"expShare":1,"\#(stone)":2}"#
        let o = try open(try save(used: 12 * hpBillion, spent: 9_300_000_000, inventory: inventory))
        XCTAssertEqual(o.store.state.spentTokens, 9_300_000_000)
        XCTAssertEqual(o.store.availableTokens, 2_700_000_000)
        XCTAssertEqual(o.store.state.inventory["shinyCharm"], 1)
        XCTAssertEqual(o.store.state.inventory["expShare"], 1)
        XCTAssertEqual(o.store.state.inventory[stone], 2)
        XCTAssertEqual(o.store.itemCount(.thunderStone), 2)
        let again = try open(Data(), file: o.file)
        XCTAssertEqual(again.store.state.spentTokens, 9_300_000_000)
        XCTAssertEqual(again.store.state.inventory[stone], 2)
    }
}
