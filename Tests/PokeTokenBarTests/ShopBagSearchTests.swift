import XCTest
@testable import PokeTokenBar

@MainActor
final class ShopBagSearchTests: XCTestCase {
    func test_matchesIsFalseForABlankQuery() {
        XCTAssertFalse(ShopSearch.matches(name: "Fire Stone", query: "  "))
    }

    func test_shopEntryNameCoversEggBoxMegaStoneAndSoup() throws {
        let s = try SearchRender.store(self, language: .en)
        XCTAssertEqual(s.shopEntryName(.egg(nil)), s.l.eggName(nil))
        XCTAssertEqual(s.shopEntryName(.extraBox), s.l.extraBoxName)
        XCTAssertEqual(s.shopEntryName(.maxSoup), Gigantamax.soupName(.en))
        let stone = try XCTUnwrap(MegaEvolutions.stones.first)
        XCTAssertEqual(s.shopEntryName(.megaStone(stone)), stone.displayName(.en))
    }

    func test_bagFindsAnOwnedMegaStoneByName() throws {
        let stone = try XCTUnwrap(MegaEvolutions.stones.first)
        let s = try SearchRender.store(self, language: .en, inventory: [stone.itemName: 1])
        XCTAssertEqual(s.bagSearchResults(stone.displayName(.en)), [.megaStone(stone)])
    }
}
