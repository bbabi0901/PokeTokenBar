import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #61 (shop cleanup: no mints / rare candies, shiny charm 10B, free egg per five
// releases, extra boxes). Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not
// drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/CompanionModel.swift
//     ItemKind: `.shinyCharm` and (#63) `.expShare` remain (`.rareCandy` and `.mint` are removed)
//     ShinyCharm.price == 5_000_000_000
//     ShopEntry.extraBox                       // new case, no payload; `ShopEntry` stays Hashable
//     enum ExtraBox { static let maxBoxes = 10   // boxes in total, the free first one included
//                     static func price(forPurchased: Int) -> Int }   // base price (difficulty 1.0) of the next extra box,
//                                                                     // forPurchased = extra boxes bought so far (0...8)
//   Core/CompanionStore.swift
//     var extraBoxPrice: Int?                  // next extra box price x shop difficulty; nil at 10 boxes
//     var canBuyExtraBox: Bool                 // boxes < maxBoxes && availableTokens >= extraBoxPrice
//     func buyExtraBox() -> Bool               // adds one empty Box, spentTokens += price; failure changes nothing
//     shopEntries                              // [egg, shinyCharm (not owned), extraBox (< 10 boxes)], order not asserted
//     release(slotID:)                         // every 5th released individual (eggs do not count) adds a free egg
//                                              // (party end, else first box with room), spentTokens untouched, and
//                                              // sets `latestEvent` (the pet/notification line). The counter is
//                                              // persisted in the save and starts at 0 for saves without it.
//     init                                     // one-time refund of inventory "mint" x 100M and "rareCandy" x 500M,
//                                              // each x shop difficulty, into availableTokens; both keys removed;
//                                              // a copy of the file kept as companion-state.pre-shop-cleanup-v1.json
//                                              // next to the save (never overwritten; none when nothing to refund)
//     grantCandies(from:limitsReady:)          // stays (limit-100% detection for D24) but grants nothing

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let bulbLine = EvoLine(baseID: 1, tree: node(1, [node(2, [node(3)])]), rarity: .common,
                               names: [1: ["en": "P1"], 2: ["en": "P2"], 3: ["en": "P3"]])

private let billion = 1_000_000_000

// MARK: JSON builders

private func monJSON(_ id: String) -> String {
    #"{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2,3],"stageIndex":1,"usedAtStage":1200000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1200000,"moves":[]}}"#
}
private func monSlot(_ id: String) -> String { #"{"id":"\#(id)","mon":\#(monJSON(id))}"# }
private func eggSlot(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func box(mons: [String] = [], eggs: [String] = []) -> String {
    #"{"mons":[\#(mons.joined(separator: ","))],"eggs":[\#(eggs.joined(separator: ","))]}"#
}
private func state(party: [String], boxes: [String] = [box()], rep: String, used: Int = 0, spent: Int = 0,
                   inventory: String? = nil) -> String {
    let inv = inventory.map { #","inventory":\#($0)"# } ?? ""
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":\#(used),"spentTokens":\#(spent),"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)"\#(inv)}"#
}

@MainActor
final class ShopCleanupScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shop-cleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeStore(file: URL, shopDifficulty: Double? = nil) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "shop-cleanup-\(UUID().uuidString)"))
        if let shopDifficulty { defaults.set(shopDifficulty, forKey: "shopDifficulty") }
        return CompanionStore(provider: StubProvider(value: bulbLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, shopDifficulty: Double? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try makeStore(file: file, shopDifficulty: shopDifficulty), file)
    }

    private func refundBackup(of file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("companion-state.pre-shop-cleanup-v1.json")
    }

    /// A save with `count` boxes in total and a wallet of `used` tokens.
    private func saveWithBoxes(_ count: Int, used: Int, inventory: String? = nil) -> String {
        state(party: [monSlot("p0")], boxes: Array(repeating: box(), count: count), rep: "p0", used: used, inventory: inventory)
    }

    /// #65 lists every evolution item always; the #61 intent is about the remaining entries.
    private func nonEvolutionEntries(_ s: CompanionStore) -> [ShopEntry] {
        s.shopEntries.filter { if case .evolutionItem = $0 { return false } else { return $0 != .maxSoup } }
    }

    private func eggs(_ s: CompanionStore) -> [PartySlot] { s.state.allEggSlots }

    // MARK: AC1

    func test_Given_NewSave_When_ReadingShopEntries_ThenEggShinyCharmExpShareAndExtraBoxOnly() throws {
        let s = try makeStore(file: try tempDir().appendingPathComponent("companion-state.json"))
        XCTAssertEqual(nonEvolutionEntries(s).count, 4)
        XCTAssertEqual(Set(nonEvolutionEntries(s)), [ShopEntry.egg(nil), ShopEntry.item(.shinyCharm), ShopEntry.item(.expShare), ShopEntry.extraBox])
    }

    func test_Given_ShinyCharmOwned_When_ReadingShopEntries_ThenNoCharmEntry() throws {
        let f = try open(saveWithBoxes(1, used: 0, inventory: #"{"shinyCharm":1}"#))
        XCTAssertEqual(Set(nonEvolutionEntries(f.store)), [ShopEntry.egg(nil), ShopEntry.item(.expShare), ShopEntry.extraBox])
    }

    func test_Given_TenBoxesAndCharmOwned_When_ReadingShopEntries_ThenOnlyTheEggAndExpShare() throws {
        let f = try open(saveWithBoxes(10, used: 0, inventory: #"{"shinyCharm":1}"#))
        XCTAssertEqual(Set(nonEvolutionEntries(f.store)), [ShopEntry.egg(nil), ShopEntry.item(.expShare)])
    }

    func test_Given_TheItemCatalog_When_ListingKinds_ThenNoMintOrRareCandy() {
        XCTAssertEqual(ItemKind.allCases.map(\.rawValue), ["shinyCharm", "expShare"])
    }

    func test_Given_SaveWithShinyCharmAndLeftoverMintAndCandy_When_ReadingTheBag_ThenOnlyTheCharm() throws {
        let f = try open(saveWithBoxes(1, used: 0, inventory: #"{"shinyCharm":1,"mint":2,"rareCandy":4}"#))
        XCTAssertEqual(f.store.ownedItems.map(\.kind), [.shinyCharm])
        XCTAssertEqual(f.store.ownedItems.map(\.count), [1])
        XCTAssertEqual(f.store.state.inventory["shinyCharm"], 1, "the charm stays")
    }

    // MARK: AC2

    func test_Given_ShopDifficulty1_When_ReadingCharmPrice_Then5B() throws {
        let f = try open(saveWithBoxes(1, used: 0))
        XCTAssertEqual(ShinyCharm.price, 5 * billion)
        XCTAssertEqual(f.store.price(of: ItemKind.shinyCharm), 5 * billion)
    }

    func test_Given_ShopDifficultyHalf_When_ReadingCharmPrice_Then2_5B() throws {
        let f = try open(saveWithBoxes(1, used: 0), shopDifficulty: 0.5)
        XCTAssertEqual(f.store.price(of: ItemKind.shinyCharm), 2_500_000_000)
    }

    func test_Given_4BAndShopDifficulty1_When_BuyingTheCharm_ThenFailsAndNothingIsDebited() throws {
        let f = try open(saveWithBoxes(1, used: 4 * billion))
        XCTAssertFalse(f.store.canBuy(.shinyCharm))
        XCTAssertFalse(f.store.buy(.shinyCharm))
        XCTAssertEqual(f.store.availableTokens, 4 * billion)
        XCTAssertNil(f.store.state.inventory["shinyCharm"])
    }

    func test_Given_3BAndShopDifficultyHalf_When_BuyingTheCharm_ThenBoughtFor2_5B() throws {
        let f = try open(saveWithBoxes(1, used: 3 * billion), shopDifficulty: 0.5)
        XCTAssertTrue(f.store.buy(.shinyCharm))
        XCTAssertEqual(f.store.availableTokens, 500_000_000)
        XCTAssertEqual(f.store.state.inventory["shinyCharm"], 1)
    }

    // MARK: AC3

    func test_Given_OneBoxAnd3B_When_BuyingAnExtraBox_ThenTwoBoxes2BLeftAndNextPriceIs1_25B() throws {
        let f = try open(saveWithBoxes(1, used: 3 * billion))
        let s = f.store
        XCTAssertEqual(s.extraBoxPrice, 1 * billion)
        XCTAssertTrue(s.canBuyExtraBox)
        XCTAssertTrue(s.buyExtraBox())
        XCTAssertEqual(s.state.boxes.count, 2)
        XCTAssertTrue(s.state.boxes[1].mons.isEmpty && s.state.boxes[1].eggs.isEmpty)
        XCTAssertEqual(s.availableTokens, 2 * billion)
        XCTAssertEqual(s.extraBoxPrice, 1_250_000_000)
    }

    func test_Given_PlentyOfTokens_When_BuyingNineExtraBoxesInARow_ThenPricesFollowTheTableAndTotal31_25B() throws {
        let f = try open(saveWithBoxes(1, used: 100 * billion))
        let s = f.store
        let table = [1_000_000_000, 1_250_000_000, 2_000_000_000, 3_000_000_000, 4_000_000_000,
                     5_000_000_000, 5_000_000_000, 5_000_000_000, 5_000_000_000]
        XCTAssertEqual((0..<9).map { ExtraBox.price(forPurchased: $0) }, table)
        for (i, price) in table.enumerated() {
            let before = s.availableTokens
            XCTAssertEqual(s.extraBoxPrice, price, "price of extra box #\(i + 1)")
            XCTAssertTrue(s.buyExtraBox(), "extra box #\(i + 1)")
            XCTAssertEqual(before - s.availableTokens, price, "debit of extra box #\(i + 1)")
            XCTAssertEqual(s.state.boxes.count, i + 2)
        }
        XCTAssertEqual(s.availableTokens, 100 * billion - 31_250_000_000)
        XCTAssertEqual(ExtraBox.maxBoxes, 10)
    }

    func test_Given_ShopDifficultyHalfAndPlentyOfTokens_When_ReadingBoxPrices_ThenEachIsHalfTheTableValue() throws {
        let f = try open(saveWithBoxes(1, used: 100 * billion), shopDifficulty: 0.5)
        let s = f.store
        XCTAssertEqual(s.extraBoxPrice, 500_000_000)
        XCTAssertTrue(s.buyExtraBox())
        XCTAssertEqual(s.extraBoxPrice, 625_000_000)
        XCTAssertEqual(s.availableTokens, 99_500_000_000)
    }

    func test_Given_FourExtraBoxesBought_When_ReadingTheNextPrice_Then4B() throws {
        let f = try open(saveWithBoxes(5, used: 50 * billion))
        XCTAssertEqual(f.store.extraBoxPrice, 4 * billion)
        XCTAssertTrue(f.store.buyExtraBox())
        XCTAssertEqual(f.store.availableTokens, 46 * billion)
    }

    func test_Given_TenBoxesAndPlentyOfTokens_When_BuyingAnExtraBox_ThenFailsAndNothingChanges() throws {
        let f = try open(saveWithBoxes(10, used: 100 * billion))
        let s = f.store
        XCTAssertNil(s.extraBoxPrice)
        XCTAssertFalse(s.canBuyExtraBox)
        XCTAssertFalse(s.buyExtraBox())
        XCTAssertEqual(s.state.boxes.count, 10)
        XCTAssertEqual(s.availableTokens, 100 * billion)
    }

    func test_Given_ExactlyTheFirstBoxPrice_When_BuyingAnExtraBox_ThenSucceedsAndWalletIsEmpty() throws {
        let f = try open(saveWithBoxes(1, used: 1 * billion))
        XCTAssertTrue(f.store.buyExtraBox())
        XCTAssertEqual(f.store.availableTokens, 0)
    }

    func test_Given_PurchasedBox_When_ReopeningTheSave_ThenTheBoxAndTheSpendPersist() throws {
        let f = try open(saveWithBoxes(1, used: 3 * billion))
        XCTAssertTrue(f.store.buyExtraBox())
        let reopened = try makeStore(file: f.file)
        XCTAssertEqual(reopened.state.boxes.count, 2)
        XCTAssertEqual(reopened.availableTokens, 2 * billion)
    }

    // MARK: AC4

    private func releasable(boxed count: Int) -> String {
        state(party: (0..<6).map { monSlot("p\($0)") },
              boxes: [box(mons: (0..<count).map { monJSON("b\($0)") })], rep: "p0", used: 7 * billion)
    }

    func test_Given_FullPartyAndTenBoxedMons_When_ReleasingFourFiveAndTen_ThenNoEggThenOneThenTwo() throws {
        let f = try open(releasable(boxed: 10))
        let s = f.store
        for i in 0..<4 { XCTAssertTrue(s.release(slotID: "b\(i)")) }
        XCTAssertEqual(eggs(s).count, 0, "4 releases: no egg")
        XCTAssertNil(s.latestEvent)
        XCTAssertTrue(s.release(slotID: "b4"))
        XCTAssertEqual(eggs(s).count, 1, "5th release: one egg")
        XCTAssertNotNil(s.latestEvent, "the free egg is announced")
        for i in 5..<9 { XCTAssertTrue(s.release(slotID: "b\(i)")) }
        XCTAssertEqual(eggs(s).count, 1, "9 releases: still one")
        XCTAssertTrue(s.release(slotID: "b9"))
        XCTAssertEqual(eggs(s).count, 2, "10th release: the second egg")
        XCTAssertEqual(s.availableTokens, 7 * billion, "free eggs cost nothing")
        XCTAssertEqual(s.state.party.count, 6, "the full party is untouched")
        XCTAssertTrue(s.state.party.allSatisfy { $0.mon != nil })
        XCTAssertEqual(s.state.boxes.flatMap(\.eggs).count, 2, "with the party full the eggs go to the box")
        XCTAssertTrue(s.state.boxes.flatMap(\.eggs).allSatisfy { $0.egg?.usage == 0 })
    }

    func test_Given_FullPartyAndFivePartyMembersToRelease_When_ReleasingThemAll_ThenTheFreeEggTakesAPartySlot() throws {
        let f = try open(releasable(boxed: 0))
        let s = f.store
        for i in 1...4 { XCTAssertTrue(s.release(slotID: "p\(i)")) }
        XCTAssertEqual(eggs(s).count, 0)
        XCTAssertTrue(s.release(slotID: "p5"))
        XCTAssertEqual(s.state.party.map(\.id).first, "p0")
        XCTAssertEqual(s.state.party.count, 2, "the representative and the egg")
        XCTAssertNotNil(s.state.party.last?.egg)
        XCTAssertNil(s.state.party.last?.mon)
        XCTAssertEqual(s.state.boxes.flatMap(\.eggs).count, 0)
        XCTAssertEqual(s.state.representativeID, "p0")
    }

    func test_Given_FourReleasesAndAnEggInTheBox_When_ReleasingTheEggAndThenOneMore_ThenTheEggDidNotCountSoTheFifthReleaseGivesTheEgg() throws {
        let f = try open(state(party: [monSlot("p0")], boxes: [box(mons: (0..<5).map { monJSON("b\($0)") }, eggs: [eggSlot("egg-old")])],
                               rep: "p0"))
        let s = f.store
        for i in 0..<4 { XCTAssertTrue(s.release(slotID: "b\(i)")) }
        XCTAssertEqual(eggs(s).map(\.id), ["egg-old"])
        XCTAssertTrue(s.release(slotID: "egg-old"))
        XCTAssertEqual(eggs(s).count, 0, "releasing an egg is not the fifth release")
        XCTAssertNil(s.latestEvent)
        XCTAssertTrue(s.release(slotID: "b4"))
        XCTAssertEqual(eggs(s).count, 1, "the real fifth release")
        XCTAssertNotEqual(eggs(s).first?.id, "egg-old")
    }

    func test_Given_ThreeReleasesBeforeRestart_When_ReopeningAndReleasingTwoMore_ThenTheCounterSurvivedAndTheEggComes() throws {
        let f = try open(releasable(boxed: 5))
        for i in 0..<3 { XCTAssertTrue(f.store.release(slotID: "b\(i)")) }
        let s = try makeStore(file: f.file)
        XCTAssertTrue(s.release(slotID: "b3"))
        XCTAssertEqual(eggs(s).count, 0, "4th release overall")
        XCTAssertTrue(s.release(slotID: "b4"))
        XCTAssertEqual(eggs(s).count, 1, "5th release overall")
    }

    func test_Given_UnknownSlotID_When_Releasing_ThenItFailsAndDoesNotCount() throws {
        let f = try open(releasable(boxed: 5))
        let s = f.store
        for i in 0..<4 { XCTAssertTrue(s.release(slotID: "b\(i)")) }
        XCTAssertFalse(s.release(slotID: "nobody"))
        XCTAssertEqual(eggs(s).count, 0)
        XCTAssertTrue(s.release(slotID: "b4"))
        XCTAssertEqual(eggs(s).count, 1)
    }

    // MARK: AC5

    private let session100 = CandyWindow(key: "claude-session", name: "Session", kind: .session, utilization: 100, epoch: "e1")
    private let weekly100 = CandyWindow(key: "claude-weekly", name: "Weekly", kind: .weekly, utilization: 100, epoch: "w1")
    private let session40 = CandyWindow(key: "claude-session", name: "Session", kind: .session, utilization: 40, epoch: "e1")

    func test_Given_SeededSaveAndASessionWindowBelow100_When_ItReaches100AndWeeklyToo_ThenNoCandyAndNothingInTheBag() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0").replacingOccurrences(
            of: #""saveVersion":2,"#, with: #""saveVersion":2,"candyFeatureSeeded":true,"#))
        let s = f.store
        s.grantCandies(from: [session40], limitsReady: true)
        s.grantCandies(from: [session100, weekly100], limitsReady: true)
        XCTAssertNil(s.state.inventory["rareCandy"])
        XCTAssertTrue(s.state.inventory.isEmpty)
        XCTAssertTrue(s.ownedItems.isEmpty)
        XCTAssertNil(s.latestEvent, "no candy notification")
    }

    func test_Given_ALimitReached100_When_GrantCandiesRuns_ThenTheDetectionStateStillRecordsIt() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0").replacingOccurrences(
            of: #""saveVersion":2,"#, with: #""saveVersion":2,"candyFeatureSeeded":true,"#))
        let s = f.store
        s.grantCandies(from: [session100, weekly100], limitsReady: true)
        XCTAssertEqual(s.state.candyGrantTier["claude-session"], 1, "100% detection is kept for D24")
        XCTAssertEqual(s.state.candyGrantTier["claude-weekly"], 1)
        s.grantCandies(from: [session40, weekly100], limitsReady: true)
        XCTAssertNil(s.state.candyGrantTier["claude-session"], "dropping below 100% re-arms the window")
        XCTAssertEqual(s.state.candyGrantTier["claude-weekly"], 1)
    }

    // MARK: AC6 (failure paths)

    private static let oldInventory = #"{"mint":3,"rareCandy":2,"shinyCharm":1}"#

    func test_Given_SaveWith3MintsAnd2CandiesAndNoTokens_When_Opening_ThenBalanceIs1_3BAndBothItemsAreGone() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0", used: 0, spent: 0, inventory: Self.oldInventory))
        let s = f.store
        XCTAssertEqual(s.availableTokens, 3 * 100_000_000 + 2 * 500_000_000)
        XCTAssertNil(s.state.inventory["mint"])
        XCTAssertNil(s.state.inventory["rareCandy"])
        XCTAssertEqual(s.state.inventory["shinyCharm"], 1, "other items stay")
    }

    func test_Given_SaveWith1BAvailableAndMintsAndCandies_When_Opening_ThenRefundAddsOnTopOfTheBalance() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0", used: 5 * billion, spent: 4 * billion,
                               inventory: #"{"mint":1,"rareCandy":4}"#))
        XCTAssertEqual(f.store.availableTokens, 1 * billion + 100_000_000 + 4 * 500_000_000)
    }

    func test_Given_ShopDifficultyHalfAndOneMintFourCandies_When_Opening_ThenRefundUsesTheScaledPrices() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0", inventory: #"{"mint":1,"rareCandy":4}"#), shopDifficulty: 0.5)
        XCTAssertEqual(f.store.availableTokens, 50_000_000 + 4 * 250_000_000)
    }

    func test_Given_RefundedSave_When_OpeningItAgainAndAgain_ThenTheBalanceIsNotAddedTwice() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0", inventory: Self.oldInventory))
        XCTAssertEqual(f.store.availableTokens, 1_300_000_000)
        let second = try makeStore(file: f.file)
        XCTAssertEqual(second.availableTokens, 1_300_000_000)
        let third = try makeStore(file: f.file)
        XCTAssertEqual(third.availableTokens, 1_300_000_000)
        XCTAssertNil(third.state.inventory["mint"])
        XCTAssertNil(third.state.inventory["rareCandy"])
    }

    func test_Given_RefundedSaveAfterAChangeOfShopDifficulty_When_Reopening_ThenNothingIsRefundedAgain() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0", inventory: Self.oldInventory))
        XCTAssertEqual(f.store.availableTokens, 1_300_000_000)
        let later = try makeStore(file: f.file, shopDifficulty: 2.0)
        XCTAssertEqual(later.availableTokens, 1_300_000_000)
    }

    func test_Given_SaveWithMintsAndCandies_When_Opening_ThenTheOriginalFileIsKeptNextToTheSave() throws {
        let original = state(party: [monSlot("p0")], rep: "p0", inventory: Self.oldInventory)
        let f = try open(original)
        let backup = refundBackup(of: f.file)
        let kept = try XCTUnwrap(try? String(contentsOf: backup, encoding: .utf8), "backup file missing")
        XCTAssertTrue(kept.contains(#""mint":3"#) && kept.contains(#""rareCandy":2"#))
        // a later open must not overwrite it with the migrated state
        _ = try makeStore(file: f.file)
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), kept)
    }

    func test_Given_SaveWithoutMintsOrCandies_When_Opening_ThenNothingIsRefundedAndNoBackupIsMade() throws {
        let f = try open(state(party: [monSlot("p0")], rep: "p0", used: 3 * billion, inventory: #"{"shinyCharm":1}"#))
        XCTAssertEqual(f.store.availableTokens, 3 * billion)
        XCTAssertFalse(FileManager.default.fileExists(atPath: refundBackup(of: f.file).path))
    }

    func test_Given_SaveWithMintsAndCandiesAnd500MUsed_When_BuyingTheFirstExtraBox_ThenTheRefundCountsTowardThePrice() throws {
        // 3 mints + 1 candy = 0.8B alone and 0.5B of real tokens alone cannot pay the 1B box; together (1.3B) they can.
        let f = try open(state(party: [monSlot("p0")], rep: "p0", used: 500_000_000, inventory: #"{"mint":3,"rareCandy":1}"#))
        XCTAssertEqual(f.store.availableTokens, 1_300_000_000)
        XCTAssertTrue(f.store.buyExtraBox())
        XCTAssertEqual(f.store.availableTokens, 300_000_000)
    }

    func test_Given_900MTokens_When_BuyingTheFirstExtraBox_ThenItFailsAndTokensStay() throws {
        let f = try open(saveWithBoxes(1, used: 900_000_000))
        let s = f.store
        XCTAssertFalse(s.canBuyExtraBox)
        XCTAssertFalse(s.buyExtraBox())
        XCTAssertEqual(s.availableTokens, 900_000_000)
        XCTAssertEqual(s.state.spentTokens, 0)
        XCTAssertEqual(s.state.boxes.count, 1)
    }

    // The refund runs before the level migration; it must not rewrite the save before that backup is taken.
    func test_Given_OldSaveWithMintsAndPreLevelData_When_Opening_ThenTheLevelBackupIsByteIdenticalToTheOriginalAndRefundAppliesOnce() throws {
        let original = state(party: [monSlot("p0")], rep: "p0", used: 0, spent: 0, inventory: Self.oldInventory)
        XCTAssertFalse(original.contains("experienceTokens"), "fixture is pre-level (no experience field)")
        let f = try open(original)
        let levelBackup = f.file.deletingLastPathComponent().appendingPathComponent("companion-state.pre-levels-v1.json")
        let kept = try XCTUnwrap(try? Data(contentsOf: levelBackup), "pre-levels backup must exist")
        XCTAssertEqual(kept, Data(original.utf8), "the backup is the file as it was before any migration touched it")
        XCTAssertEqual(f.store.availableTokens, 3 * 100_000_000 + 2 * 500_000_000)
        XCTAssertNotNil(f.store.state.active?.profile?.experienceTokens, "the level migration still ran")
        let again = try makeStore(file: f.file)
        XCTAssertEqual(again.availableTokens, 3 * 100_000_000 + 2 * 500_000_000, "refund not applied twice")
        XCTAssertEqual(try Data(contentsOf: levelBackup), Data(original.utf8), "never overwritten")
    }
}
