import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Every door that could change an individual promised in a trade (#153): offered in a running session
// (`tradeOfferedID`) or journaled in an interrupted one (`pendingTrade.givenID`). Each has a free control.

@MainActor
private enum Promise: String, CaseIterable {
    case offered, journaled

    func apply(to id: String, in s: CompanionStore) {
        switch self {
        case .offered: s.tradeOfferedID = id
        case .journaled: s.beginPendingTrade(PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: id, receivedID: "in",
                                                          receivedSlot: Data(), givenSpeciesID: nil))
        }
    }
}

@MainActor
final class HeldItemPromisedScenarioTests: XCTestCase {
    private func store(_ promise: Promise, _ id: String, boxed: [MonState], inventory: [String: Int] = [:]) throws -> CompanionStore {
        let s = try Held.store(self, Held.state(boxes: [boxed], inventory: inventory))
        promise.apply(to: id, in: s)
        return s
    }

    private func zard(_ id: String) -> MonState { Held.mon(id, [4, 5, 6], stone: "charizardite-x") }
    private func floette(_ id: String) -> MonState { Held.mon(id, [669, 670], item: .metalCoat) }
    private func eligible(_ targets: [ItemTarget], _ id: String) -> Bool? { targets.first { $0.instanceID == id }?.isEligible }

    func test_Given_a_promised_individual_When_it_is_released_from_the_box_Then_nothing_is_removed_or_counted_while_a_free_one_goes() throws {
        for promise in Promise.allCases {
            let s = try store(promise, "kept", boxed: [zard("kept"), zard("free")])
            let box = BoxController(store: s)
            box.select("kept")
            box.requestRelease()
            box.confirmRelease()
            XCTAssertFalse(s.release(slotID: "kept"), "\(promise)")
            XCTAssertEqual(s.release(slotIDs: ["kept"]), 0, "\(promise)")
            XCTAssertNotNil(s.state.individual(id: "kept"), "\(promise)")
            XCTAssertEqual(s.state.releasedMonCount, 0, "\(promise)")
            XCTAssertEqual(Held.bag("charizardite-x", s), 0, "\(promise)")
            XCTAssertTrue(s.release(slotID: "free"), "control \(promise)")
            XCTAssertEqual(s.state.releasedMonCount, 1, "control \(promise)")
        }
    }

    func test_Given_a_promised_Floette_When_a_Shiny_Stone_is_used_on_it_Then_stone_species_and_hands_are_unchanged_while_a_free_one_evolves() async throws {
        for promise in Promise.allCases {
            let s = try store(promise, "kept", boxed: [floette("kept"), floette("free")], inventory: ["shiny-stone": 2])
            let refused = await s.useItem(.shinyStone, on: "kept")
            XCTAssertFalse(refused, "\(promise)")
            XCTAssertEqual(s.itemCount(.shinyStone), 2, "\(promise)")
            XCTAssertEqual(s.state.individual(id: "kept")?.currentID, 670, "\(promise)")
            XCTAssertEqual(s.state.individual(id: "kept")?.heldItem, .metalCoat, "\(promise)")
            let used = await s.useItem(.shinyStone, on: "free")
            XCTAssertTrue(used, "control \(promise)")
            XCTAssertEqual(s.state.individual(id: "free")?.currentID, 671, "control \(promise)")
        }
    }

    func test_Given_a_promised_individual_When_targets_of_a_held_item_and_a_use_item_are_listed_Then_it_is_not_eligible_and_a_free_one_is() throws {
        for promise in Promise.allCases {
            let s = try store(promise, "kept", boxed: [floette("kept"), floette("free")],
                              inventory: ["shiny-stone": 1, "razor-claw": 1])
            for item in [EvolutionItem.razorClaw, .shinyStone] {
                let targets = s.itemTargets(for: item)
                XCTAssertEqual(eligible(targets, "kept"), false, "\(item) \(promise)")
                XCTAssertEqual(eligible(targets, "free"), true, "control \(item) \(promise)")
            }
        }
    }

    func test_Given_a_promised_Charizard_When_targets_of_a_stone_that_fits_it_are_listed_Then_it_is_not_eligible_and_a_free_one_is() throws {
        for promise in Promise.allCases {
            let s = try store(promise, "kept", boxed: [zard("kept"), zard("free")], inventory: ["charizardite-y": 1])
            let targets = s.itemTargets(for: heldZardY)
            XCTAssertEqual(eligible(targets, "kept"), false, "\(promise)")
            XCTAssertEqual(eligible(targets, "free"), true, "control \(promise)")
        }
    }

    func test_Given_a_promised_holder_When_its_window_is_drawn_Then_there_is_no_Give_or_Take_back_button_while_a_free_one_has_both() async throws {
        for promise in Promise.allCases {
            let s = try store(promise, "kept", boxed: [zard("kept"), zard("free")], inventory: ["everstone": 1])
            func window(_ id: String) async -> HeldProbe {
                let probe = HeldProbe(self, HeldItemWindowView(store: s, instanceID: id, onClose: {}),
                                      width: PopoverMetrics.contentWidth, height: 420)
                await probe.settle()
                return probe
            }
            let free = await window("free")
            _ = try await free.find("Give another item")
            _ = try await free.find("Take back")
            let kept = await window("kept")
            _ = try await kept.find("Charizardite X")
            let seen = try kept.text()
            XCTAssertFalse(seen.localizedCaseInsensitiveContains("Give"), "\(promise)\n\(seen)")
            XCTAssertFalse(seen.localizedCaseInsensitiveContains("Take back"), "\(promise)\n\(seen)")
        }
    }

    func test_Given_a_promised_holder_on_a_bag_card_When_Take_back_is_clicked_Then_it_is_disabled_and_nothing_moves_while_a_free_one_returns() async throws {
        func bag(_ s: CompanionStore) async -> HeldProbe {
            let probe = HeldProbe(self, BagView(store: s, nav: PopoverNavigation(), initialTab: .evolutionItems),
                                  width: PopoverMetrics.contentWidth, height: 520)
            await probe.settle()
            return probe
        }
        let holders: [(mon: MonState, key: String)] = [(zard("kept"), "charizardite-x"), (floette("kept"), "metal-coat")]
        for (mon, key) in holders {
            let control = try Held.store(self, Held.state(boxes: [[mon]]))
            let free = await bag(control)
            let button = try await free.find("Take back")   // same layout on every card below
            let enabled = try free.darkest(in: button)
            let point = CGPoint(x: button.midX, y: button.midY)

            for promise in Promise.allCases {
                let s = try store(promise, "kept", boxed: [mon])
                let probe = await bag(s)
                XCTAssertGreaterThan(try probe.darkest(in: button), enabled + 0.15, "drawn disabled: \(key) \(promise)")
                try probe.click(point)
                await probe.settle()
                XCTAssertEqual(Held.bag(key, s), 0, "\(key) \(promise)")
                XCTAssertNotNil(s.state.individual(id: "kept")?.heldEntry, "\(key) \(promise)")
            }

            try free.click(point)
            await free.settle()
            XCTAssertEqual(Held.bag(key, control), 1, "control \(key)")
        }
    }
}
