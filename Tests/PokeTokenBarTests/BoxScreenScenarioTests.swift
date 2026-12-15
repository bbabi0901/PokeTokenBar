import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #15 (box screen in the Collection tab).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
// The screen's decisions live in pure types; only AC10 renders, and only frames are asserted.
//
// Interface these tests assume (see report):
//   Core/BoxGrid.swift
//     typealias BoxGridCell = PartyStripCell                      // slotID nil = empty cell; isRepresentative always false
//     struct BoxGridAction: Equatable { kind: Kind; disabledReason: DisabledReason?
//                                       init(kind:disabledReason: = nil)
//                                       enum Kind { moveToParty, release }
//                                       enum DisabledReason: Equatable { case partyFull; func text(in l: L) -> String } }
//     struct BoxHeader: Equatable { number: Int /* 1-based */; filled: Int; capacity: Int }
//     struct BoxGridLayout: Equatable { var cells: [CGRect]; var actionArea: CGRect? }
//     enum BoxGrid { static func cells(forBoxAt: Int, in: CompanionState) -> [BoxGridCell]            // always 30
//                    static func actions(for slotID: String, in: CompanionState) -> [BoxGridAction]   // boxed id: [moveToParty, release]; else []
//                    static func header(forBoxAt: Int, in: CompanionState) -> BoxHeader
//                    @MainActor static func displayName(for slotID: String, in: CompanionState, language: AppLanguage) -> String }
//     @MainActor @Observable final class BoxController { init(store:); boxIndex; canGoPrevious; canGoNext; goPrevious(); goNext();
//         selectedSlotID; stage: Stage(.actions/.confirmingRelease); select(_:); perform(_:); requestRelease(); confirmRelease(); cancelRelease() }
//     enum CollectionSection: CaseIterable { case dex, box, log; func title(in l: L) -> String }
//   Core/Localization.swift  L.boxName(_ number: Int) -> String
//   UI/PopoverView.swift     PopoverNavigation.collectionSection: CollectionSection (showingCollectionLog stays, derived: == .log)
//   UI/BoxGridView.swift     BoxGridView(store:controller:spriteStore:onLayout:)   // header + 6x5 grid + action area
//   UI/CompanionView.swift   CollectionView(store:navigation:spriteStore:)

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func evoNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let stubLine = EvoLine(baseID: 1, tree: evoNode(1, [evoNode(2, [evoNode(3)])]), rarity: .common,
                               names: [1: ["en": "P1"], 2: ["en": "P2"], 3: ["en": "P3"]])

// MARK: JSON builders

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int], shiny: Bool = false) -> String {
    let stage = path.count - 1
    return #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(stage),"usedAtStage":1000,"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(shiny),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func bulbasaur(_ id: String = "bulb") -> String { monJSON(id, base: 1, path: [1], planned: [1, 2, 3]) }
private func charizard(_ id: String = "zard") -> String { monJSON(id, base: 4, path: [4, 5, 6], planned: [4, 5, 6]) }
private func wartortle(_ id: String = "wart", shiny: Bool = true) -> String { monJSON(id, base: 7, path: [7, 8], planned: [7, 8, 9], shiny: shiny) }
private func rattata(_ id: String = "rat") -> String { monJSON(id, base: 19, path: [19], planned: [19, 20]) }
private func raticate(_ id: String = "raticate") -> String { monJSON(id, base: 19, path: [19, 20], planned: [19, 20]) }
private func pidgeotto(_ id: String = "pidg") -> String { monJSON(id, base: 16, path: [16, 17], planned: [16, 17, 18]) }

private func slotJSON(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private func eggJSON(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func boxJSON(mons: [String] = [], eggs: [String] = []) -> String {
    #"{"mons":[\#(mons.joined(separator: ","))],"eggs":[\#(eggs.joined(separator: ","))]}"#
}
private func v2JSON(party: [String], boxes: [String], rep: String = "bulb", language: AppLanguage = .en) -> String {
    #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)","dex":[]}"#
}
private func leadOnly() -> [String] { [slotJSON("bulb", bulbasaur())] }
private func sixInParty() -> [String] {
    [slotJSON("bulb", bulbasaur())] + (1..<CompanionState.maxPartySize).map { slotJSON("p\($0)", rattata("p\($0)")) }
}
private func fullBoxJSON() -> String { boxJSON(mons: (0..<Box.capacity).map { rattata("fill\($0)") }) }

@MainActor
private func boxedIDs(_ s: CompanionStore, _ index: Int = 0) -> [String] {
    s.state.boxes[index].mons.compactMap { $0.profile?.instanceID } + s.state.boxes[index].eggs.map(\.id)
}
@MainActor
private func partyIDs(_ s: CompanionStore) -> [String] { s.state.party.map(\.id) }

private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private let boxKinds: [BoxGridAction.Kind] = [.moveToParty, .release]

@MainActor
final class BoxScreenScenarioTests: XCTestCase {
    private func openStore(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-screen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "box-screen-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: stubLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func mixedBoxStore() throws -> CompanionStore {
        try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard(), wartortle()], eggs: [eggJSON("egg1")])]))
    }

    // MARK: AC1

    func test_GivenBoxWithCharizardShinyWartortleAndOneEgg_WhenBuildingTheGrid_ThenThirtyCellsMonsInOrderThenEggThenTwentySevenEmpties() throws {
        let s = try mixedBoxStore()
        let cells = BoxGrid.cells(forBoxAt: 0, in: s.state)
        XCTAssertEqual(cells.count, 30)
        XCTAssertEqual(cells.prefix(3).map(\.slotID), ["zard", "wart", "egg1"])
        XCTAssertEqual(cells[0].kind, .mon(speciesID: 6, isShiny: false, form: nil))
        XCTAssertEqual(cells[1].kind, .mon(speciesID: 8, isShiny: true, form: nil), "the current species of the 2nd stage, shiny kept")
        XCTAssertEqual(cells[2].kind, .egg)
        XCTAssertEqual(cells[3...].map(\.kind), Array(repeating: .empty, count: 27))
        XCTAssertEqual(cells[3...].map(\.slotID), Array(repeating: nil, count: 27))
        XCTAssertFalse(cells.contains { $0.isRepresentative })
    }

    func test_GivenBoxWithOneRaticateAndTwoEggs_WhenBuildingTheGrid_ThenTheIndividualComesBeforeTheEggsInTheirOrder() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [raticate("rt")], eggs: [eggJSON("eA"), eggJSON("eB")])]))
        let cells = BoxGrid.cells(forBoxAt: 0, in: s.state)
        XCTAssertEqual(cells.prefix(4).map(\.slotID), ["rt", "eA", "eB", nil])
        XCTAssertEqual(cells[0].kind, .mon(speciesID: 20, isShiny: false, form: nil))
        XCTAssertEqual(cells[1...2].map(\.kind), [.egg, .egg])
    }

    func test_GivenCompletelyFullBoxOfMonsAndEggs_WhenBuildingTheGrid_ThenThirtyCellsAndNoEmptyCell() throws {
        let mons = (0..<28).map { rattata("m\($0)") }
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: mons, eggs: [eggJSON("eA"), eggJSON("eB")])]))
        let cells = BoxGrid.cells(forBoxAt: 0, in: s.state)
        XCTAssertEqual(cells.count, 30)
        XCTAssertFalse(cells.contains { $0.kind == .empty })
        XCTAssertEqual(cells.suffix(2).map(\.slotID), ["eA", "eB"])
    }

    func test_GivenTwoBoxes_WhenBuildingTheGridOfEachIndex_ThenEachShowsOnlyItsOwnCells() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard()]), boxJSON(mons: [wartortle("w2"), pidgeotto("pg")])]))
        XCTAssertEqual(BoxGrid.cells(forBoxAt: 0, in: s.state).compactMap(\.slotID), ["zard"])
        XCTAssertEqual(BoxGrid.cells(forBoxAt: 1, in: s.state).compactMap(\.slotID), ["w2", "pg"])
        XCTAssertEqual(BoxGrid.cells(forBoxAt: 1, in: s.state)[1].kind, .mon(speciesID: 17, isShiny: false, form: nil))
    }

    // MARK: AC2

    func test_GivenMixedBox_WhenReadingActionsPerCell_ThenIndividualAndEggGetMoveToPartyThenReleaseBothEnabledAndOtherIDsGetNone() throws {
        let s = try mixedBoxStore()
        let both = boxKinds.map { BoxGridAction(kind: $0, disabledReason: nil) }
        XCTAssertEqual(BoxGrid.actions(for: "wart", in: s.state), both)
        XCTAssertEqual(BoxGrid.actions(for: "egg1", in: s.state), both)
        XCTAssertEqual(BoxGrid.actions(for: "bulb", in: s.state), [], "a party slot is not a box cell")
        XCTAssertEqual(BoxGrid.actions(for: "no-such-slot", in: s.state), [])
    }

    func test_GivenMixedBox_WhenSelectingMonEggEmptyCellAndRepeating_ThenEmptyIsIgnoredAndSecondTapOnTheSameCellDeselects() throws {
        let s = try mixedBoxStore()
        let c = BoxController(store: s)
        XCTAssertNil(c.selectedSlotID)
        c.select("wart")
        XCTAssertEqual(c.selectedSlotID, "wart")
        XCTAssertEqual(c.stage, .actions)
        c.select("egg1")
        XCTAssertEqual(c.selectedSlotID, "egg1")
        let emptyCell = try XCTUnwrap(BoxGrid.cells(forBoxAt: 0, in: s.state).last)
        c.select(emptyCell.slotID)   // nil = an empty cell
        XCTAssertEqual(c.selectedSlotID, "egg1", "tapping an empty cell must not change the selection")
        c.select("no-such-slot")
        XCTAssertEqual(c.selectedSlotID, "egg1")
        c.select("wart")
        c.select("wart")
        XCTAssertNil(c.selectedSlotID)
    }

    func test_GivenNothingSelected_WhenTappingAnEmptyCell_ThenNothingIsSelected() throws {
        let s = try mixedBoxStore()
        let c = BoxController(store: s)
        c.select(nil)
        XCTAssertNil(c.selectedSlotID)
        c.select("bulb")   // a party slot, not in this box
        XCTAssertNil(c.selectedSlotID)
    }

    // MARK: AC3

    func test_GivenPartyLeadAndBoxCharizardWartortle_WhenSelectingWartortleAndMovingItToParty_ThenPartyGainsItAtTheEndTheBoxLosesItAndSelectionIsCleared() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard(), wartortle()])]))
        let c = BoxController(store: s)
        c.select("wart")
        c.perform(.moveToParty)
        XCTAssertEqual(partyIDs(s), ["bulb", "wart"])
        XCTAssertEqual(boxedIDs(s), ["zard"])
        XCTAssertEqual(s.state.representativeID, "bulb")
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenBoxWithAnEgg_WhenMovingTheEggToParty_ThenItIsAnEggSlotAtTheEndOfTheParty() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard()], eggs: [eggJSON("egg1")])]))
        let c = BoxController(store: s)
        c.select("egg1")
        c.perform(.moveToParty)
        XCTAssertEqual(partyIDs(s), ["bulb", "egg1"])
        XCTAssertNotNil(s.state.party[1].egg)
        XCTAssertEqual(boxedIDs(s), ["zard"])
        XCTAssertNil(c.selectedSlotID)
    }

    func test_GivenPartyOfSixAndBoxCharizard_WhenSelectingIt_ThenMoveToPartyIsDisabledForPartyFullAndReleaseStaysEnabled() throws {
        let s = try openStore(v2JSON(party: sixInParty(), boxes: [boxJSON(mons: [charizard()])]))
        XCTAssertEqual(BoxGrid.actions(for: "zard", in: s.state), [
            BoxGridAction(kind: .moveToParty, disabledReason: .partyFull),
            BoxGridAction(kind: .release, disabledReason: nil),
        ])
        // performing the disabled action changes nothing
        let c = BoxController(store: s)
        c.select("zard")
        c.perform(.moveToParty)
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(boxedIDs(s), ["zard"])
        XCTAssertEqual(c.selectedSlotID, "zard")
        // ...while release is still available
        c.perform(.release)
        XCTAssertEqual(c.stage, .confirmingRelease)
    }

    func test_GivenPartyOfFiveAndBoxCharizard_WhenReadingActions_ThenMoveToPartyIsStillEnabled() throws {
        let five = Array(sixInParty().prefix(5))
        let s = try openStore(v2JSON(party: five, boxes: [boxJSON(mons: [charizard()])]))
        XCTAssertNil(BoxGrid.actions(for: "zard", in: s.state).first { $0.kind == .moveToParty }?.disabledReason)
    }

    func test_GivenAnyLanguage_WhenReadingThePartyFullReason_ThenItIsTextDistinctFromTheBoxesFullReasonAndSaysSo() {
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let text = BoxGridAction.DisabledReason.partyFull.text(in: l)
            XCTAssertFalse(text.isEmpty, "\(lang)")
            XCTAssertNotEqual(text, PartyStripAction.DisabledReason.boxesFull.text(in: l), "\(lang)")
        }
        XCTAssertTrue(BoxGridAction.DisabledReason.partyFull.text(in: L(.en)).lowercased().contains("party"))
        XCTAssertTrue(BoxGridAction.DisabledReason.partyFull.text(in: L(.en)).lowercased().contains("full"))
        XCTAssertTrue(BoxGridAction.DisabledReason.partyFull.text(in: L(.ko)).contains("파티"))
        XCTAssertTrue(BoxGridAction.DisabledReason.partyFull.text(in: L(.ko)).contains("가득"))
    }

    // MARK: AC4

    func test_GivenBoxCharizardRattataAndEgg_WhenReleasingRattataThroughCancelThenConfirm_ThenCancelChangesNothingAndConfirmRemovesItButKeepsTheDexEntry() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard(), rattata()], eggs: [eggJSON("egg1")])]))
        let c = BoxController(store: s)
        c.select("rat")
        c.perform(.release)
        XCTAssertEqual(c.stage, .confirmingRelease)
        XCTAssertEqual(c.selectedSlotID, "rat")
        XCTAssertEqual(boxedIDs(s), ["zard", "rat", "egg1"], "asking for confirmation changes nothing")
        c.cancelRelease()
        XCTAssertEqual(c.stage, .actions)
        XCTAssertEqual(c.selectedSlotID, "rat")
        XCTAssertEqual(boxedIDs(s), ["zard", "rat", "egg1"])
        XCTAssertTrue(s.state.dex.isEmpty, "cancelling registers nothing")
        c.perform(.release)
        c.confirmRelease()
        XCTAssertEqual(boxedIDs(s), ["zard", "egg1"])
        XCTAssertFalse(s.state.ownedMons.contains { $0.pathIDs.contains(19) }, "Rattata is no longer in the party or box")
        XCTAssertTrue(s.state.ownsSpecies(19), "a released individual stays registered in the Pokédex")
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenBoxWithAnEgg_WhenReleasingTheEgg_ThenItLeavesNothingBehind() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard(), rattata()], eggs: [eggJSON("egg1")])]))
        let c = BoxController(store: s)
        c.select("egg1")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        XCTAssertEqual(boxedIDs(s), ["zard", "rat", "egg1"])
        c.confirmRelease()
        XCTAssertEqual(boxedIDs(s), ["zard", "rat"])
        XCTAssertTrue(s.state.dex.isEmpty, "an egg adds no Pokédex registration")
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenConfirmingReleaseOfRattata_WhenSelectingAnotherCell_ThenTheConfirmationDoesNotCarryOverAndNothingIsReleased() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [charizard(), rattata()])]))
        let c = BoxController(store: s)
        c.select("rat")
        c.requestRelease()
        c.select("zard")
        XCTAssertEqual(c.selectedSlotID, "zard")
        XCTAssertEqual(c.stage, .actions)
        c.confirmRelease()   // no confirmation is pending
        XCTAssertEqual(boxedIDs(s), ["zard", "rat"])
    }

    func test_GivenNothingSelected_WhenRequestingOrConfirmingRelease_ThenNothingChanges() throws {
        let s = try mixedBoxStore()
        let c = BoxController(store: s)
        c.requestRelease()
        XCTAssertEqual(c.stage, .actions)
        c.confirmRelease()
        XCTAssertEqual(boxedIDs(s), ["zard", "wart", "egg1"])
    }

    // MARK: AC5 (failure path)

    func test_GivenRattataSelectedButMovedToPartyElsewhere_WhenRequestingRelease_ThenTheRattataStaysInThePartyAndSelectionIsCleared() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [rattata()])]))
        let c = BoxController(store: s)
        c.select("rat")
        XCTAssertTrue(s.moveToParty(slotID: "rat"))
        c.perform(.release)   // store.release would also delete a party slot: the controller must notice it left the box
        XCTAssertEqual(c.stage, .actions)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(partyIDs(s), ["bulb", "rat"])
        XCTAssertFalse(s.state.dex.contains { $0.id == "rat" })
    }

    func test_GivenConfirmingReleaseAndTheSlotMovesToPartyBeforeConfirming_WhenConfirming_ThenThePartyIndividualSurvivesAndSelectionIsCleared() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [rattata()])]))
        let c = BoxController(store: s)
        c.select("rat")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        XCTAssertTrue(s.moveToParty(slotID: "rat"))
        c.confirmRelease()
        XCTAssertEqual(partyIDs(s), ["bulb", "rat"])
        XCTAssertTrue(s.state.dex.isEmpty)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenRattataSelectedButReleasedElsewhere_WhenMovingItToParty_ThenThePartyIsUnchangedAndSelectionIsCleared() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(mons: [rattata(), charizard()])]))
        let c = BoxController(store: s)
        c.select("rat")
        XCTAssertTrue(s.release(slotID: "rat"))
        c.perform(.moveToParty)
        XCTAssertEqual(partyIDs(s), ["bulb"])
        XCTAssertEqual(boxedIDs(s), ["zard"])
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenEggSelectedButMovedToPartyElsewhere_WhenRequestingRelease_ThenTheEggStaysInThePartyAndSelectionIsCleared() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON(eggs: [eggJSON("egg1")])]))
        let c = BoxController(store: s)
        c.select("egg1")
        XCTAssertTrue(s.moveToParty(slotID: "egg1"))
        c.requestRelease()
        XCTAssertEqual(partyIDs(s), ["bulb", "egg1"])
        XCTAssertNil(c.selectedSlotID)
    }

    // MARK: AC6

    private func twoBoxStore() throws -> CompanionStore {
        try openStore(v2JSON(party: leadOnly(),
                             boxes: [fullBoxJSON(), boxJSON(mons: [charizard("b0"), wartortle("b1"), pidgeotto("b2")])]))
    }

    func test_GivenTwoBoxesFirstFullSecondWithThree_WhenOpeningThenPagingNextAndPrevious_ThenEdgesBlockAndSelectionAndGridFollowTheBox() throws {
        let s = try twoBoxStore()
        let c = BoxController(store: s)
        XCTAssertEqual(c.boxIndex, 0)
        XCTAssertFalse(c.canGoPrevious)
        XCTAssertTrue(c.canGoNext)
        c.goPrevious()
        XCTAssertEqual(c.boxIndex, 0, "no previous from the first box")

        c.select("fill3")
        c.perform(.release)
        XCTAssertEqual(c.stage, .confirmingRelease)
        c.goNext()
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertNil(c.selectedSlotID, "paging drops the selection")
        XCTAssertEqual(c.stage, .actions, "paging drops a pending confirmation")
        let second = BoxGrid.cells(forBoxAt: c.boxIndex, in: s.state)
        XCTAssertEqual(second.compactMap(\.slotID), ["b0", "b1", "b2"])
        XCTAssertEqual(second.filter { $0.kind == .empty }.count, 27)
        XCTAssertEqual(BoxGrid.header(forBoxAt: c.boxIndex, in: s.state).filled, 3)
        XCTAssertFalse(c.canGoNext)
        XCTAssertTrue(c.canGoPrevious)
        c.goNext()
        XCTAssertEqual(c.boxIndex, 1, "no next from the last box")

        c.select("b1")
        c.goPrevious()
        XCTAssertEqual(c.boxIndex, 0)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(BoxGrid.header(forBoxAt: c.boxIndex, in: s.state).filled, 30)
        XCTAssertEqual(boxedIDs(s, 0).count, 30, "paging released nothing")
    }

    func test_GivenOnlyOneBox_WhenAskingToPage_ThenNeitherDirectionIsPossibleAndTheIndexStays() throws {
        let s = try mixedBoxStore()
        let c = BoxController(store: s)
        XCTAssertFalse(c.canGoPrevious)
        XCTAssertFalse(c.canGoNext)
        c.select("wart")
        c.goNext()
        c.goPrevious()
        XCTAssertEqual(c.boxIndex, 0)
        XCTAssertEqual(c.selectedSlotID, "wart", "a blocked page turn leaves the selection alone")
    }

    // MARK: AC7

    func test_GivenBoxWithTwelveMonsAndTwoEggsAndAnotherWithThreeMons_WhenBuildingEachHeader_ThenFilledIsMonsPlusEggsOutOfThirty() throws {
        let twelve = (0..<12).map { rattata("m\($0)") }
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [
            boxJSON(mons: twelve, eggs: [eggJSON("eA"), eggJSON("eB")]),
            boxJSON(mons: [charizard("c0"), wartortle("c1"), pidgeotto("c2")]),
            boxJSON(eggs: [eggJSON("eC")]),
        ]))
        XCTAssertEqual(BoxGrid.header(forBoxAt: 0, in: s.state), BoxHeader(number: 1, filled: 14, capacity: 30))
        XCTAssertEqual(BoxGrid.header(forBoxAt: 1, in: s.state), BoxHeader(number: 2, filled: 3, capacity: 30))
        XCTAssertEqual(BoxGrid.header(forBoxAt: 2, in: s.state), BoxHeader(number: 3, filled: 1, capacity: 30))
    }

    func test_GivenEmptyBox_WhenBuildingTheHeader_ThenZeroOutOfThirty() throws {
        let s = try openStore(v2JSON(party: leadOnly(), boxes: [boxJSON()]))
        XCTAssertEqual(BoxGrid.header(forBoxAt: 0, in: s.state), BoxHeader(number: 1, filled: 0, capacity: 30))
    }

    func test_GivenAnyLanguage_WhenNamingTheBox_ThenTheNumberIsInTheNameAndKoreanReadsBox1() {
        XCTAssertEqual(L(.ko).boxName(1), "박스 1")
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertTrue(l.boxName(1).contains("1"), "\(lang)")
            XCTAssertTrue(l.boxName(2).contains("2"), "\(lang)")
            XCTAssertNotEqual(l.boxName(1), l.boxName(2), "\(lang)")
        }
    }

    // MARK: AC8

    func test_GivenTheCollectionTab_WhenReadingTheSections_ThenDexBoxLogInThatOrderWithDistinctTitlesInEveryLanguage() {
        XCTAssertEqual(CollectionSection.allCases, [.dex, .box, .log])
        for lang in AppLanguage.allCases {
            let titles = CollectionSection.allCases.map { $0.title(in: L(lang)) }
            XCTAssertFalse(titles.contains(""), "\(lang)")
            XCTAssertEqual(Set(titles).count, 3, "\(lang): \(titles)")
        }
    }

    func test_GivenBoxSectionIsShowing_WhenOpeningADexEntryOrTheRepresentativeDex_ThenTheDexSectionIsOpen() {
        let nav = PopoverNavigation()
        nav.collectionSection = .box
        nav.showSettings = true
        nav.openDexEntry(collectionID: "25")
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.dexDetailCollectionID, "25", "set after the section change that clears it")
        XCTAssertFalse(nav.showSettings)

        nav.collectionSection = .box
        nav.openRepresentativeDex()
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertEqual(nav.tab, .collection)
    }

    func test_GivenTheOldBooleanSegmentApi_WhenSwitchingSections_ThenItStillMeansCatchLogOrNot() {
        let nav = PopoverNavigation()
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertFalse(nav.showingCollectionLog)
        nav.showingCollectionLog = true
        XCTAssertEqual(nav.collectionSection, .log)
        nav.showingCollectionLog = false
        XCTAssertEqual(nav.collectionSection, .dex)
        nav.collectionSection = .box
        XCTAssertFalse(nav.showingCollectionLog, "the box section is not the catch log")
        nav.collectionSection = .log
        XCTAssertTrue(nav.showingCollectionLog)
    }

    func test_GivenADexDetailPageIsOpen_WhenSwitchingToTheBoxSection_ThenTheDetailPageIsDroppedButSameSectionKeepsIt() {
        let nav = PopoverNavigation()
        nav.tab = .collection
        nav.dexDetailCollectionID = "25"
        nav.collectionSection = .dex
        XCTAssertEqual(nav.dexDetailCollectionID, "25", "re-selecting the same section keeps the page")
        nav.collectionSection = .box
        XCTAssertNil(nav.dexDetailCollectionID)
    }

    // MARK: AC9

    private func stateWithBoxedMon(_ monJSONText: String, names: [Int: [String: String]]?) throws -> CompanionState {
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(v2JSON(party: leadOnly(), boxes: [boxJSON()]).utf8))
        var mon = try JSONDecoder().decode(MonState.self, from: Data(monJSONText.utf8))
        mon.names = names
        state.boxes[0].mons = [mon]
        return state
    }

    func test_GivenBoxedRaticateWithSavedNames_WhenAskingItsDisplayName_ThenItIsTheCurrentSpeciesNameInTheCurrentLanguageNotTheBaseSpecies() throws {
        let names: [Int: [String: String]] = [19: ["en": "Rattata", "ko": "꼬렛"], 20: ["en": "Raticate", "ko": "레트라"]]
        let state = try stateWithBoxedMon(raticate("rt"), names: names)
        XCTAssertEqual(BoxGrid.displayName(for: "rt", in: state, language: .en), "Raticate")
        XCTAssertEqual(BoxGrid.displayName(for: "rt", in: state, language: .ko), "레트라")
    }

    func test_GivenBoxedPidgeottoWithItsOwnNames_WhenAskingItsDisplayName_ThenItFollowsThisMonsNamesNotTheRaticatesOnes() throws {
        let names: [Int: [String: String]] = [16: ["en": "Pidgey", "ko": "구구"], 17: ["en": "Pidgeotto", "ko": "피죤"]]
        let state = try stateWithBoxedMon(pidgeotto("pg"), names: names)
        XCTAssertEqual(BoxGrid.displayName(for: "pg", in: state, language: .en), "Pidgeotto")
        XCTAssertEqual(BoxGrid.displayName(for: "pg", in: state, language: .ko), "피죤")
    }

    func test_GivenBoxedRaticateWithoutSavedNames_WhenAskingItsDisplayName_ThenItIsTheCurrentSpeciesNumber() throws {
        let state = try stateWithBoxedMon(raticate("rt"), names: nil)
        XCTAssertEqual(BoxGrid.displayName(for: "rt", in: state, language: .en), "#20")
        XCTAssertEqual(BoxGrid.displayName(for: "rt", in: state, language: .ko), "#20")
    }

    func test_GivenSavedNamesThatMissTheCurrentSpecies_WhenAskingTheDisplayName_ThenItFallsBackToTheNumberNotTheBaseName() throws {
        let state = try stateWithBoxedMon(raticate("rt"), names: [19: ["en": "Rattata", "ko": "꼬렛"]])
        XCTAssertEqual(BoxGrid.displayName(for: "rt", in: state, language: .en), "#20")
    }

    func test_GivenBoxedEggOrUnknownID_WhenAskingTheDisplayName_ThenItIsEmpty() throws {
        let s = try mixedBoxStore()
        XCTAssertEqual(BoxGrid.displayName(for: "egg1", in: s.state, language: .en), "")
        XCTAssertEqual(BoxGrid.displayName(for: "nope", in: s.state, language: .en), "")
    }
}

// MARK: - AC10 layout (frames only; no OCR, no AppKit class search)

@MainActor
final class BoxScreenRenderScenarioTests: XCTestCase {
    private final class LayoutBox { var layout: BoxGridLayout? }

    /// `monCount` individuals (rotating species, every third shiny) then `eggCount` eggs in the first box,
    /// optionally a second box.
    private func makeStore(monCount: Int, eggCount: Int, secondBoxMons: Int = 0, language: AppLanguage) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let makers: [(String, Bool) -> String] = [
            { id, _ in rattata(id) }, { id, shiny in wartortle(id, shiny: shiny) },
            { id, _ in charizard(id) }, { id, _ in raticate(id) }, { id, _ in pidgeotto(id) },
        ]
        func mons(_ prefix: String, _ n: Int) -> [String] { (0..<n).map { makers[$0 % makers.count]("\(prefix)\($0)", $0 % 3 == 0) } }
        var boxes = [boxJSON(mons: mons("m", monCount), eggs: (0..<eggCount).map { eggJSON("e\($0)") })]
        if secondBoxMons > 0 { boxes.append(boxJSON(mons: mons("n", secondBoxMons))) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(v2JSON(party: leadOnly(), boxes: boxes, language: language).utf8).write(to: file)
        let suite = "box-render-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: stubLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func spriteStore() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-sprites-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        // The mounted views fill the shared NSCache (countLimit 64); NSCache then evicts other tests' entries.
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        return SpriteStore(directory: dir)
    }

    private func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat = 700) -> (NSHostingView<AnyView>, NSWindow) {
        let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        return (host, window)
    }

    private func assertSixByFive(_ layout: BoxGridLayout, width: CGFloat, _ tag: String) {
        XCTAssertEqual(layout.cells.count, 30, tag)
        guard layout.cells.count == 30 else { return }
        for (i, c) in layout.cells.enumerated() {
            XCTAssertEqual(c.width, 48, accuracy: 0.5, "\(tag) cell \(i) width")
            XCTAssertGreaterThanOrEqual(c.minX, -0.5, "\(tag) cell \(i)")
            XCTAssertLessThanOrEqual(c.maxX, width + 0.5, "\(tag) cell \(i) overflows")
            // row-major: column = i % 6, row = i / 6
            XCTAssertEqual(c.minX, layout.cells[i % 6].minX, accuracy: 0.5, "\(tag) cell \(i) column")
            XCTAssertEqual(c.minY, layout.cells[(i / 6) * 6].minY, accuracy: 0.5, "\(tag) cell \(i) row")
        }
        XCTAssertEqual(Set(layout.cells.map { Int($0.minX.rounded()) }).count, 6, "\(tag): six columns")
        XCTAssertEqual(Set(layout.cells.map { Int($0.minY.rounded()) }).count, 5, "\(tag): five rows")
        XCTAssertLessThanOrEqual((layout.cells.map(\.maxX).max() ?? 0) - (layout.cells.map(\.minX).min() ?? 0), width + 0.5, tag)
    }

    func test_GivenEmptyOrFullBoxInEveryLanguage_WhenMountingTheGridAt320_ThenSixByFiveCellsFitTheWidthAndDoNotMoveWhenACellIsSelected() async throws {
        let width = PopoverMetrics.scrollContentWidth
        XCTAssertLessThanOrEqual(width, 320)
        for lang in AppLanguage.allCases {
            for filled in [false, true] {
                let tag = "\(lang)/\(filled ? "full" : "empty")"
                let store = try makeStore(monCount: filled ? 25 : 0, eggCount: filled ? 5 : 0, language: lang)
                let controller = BoxController(store: store)
                let frames = LayoutBox()
                let (host, window) = mount(BoxGridView(store: store, controller: controller, spriteStore: try spriteStore(),
                                                       onLayout: { frames.layout = $0 }), width: width)
                defer { window.close() }
                let appeared = await waitUntil { frames.layout?.cells.count == 30 }
                XCTAssertTrue(appeared, tag)
                host.layoutSubtreeIfNeeded()
                let before = try XCTUnwrap(frames.layout, tag)
                XCTAssertNil(before.actionArea, "\(tag): nothing selected yet")
                assertSixByFive(before, width: width, tag)
                guard filled else { continue }   // an empty box has nothing to select

                for pick in ["m1", "e4"] {       // an individual, then the egg in the very last cell
                    controller.select(pick)
                    let shown = await waitUntil { frames.layout?.actionArea != nil }
                    XCTAssertTrue(shown, "\(tag) \(pick)")
                    host.layoutSubtreeIfNeeded()
                    let after = try XCTUnwrap(frames.layout, tag)
                    assertSixByFive(after, width: width, "\(tag) \(pick)")
                    for i in 0..<30 {
                        XCTAssertEqual(before.cells[i].minX, after.cells[i].minX, accuracy: 0.5, "\(tag) \(pick) cell \(i) x moved")
                        XCTAssertEqual(before.cells[i].minY, after.cells[i].minY, accuracy: 0.5, "\(tag) \(pick) cell \(i) y moved")
                        XCTAssertEqual(before.cells[i].width, after.cells[i].width, accuracy: 0.5, "\(tag) \(pick) cell \(i) width changed")
                    }
                    let area = try XCTUnwrap(after.actionArea, tag)
                    XCTAssertGreaterThanOrEqual(area.minX, -0.5, tag)
                    XCTAssertLessThanOrEqual(area.maxX, width + 0.5, "\(tag) \(pick): action area overflows")
                    XCTAssertGreaterThanOrEqual(area.minY, (after.cells.map(\.maxY).max() ?? 0) - 0.5, "\(tag) \(pick): action area sits under the grid")
                }

                // the release confirmation replaces the actions in the same place and width
                controller.requestRelease()
                let confirming = await waitUntil { controller.stage == .confirmingRelease }
                XCTAssertTrue(confirming, tag)
                try await Task.sleep(for: .milliseconds(100))
                host.layoutSubtreeIfNeeded()
                let confirmLayout = try XCTUnwrap(frames.layout, tag)
                let confirm = try XCTUnwrap(confirmLayout.actionArea, tag)
                XCTAssertLessThanOrEqual(confirm.maxX, width + 0.5, "\(tag): release confirmation overflows")
                XCTAssertGreaterThanOrEqual(confirm.minY, (confirmLayout.cells.map(\.maxY).max() ?? 0) - 0.5, tag)
                for i in 0..<30 {
                    XCTAssertEqual(confirmLayout.cells[i].minX, before.cells[i].minX, accuracy: 0.5, "\(tag) cell \(i)")
                    XCTAssertEqual(confirmLayout.cells[i].minY, before.cells[i].minY, accuracy: 0.5, "\(tag) cell \(i)")
                }
            }
        }
    }

    // PR images (illustrations of sample data, not assertions). Set PTB_BOX_RENDER_DIR to write PNGs.
    func test_GivenRenderDirIsSet_WhenRenderingTheBoxScreenStates_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_BOX_RENDER_DIR"] else {
            throw XCTSkip("set PTB_BOX_RENDER_DIR to write the PR images")
        }
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let width = PopoverMetrics.contentWidth
        let sprites = try spriteStore()

        func write<V: View>(_ view: V, _ fileName: String) async throws {
            let (host, window) = mount(view, width: width, height: 1200)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(200))
            host.layoutSubtreeIfNeeded()
            host.frame.size = NSSize(width: width, height: max(60, host.fittingSize.height))
            window.setContentSize(host.frame.size)
            try await Task.sleep(for: .milliseconds(100))
            host.layoutSubtreeIfNeeded()
            let bounds = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = bounds.size
            host.cacheDisplay(in: bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent(fileName))
            XCTAssertGreaterThan(png.count, 1000, fileName)
        }

        let emptyStore = try makeStore(monCount: 0, eggCount: 0, language: .en)
        try await write(BoxGridView(store: emptyStore, controller: BoxController(store: emptyStore), spriteStore: sprites), "box-empty.png")

        let mixedStore = try makeStore(monCount: 12, eggCount: 2, language: .en)
        try await write(BoxGridView(store: mixedStore, controller: BoxController(store: mixedStore), spriteStore: sprites), "box-mixed.png")

        let selectedStore = try makeStore(monCount: 12, eggCount: 2, language: .en)
        let selected = BoxController(store: selectedStore)
        selected.select("m4")
        try await write(BoxGridView(store: selectedStore, controller: selected, spriteStore: sprites), "box-selected.png")

        let confirmStore = try makeStore(monCount: 12, eggCount: 2, language: .en)
        let confirm = BoxController(store: confirmStore)
        confirm.select("m4")
        confirm.requestRelease()
        try await write(BoxGridView(store: confirmStore, controller: confirm, spriteStore: sprites), "box-release-confirm.png")

        let twoStore = try makeStore(monCount: 30, eggCount: 0, secondBoxMons: 3, language: .en)
        try await write(BoxGridView(store: twoStore, controller: BoxController(store: twoStore), spriteStore: sprites), "box-two-boxes-header.png")

        let sectionsStore = try makeStore(monCount: 12, eggCount: 2, language: .en)
        let nav = PopoverNavigation()
        nav.tab = .collection
        nav.collectionSection = .box
        try await write(CollectionView(store: sectionsStore, navigation: nav, spriteStore: sprites), "collection-sections.png")
    }
}
