import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #153 AC7 (conversion at load and import) and AC8 (unknown / unfitting stones).
// The pre-conversion copy is `companion-state.pre-held-items-v1.json`, the scheme of the other `pre-*-v1` copies.

@MainActor
final class HeldItemConversionScenarioTests: XCTestCase {
    /// The save as a release before D66 wrote it: without the two new keys.
    private func oldBytes(_ state: CompanionState) throws -> Data {
        func strip(_ any: Any) -> Any {
            if let d = any as? [String: Any] { return d.filter { $0.key != "megaStone" && $0.key != "gmaxFed" }.mapValues(strip) }
            if let a = any as? [Any] { return a.map(strip) }
            return any
        }
        return try JSONSerialization.data(withJSONObject: strip(JSONSerialization.jsonObject(with: JSONEncoder().encode(state))))
    }

    private func openOld(_ state: CompanionState) throws -> (CompanionStore, URL, UserDefaults, Data) {
        let (file, defaults) = try Held.files(self)
        let bytes = try oldBytes(state)
        try bytes.write(to: file)
        return (Held.open(file, defaults), file, defaults, bytes)
    }

    private func sorted(_ s: CompanionStore) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try e.encode(s.state)
    }

    private func zard(_ id: String, _ value: String, item: EvolutionItem? = nil) -> MonState {
        Held.mon(id, [4, 5, 6], mega: value, item: item)
    }

    private func assertOnly(_ winner: String, of ids: [String], holds stone: String, _ s: CompanionStore,
                            file: StaticString = #filePath, line: UInt = #line) {
        for id in ids {
            let m = s.state.individual(id: id)
            XCTAssertEqual(m?.megaStone, id == winner ? stone : nil, id, file: file, line: line)
            XCTAssertEqual(m?.mega != nil, id == winner, "\(id) mega", file: file, line: line)
        }
        XCTAssertEqual(Held.bag(stone, s), 0, "the winner took it out of the bag", file: file, line: line)
        XCTAssertEqual(Held.total(stone, s), 1, file: file, line: line)
    }

    // MARK: AC7

    func test_Given_three_Mega_X_and_the_lead_second_in_the_party_When_loading_Then_the_lead_alone_holds_the_stone() throws {
        let (s, _, _, _) = try openOld(Held.state(rep: zard("lead", "mega-x"), party: [zard("first", "mega-x")], repIndex: 1,
                                                  boxes: [[zard("boxed", "mega-x")]], inventory: ["charizardite-x": 1]))
        assertOnly("lead", of: ["lead", "first", "boxed"], holds: "charizardite-x", s)
    }

    func test_Given_Mega_Y_in_party_slots_2_and_3_and_in_a_box_When_loading_Then_the_earlier_party_member_holds_the_stone() throws {
        let (s, _, _, _) = try openOld(Held.state(party: [zard("p1", "mega-y"), zard("p2", "mega-y")],
                                                  boxes: [[zard("boxed", "mega-y")]], inventory: ["charizardite-y": 1]))
        assertOnly("p1", of: ["p1", "p2", "boxed"], holds: "charizardite-y", s)
    }

    func test_Given_boxed_Meowstic_of_both_genders_and_one_Meowsticite_When_loading_Then_the_earlier_box_position_wins() throws {
        let male = Held.mon("he", [677, 678], mega: "male-mega", gender: .male)
        let female = Held.mon("she", [677, 678], mega: "female-mega", gender: .female)
        let male2 = Held.mon("late", [677, 678], mega: "male-mega", gender: .male)
        let (s, _, _, _) = try openOld(Held.state(boxes: [[Held.mon("x", [25]), female], [male, male2]], inventory: ["meowsticite": 1]))
        assertOnly("she", of: ["she", "he", "late"], holds: "meowsticite", s)
    }

    func test_Given_different_stones_and_evolution_items_on_Mega_individuals_When_loading_Then_the_holder_returns_its_item_and_the_loser_keeps_its_own() throws {
        let (s, _, _, _) = try openOld(Held.state(
            rep: zard("lead", "mega-x", item: .everstone),
            party: [zard("loser", "mega-x", item: .razorClaw), Held.mon("venu", [1, 2, 3], mega: "mega", item: .ovalStone)],
            inventory: ["charizardite-x": 1, "venusaurite": 1, "everstone": 2, "razor-claw": 5]))
        XCTAssertEqual(s.state.individual(id: "lead")?.megaStone, "charizardite-x")
        XCTAssertNil(s.state.individual(id: "lead")?.heldItem)
        XCTAssertEqual(s.state.individual(id: "venu")?.megaStone, "venusaurite")
        XCTAssertNil(s.state.individual(id: "venu")?.heldItem)
        XCTAssertEqual(s.state.individual(id: "venu")?.mega, "mega")
        XCTAssertNil(s.state.individual(id: "loser")?.megaStone)
        XCTAssertNil(s.state.individual(id: "loser")?.mega)
        XCTAssertEqual(s.state.individual(id: "loser")?.heldItem, .razorClaw)
        XCTAssertEqual([Held.bag("everstone", s), Held.bag("oval-stone", s), Held.bag("razor-claw", s)], [3, 1, 5])
        XCTAssertEqual([Held.total("charizardite-x", s), Held.total("venusaurite", s)], [1, 1])
    }

    func test_Given_a_Gigantamax_individual_and_a_plain_one_When_loading_Then_only_the_Gigantamax_one_counts_as_fed_and_keeps_it_on() throws {
        let (s, _, _, _) = try openOld(Held.state(party: [Held.mon("on", [4, 5, 6], gmax: "gmax"), Held.mon("off", [172, 25])],
                                                  inventory: [heldSoup: 2]))
        XCTAssertEqual(s.state.individual(id: "on")?.gmaxFed, true)
        XCTAssertEqual(s.state.individual(id: "on")?.gmax, "gmax")
        XCTAssertEqual(s.state.individual(id: "off")?.gmaxFed, false)
        XCTAssertEqual(s.maxSoupCount, 2)
        XCTAssertTrue(s.revertGigantamax("on"))
        XCTAssertTrue(s.gigantamax("on", to: try Held.gmax(10196)))
        XCTAssertEqual(s.maxSoupCount, 2)
    }

    func test_Given_a_Mega_Rayquaza_When_loading_Then_it_stays_Mega_without_a_stone_and_keeps_its_item() throws {
        let (s, _, _, _) = try openOld(Held.state(party: [Held.mon("ray", [384], mega: "mega", item: .everstone)], inventory: ["everstone": 1]))
        XCTAssertEqual(s.state.individual(id: "ray")?.mega, "mega")
        XCTAssertNil(s.state.individual(id: "ray")?.megaStone)
        XCTAssertEqual(s.state.individual(id: "ray")?.heldItem, .everstone)
        XCTAssertEqual(Held.bag("everstone", s), 1)
    }

    func test_Given_a_converted_save_When_it_is_loaded_again_Then_nothing_changes_and_the_original_copy_is_kept() throws {
        let (first, file, defaults, original) = try openOld(Held.state(
            rep: zard("lead", "mega-x", item: .everstone), party: [zard("loser", "mega-x"), Held.mon("g", [172, 25], gmax: "gmax")],
            inventory: ["charizardite-x": 1, heldSoup: 1]))
        XCTAssertEqual(first.state.individual(id: "lead")?.megaStone, "charizardite-x")
        let copy = file.deletingLastPathComponent().appendingPathComponent("companion-state.pre-held-items-v1.json")
        XCTAssertEqual(try Data(contentsOf: copy), original)
        first.setLanguage(.en)   // forces a save
        let second = Held.open(file, defaults)
        XCTAssertEqual(try sorted(second), try sorted(first))
        second.setLanguage(.en)
        XCTAssertEqual(try sorted(Held.open(file, defaults)), try sorted(first))
        XCTAssertEqual(try Data(contentsOf: copy), original, "never overwritten")
    }

    // MARK: AC8

    func test_Given_unfitting_unknown_and_unowned_stones_in_a_save_When_loading_Then_none_is_held_known_ones_are_in_the_bag_and_nobody_is_Mega() throws {
        let (file, defaults) = try Held.files(self)
        let state = Held.state(party: [
            Held.mon("pika", [25], stone: "charizardite-x", mega: "mega-x"),
            Held.mon("zard", [4, 5, 6], stone: "venusaurite", item: nil),
            Held.mon("odd", [4, 5, 6], stone: "bogus-ite", mega: "mega-y"),
            Held.mon("never", [7, 8, 9], mega: "mega"),
        ])
        try JSONEncoder().encode(state).write(to: file)
        let s = Held.open(file, defaults)
        for id in ["pika", "zard", "odd", "never"] {
            XCTAssertNil(s.state.individual(id: id)?.megaStone, id)
            XCTAssertNil(s.state.individual(id: id)?.mega, id)
        }
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag("venusaurite", s), Held.bag("bogus-ite", s), Held.bag("charizardite-y", s)],
                       [1, 1, 0, 0])
        s.setLanguage(.en)
        let again = Held.open(file, defaults)
        XCTAssertEqual([Held.bag("charizardite-x", again), Held.bag("venusaurite", again)], [1, 1], "returned once only")
    }

    // MARK: import

    private func importing(_ data: Data) throws -> CompanionStore {
        let s = try Held.store(self, Held.state())
        try s.applySave(try SaveTransfer.decode(data), todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        return s
    }

    private func envelope(_ state: CompanionState) throws -> Data {
        try SaveTransfer.encode(state: state, appVersion: "t", deviceName: "t", now: heldEpoch)
    }

    func test_Given_an_export_with_unfitting_and_unknown_stones_When_imported_Then_known_goes_to_the_bag_and_unknown_is_dropped() throws {
        let s = try importing(envelope(Held.state(party: [Held.mon("pika", [25], stone: "venusaurite", mega: "mega"),
                                                          Held.mon("odd", [4, 5, 6], stone: "bogus-ite", mega: "mega-x")])))
        for id in ["pika", "odd"] {
            XCTAssertNil(s.state.individual(id: id)?.megaStone, id)
            XCTAssertNil(s.state.individual(id: id)?.mega, id)
        }
        XCTAssertEqual([Held.bag("venusaurite", s), Held.bag("bogus-ite", s)], [1, 0])
    }

    func test_Given_an_older_export_with_Mega_and_Gigantamax_individuals_When_imported_Then_it_is_converted_the_same_way() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: envelope(Held.state(
            party: [zard("m", "mega-y"), Held.mon("g", [172, 25], gmax: "gmax")], inventory: ["charizardite-y": 1]))) as? [String: Any])
        json["state"] = try JSONSerialization.jsonObject(with: oldBytes(Held.state(
            party: [zard("m", "mega-y"), Held.mon("g", [172, 25], gmax: "gmax")], inventory: ["charizardite-y": 1])))
        let s = try importing(JSONSerialization.data(withJSONObject: json))
        assertOnly("m", of: ["m"], holds: "charizardite-y", s)
        XCTAssertEqual(s.state.individual(id: "g")?.gmaxFed, true)
        XCTAssertEqual(s.state.individual(id: "g")?.gmax, "gmax")
    }

    func test_Given_an_old_save_whose_trade_journal_names_a_Mega_individual_When_loaded_Then_the_stone_stays_in_the_bag() throws {
        var state = Held.state(boxes: [[Held.mon("zard", [4, 5, 6], mega: "mega-x")]], inventory: ["charizardite-x": 1])
        state.pendingTrade = PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: "zard", receivedID: "in",
                                          receivedSlot: Data(), givenSpeciesID: 6)
        let (file, defaults) = try Held.files(self)
        try JSONEncoder().encode(state).write(to: file)
        for load in ["first load", "second load"] {
            let s = Held.open(file, defaults)
            XCTAssertNil(s.state.individual(id: "zard")?.megaStone, load)
            XCTAssertNil(s.state.individual(id: "zard")?.mega, load)
            XCTAssertEqual(Held.bag("charizardite-x", s), 1, load)
            s.save()
        }
    }
}
