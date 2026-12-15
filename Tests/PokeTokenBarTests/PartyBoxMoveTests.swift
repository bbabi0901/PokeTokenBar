import XCTest
@testable import PokeTokenBar

final class PartyBoxMoveTests: XCTestCase {
    private func mon(_ id: String, base: Int = 4, path: [Int] = [4, 5, 6], stage: Int = 1, shiny: Bool = false) -> MonState {
        var m = MonState(baseID: base, pathIDs: path, plannedPathIDs: path, stageIndex: stage, usedAtStage: 10,
                         rarity: .common, totalForms: path.count, isShiny: shiny, nature: .modest,
                         profile: PokemonProfile.generate(seed: 1, instanceID: id))
        m.caughtAt = Date(timeIntervalSince1970: 1)
        return m
    }
    private func state(party: [PartySlot], boxes: [Box]) -> CompanionState {
        var s = CompanionState()
        s.party = party
        s.boxes = boxes
        s.representativeID = party[0].id
        return s
    }
    private let now = Date(timeIntervalSince1970: 99)

    func test_GivenTwoBoxesFirstFull_WhenMovingToBox_ThenGoesToSecondBox() {
        let full = Box(mons: (0..<Box.capacity).map { mon("f\($0)") })
        var s = state(party: [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "b", mon: mon("b"))], boxes: [full, Box()])
        XCTAssertTrue(s.moveToBox(slotID: "b"))
        XCTAssertEqual(s.boxes[1].mons.map { $0.profile?.instanceID }, ["b"])
        XCTAssertEqual(s.boxes[0].mons.count, Box.capacity)
    }

    func test_GivenNoBoxes_WhenMovingToBox_ThenFirstBoxIsCreated() {
        var s = state(party: [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "b", mon: mon("b"))], boxes: [])
        XCTAssertTrue(s.moveToBox(slotID: "b"))
        XCTAssertEqual(s.boxes.count, 1)
        XCTAssertEqual(s.boxes[0].mons.count, 1)
    }

    func test_GivenSlotBeforeRepresentativeReleased_ThenRepresentativeAndActiveStay() {
        var s = state(party: [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "b", mon: mon("b"))], boxes: [Box()])
        s.representativeID = "b"
        XCTAssertTrue(s.release(slotID: "a", at: now))
        XCTAssertEqual(s.representativeID, "b")
        XCTAssertEqual(s.active?.profile?.instanceID, "b")
    }

    func test_GivenDisguisedShinyDitto_WhenReleased_ThenRegistrationHidesShiny() {
        var d = mon("d", base: 132, path: [132], stage: 0, shiny: true)
        d.dittoDisguise = 25
        var s = state(party: [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "d", mon: d)], boxes: [Box()])
        XCTAssertTrue(s.release(slotID: "d", at: now))
        XCTAssertFalse(s.dex[0].isShiny)
    }

    func test_GivenTwoSameSpecies_WhenReleasingOne_ThenOtherStaysOwnedAndRegistrationAddedOnce() {
        var s = state(party: [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "b", mon: mon("b"))], boxes: [Box()])
        XCTAssertTrue(s.release(slotID: "b", at: now))
        XCTAssertEqual(s.dex.count, 1)
        XCTAssertEqual(s.dex[0].releasedAt, now)
        XCTAssertEqual(s.dex[0].chainOrder, [4, 5])
        XCTAssertFalse(s.release(slotID: "b", at: now))
        XCTAssertEqual(s.dex.count, 1)
        XCTAssertEqual(s.ownedMons.count, 1)
    }

    func test_GivenBoxedMonWithoutProfile_WhenMovingOrReleasingByAnyId_ThenRejected() {
        var m = mon("x"); m.profile = nil
        var s = state(party: [PartySlot(id: "a", mon: mon("a"))], boxes: [Box(mons: [m])])
        XCTAssertFalse(s.moveToParty(slotID: "x"))
        XCTAssertFalse(s.release(slotID: "x", at: now))
        XCTAssertEqual(s.boxMons.count, 1)
    }

    func test_GivenBoxedEgg_WhenMovingToParty_ThenEggEndsPartyKeepingItsState() {
        var e = EggState(); e.usage = 5
        var s = state(party: [PartySlot(id: "a", mon: mon("a"))], boxes: [Box(eggs: [PartySlot(id: "egg", mon: nil, egg: e)])])
        XCTAssertTrue(s.moveToParty(slotID: "egg"))
        XCTAssertEqual(s.party.map(\.id), ["a", "egg"])
        XCTAssertEqual(s.party[1].egg?.usage, 5)
        XCTAssertTrue(s.boxes[0].eggs.isEmpty)
    }

    func test_GivenExistingRegistrationOfSameInstance_WhenReleasing_ThenNoDuplicate() {
        var s = state(party: [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "b", mon: mon("b"))], boxes: [Box()])
        s.dex = [DexEntry(mon("b"), id: "b")]
        XCTAssertTrue(s.release(slotID: "b", at: now))
        XCTAssertEqual(s.dex.count, 1)
    }
}
