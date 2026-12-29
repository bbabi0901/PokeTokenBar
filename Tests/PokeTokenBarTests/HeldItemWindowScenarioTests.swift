import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #153 AC1-AC6 and AC10, measured on the models the views draw.
//
// New interface these tests assume:
//   Core/HeldItemWindow.swift
//     struct HeldItemWindow: Equatable {
//         struct MegaSwitch: Equatable { let entry: MegaEntry; let isOn: Bool; let title: String }
//         enum MaxSoup: Equatable { case feed(button: String), gigantamax(isOn: Bool), unavailable(note: String) }
//         let item: ShopEntry?          // nil = holds nothing
//         let title: String             // item name, or "holds nothing"
//         let detail: String?           // one line about the held item; nil without one
//         let mega: MegaSwitch?
//         let maxSoup: MaxSoup?         // nil = no Gigantamax form
//         let giveTitle: String         // "Give an item" / "Give another item"
//         let takeBackTitle: String?    // nil without an item
//         let holdable: [ShopEntry]
//         let nothingToGive: String?    // only when `holdable` is empty
//         @MainActor init?(store: CompanionStore, instanceID: String)   // nil for an egg or an unknown id
//     }
//   CompanionStore.holdableItems(for: String) -> [ShopEntry]      // .evolutionItem / .megaStone
//   CompanionStore.itemTargets(for stone: MegaStone) -> [ItemTarget]
//   PartyStripAction.Kind.heldItem, BoxGridAction.Kind.heldItem (first in every individual's row; replaces mega / gmax kinds)
//   PartyStripController / BoxController: openItemWindow(_:), itemWindowSlotID, closeItemWindow()
//   PartyStripCell.heldItem: ShopEntry?  (box cells too), HomePartyRow.heldItem: ShopEntry?

@MainActor
final class HeldItemWindowScenarioTests: XCTestCase {
    private let claw = ShopEntry.evolutionItem(.razorClaw), ever = ShopEntry.evolutionItem(.everstone)
    private func stone(_ name: String) -> ShopEntry { .megaStone(MegaStone(name)) }

    private func window(_ s: CompanionStore, _ id: String) throws -> HeldItemWindow {
        try XCTUnwrap(HeldItemWindow(store: s, instanceID: id))
    }

    // MARK: AC1 icons

    func test_Given_different_holders_When_reading_lead_rows_and_box_cells_Then_each_shows_its_own_item_and_the_others_none() throws {
        let s = try Held.store(self, Held.state(
            rep: Held.mon("rep", [4, 5, 6], stone: "charizardite-x"),
            party: [Held.mon("claw", [25], item: .razorClaw), Held.mon("bare", [25])],
            boxes: [[Held.mon("venu", [1, 2, 3], stone: "venusaurite"), Held.mon("ever", [25], item: .everstone), Held.mon("none", [25])]]))
        XCTAssertEqual(HomePartyMenu.lead(store: s).heldItem, stone("charizardite-x"))
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows.first { $0.slotID == "claw" }?.heldItem, claw)
        XCTAssertNil(rows.first { $0.slotID == "bare" }?.heldItem)
        XCTAssertEqual(PartyStrip.cells(for: s.state).prefix(3).map(\.heldItem), [stone("charizardite-x"), claw, nil])
        XCTAssertEqual(BoxGrid.cells(forBoxAt: 0, in: s.state).prefix(3).map(\.heldItem), [stone("venusaurite"), ever, nil])
    }

    // MARK: AC2 / AC5 action rows

    func test_Given_stones_and_soups_When_reading_every_action_row_Then_it_has_the_item_button_and_no_mega_or_gmax_button() throws {
        var state = Held.state(rep: Held.mon("lead", [4, 5, 6], stone: "charizardite-x", mega: "mega-x"),
                               party: [Held.mon("fed", [4, 5, 6], fed: true, gmax: "gmax"), Held.mon("bare", [25])],
                               boxes: [[Held.mon("boxed", [4, 5, 6], stone: "charizardite-y", fed: true)]],
                               inventory: [heldSoup: 1])
        state.party.append(PartySlot(id: "egg", mon: nil))
        func party(_ id: String) -> [PartyStripAction.Kind] { PartyStrip.actions(for: id, in: state).map(\.kind) }
        XCTAssertEqual(party("lead"), [.heldItem])
        for id in ["fed", "bare"] { XCTAssertEqual(party(id), [.heldItem, .makeRepresentative, .sendToBox, .release], id) }
        XCTAssertEqual(party("egg"), [.makeRepresentative, .sendToBox, .release], "an egg holds nothing")
        XCTAssertEqual(BoxGrid.actions(for: "boxed", in: state).map(\.kind), [.heldItem, .moveToParty, .release])
    }

    func test_Given_the_lead_and_a_boxed_one_without_items_When_the_item_button_is_pressed_Then_that_window_opens_and_closes() throws {
        let s = try Held.store(self, Held.state(boxes: [[Held.mon("boxed", [25])]]))
        let party = PartyStripController(store: s)
        party.select("rep")
        XCTAssertNil(party.itemWindowSlotID)
        party.perform(.heldItem)
        XCTAssertEqual(party.itemWindowSlotID, "rep")
        party.closeItemWindow()
        XCTAssertNil(party.itemWindowSlotID)
        let box = BoxController(store: s)
        box.select("boxed")
        box.perform(.heldItem)
        XCTAssertEqual(box.itemWindowSlotID, "boxed")
        box.closeItemWindow()
        XCTAssertNil(box.itemWindowSlotID)
        box.openItemWindow("boxed")   // the icon at the sprite
        XCTAssertEqual(box.itemWindowSlotID, "boxed")
        party.openItemWindow("rep")
        XCTAssertEqual(party.itemWindowSlotID, "rep")
    }

    func test_Given_nothing_held_and_an_empty_bag_When_opening_the_window_Then_it_says_so_and_has_nothing_to_give() throws {
        let s = try Held.store(self, Held.state())
        let w = try window(s, "rep")
        XCTAssertNil(w.item)
        XCTAssertNil(w.detail)
        XCTAssertNil(w.mega)
        XCTAssertNil(w.takeBackTitle)
        XCTAssertEqual(w.giveTitle, "Give an item")
        XCTAssertFalse(w.title.isEmpty)
        XCTAssertEqual(w.holdable, [])
        XCTAssertFalse(try XCTUnwrap(w.nothingToGive).isEmpty)
        XCTAssertNil(HeldItemWindow(store: s, instanceID: "nobody"))
    }

    func test_Given_holders_of_a_stone_and_of_an_item_When_opening_the_window_Then_name_description_switch_and_buttons_follow_what_is_held() throws {
        let s = try Held.store(self, Held.state(party: [
            Held.mon("x", [4, 5, 6], stone: "charizardite-x"),
            Held.mon("y", [4, 5, 6], stone: "charizardite-y", mega: "mega-y"),
            Held.mon("ev", [25], item: .everstone),
        ], inventory: ["razor-claw": 1]))
        let x = try window(s, "x")
        XCTAssertEqual(x.item, stone("charizardite-x"))
        XCTAssertEqual(x.title, "Charizardite X")
        XCTAssertFalse(try XCTUnwrap(x.detail).isEmpty)
        XCTAssertEqual(x.mega?.entry.pokemonID, 10034)
        XCTAssertEqual(x.mega?.isOn, false)
        XCTAssertTrue(x.mega?.title.hasPrefix("Mega Evolve") == true)
        XCTAssertEqual(x.giveTitle, "Give another item")
        XCTAssertEqual(x.takeBackTitle, "Take back")
        XCTAssertNil(x.nothingToGive)
        let y = try window(s, "y")
        XCTAssertEqual(y.title, "Charizardite Y")
        XCTAssertEqual(y.mega?.entry.pokemonID, 10035)
        XCTAssertEqual(y.mega?.isOn, true)
        let ev = try window(s, "ev")
        XCTAssertEqual(ev.item, ever)
        XCTAssertEqual(ev.title, "Everstone")
        XCTAssertEqual(ev.detail, s.evolutionItemDescription(.everstone))
        XCTAssertNil(ev.mega)
    }

    func test_Given_Rayquaza_Kyogre_and_a_female_Meowstic_When_opening_the_window_Then_each_switch_is_its_own_mega() throws {
        let s = try Held.store(self, Held.state(party: [
            Held.mon("ray", [384]), Held.mon("kyo", [382], stone: "blue-orb"),
            Held.mon("she", [677, 678], stone: "meowsticite", gender: .female),
        ]))
        let ray = try window(s, "ray")
        XCTAssertNil(ray.item)
        XCTAssertEqual(ray.mega?.entry.pokemonID, 10079)
        XCTAssertEqual(try window(s, "kyo").mega?.title, "Primal Reversion")
        XCTAssertEqual(try window(s, "kyo").mega?.entry.pokemonID, 10077)
        XCTAssertEqual(try window(s, "she").mega?.entry.pokemonID, 10326)
    }

    // MARK: AC3

    func test_Given_a_bag_of_mixed_things_When_listing_what_each_can_hold_Then_only_holdable_and_fitting_bag_items_show() throws {
        let s = try Held.store(self, Held.state(
            party: [Held.mon("zard", [4, 5, 6]), Held.mon("venu", [1, 2, 3])],
            boxes: [[Held.mon("other", [4, 5, 6], stone: "charizardite-x")]],
            inventory: ["everstone": 1, "razor-claw": 2, "fire-stone": 1, "charizardite-y": 1, "venusaurite": 1,
                        "charizardite-x": 0, "oval-stone": 0, heldSoup: 1, "shinyCharm": 1]))
        let zard = s.holdableItems(for: "zard")
        XCTAssertEqual(Set(zard), [ever, claw, stone("charizardite-y")])
        XCTAssertEqual(zard.count, 3)
        XCTAssertEqual(Set(s.holdableItems(for: "venu")), [ever, claw, stone("venusaurite")])
        XCTAssertEqual(try window(s, "zard").holdable, zard)
        XCTAssertEqual(s.holdableItems(for: "nobody"), [])
    }

    // MARK: AC4

    func test_Given_each_soup_situation_When_opening_the_window_Then_the_Max_Soup_line_matches_it() throws {
        let party = [Held.mon("new", [4, 5, 6]), Held.mon("on", [172, 25], fed: true, gmax: "gmax"), Held.mon("off", [133], fed: true),
                     Held.mon("chomp", [443, 444, 445]), Held.mon("gal", [52], form: "galar")]
        let with = try Held.store(self, Held.state(party: party, inventory: [heldSoup: 1]))
        XCTAssertEqual(try window(with, "new").maxSoup, .feed(button: "Feed"))
        XCTAssertEqual(try window(with, "on").maxSoup, .gigantamax(isOn: true))
        XCTAssertEqual(try window(with, "off").maxSoup, .gigantamax(isOn: false))
        XCTAssertNil(try window(with, "chomp").maxSoup)
        XCTAssertNil(try window(with, "gal").maxSoup, "a regional form has no Gigantamax")
        let without = try Held.store(self, Held.state(party: party))
        guard case .unavailable(let note)? = try window(without, "new").maxSoup else { return XCTFail("no note") }
        XCTAssertFalse(note.isEmpty)
        XCTAssertEqual(try window(without, "off").maxSoup, .gigantamax(isOn: false))
    }

    // MARK: AC6 bag

    func test_Given_a_held_and_a_bagged_stone_When_choosing_a_target_Then_party_then_box_are_listed_and_only_fitting_ones_can_be_picked() throws {
        let s = try Held.store(self, Held.state(
            party: [Held.mon("zard", [4, 5, 6]), Held.mon("alo", [172, 25, 26], form: "alola")],
            boxes: [[Held.mon("venu", [1, 2, 3]), Held.mon("boxzard", [4, 5, 6], item: .everstone)]],
            inventory: ["charizardite-x": 1]))
        XCTAssertEqual(s.itemTargets(for: heldZardX), [
            ItemTarget(instanceID: "rep", isEligible: false), ItemTarget(instanceID: "zard", isEligible: true),
            ItemTarget(instanceID: "alo", isEligible: false), ItemTarget(instanceID: "venu", isEligible: false),
            ItemTarget(instanceID: "boxzard", isEligible: true),
        ])
        XCTAssertTrue(s.giveMegaStone(heldZardX, to: "boxzard"))
        XCTAssertEqual(s.holders(of: heldZardX), ["boxzard"])
        XCTAssertEqual(s.bagMegaStones, [heldZardX])
        XCTAssertTrue(s.takeBackItem(from: "boxzard"))
        XCTAssertEqual(s.holders(of: heldZardX), [])
        XCTAssertEqual(Held.bag("charizardite-x", s), 1)
    }

    // MARK: AC10

    func test_Given_each_of_the_8_languages_When_reading_the_window_texts_Then_all_are_translated_and_Korean_is_plain_style() throws {
        func texts(_ language: AppLanguage) throws -> [String] {
            let s = try Held.store(self, Held.state(party: [Held.mon("x", [4, 5, 6], stone: "charizardite-x")], language: language))
            let none = try window(s, "rep")
            let x = try window(s, "x")
            guard case .unavailable(let note)? = x.maxSoup else { XCTFail("no note"); return [] }
            let fed = try Held.store(self, Held.state(party: [Held.mon("n", [4, 5, 6])], inventory: [heldSoup: 1], language: language))
            guard case .feed(let feed)? = try window(fed, "n").maxSoup else { XCTFail("no feed"); return [] }
            return [none.title, none.giveTitle, try XCTUnwrap(none.nothingToGive), x.giveTitle, try XCTUnwrap(x.takeBackTitle),
                    try XCTUnwrap(x.detail), note, feed]
        }
        let english = try texts(.en)
        for language in AppLanguage.allCases {
            let t = try texts(language)
            XCTAssertEqual(t.count, english.count)
            XCTAssertTrue(t.allSatisfy { !$0.isEmpty }, "\(language): \(t)")
            if language != .en { for (a, b) in zip(t, english) { XCTAssertNotEqual(a, b, "\(language)") } }
        }
        for text in try texts(.ko) {
            for polite in ["니다", "세요", "해요", "어요", "아요", "에요", "예요"] { XCTAssertFalse(text.contains(polite), text) }
        }
    }

    func test_Given_the_individual_promised_in_an_interrupted_trade_When_its_window_is_built_Then_it_offers_no_take_back_give_or_feed() throws {
        let s = try Held.store(self, Held.state(boxes: [[Held.mon("zard", [4, 5, 6], stone: "charizardite-x")]],
                                                inventory: ["charizardite-y": 1, "everstone": 1, heldSoup: 1]))
        s.beginPendingTrade(PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: "zard", receivedID: "in",
                                         receivedSlot: Data(), givenSpeciesID: 6))
        let window = try XCTUnwrap(HeldItemWindow(store: s, instanceID: "zard"))
        XCTAssertNil(window.takeBackTitle)
        XCTAssertEqual(window.holdable, [])
        if case .feed = window.maxSoup { XCTFail("Feed would do nothing") }
    }
}
