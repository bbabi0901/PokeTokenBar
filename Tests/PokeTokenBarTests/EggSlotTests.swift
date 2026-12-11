import XCTest
@testable import PokeTokenBar

// Internal unit tests for per-egg state (issue #7). The AC scenarios live in EggSlotScenarioTests.
final class EggSlotTests: XCTestCase {
    private let mon = #"{"baseID":1,"pathIDs":[1],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":1}"#

    private func mon1() -> MonState { MonState(baseID: 1, pathIDs: [1], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1) }

    private func egg(usage: Int = 0, tier: Rarity? = nil) -> EggState {
        var e = EggState()
        e.usage = usage
        e.tier = tier
        return e
    }

    func testV2FileWithTopLevelEggMovesItOntoTheRepresentativeEggOnly() throws {
        let json = #"{"saveVersion":2,"party":[{"id":"a"},{"id":"b"}],"boxes":[{"mons":[]}],"representativeID":"b","eggUsage":42,"eggTier":"rare","pendingHatchID":7,"eggPrayers":{"count":3}}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.party[0].egg, EggState(), "a non-representative egg is not polluted")
        XCTAssertEqual(s.party[1].egg?.usage, 42)
        XCTAssertEqual(s.party[1].egg?.tier, .rare)
        XCTAssertEqual(s.party[1].egg?.pendingHatchID, 7)
        XCTAssertEqual(s.party[1].egg?.prayers?.count, 3)
    }

    func testTopLevelEggFieldsAreNotAppliedOverAnEggThatHasItsOwnState() throws {
        let json = #"{"saveVersion":2,"party":[{"id":"a","egg":{"usage":5}}],"representativeID":"a","eggUsage":99}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.party[0].egg?.usage, 5)
    }

    func testEggAccessorWritesWhileAnIndividualIsRepresentativeDoNotTouchOtherEggs() {
        var s = CompanionState()
        s.active = mon1()
        s.party.append(PartySlot(id: "e", mon: nil, egg: egg(usage: 10, tier: .rare)))
        s.eggUsage = 999
        s.eggTier = nil
        XCTAssertEqual(s.eggUsage, 0)
        XCTAssertEqual(s.party[1].egg?.usage, 10)
        XCTAssertEqual(s.party[1].egg?.tier, .rare)
    }

    func testEggSlotSetBackToNilKeepsItsEggState() {
        var s = CompanionState()
        s.eggUsage = 77
        s.active = nil
        XCTAssertEqual(s.eggUsage, 77)
        s.active = mon1()
        XCTAssertNil(s.party[0].egg, "an individual carries no egg state")
    }

    func testBoxDecodeDropsEggEntriesThatCarryAnIndividual() throws {
        let json = #"{"mons":[],"eggs":[{"id":"x","mon":\#(mon)},{"id":"y","egg":{"usage":1}}]}"#
        let box = try JSONDecoder().decode(Box.self, from: Data(json.utf8))
        XCTAssertEqual(box.eggs.map(\.id), ["y"])
    }

    func testAddEggCreatesAFirstBoxWhenNoneExistsAndRejectsWhenEverythingIsFull() {
        var s = CompanionState()
        s.party = (0..<CompanionState.maxPartySize).map { PartySlot(id: "p\($0)", mon: mon1()) }
        s.boxes = []
        XCTAssertTrue(s.hasRoomForEgg)
        XCTAssertTrue(s.addEgg(egg()))
        XCTAssertEqual(s.boxes.count, 1)
        XCTAssertEqual(s.boxes[0].eggs.count, 1)
        s.boxes[0].mons = Array(repeating: mon1(), count: Box.capacity - 1)
        XCTAssertFalse(s.hasRoomForEgg)
        XCTAssertFalse(s.addEgg(egg()))
        XCTAssertEqual(s.boxes[0].filled, Box.capacity)
    }

    func testAddEggUsesTheFirstBoxWithRoom() {
        var s = CompanionState()
        s.party = (0..<CompanionState.maxPartySize).map { PartySlot(id: "p\($0)", mon: mon1()) }
        s.boxes = [Box(mons: Array(repeating: mon1(), count: Box.capacity)), Box()]
        XCTAssertTrue(s.addEgg(egg()))
        XCTAssertEqual(s.boxes[0].eggs.count, 0)
        XCTAssertEqual(s.boxes[1].eggs.count, 1)
    }

    func testSanitizedNormalizesBoxedEggsToo() {
        var s = CompanionState()
        s.boxes[0].eggs = [PartySlot(id: "b", mon: nil, egg: egg(usage: Int.max, tier: .legendary))]
        let cleaned = SaveTransfer.sanitized(s)
        XCTAssertEqual(cleaned.boxes[0].eggs[0].egg?.usage, SaveTransfer.maxTokenValue)
        XCTAssertNil(cleaned.boxes[0].eggs[0].egg?.tier, "an unsatisfiable guarantee would brick the egg")
    }

    func testBoxedEggsAreNotCountedAsIndividuals() {
        var s = CompanionState()
        s.boxes[0].eggs = [PartySlot(id: "b", mon: nil, egg: egg())]
        s.party.append(PartySlot(id: "e", mon: nil, egg: egg()))
        XCTAssertEqual(s.dexCount, 0)
        XCTAssertTrue(s.registeredEntries.isEmpty)
        XCTAssertTrue(s.ownedMons.isEmpty)
        XCTAssertEqual(s.allEggSlots.count, 3, "fresh representative egg + party egg + boxed egg")
    }
}

@MainActor
final class EggSlotStoreTests: XCTestCase {
    func testSettingTheCurrentRepresentativeAgainSucceedsAndChangesNothing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("egg-slot-unit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "egg-slot-unit-\(UUID().uuidString)"))
        let store = CompanionStore(provider: StubProvider(value: EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []),
                                                                         rarity: .common, names: [:])),
                                   clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                                   fileURL: dir.appendingPathComponent("companion-state.json"),
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        let id = try XCTUnwrap(store.state.representativeID)
        XCTAssertTrue(store.setRepresentative(slotID: id))
        XCTAssertEqual(store.state.representativeID, id)
        XCTAssertEqual(store.state.party.count, 1)
    }
}
