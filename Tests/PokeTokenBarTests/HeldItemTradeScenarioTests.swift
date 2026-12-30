import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #153 AC9 (trade). New: MonState.heldEntry: ShopEntry? (what the trade screens label),
// HeldItemLabel(item: ShopEntry?, language:, l:).

@MainActor
final class HeldItemTradeScenarioTests: XCTestCase {
    private func wire(_ mon: MonState) throws -> Data { try JSONEncoder().encode(PartySlot(id: mon.profile!.instanceID, mon: mon)) }

    private func receive(_ s: CompanionStore, _ mon: MonState, giving: String? = nil) async throws -> TradeReceiveResult {
        switch await s.prepareReceive(try wire(mon), partnerSpeciesID: nil, giving: giving) {
        case .success(let prepared): return s.placeReceived(prepared, giving: giving)
        case .failure(let rejection): return .rejected(rejection)
        }
    }

    func test_Given_a_stone_holder_an_item_holder_and_an_empty_handed_one_When_labelled_for_trade_Then_each_shows_its_own() {
        XCTAssertEqual(Held.mon("a", [4, 5, 6], stone: "charizardite-y").heldEntry, .megaStone(heldZardY))
        XCTAssertEqual(Held.mon("b", [95], item: .metalCoat).heldEntry, .evolutionItem(.metalCoat))
        XCTAssertNil(Held.mon("c", [25]).heldEntry)
    }

    func test_Given_an_incoming_fed_Charizard_holding_X_When_received_Then_stone_and_fed_state_stay_and_nothing_extra_enters_the_bag() async throws {
        let (file, defaults) = try Held.files(self)
        try JSONEncoder().encode(Held.state()).write(to: file)
        let s = Held.open(file, defaults)
        let result = try await receive(s, Held.mon("in", [4, 5, 6], stone: "charizardite-x", fed: true))
        XCTAssertEqual(result, .received(instanceID: "in", evolvedTo: nil))
        XCTAssertEqual(s.state.individual(id: "in")?.megaStone, "charizardite-x")
        XCTAssertEqual(s.state.individual(id: "in")?.gmaxFed, true)
        XCTAssertEqual(Held.bag("charizardite-x", s), 0)
        XCTAssertTrue(s.megaEvolve("in", to: try Held.mega(10034)))
        XCTAssertEqual(Held.open(file, defaults).state.individual(id: "in")?.megaStone, "charizardite-x")
    }

    func test_Given_my_Charizard_holding_X_When_it_is_traded_away_Then_the_stone_leaves_with_it_and_the_shop_sells_it_again() async throws {
        var state = Held.state(boxes: [[Held.mon("zard", [4, 5, 6], stone: "charizardite-x", fed: true)]], used: 30_000_000_000)
        state.dex = [DexEntry(baseID: 4, finalID: 6, chainOrder: [4, 5, 6], rarity: .common, caughtAt: heldEpoch)]   // stays registered after it leaves
        let s = try Held.store(self, state)
        let result = try await receive(s, Held.mon("in", [172, 25]), giving: "zard")
        XCTAssertEqual(result, .received(instanceID: "in", evolvedTo: nil))
        XCTAssertNil(s.state.individual(id: "zard"))
        XCTAssertFalse(s.ownsMegaStone(heldZardX))
        XCTAssertEqual(Held.total("charizardite-x", s), 0)
        XCTAssertNil(s.state.individual(id: "in")?.megaStone)
        XCTAssertEqual(s.state.individual(id: "in")?.gmaxFed, false)
        XCTAssertTrue(s.shopMegaStones.contains(heldZardX))
    }

    func test_Given_I_already_have_the_stone_When_a_holder_arrives_and_its_stone_is_taken_back_Then_both_copies_survive_a_reload() async throws {
        let (file, defaults) = try Held.files(self)
        try JSONEncoder().encode(Held.state(inventory: ["charizardite-x": 1])).write(to: file)
        let s = Held.open(file, defaults)
        _ = try await receive(s, Held.mon("in", [4, 5, 6], stone: "charizardite-x"))
        XCTAssertEqual(Held.total("charizardite-x", s), 2)
        XCTAssertTrue(s.takeBackItem(from: "in"))
        XCTAssertEqual(Held.bag("charizardite-x", s), 2)
        XCTAssertEqual(Held.bag("charizardite-x", Held.open(file, defaults)), 2)
    }

    func test_Given_an_incoming_unfitting_or_unknown_stone_or_a_Mega_without_one_When_received_Then_it_is_not_held_not_Mega_and_takes_none_of_mine() async throws {
        let s = try Held.store(self, Held.state(inventory: ["charizardite-y": 1]))
        _ = try await receive(s, Held.mon("pika", [172, 25], stone: "venusaurite", mega: "mega"))
        _ = try await receive(s, Held.mon("odd", [4, 5, 6], stone: "bogus-ite", mega: "mega-x"))
        _ = try await receive(s, Held.mon("bare", [4, 5, 6], mega: "mega-y"))
        for id in ["pika", "odd", "bare"] {
            XCTAssertNotNil(s.state.individual(id: id), id)
            XCTAssertNil(s.state.individual(id: id)?.megaStone, id)
            XCTAssertNil(s.state.individual(id: id)?.mega, id)
        }
        XCTAssertEqual([Held.bag("charizardite-y", s), Held.bag("bogus-ite", s)], [1, 0])
    }

    func test_Given_a_fed_Machoke_and_an_unfed_one_When_received_by_trade_Then_both_still_evolve_and_keep_their_own_fed_state() async throws {
        let s = try Held.store(self, Held.state())
        let fed = try await receive(s, Held.mon("fed", [66, 67], fed: true))
        let plain = try await receive(s, Held.mon("plain", [66, 67]))
        XCTAssertEqual(fed, .received(instanceID: "fed", evolvedTo: 68))
        XCTAssertEqual(plain, .received(instanceID: "plain", evolvedTo: 68))
        XCTAssertEqual(s.state.individual(id: "fed")?.gmaxFed, true)
        XCTAssertEqual(s.state.individual(id: "plain")?.gmaxFed, false)
    }
}
