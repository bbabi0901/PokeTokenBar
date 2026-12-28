import XCTest
@testable import PokeTokenBar

// Scenario tests for issues #129 (multi-select release in the Box tab, D60) and #134 (picks span boxes).
// Saves are raw JSON literals in temp dirs, never the real save; no network.
//
// Interface these tests assume (see report):
//   Core/BoxGrid.swift
//     BoxController: private(set) isSelecting: Bool; private(set) picked: Set<String>; Stage gains .confirmingBulkRelease
//                    toggleSelecting(); togglePick(_ slotID: String?); var releasablePicked: [String]; var canReleasePicked: Bool; var pickBadge: Int?
//                    requestBulkRelease(); confirmBulkRelease(); cancelBulkRelease()
//     BoxGrid.cells(forBoxAt:in:picked: Set<String> = [])  // sets BoxGridCell.isPicked
//     PartyStripCell.isPicked: Bool (default false)
//   Core/CompanionStore.swift  release(slotIDs: [String]) -> Int   (@discardableResult)
//   Core/Localization.swift    L.boxSelect, L.boxSelectDone, L.boxPickedCount(_ n: Int), L.boxBulkReleaseConfirm(_ n: Int)

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let stubLine = EvoLine(baseID: 19, tree: EvoNode(speciesID: 19, children: []), rarity: .common,
                               names: [19: ["en": "Rattata"]])

private func monJSON(_ id: String, base: Int) -> String {
    #"{"baseID":\#(base),"pathIDs":[\#(base)],"plannedPathIDs":[\#(base)],"stageIndex":0,"usedAtStage":1000,"rarity":"common","totalForms":1,"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func slotJSON(_ id: String, base: Int = 1) -> String { #"{"id":"\#(id)","mon":\#(monJSON(id, base: base))}"# }
private func eggJSON(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func boxJSON(mons: [String] = [], eggs: [String] = []) -> String {
    #"{"mons":[\#(mons.map { monJSON($0, base: 19) }.joined(separator: ","))],"eggs":[\#(eggs.map(eggJSON).joined(separator: ","))]}"#
}
private func saveJSON(party: [String]? = nil, boxes: [String], released: Int = 0, language: AppLanguage = .en) -> String {
    let p = (party ?? [slotJSON("bulb")]).joined(separator: ",")
    return #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"releasedMonCount":\#(released),"party":[\#(p)],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"bulb","dex":[]}"#
}
private func ids(_ prefix: String, _ range: Range<Int>) -> [String] { range.map { "\(prefix)\($0)" } }

@MainActor
private func eggTotal(_ s: CompanionStore) -> Int {
    s.state.party.filter { $0.mon == nil }.count + s.state.boxes.reduce(0) { $0 + $1.eggs.count }
}
@MainActor
private func boxedIDs(_ s: CompanionStore, _ i: Int = 0) -> [String] {
    s.state.boxes[i].mons.compactMap { $0.profile?.instanceID } + s.state.boxes[i].eggs.map(\.id)
}

@MainActor
final class BoxMultiReleaseScenarioTests: XCTestCase {
    private var saveFile: URL?

    private func openStore(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-multi-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        saveFile = file
        let suite = "box-multi-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: stubLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    /// Box 1 with 20 Pokemon m0...m19 (cell i holds m<i>).
    private func twentyMons(released: Int = 0) throws -> (CompanionStore, BoxController) {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ids("m", 0..<20))], released: released))
        return (s, BoxController(store: s))
    }

    // MARK: AC1 mode

    func test_GivenBoxOpen_When_ToggleSelectingTwice_Then_ModeIsOnThenOff() throws {
        let (_, c) = try twentyMons()
        XCTAssertFalse(c.isSelecting)
        c.toggleSelecting()
        XCTAssertTrue(c.isSelecting)
        c.toggleSelecting()
        XCTAssertFalse(c.isSelecting)
    }

    func test_GivenSingleSelectionWithReleaseConfirmationOpen_When_EnteringTheMode_Then_SelectionAndStageAreDropped() throws {
        let (_, c) = try twentyMons()
        c.select("m4")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        c.toggleSelecting()
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
        XCTAssertTrue(c.picked.isEmpty)
    }

    func test_GivenPicksAndBulkConfirmationOpen_When_LeavingTheMode_Then_PicksAreDroppedAndStageIsActions() throws {
        let (_, c) = try twentyMons()
        c.toggleSelecting()
        c.togglePick("m1"); c.togglePick("m2")
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .confirmingBulkRelease)
        c.toggleSelecting()
        XCTAssertFalse(c.isSelecting)
        XCTAssertTrue(c.picked.isEmpty)
        XCTAssertEqual(c.stage, .actions)
        c.toggleSelecting()
        XCTAssertTrue(c.picked.isEmpty, "Given: re-entering must not resurrect old picks")
    }

    func test_GivenSelectingMode_When_SelectIsCalled_Then_ItDoesNothing() throws {
        let (_, c) = try twentyMons()
        c.toggleSelecting()
        c.select("m3")
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    // MARK: AC2 picking

    func test_GivenBox1With20Mons_When_EnteringModeAndTappingCells3_7_12ThenTapping7Again_Then_3PickedThen2() throws {
        let (s, c) = try twentyMons()
        let cells = BoxGrid.cells(forBoxAt: 0, in: s.state)
        c.toggleSelecting()
        for i in [3, 7, 12] { c.togglePick(cells[i].slotID) }
        XCTAssertEqual(c.picked, ["m3", "m7", "m12"])
        c.togglePick(cells[7].slotID)
        XCTAssertEqual(c.picked, ["m3", "m12"])
        let marked = BoxGrid.cells(forBoxAt: 0, in: s.state, picked: c.picked)
        XCTAssertEqual(marked.enumerated().filter { $0.element.isPicked }.map(\.offset), [3, 12])
        XCTAssertFalse(BoxGrid.cells(forBoxAt: 0, in: s.state).contains { $0.isPicked }, "no picks given -> nothing marked")
    }

    func test_GivenBoxWithMonsAndEggs_When_OneEggAndOneMonPicked_Then_ExactlyThoseTwoCellsAreMarked() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["m0", "m1"], eggs: ["e0", "e1"])]))
        let c = BoxController(store: s)
        c.toggleSelecting()
        c.togglePick("e1"); c.togglePick("m0")
        XCTAssertEqual(c.picked, ["e1", "m0"])
        let marked = BoxGrid.cells(forBoxAt: 0, in: s.state, picked: c.picked)
        // cells: m0, m1, e0, e1, then empties
        XCTAssertEqual(marked.enumerated().filter { $0.element.isPicked }.map(\.offset), [0, 3])
    }

    func test_GivenSelectingMode_When_TappingAnEmptyCellOrNilID_Then_NothingIsPicked() throws {
        let (s, c) = try twentyMons()
        let cells = BoxGrid.cells(forBoxAt: 0, in: s.state)
        XCTAssertNil(cells[25].slotID)
        c.toggleSelecting()
        c.togglePick(cells[25].slotID)
        c.togglePick(nil)
        c.togglePick("no-such-id")
        XCTAssertTrue(c.picked.isEmpty)
    }

    func test_GivenTradeOfferedMon_When_TappedInTheMode_Then_ItIsNotPickedButOthersAre() throws {
        let (s, c) = try twentyMons()
        s.tradeOfferedID = "m5"
        c.toggleSelecting()
        c.togglePick("m5")
        XCTAssertTrue(c.picked.isEmpty)
        c.togglePick("m6")
        XCTAssertEqual(c.picked, ["m6"])
    }

    func test_GivenNotInTheMode_When_TogglePick_Then_NothingIsPicked() throws {
        let (_, c) = try twentyMons()
        c.togglePick("m2")
        XCTAssertTrue(c.picked.isEmpty)
        XCTAssertFalse(c.isSelecting)
    }

    func test_GivenMonInAnotherBox_When_TappedWhileBox1IsShown_Then_ItIsNotPicked() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["a0"]), boxJSON(mons: ["b0"])]))
        let c = BoxController(store: s)
        c.toggleSelecting()
        c.togglePick("b0")
        XCTAssertTrue(c.picked.isEmpty)
        c.togglePick("a0")
        XCTAssertEqual(c.picked, ["a0"])
    }

    func test_GivenPicksInBox1_When_PagingToBox2AndBackBySwipeAndArrows_Then_ModeStaysOnAndPicksSurvive() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["a0", "a1"]), boxJSON(mons: ["b0"]), boxJSON(mons: ["c0"])]))
        let c = BoxController(store: s)
        c.toggleSelecting()
        c.togglePick("a0")
        c.goNext()
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertTrue(c.isSelecting)
        XCTAssertEqual(c.picked, ["a0"])
        c.togglePick("b0")
        c.page(by: 1)
        XCTAssertEqual(c.boxIndex, 2)
        XCTAssertTrue(c.isSelecting)
        XCTAssertEqual(c.picked, ["a0", "b0"])
        c.togglePick("c0")
        c.goPrevious()
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertTrue(c.isSelecting)
        XCTAssertEqual(c.picked, ["a0", "b0", "c0"])
        c.page(by: -1)
        XCTAssertEqual(c.boxIndex, 0)
        XCTAssertTrue(c.isSelecting)
        XCTAssertEqual(c.picked, ["a0", "b0", "c0"])
    }

    // MARK: picks across boxes (#134)

    /// Box 1: a0...a7, box 2: b0...b5. Box 2 is shown, with a1, a4, a6 (box 1) and b0, b3 (box 2) picked.
    private func fivePicksAcrossTwoBoxes(released: Int = 0) throws -> (CompanionStore, BoxController) {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ids("a", 0..<8)), boxJSON(mons: ids("b", 0..<6))], released: released))
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ["a1", "a4", "a6"] { c.togglePick(id) }
        c.goNext()
        for id in ["b0", "b3"] { c.togglePick(id) }
        return (s, c)
    }

    private func markedCells(_ s: CompanionStore, _ c: BoxController) -> [Int] {
        BoxGrid.cells(forBoxAt: c.boxIndex, in: s.state, picked: c.picked).enumerated().filter { $0.element.isPicked }.map(\.offset)
    }

    func test_Given3PicksInBox1_When_PagingToBox2AndPicking2_Then_5PickedAndEachBoxShowsOnlyItsOwnMarks() throws {
        let (s, c) = try fivePicksAcrossTwoBoxes()
        XCTAssertEqual(c.picked, ["a1", "a4", "a6", "b0", "b3"])
        XCTAssertEqual(c.releasablePicked, ["a1", "a4", "a6", "b0", "b3"])
        XCTAssertEqual(markedCells(s, c), [0, 3], "box 2 shows its own marks only")
        c.goPrevious()
        XCTAssertEqual(markedCells(s, c), [1, 4, 6], "box 1 shows its marks again")
        c.page(by: 1)
        XCTAssertEqual(markedCells(s, c), [0, 3])
    }

    func test_Given5PicksAcrossBoxes_When_ConfirmingWhileBox2IsShown_Then_ExactlyThose5AreGoneFromBothBoxesAndModeIsOff() throws {
        let (s, c) = try fivePicksAcrossTwoBoxes()
        XCTAssertEqual(c.boxIndex, 1)
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .confirmingBulkRelease)
        c.confirmBulkRelease()
        XCTAssertEqual(boxedIDs(s, 0), ["a0", "a2", "a3", "a5", "a7"])
        XCTAssertEqual(boxedIDs(s, 1), ["b1", "b2", "b4", "b5"])
        XCTAssertEqual(s.state.releasedMonCount, 5)
        XCTAssertFalse(c.isSelecting)
        XCTAssertTrue(c.picked.isEmpty)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenPicksInTwoBoxesAndConfirmationOpen_When_PagingByArrowOrSwipe_Then_StageIsActionsAndPicksRemain() throws {
        let (s, c) = try fivePicksAcrossTwoBoxes()
        let all: Set<String> = ["a1", "a4", "a6", "b0", "b3"]
        for (name, move) in [("previous arrow", { c.goPrevious() }), ("next arrow", { c.goNext() }),
                             ("swipe back", { c.page(by: -1) }), ("swipe forward", { c.page(by: 1) })] {
            c.requestBulkRelease()
            XCTAssertEqual(c.stage, .confirmingBulkRelease, name)
            move()
            XCTAssertEqual(c.stage, .actions, name)
            XCTAssertTrue(c.isSelecting, name)
            XCTAssertEqual(c.picked, all, name)
        }
        c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 0, "a confirmation closed by paging must not release")
    }

    func test_GivenPicksInTwoBoxes_When_LeavingTheModeOnBox2_Then_AllPicksAreDroppedOnEveryBox() throws {
        let (s, c) = try fivePicksAcrossTwoBoxes()
        c.toggleSelecting()
        XCTAssertFalse(c.isSelecting)
        XCTAssertTrue(c.picked.isEmpty)
        c.goPrevious()
        c.toggleSelecting()
        XCTAssertTrue(c.picked.isEmpty)
        XCTAssertEqual(markedCells(s, c), [])
    }

    func test_GivenAPickInBox1_When_ItsIDIsTappedWhileBox2IsShown_Then_ItStaysPicked() throws {
        let (_, c) = try fivePicksAcrossTwoBoxes()
        c.togglePick("a4")   // not a cell of the shown box: neither picks nor unpicks
        XCTAssertEqual(c.picked, ["a1", "a4", "a6", "b0", "b3"])
        c.togglePick("a2")
        XCTAssertEqual(c.picked, ["a1", "a4", "a6", "b0", "b3"])
    }

    func test_GivenPicksOnlyInBox1_When_Box2IsShown_Then_CanReleaseAndConfirmationOpens() throws {
        let (_, c) = try twoBoxesPickedInBox1()
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertEqual(c.releasablePicked, ["a1", "a2", "a3"])
        XCTAssertTrue(c.canReleasePicked)
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .confirmingBulkRelease)
    }

    /// Box 1: a0...a7, box 2: b0...b5. a1, a2, a3 picked in box 1; box 2 is shown.
    private func twoBoxesPickedInBox1() throws -> (CompanionStore, BoxController) {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ids("a", 0..<8)), boxJSON(mons: ids("b", 0..<6))]))
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ["a1", "a2", "a3"] { c.togglePick(id) }
        c.goNext()
        return (s, c)
    }

    func test_GivenAPickOfBox1MovedToThePartyWhileBox2IsShown_When_Confirming_Then_ItStaysInThePartyAndOnlyTheOthersAreReleased() throws {
        let (s, c) = try twoBoxesPickedInBox1()
        c.requestBulkRelease()
        XCTAssertTrue(s.moveToParty(slotID: "a2"))
        XCTAssertEqual(c.releasablePicked, ["a1", "a3"])
        c.confirmBulkRelease()
        XCTAssertTrue(s.state.party.contains { $0.id == "a2" })
        XCTAssertEqual(boxedIDs(s, 0), ["a0", "a4", "a5", "a6", "a7"])
        XCTAssertEqual(boxedIDs(s, 1), ids("b", 0..<6))
        XCTAssertEqual(s.state.releasedMonCount, 2)
    }

    func test_GivenAPickOfBox1VanishedWhileBox2IsShown_When_Confirming_Then_ItIsSkippedAndNotCountedTwice() throws {
        let (s, c) = try twoBoxesPickedInBox1()
        c.requestBulkRelease()
        XCTAssertTrue(s.release(slotID: "a1"))
        XCTAssertEqual(c.releasablePicked, ["a2", "a3"])
        c.confirmBulkRelease()
        XCTAssertEqual(boxedIDs(s, 0), ["a0", "a4", "a5", "a6", "a7"])
        XCTAssertEqual(s.state.releasedMonCount, 3, "a1 counted once")
        XCTAssertFalse(c.isSelecting)
    }

    func test_GivenAPickOfBox1BecameTheTradeOfferedSlotWhileBox2IsShown_When_Confirming_Then_ItStaysInBox1() throws {
        let (s, c) = try twoBoxesPickedInBox1()
        c.requestBulkRelease()
        s.tradeOfferedID = "a3"
        XCTAssertEqual(c.releasablePicked, ["a1", "a2"])
        c.confirmBulkRelease()
        XCTAssertEqual(boxedIDs(s, 0), ["a0", "a3", "a4", "a5", "a6", "a7"])
        XCTAssertEqual(s.state.releasedMonCount, 2)
    }

    func test_GivenAPickOfBox1BecameThePendingTradesGivenSlotWhileBox2IsShown_When_Confirming_Then_ItStaysInBox1() throws {
        let (s, c) = try twoBoxesPickedInBox1()
        c.requestBulkRelease()
        s.beginPendingTrade(PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: "a1", receivedID: "r", receivedSlot: Data("{}".utf8), givenSpeciesID: 19))
        XCTAssertEqual(c.releasablePicked, ["a2", "a3"])
        c.confirmBulkRelease()
        XCTAssertEqual(boxedIDs(s, 0), ["a0", "a1", "a4", "a5", "a6", "a7"])
        XCTAssertEqual(s.state.releasedMonCount, 2)
    }

    func test_GivenEggsAndAMonPickedInBox1_When_ConfirmingWhileBox2IsShown_Then_TheEggsAreGoneToo() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["a0", "a1"], eggs: ["e0", "e1", "e2"]), boxJSON(mons: ["b0", "b1"])]))
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ["a0", "e0", "e2"] { c.togglePick(id) }
        c.goNext()
        c.togglePick("b1")
        XCTAssertEqual(c.releasablePicked, ["a0", "b1", "e0", "e2"])
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(boxedIDs(s, 0), ["a1", "e1"])
        XCTAssertEqual(boxedIDs(s, 1), ["b0"])
        XCTAssertEqual(s.state.releasedMonCount, 2, "eggs are not counted")
    }

    func test_GivenReleasedCount1And2PicksInEachOfTwoBoxes_When_Confirming_Then_TheTotalOf5GivesExactlyOneFreeEgg() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["a0", "a1", "a2"]), boxJSON(mons: ["b0", "b1", "b2"])], released: 1))
        let c = BoxController(store: s)
        c.toggleSelecting()
        c.togglePick("a0"); c.togglePick("a1")
        c.goNext()
        c.togglePick("b0"); c.togglePick("b1")
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 5)
        XCTAssertEqual(eggTotal(s), 1)
    }

    // MARK: number on the header button (#134)

    func test_GivenTheModeWith0Picks_When_ReadingPickBadge_Then_Nil() throws {
        let (_, c) = try twentyMons()
        c.toggleSelecting()
        XCTAssertNil(c.pickBadge)
        c.togglePick("m1")
        XCTAssertEqual(c.pickBadge, 1)
        c.togglePick("m1")
        XCTAssertNil(c.pickBadge)
    }

    func test_GivenNotInTheMode_When_ReadingPickBadge_Then_Nil() throws {
        let (_, c) = try twentyMons()
        XCTAssertNil(c.pickBadge)
        c.toggleSelecting()
        c.togglePick("m1"); c.togglePick("m2")
        c.toggleSelecting()
        XCTAssertNil(c.pickBadge)
    }

    func test_Given4PicksOfWhichOneBecameUnreleasable_When_ReadingPickBadge_Then_3() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        for id in ["m1", "m2", "m3", "m4"] { c.togglePick(id) }
        XCTAssertEqual(c.pickBadge, 4)
        s.tradeOfferedID = "m2"
        XCTAssertEqual(c.pickBadge, 3)
    }

    func test_Given3PicksInBox1And2InBox2_When_ReadingPickBadgeOnEitherBox_Then_5() throws {
        let (_, c) = try fivePicksAcrossTwoBoxes()
        XCTAssertEqual(c.pickBadge, 5)
        c.goPrevious()
        XCTAssertEqual(c.pickBadge, 5)
    }

    func test_GivenAllPicksOfAnotherBoxBecameUnreleasable_When_ReadingPickBadge_Then_NilAndCannotRelease() throws {
        let (s, c) = try twoBoxesPickedInBox1()
        for id in ["a1", "a2", "a3"] { XCTAssertTrue(s.release(slotID: id)) }
        XCTAssertNil(c.pickBadge)
        XCTAssertFalse(c.canReleasePicked)
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenBulkConfirmationOpen_When_Paging_Then_StageReturnsToActions() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["a0"]), boxJSON(mons: ["b0"])]))
        let c = BoxController(store: s)
        c.toggleSelecting()
        c.togglePick("a0")
        c.requestBulkRelease()
        c.goNext()
        XCTAssertEqual(c.stage, .actions)
        XCTAssertTrue(c.isSelecting)
    }

    // MARK: AC3 bar

    func test_Given0Picks_When_CheckingCanReleaseAndRequesting_Then_DisabledAndNoConfirmationOpens() throws {
        let (_, c) = try twentyMons()
        c.toggleSelecting()
        XCTAssertFalse(c.canReleasePicked)
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .actions)
        c.togglePick("m1")
        XCTAssertTrue(c.canReleasePicked)
        c.togglePick("m1")
        XCTAssertFalse(c.canReleasePicked, "back to 0 picks disables it again")
    }

    func test_GivenNoPicksAndNotInTheMode_When_ConfirmBulkRelease_Then_NothingIsReleased() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        c.confirmBulkRelease()   // no request, no picks
        XCTAssertEqual(s.state.boxes[0].mons.count, 20)
        XCTAssertEqual(s.state.releasedMonCount, 0)
        c.togglePick("m1")
        c.confirmBulkRelease()   // picks but never requested
        XCTAssertEqual(s.state.boxes[0].mons.count, 20, "confirm without the confirmation stage must not release")
        XCTAssertTrue(c.isSelecting)
    }

    func test_Given2PicksAndConfirmationOpen_When_Cancel_Then_NothingReleasedPicksKeptStillPicking() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        c.togglePick("m8"); c.togglePick("m9")
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .confirmingBulkRelease)
        c.cancelBulkRelease()
        XCTAssertEqual(c.stage, .actions)
        XCTAssertTrue(c.isSelecting)
        XCTAssertEqual(c.picked, ["m8", "m9"])
        XCTAssertEqual(s.state.boxes[0].mons.count, 20)
    }

    // MARK: AC4 release

    func test_Given3Picked_When_Confirming_Then_Box17ThoseIdsGoneDexKeepsSpeciesModeOff() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        for id in ["m3", "m7", "m12"] { c.togglePick(id) }
        c.requestBulkRelease()
        c.confirmBulkRelease()
        XCTAssertEqual(s.state.boxes[0].mons.count, 17)
        XCTAssertTrue(Set(boxedIDs(s)).isDisjoint(with: ["m3", "m7", "m12"]))
        XCTAssertTrue(Set(boxedIDs(s)).isSuperset(of: ids("m", 0..<20).filter { !["m3", "m7", "m12"].contains($0) }))
        let released = s.state.dex.filter { ["m3", "m7", "m12"].contains($0.id) }
        XCTAssertEqual(released.count, 3)
        XCTAssertTrue(released.allSatisfy { $0.releasedAt != nil && $0.baseID == 19 })
        XCTAssertEqual(s.state.releasedMonCount, 3)
        XCTAssertFalse(c.isSelecting)
        XCTAssertTrue(c.picked.isEmpty)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_Given3Picked_When_Confirming_Then_TheSaveFileHoldsTheResult() throws {
        let (_, c) = try twentyMons()
        c.toggleSelecting()
        for id in ["m0", "m1", "m2"] { c.togglePick(id) }
        c.requestBulkRelease(); c.confirmBulkRelease()
        let onDisk = try JSONDecoder().decode(CompanionState.self, from: Data(contentsOf: XCTUnwrap(saveFile)))
        XCTAssertEqual(onDisk.boxes[0].mons.count, 17)
        XCTAssertEqual(onDisk.releasedMonCount, 3)
    }

    func test_GivenReleasedCount3And8Picked_When_Confirming_Then_2FreeEggsAreAdded() throws {
        let (s, c) = try twentyMons(released: 3)
        XCTAssertEqual(eggTotal(s), 0)
        c.toggleSelecting()
        for id in ids("m", 0..<8) { c.togglePick(id) }
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 11)
        XCTAssertEqual(eggTotal(s), 2)
    }

    func test_GivenReleasedCount0And4Picked_When_Confirming_Then_NoFreeEgg_AndCount1With4_Then_One() throws {
        let (s0, c0) = try twentyMons(released: 0)
        c0.toggleSelecting()
        for id in ids("m", 0..<4) { c0.togglePick(id) }
        c0.requestBulkRelease(); c0.confirmBulkRelease()
        XCTAssertEqual(eggTotal(s0), 0)
        let (s1, c1) = try twentyMons(released: 1)
        c1.toggleSelecting()
        for id in ids("m", 0..<4) { c1.togglePick(id) }
        c1.requestBulkRelease(); c1.confirmBulkRelease()
        XCTAssertEqual(s1.state.releasedMonCount, 5)
        XCTAssertEqual(eggTotal(s1), 1)
    }

    func test_GivenReleasedCount3AndPicked2MonsPlus3Eggs_When_Confirming_Then_EggsAreRemovedButNotCountedSoOneFreeEgg() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["m0", "m1", "m2"], eggs: ["e0", "e1", "e2", "e3"])], released: 3))
        let c = BoxController(store: s)
        XCTAssertEqual(eggTotal(s), 4)
        c.toggleSelecting()
        for id in ["m0", "m1", "e0", "e1", "e2"] { c.togglePick(id) }
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 5, "eggs are not counted")
        XCTAssertTrue(Set(boxedIDs(s)).isDisjoint(with: ["m0", "m1", "e0", "e1", "e2"]))
        XCTAssertEqual(eggTotal(s), 4 - 3 + 1, "3 eggs gone, 1 free egg")
        XCTAssertFalse(s.state.dex.contains { $0.id.hasPrefix("e") }, "an egg leaves nothing in the dex")
    }

    func test_GivenOnlyEggsPickedAtCount4_When_Confirming_Then_CountStaysAndNoFreeEgg() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(eggs: ["e0", "e1", "e2"])], released: 4))
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ["e0", "e1", "e2"] { c.togglePick(id) }
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 4)
        XCTAssertEqual(eggTotal(s), 0)
    }

    func test_GivenOnlyEggsPickedAtCount5_When_Confirming_Then_CountStaysAndExactlyThePickedEggsAreGoneWithNoFreeEgg() throws {
        let s = try openStore(saveJSON(boxes: [boxJSON(eggs: ["e0", "e1", "e2"])], released: 5))
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ["e0", "e2"] { c.togglePick(id) }
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 5)
        XCTAssertEqual(s.state.boxes[0].eggs.map(\.id), ["e1"], "exactly the picked eggs are gone, no free egg added")
        XCTAssertEqual(eggTotal(s), 1)
    }

    func test_GivenCount4AndPickedOneMonThenEggs_When_Confirming_Then_ExactlyOneFreeEgg() throws {
        // ids sort as strings: "a0" (the Pokemon) is released first and brings the count to 5, then the eggs.
        let s = try openStore(saveJSON(boxes: [boxJSON(mons: ["a0", "z1"], eggs: ["e0", "e1", "e2"])], released: 4))
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ["a0", "e0", "e1"] { c.togglePick(id) }
        XCTAssertEqual(c.releasablePicked, ["a0", "e0", "e1"])
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 5)
        XCTAssertEqual(eggTotal(s), 3 - 2 + 1, "2 eggs gone, exactly 1 free egg")
        XCTAssertEqual(s.state.boxes[0].mons.count, 1)
    }

    func test_GivenPickThatVanishedBeforeConfirm_When_Confirming_Then_ItIsSkippedAndTheRestReleased() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        for id in ["m1", "m2", "m3"] { c.togglePick(id) }
        c.requestBulkRelease()
        XCTAssertTrue(s.release(slotID: "m2"))   // gone meanwhile (traded away / released elsewhere)
        c.confirmBulkRelease()
        XCTAssertEqual(s.state.boxes[0].mons.count, 17)
        XCTAssertTrue(Set(boxedIDs(s)).isDisjoint(with: ["m1", "m2", "m3"]))
        XCTAssertEqual(s.state.releasedMonCount, 3, "m2 counted once, not twice")
        XCTAssertFalse(c.isSelecting)
    }

    func test_GivenPickThatMovedToTheParty_When_Confirming_Then_ItStaysInThePartyUntouchedAndOnlyTheOtherIsReleased() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        c.togglePick("m1"); c.togglePick("m2")
        c.requestBulkRelease()
        XCTAssertTrue(s.moveToParty(slotID: "m2"))
        c.confirmBulkRelease()
        XCTAssertFalse(boxedIDs(s).contains("m1"))
        XCTAssertEqual(s.state.boxes[0].mons.count, 18, "m1 gone, m2 left the box for the party")
        XCTAssertTrue(s.state.party.contains { $0.id == "m2" }, "m2 must still be in the party")
        XCTAssertEqual(s.state.releasedMonCount, 1, "exactly the one really released")
        XCTAssertNil(s.state.dex.first { $0.id == "m2" }, "m2 was never released: no released dex entry")
        XCTAssertNotNil(s.state.dex.first { $0.id == "m1" }?.releasedAt)
    }

    // MARK: releasablePicked (the count shown must equal the count released)

    func test_Given3PickedAndOneMovedToTheParty_When_ReadingReleasablePicked_Then_2AndSortedAndConfirmReleasesExactlyThose() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        for id in ["m3", "m12", "m7"] { c.togglePick(id) }
        XCTAssertEqual(c.releasablePicked, ["m12", "m3", "m7"], "sorted as strings")
        XCTAssertTrue(s.moveToParty(slotID: "m7"))
        XCTAssertEqual(c.releasablePicked, ["m12", "m3"])
        XCTAssertEqual(c.releasablePicked.count, 2)
        XCTAssertTrue(c.canReleasePicked)
        c.requestBulkRelease()
        c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 2)
        XCTAssertTrue(s.state.party.contains { $0.id == "m7" })
    }

    func test_Given2PickedAndOneBecomesTradeOffered_When_Confirming_Then_ReleasablePickedIs1AndTheOfferedOneStaysInTheBox() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        c.togglePick("m4"); c.togglePick("m9")
        s.tradeOfferedID = "m9"
        XCTAssertEqual(c.releasablePicked, ["m4"])
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .confirmingBulkRelease)
        c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 1)
        XCTAssertTrue(boxedIDs(s).contains("m9"))
        XCTAssertFalse(boxedIDs(s).contains("m4"))
    }

    func test_Given2PickedAndOneBecomesThePendingTradesGivenSlot_When_ReadingReleasablePicked_Then_1AndItStaysInTheBox() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        c.togglePick("m5"); c.togglePick("m6")
        s.beginPendingTrade(PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: "m6", receivedID: "r", receivedSlot: Data("{}".utf8), givenSpeciesID: 19))
        XCTAssertEqual(c.releasablePicked, ["m5"])
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 1)
        XCTAssertTrue(boxedIDs(s).contains("m6"))
    }

    func test_GivenPendingTradesGivenSlot_When_TappedInTheMode_Then_ItIsNotPickedButOthersAre() throws {
        let (s, c) = try twentyMons()
        s.beginPendingTrade(PendingTrade(tradeID: "t", partnerDeviceID: "d", givenID: "m8", receivedID: "r", receivedSlot: Data("{}".utf8), givenSpeciesID: 19))
        c.toggleSelecting()
        c.togglePick("m8")
        XCTAssertTrue(c.picked.isEmpty)
        XCTAssertTrue(c.releasablePicked.isEmpty)
        c.togglePick("m9")
        XCTAssertEqual(c.picked, ["m9"])
        XCTAssertEqual(c.releasablePicked, ["m9"])
    }

    func test_GivenAllPicksBecameUnreleasable_When_RequestingOrConfirming_Then_DisabledNoConfirmationAndNothingReleased() throws {
        let (s, c) = try twentyMons()
        c.toggleSelecting()
        c.togglePick("m1"); c.togglePick("m2")
        XCTAssertTrue(s.moveToParty(slotID: "m1"))
        s.tradeOfferedID = "m2"
        XCTAssertTrue(c.releasablePicked.isEmpty)
        XCTAssertFalse(c.canReleasePicked)
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .actions, "the confirmation must not open for an empty release")
        // confirmation already open, then everything becomes unreleasable
        s.tradeOfferedID = nil
        c.requestBulkRelease()
        XCTAssertEqual(c.stage, .confirmingBulkRelease)
        XCTAssertTrue(s.moveToParty(slotID: "m2"))
        c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 0)
        XCTAssertEqual(s.state.boxes[0].mons.count, 18)
    }

    func test_GivenFullStorageAndReleasedCount0_When_Releasing5_Then_TheFreeEggFitsIntoAFreedCell() throws {
        let party = [slotJSON("bulb")] + (1..<CompanionState.maxPartySize).map { slotJSON("p\($0)", base: 19) }
        let s = try openStore(saveJSON(party: party, boxes: [boxJSON(mons: ids("f", 0..<Box.capacity))]))
        XCTAssertFalse(s.state.hasRoomForEgg, "Given: no free cell")
        let c = BoxController(store: s)
        c.toggleSelecting()
        for id in ids("f", 0..<5) { c.togglePick(id) }
        c.requestBulkRelease(); c.confirmBulkRelease()
        XCTAssertEqual(s.state.releasedMonCount, 5)
        XCTAssertEqual(s.state.boxes[0].mons.count, Box.capacity - 5)
        XCTAssertEqual(s.state.boxes[0].eggs.count, 1)
        XCTAssertEqual(s.state.boxes[0].filled, Box.capacity - 4)
    }

    // MARK: store.release(slotIDs:)

    func test_GivenMonsAndUnknownId_When_ReleaseSlotIDs_Then_ReturnsNumberReleased() throws {
        let (s, _) = try twentyMons()
        XCTAssertEqual(s.release(slotIDs: ["m0", "nope", "m1"]), 2)
        XCTAssertEqual(s.state.boxes[0].mons.count, 18)
        XCTAssertEqual(s.release(slotIDs: []), 0)
        XCTAssertEqual(s.release(slotIDs: ["m0"]), 0, "already gone")
    }

    func test_GivenTradeOfferedMon_When_ReleaseSlotIDsIncludesIt_Then_ItStaysAndIsNotCounted() throws {
        let (s, _) = try twentyMons()
        s.tradeOfferedID = "m4"
        XCTAssertEqual(s.release(slotIDs: ["m4", "m5", "m6"]), 2)
        XCTAssertTrue(boxedIDs(s).contains("m4"))
        XCTAssertEqual(s.state.releasedMonCount, 2)
    }

    // MARK: AC5 strings

    func test_GivenKorean_When_ReadingTheStrings_Then_TheExactTextsAreUsed() {
        let l = L(.ko)
        XCTAssertEqual(l.boxSelect, "선택")
        XCTAssertEqual(l.boxSelectDone, "완료")
        XCTAssertEqual(l.boxPickedCount(3), "3마리 선택")
        XCTAssertEqual(l.boxBulkReleaseConfirm(12), "12마리를 내보내겠습니까? 되돌릴 수 없다.")
    }

    func test_GivenEveryLanguage_When_ReadingTheStrings_Then_NonEmptyDistinctAndTheNumberAppears() {
        let all = AppLanguage.allCases
        XCTAssertEqual(all.count, 8)
        XCTAssertEqual(Set(all.map { L($0).boxSelect }).count, 8)
        XCTAssertEqual(Set(all.map { L($0).boxSelectDone }).count, 8)
        XCTAssertEqual(Set(all.map { L($0).boxPickedCount(3) }).count, 8)
        XCTAssertEqual(Set(all.map { L($0).boxBulkReleaseConfirm(3) }).count, 8)
        for lang in all {
            let l = L(lang)
            XCTAssertFalse(l.boxSelect.isEmpty, "\(lang)")
            XCTAssertFalse(l.boxSelectDone.isEmpty, "\(lang)")
            XCTAssertNotEqual(l.boxSelect, l.boxSelectDone, "\(lang)")
            XCTAssertTrue(l.boxPickedCount(3).contains("3"), "\(lang)")
            XCTAssertTrue(l.boxPickedCount(27).contains("27"), "\(lang)")
            XCTAssertFalse(l.boxPickedCount(27).contains("3"), "\(lang)")
            XCTAssertTrue(l.boxBulkReleaseConfirm(5).contains("5"), "\(lang)")
            XCTAssertTrue(l.boxBulkReleaseConfirm(14).contains("14"), "\(lang)")
        }
    }

    // Russian: a count before a noun needs case/number agreement (1 / 2-4 / 5-20 / 21 / 22-24 / 25+), so the
    // strings put the number LAST after a colon, where it needs no agreement: "Выбрано: N",
    // "Отпустить покемонов: N? Это нельзя отменить." Same text for every n.
    func test_GivenRussian_When_ReadingCountStringsForVariousN_Then_NumberLastFormWithoutDeclension() {
        let l = L(.ru)
        for n in [1, 2, 5, 11, 21, 22, 25] {
            XCTAssertEqual(l.boxPickedCount(n), "Выбрано: \(n)")
            XCTAssertEqual(l.boxBulkReleaseConfirm(n), "Отпустить покемонов: \(n)? Это нельзя отменить.")
        }
    }
}
