import XCTest
@testable import PokeTokenBar

// Internal checks for #61 beyond the scenarios: price-table edges, the refund's zero/odd cases, the persisted counter.

private struct NoLineProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class ShopCleanupUnitTests: XCTestCase {
    private func store(_ json: String) throws -> (CompanionStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shop-cleanup-unit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: url)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "shop-cleanup-unit-\(UUID().uuidString)"))
        return (CompanionStore(provider: NoLineProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                               fileURL: url, rng: SeededRNG(seed: 1), dittoDisguiseRollingEnabled: false,
                               defaults: defaults), url)
    }

    func testExtraBoxPriceTableClampsOutOfRangeCounts() {
        XCTAssertEqual(ExtraBox.price(forPurchased: -1), 2_000_000_000, "a negative count reads as the first box")
        XCTAssertEqual(ExtraBox.price(forPurchased: 4), 8_000_000_000)
        XCTAssertEqual(ExtraBox.price(forPurchased: 5), 10_000_000_000)
        XCTAssertEqual(ExtraBox.price(forPurchased: 40), 10_000_000_000, "beyond the table stays at the cap price")
    }

    func testZeroCountsOfRemovedItemsAreDroppedWithoutARefundOrABackup() throws {
        let (s, url) = try store(#"{"saveVersion":2,"usedSinceInstall":0,"spentTokens":0,"inventory":{"mint":0,"rareCandy":-4,"shinyCharm":1}}"#)
        XCTAssertEqual(s.availableTokens, 0)
        XCTAssertEqual(s.state.spentTokens, 0)
        XCTAssertEqual(s.state.refundedTokens, 0)
        XCTAssertEqual(s.state.inventory, ["shinyCharm": 1])
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: url.deletingLastPathComponent().appendingPathComponent("companion-state.pre-shop-cleanup-v1.json").path))
    }

    func testAnAbsurdCountIsCappedSoTheRefundCannotOverflow() throws {
        let (s, _) = try store(#"{"saveVersion":2,"inventory":{"rareCandy":9223372036854775807}}"#)
        XCTAssertEqual(s.availableTokens, LegacyItemRefund.maxCount * LegacyItemRefund.rareCandyPrice)
    }

    func testARefundAndTheHostileSpentLedgerStaySeparate() throws {
        let (s, _) = try store(#"{"saveVersion":2,"usedSinceInstall":0,"spentTokens":-5000,"inventory":{"mint":1}}"#)
        XCTAssertEqual(s.state.spentTokens, 0, "a negative spent ledger is still clamped; the refund lives in refundedTokens")
        XCTAssertEqual(s.state.refundedTokens, 100_000_000)
        XCTAssertEqual(s.availableTokens, 100_000_000)
    }

    func testTheReleaseCounterIsPartOfTheSaveAndAnOldSaveStartsAtZero() throws {
        var state = CompanionState()
        state.releasedMonCount = 3
        let round = try JSONDecoder().decode(CompanionState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(round.releasedMonCount, 3)
        let old = try JSONDecoder().decode(CompanionState.self, from: Data(#"{"saveVersion":2}"#.utf8))
        XCTAssertEqual(old.releasedMonCount, 0)
        let negative = try JSONDecoder().decode(CompanionState.self, from: Data(#"{"saveVersion":2,"releasedMonCount":-7}"#.utf8))
        XCTAssertEqual(negative.releasedMonCount, 0)
    }

    func testABoxBoughtWhilePartyAndBoxesAreFullHoldsTheNextEgg() throws {
        // 30 boxed individuals fill the only box and the party is full: no room, so no egg can be bought.
        let mon = #"{"baseID":1,"pathIDs":[1],"plannedPathIDs":[1],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":1}"#
        let slots = (0..<6).map { #"{"id":"p\#($0)","mon":\#(mon)}"# }.joined(separator: ",")
        let boxed = Array(repeating: mon, count: 30).joined(separator: ",")
        let (s, _) = try store(#"{"saveVersion":2,"usedSinceInstall":9000000000,"party":[\#(slots)],"boxes":[{"mons":[\#(boxed)],"eggs":[]}],"representativeID":"p0"}"#)
        XCTAssertFalse(s.canBuyEgg(nil))
        XCTAssertTrue(s.buyExtraBox())
        XCTAssertTrue(s.canBuyEgg(nil), "the new box has room")
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.state.boxes[1].eggs.count, 1)
    }
}
