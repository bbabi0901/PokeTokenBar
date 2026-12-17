import XCTest
@testable import PokeTokenBar

final class EvolutionItemsUnitTests: XCTestCase {
    private func mon(_ id: String, held: EvolutionItem?) -> MonState {
        var m = MonState(baseID: 4, pathIDs: [4], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1,
                         profile: PokemonProfile.generate(seed: 1, instanceID: id))
        m.heldItem = held
        return m
    }

    func testReleasingAHolderReturnsTheItemToTheBag() {
        var s = CompanionState()
        s.party = [PartySlot(id: "a", mon: mon("a", held: nil)), PartySlot(id: "b", mon: mon("b", held: .razorClaw))]
        s.representativeID = "a"
        XCTAssertTrue(s.release(slotID: "b", at: Date(timeIntervalSince1970: 0)))
        XCTAssertEqual(s.inventory["razor-claw"], 1)
    }

    func testSanitizedClampsEvolutionItemCountsSoABuyCannotOverflow() {
        var s = CompanionState()
        s.inventory = ["fire-stone": Int.max, "everstone": -5, "banana": Int.max]
        let clean = SaveTransfer.sanitized(s)
        XCTAssertEqual(clean.inventory["fire-stone"], LegacyItemRefund.maxCount)
        XCTAssertEqual(clean.inventory["everstone"], 0)
        XCTAssertEqual(clean.inventory["banana"], Int.max, "unknown keys are not touched")
    }
}
