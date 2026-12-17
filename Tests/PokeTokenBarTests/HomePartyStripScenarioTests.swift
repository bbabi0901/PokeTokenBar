import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #12 (home party strip; shop egg card; growth-limit and candy copy).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/PartyStrip.swift
//     struct PartyStripCell: Equatable { slotID: String?; kind: Kind; isRepresentative: Bool
//                                        enum Kind: Equatable { case mon(speciesID: Int, isShiny: Bool, form: PokemonForm?), egg, empty } }
//     struct PartyStripAction: Equatable { kind: Kind; disabledReason: DisabledReason?
//                                          enum Kind { makeRepresentative, sendToBox, release }
//                                          enum DisabledReason { boxesFull; func text(in l: L) -> String } }
//     enum PartyStrip { static func cells(for: CompanionState) -> [PartyStripCell]   // always 6
//                       static func actions(for slotID: String, in: CompanionState) -> [PartyStripAction] }
//     @MainActor @Observable final class PartyStripController { init(store:) ... }
//     struct PartyStripLayout: Equatable { var cells: [CGRect]; var actionArea: CGRect? }
//   Core/EggPurchase.swift   EggPurchase.status / destination, EggCardController, EggPurchaseStatus, EggDestination
//   Core/HomeProgressCaption.swift   HomeProgressCaption (+ text(_ l: L)), CandyPreview.notes(for:l:)
//   Core/Localization.swift  L.eggBuyConfirm(_:destination:), eggShopNoRoomHint, toGrowthLimit(_:), fullyGrown, candyReachesLimit
//   UI/PartyStripView.swift  PartyStripView(store:controller:spriteStore:onLayout:)
//   UI/CompanionView.swift   CompanionHeader(..., partyStrip: PartyStripController?)
//   UI/ShopView.swift       EggCard (internal) init(store:nav:tier:spriteStore:)

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func evoLine(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let bulbLine = evoLine(1, node(1, [node(2, [node(3)])]))

// MARK: JSON builders

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int], used: Int,
                     shiny: Bool = false, extra: String = "") -> String {
    let stage = path.count - 1
    let ex = extra.isEmpty ? "" : "," + extra
    return #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(stage),"usedAtStage":\#(used),"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(shiny),"nature":"modest"\#(ex),"profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":\#(used),"moves":[]}}"#
}
private func slot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }

// Bulbasaur line (1-2-3): used by every scenario that lets the store load its line.
private func bulbasaur(_ id: String = "bulb", used: Int = 400_000, shiny: Bool = false) -> String {
    monJSON(id, base: 1, path: [1], planned: [1, 2, 3], used: used, shiny: shiny)
}
private func ivysaur(_ id: String = "ivy", used: Int = 1_200_000, shiny: Bool = false) -> String {
    monJSON(id, base: 1, path: [1, 2], planned: [1, 2, 3], used: used, shiny: shiny)
}
private func venusaur(_ id: String = "venu", used: Int = 0, shiny: Bool = false) -> String {
    monJSON(id, base: 1, path: [1, 2, 3], planned: [1, 2, 3], used: used, shiny: shiny)
}
// Species-only fixtures for pure strip scenarios (their line is never loaded there).
private func charmeleon(_ id: String = "chameleon", shiny: Bool = false) -> String {
    monJSON(id, base: 4, path: [4, 5], planned: [4, 5, 6], used: 400_000, shiny: shiny)
}
private func rattata(_ id: String = "rat") -> String { monJSON(id, base: 19, path: [19], planned: [19, 20], used: 77_000) }

private func eggSlot(_ id: String, usage: Int = 0) -> String { #"{"id":"\#(id)","egg":{"usage":\#(usage)}}"# }
private func box(mons: [String] = [], eggs: [String] = []) -> String {
    #"{"mons":[\#(mons.joined(separator: ","))],"eggs":[\#(eggs.joined(separator: ","))]}"#
}
private func fullBox(prefix: String = "fill") -> String { box(mons: (0..<Box.capacity).map { rattata("\(prefix)\($0)") }) }
private func v2State(party: [String], boxes: [String] = [box()], rep: String, balance: Int = 0,
                     language: AppLanguage = .en) -> String {
    #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":\#(balance),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)","dex":[]}"#
}

private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private let kinds: [PartyStripAction.Kind] = [.makeRepresentative, .sendToBox, .release]

@MainActor
final class HomePartyStripScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-party-strip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func open(_ json: String) throws -> CompanionStore {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "home-party-strip-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: bulbLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["test": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    private func loadLine(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { s.currentLine != nil }
    }

    private func boxIDs(_ s: CompanionStore) -> [String] {
        s.state.boxes.flatMap { $0.mons.compactMap { $0.profile?.instanceID } + $0.eggs.map(\.id) }
    }

    // MARK: AC1

    func test_GivenPartyBulbasaurRepShinyCharmeleonAndEgg_WhenBuildingTheStrip_ThenSixCellsInPartyOrderWithEmptiesAndOnlyTheFirstIsRepresentative() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("cm", charmeleon("cm", shiny: true)), eggSlot("egg")], rep: "bulb"))
        let cells = PartyStrip.cells(for: s.state)
        XCTAssertEqual(cells.count, 6)
        XCTAssertEqual(cells.map(\.slotID), ["bulb", "cm", "egg", nil, nil, nil])
        XCTAssertEqual(cells[0].kind, .mon(speciesID: 1, isShiny: false, form: nil))
        XCTAssertEqual(cells[1].kind, .mon(speciesID: 5, isShiny: true, form: nil))
        XCTAssertEqual(cells[2].kind, .egg)
        XCTAssertEqual(cells[3...].map(\.kind), [.empty, .empty, .empty])
        XCTAssertEqual(cells.map(\.isRepresentative), [true, false, false, false, false, false])
    }

    func test_GivenEggIsTheRepresentativeAmongThree_WhenBuildingTheStrip_ThenOnlyThatEggCellIsMarkedAndTheSpeciesIsTheCurrentStage() throws {
        let s = try open(v2State(party: [slot("ivy", ivysaur()), slot("cm", charmeleon("cm")), eggSlot("egg")], rep: "egg"))
        let cells = PartyStrip.cells(for: s.state)
        XCTAssertEqual(cells.map(\.isRepresentative), [false, false, true, false, false, false])
        XCTAssertEqual(cells[0].kind, .mon(speciesID: 2, isShiny: false, form: nil))   // current stage, not the base
    }

    func test_GivenFullPartyWithFormAndDisguisedShinyDitto_WhenBuildingTheStrip_ThenFormIsKeptAndShinyFollowsWhatIsDisplayed() throws {
        let unown = monJSON("unown", base: 201, path: [201], planned: [201], used: 0, extra: #""form":"b""#)
        let ditto = monJSON("ditto", base: 19, path: [19], planned: [19], used: 0, shiny: true,
                            extra: #""dittoDisguise":19,"dittoRevealed":false"#)
        let s = try open(v2State(party: [slot("ivy", ivysaur()), slot("unown", unown), slot("ditto", ditto),
                                         slot("r1", rattata("r1")), slot("r2", rattata("r2")), slot("r3", rattata("r3"))], rep: "ivy"))
        let cells = PartyStrip.cells(for: s.state)
        XCTAssertEqual(cells.count, 6)
        XCTAssertFalse(cells.contains { $0.kind == .empty })
        XCTAssertEqual(cells[1].kind, .mon(speciesID: 201, isShiny: false, form: PokemonForm("b")))
        guard case .mon(_, let shiny, _) = cells[2].kind else { return XCTFail("expected a mon cell") }
        XCTAssertFalse(shiny, "a disguised Ditto must not leak its shininess")
    }

    // MARK: AC2

    func test_GivenMixedParty_WhenReadingActionsPerCell_ThenNonRepresentativeIndividualAndEggGetThreeEnabledActionsAndRepresentativeGetsNone() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("cm", charmeleon("cm", shiny: true)), eggSlot("egg")], rep: "bulb"))
        let three = kinds.map { PartyStripAction(kind: $0, disabledReason: nil) }
        XCTAssertEqual(PartyStrip.actions(for: "cm", in: s.state), three)
        XCTAssertEqual(PartyStrip.actions(for: "egg", in: s.state), three)
        XCTAssertEqual(PartyStrip.actions(for: "bulb", in: s.state), [])
        XCTAssertEqual(PartyStrip.actions(for: "no-such-slot", in: s.state), [])
    }

    func test_GivenMixedParty_WhenSelectingSlotsOrEmptyCells_ThenSlotsSelectTogglesOffOnSecondTapAndEmptyCellIsNeverSelected() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("cm", charmeleon("cm")), eggSlot("egg")], rep: "bulb"))
        let c = PartyStripController(store: s)
        XCTAssertNil(c.selectedSlotID)
        c.select("cm")
        XCTAssertEqual(c.selectedSlotID, "cm")
        XCTAssertEqual(c.stage, .actions)
        c.select("egg")
        XCTAssertEqual(c.selectedSlotID, "egg")
        c.select("egg")
        XCTAssertNil(c.selectedSlotID)
        let emptyCell = try XCTUnwrap(PartyStrip.cells(for: s.state).last)
        c.select(emptyCell.slotID)   // nil = an empty cell
        XCTAssertNil(c.selectedSlotID)
        c.select("cm")
        c.select(nil)
        XCTAssertEqual(c.selectedSlotID, "cm", "tapping an empty cell must not drop the current selection")
    }

    // MARK: AC3

    func test_GivenIvysaurRepAt1200kAndBulbasaurAt400k_WhenMakingBulbasaurRepresentative_ThenHomeHeaderShowsBulbasaurWithItsOwnProgressAndSelectionIsCleared() throws {
        let s = try open(v2State(party: [slot("ivy", ivysaur(used: 1_200_000)), slot("bulb", bulbasaur(used: 400_000))], rep: "ivy"))
        XCTAssertEqual(s.currentSpeciesID, 2)
        let c = PartyStripController(store: s)
        c.select("bulb")
        c.perform(.makeRepresentative)
        XCTAssertEqual(s.state.representativeID, "bulb")
        XCTAssertEqual(s.currentSpeciesID, 1)
        XCTAssertEqual(s.state.active?.usedAtStage, 400_000)
        XCTAssertEqual(PartyStrip.cells(for: s.state).map(\.isRepresentative), [false, true, false, false, false, false])
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenIvysaurRepAndAnEgg_WhenMakingTheEggRepresentative_ThenHomeHeaderIsTheEggAndSelectionIsCleared() throws {
        let s = try open(v2State(party: [slot("ivy", ivysaur()), eggSlot("egg", usage: 123_000)], rep: "ivy"))
        let c = PartyStripController(store: s)
        c.select("egg")
        c.perform(.makeRepresentative)
        XCTAssertTrue(s.isEgg)
        XCTAssertEqual(s.state.eggUsage, 123_000)
        XCTAssertNil(c.selectedSlotID)
    }

    // MARK: AC4

    func test_GivenPartyBulbasaurIvysaurEggAndEmptyBox_WhenSendingTheEggToBox_ThenStripLosesItAndBoxHoldsItAndSelectionIsCleared() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("ivy", ivysaur()), eggSlot("egg")], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("egg")
        c.perform(.sendToBox)
        XCTAssertEqual(PartyStrip.cells(for: s.state).map(\.slotID), ["bulb", "ivy", nil, nil, nil, nil])
        XCTAssertEqual(boxIDs(s), ["egg"])
        XCTAssertNil(c.selectedSlotID)
    }

    func test_GivenPartyBulbasaurIvysaurAndEmptyBox_WhenSendingTheIndividualToBox_ThenItLeavesTheStripAndKeepsItsValuesInTheBox() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("ivy", ivysaur(used: 1_234_567, shiny: true))], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("ivy")
        c.perform(.sendToBox)
        XCTAssertEqual(PartyStrip.cells(for: s.state).map(\.slotID), ["bulb", nil, nil, nil, nil, nil])
        let boxed = try XCTUnwrap(s.state.boxes.flatMap(\.mons).first)
        XCTAssertEqual(boxed.usedAtStage, 1_234_567)
        XCTAssertTrue(boxed.isShiny)
        XCTAssertNil(c.selectedSlotID)
    }

    // Decoding and the store's load both run `normalizeParty` (CompanionModel.swift:755, PartyBox.swift:230), which
    // always leaves one box. So an empty `boxes` only exists on an in-memory CompanionState; measured there directly.
    func test_GivenNoBoxExistsAtAll_WhenReadingAndPerformingSendToBox_ThenItIsEnabledAndTheIndividualEndsUpInANewBox() throws {
        let json = v2State(party: [slot("bulb", bulbasaur()), slot("ivy", ivysaur())], rep: "bulb")
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        state.boxes = []
        XCTAssertTrue(state.boxes.isEmpty, "Given: no box exists")
        XCTAssertNil(PartyStrip.actions(for: "ivy", in: state).first { $0.kind == .sendToBox }?.disabledReason)
        XCTAssertTrue(state.moveToBox(slotID: "ivy"))
        XCTAssertEqual(state.party.map(\.id), ["bulb"])
        XCTAssertEqual(state.boxes.count, 1)
        XCTAssertEqual(state.boxes[0].mons.compactMap { $0.profile?.instanceID }, ["ivy"])
    }

    func test_GivenEveryBoxCellTaken_WhenSelectingAPartyIndividual_ThenSendToBoxIsDisabledForBoxesFullAndTheOthersStayEnabled() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("ivy", ivysaur())], boxes: [fullBox()], rep: "bulb"))
        XCTAssertEqual(PartyStrip.actions(for: "ivy", in: s.state), [
            PartyStripAction(kind: .makeRepresentative, disabledReason: nil),
            PartyStripAction(kind: .sendToBox, disabledReason: .boxesFull),
            PartyStripAction(kind: .release, disabledReason: nil),
        ])
        // performing a disabled action changes nothing
        let c = PartyStripController(store: s)
        c.select("ivy")
        c.perform(.sendToBox)
        XCTAssertEqual(s.state.party.map(\.id), ["bulb", "ivy"])
        XCTAssertEqual(s.state.boxes.flatMap(\.mons).count, Box.capacity)
    }

    func test_GivenFirstBoxFullButSecondBoxHasRoom_WhenSelectingAPartyIndividual_ThenSendToBoxIsEnabled() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("ivy", ivysaur())],
                                 boxes: [fullBox(), box(mons: [rattata("one")])], rep: "bulb"))
        XCTAssertEqual(PartyStrip.actions(for: "ivy", in: s.state).first { $0.kind == .sendToBox }?.disabledReason, nil)
        let c = PartyStripController(store: s)
        c.select("ivy")
        c.perform(.sendToBox)
        XCTAssertEqual(s.state.party.map(\.id), ["bulb"])
    }

    func test_GivenAnyLanguage_WhenReadingTheBoxesFullReason_ThenItHasText() {
        for lang in AppLanguage.allCases {
            XCTAssertFalse(PartyStripAction.DisabledReason.boxesFull.text(in: L(lang)).isEmpty, "\(lang)")
        }
    }

    // MARK: AC5

    func test_GivenPartyBulbasaurAndRattata_WhenReleasingRattataThroughCancelThenConfirm_ThenCancelChangesNothingAndConfirmRemovesItButKeepsTheDexEntry() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata())], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("rat")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        XCTAssertEqual(c.selectedSlotID, "rat")
        XCTAssertEqual(s.state.party.count, 2)
        c.cancelRelease()
        XCTAssertEqual(c.stage, .actions)
        XCTAssertEqual(c.selectedSlotID, "rat")
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertTrue(s.state.dex.isEmpty, "cancelling registers nothing")
        c.requestRelease()
        c.confirmRelease()
        XCTAssertEqual(s.state.party.map(\.id), ["bulb"])
        XCTAssertFalse(s.state.ownedMons.contains { $0.pathIDs.contains(19) }, "Rattata is no longer in the party or box")
        XCTAssertTrue(s.state.ownsSpecies(19), "a released individual stays registered in the Pokédex")
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenPartyWithAnEgg_WhenReleasingTheEgg_ThenItLeavesNothingBehind() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), eggSlot("egg")], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("egg")
        c.requestRelease()
        c.confirmRelease()
        XCTAssertEqual(s.state.party.map(\.id), ["bulb"])
        XCTAssertTrue(s.state.dex.isEmpty)
    }

    func test_GivenConfirmingReleaseOfRattata_WhenSelectingAnotherSlot_ThenTheConfirmationDoesNotCarryOverAndNothingIsReleased() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata()), slot("ivy", ivysaur())], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("rat")
        c.requestRelease()
        c.select("ivy")
        XCTAssertEqual(c.selectedSlotID, "ivy")
        XCTAssertEqual(c.stage, .actions)
        c.confirmRelease()   // no confirmation is pending
        XCTAssertEqual(s.state.party.count, 3)
    }

    func test_GivenRepresentativeSelected_WhenRequestingRelease_ThenNoConfirmationOpensAndNothingChanges() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata())], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("bulb")
        c.requestRelease()
        XCTAssertEqual(c.stage, .actions)
        c.confirmRelease()
        XCTAssertEqual(s.state.party.count, 2)
    }

    // MARK: AC6 (failure path)

    func test_GivenRattataSelectedButReleasedElsewhere_WhenMakingItRepresentative_ThenRepresentativeStaysAndSelectionIsCleared() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata())], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("rat")
        XCTAssertTrue(s.release(slotID: "rat"))
        c.perform(.makeRepresentative)
        XCTAssertEqual(s.state.representativeID, "bulb")
        XCTAssertEqual(s.state.party.map(\.id), ["bulb"])
        XCTAssertNil(c.selectedSlotID)
    }

    func test_GivenRattataSelectedButMovedToBoxElsewhere_WhenRequestingRelease_ThenTheBoxedRattataIsUntouchedAndSelectionIsCleared() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata())], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("rat")
        XCTAssertTrue(s.moveToBox(slotID: "rat"))
        c.requestRelease()   // store.release would also delete a boxed slot: the controller must notice it left the party
        XCTAssertEqual(c.stage, .actions)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(boxIDs(s), ["rat"])
        XCTAssertFalse(s.state.dex.contains { $0.id == "rat" })
    }

    func test_GivenConfirmingReleaseAndTheSlotLeavesThePartyBeforeConfirming_WhenConfirming_ThenTheBoxedIndividualSurvivesAndSelectionIsCleared() throws {
        let s = try open(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata())], rep: "bulb"))
        let c = PartyStripController(store: s)
        c.select("rat")
        c.requestRelease()
        XCTAssertTrue(s.moveToBox(slotID: "rat"))
        c.confirmRelease()
        XCTAssertEqual(boxIDs(s), ["rat"])
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    // MARK: AC7

    func test_GivenEggIsTheRepresentativeAndWalletCoversTheEgg_WhenBuyingAndConfirming_ThenItIsBuyableOneConfirmStepAndPartyGainsAnEgg() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let s = try open(v2State(party: [eggSlot("egg-rep", usage: 500_000), slot("rat", rattata())], rep: "egg-rep", balance: price + 7))
        XCTAssertEqual(EggPurchase.status(tier: nil, store: s), .buyable)
        let card = EggCardController(store: s, tier: nil)
        XCTAssertEqual(card.stage, .idle)
        card.buy()
        XCTAssertEqual(card.stage, .confirm)
        XCTAssertTrue(card.confirm())
        XCTAssertEqual(card.stage, .idle, "one confirm step: nothing further to confirm")
        XCTAssertEqual(s.state.party.count, 3)
        XCTAssertEqual(s.state.party.filter { $0.egg != nil }.count, 2)
        XCTAssertEqual(s.state.representativeID, "egg-rep")
        XCTAssertEqual(s.availableTokens, 7)
    }

    func test_GivenShinyRepresentativeIndividual_WhenBuyingAnEggAndConfirmingOnce_ThenItIsBoughtWithoutAnExtraWarningStep() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let s = try open(v2State(party: [slot("ivy", ivysaur(shiny: true))], rep: "ivy", balance: price))
        let card = EggCardController(store: s, tier: nil)
        card.buy()
        XCTAssertEqual(card.stage, .confirm)
        XCTAssertTrue(card.confirm())
        XCTAssertEqual(card.stage, .idle)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertNil(s.state.party[1].egg?.tier)
        XCTAssertEqual(s.state.representativeID, "ivy")
        XCTAssertEqual(s.currentSpeciesID, 2)
    }

    func test_GivenCancelAfterBuy_WhenCancelling_ThenNothingIsSpent() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let s = try open(v2State(party: [slot("ivy", ivysaur())], rep: "ivy", balance: price))
        let card = EggCardController(store: s, tier: nil)
        card.buy()
        card.cancel()
        XCTAssertEqual(card.stage, .idle)
        XCTAssertEqual(s.state.party.count, 1)
        XCTAssertEqual(s.availableTokens, price)
    }

    func test_GivenPartyHasRoomOrIsFullWithBoxRoom_WhenAskingWhereTheEggGoes_ThenPartyThenBox() throws {
        let roomy = try open(v2State(party: [slot("ivy", ivysaur())], rep: "ivy"))
        XCTAssertEqual(EggPurchase.destination(store: roomy), .party)
        let six = (0..<6).map { slot("m\($0)", rattata("m\($0)")) }
        let full = try open(v2State(party: six, rep: "m0"))
        XCTAssertEqual(EggPurchase.destination(store: full), .box)
    }

    func test_GivenAnyLanguage_WhenBuildingTheEggConfirmText_ThenItNamesTheEggAndWhereItGoesAndNeverTakesTheCurrentPokemon() {
        for lang in AppLanguage.allCases {
            let l = L(lang)
            // Compile-time: the confirm text takes only (eggName, destination); no current-Pokémon name.
            let make: (String, EggDestination) -> String = l.eggBuyConfirm
            let toParty = make("Zzegg", .party), toBox = make("Zzegg", .box)
            XCTAssertTrue(toParty.contains("Zzegg"), "\(lang)")
            XCTAssertTrue(toBox.contains("Zzegg"), "\(lang)")
            XCTAssertNotEqual(toParty, toBox, "\(lang): the destination must be stated")
        }
    }

    // MARK: AC8 (failure path)

    func test_GivenOneIndividualAndWalletOneShortOfTheEgg_WhenReadingTheStatus_ThenNotEnoughTokens() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let s = try open(v2State(party: [slot("ivy", ivysaur())], rep: "ivy", balance: price - 1))
        XCTAssertEqual(EggPurchase.status(tier: nil, store: s), .notEnoughTokens)
        let card = EggCardController(store: s, tier: nil)
        card.buy()
        XCTAssertEqual(card.stage, .idle, "an unbuyable egg never reaches the confirm step")
    }

    func test_GivenWalletExactlyCoversTheEggAndAnotherOneShort_WhenReadingTheStatus_ThenBuyableAndNotEnoughTokens() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let covers = try open(v2State(party: [slot("ivy", ivysaur())], rep: "ivy", balance: price))
        XCTAssertEqual(EggPurchase.status(tier: nil, store: covers), .buyable)
        let short = try open(v2State(party: [slot("ivy", ivysaur())], rep: "ivy", balance: price - 1))
        XCTAssertEqual(EggPurchase.status(tier: nil, store: short), .notEnoughTokens)
    }

    func test_GivenPartyOfSixAndFullBoxAndPlentyOfTokens_WhenReadingTheStatus_ThenNoRoom() throws {
        let six = (0..<6).map { slot("m\($0)", rattata("m\($0)")) }
        let s = try open(v2State(party: six, boxes: [fullBox()], rep: "m0", balance: FreshEgg.price(guaranteeing: nil) * 2))
        XCTAssertEqual(EggPurchase.status(tier: nil, store: s), .noRoom)
        let card = EggCardController(store: s, tier: nil)
        card.buy()
        XCTAssertEqual(card.stage, .idle)
        XCTAssertFalse(card.confirm())
        XCTAssertEqual(s.state.party.count, 6)
    }

    func test_GivenPartyOfSixFullBoxAndNoTokens_WhenReadingTheStatus_ThenNoRoomComesFirst() throws {
        let six = (0..<6).map { slot("m\($0)", rattata("m\($0)")) }
        let s = try open(v2State(party: six, boxes: [fullBox()], rep: "m0", balance: 0))
        XCTAssertEqual(EggPurchase.status(tier: nil, store: s), .noRoom)
    }

    func test_GivenAnyLanguage_WhenReadingTheTwoUnbuyableReasons_ThenTheyAreDistinctTexts() throws {
        let s = try open(v2State(party: [slot("ivy", ivysaur())], rep: "ivy"))
        let six = (0..<6).map { slot("m\($0)", rattata("m\($0)")) }
        let full = try open(v2State(party: six, boxes: [fullBox()], rep: "m0"))
        let noTokens = EggPurchase.status(tier: nil, store: s)
        let noRoom = EggPurchase.status(tier: nil, store: full)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertEqual(noTokens.reasonText(in: l), l.notEnoughTokens, "\(lang)")
            XCTAssertEqual(noRoom.reasonText(in: l), l.eggShopNoRoomHint, "\(lang)")
            XCTAssertNotEqual(l.eggShopNoRoomHint, l.notEnoughTokens, "\(lang)")
        }
        XCTAssertNil(EggPurchaseStatus.buyable.reasonText(in: L(.en)))
    }

    // MARK: AC9

    private static let forbiddenStems = ["졸업", "graduat", "gradú", "gradua", "卒業", "diplôm", "Abschied", "Abschluss", "выпуск"]

    private func assertNoGraduation(_ text: String, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        for stem in Self.forbiddenStems {
            XCTAssertFalse(text.lowercased().contains(stem.lowercased()), "\(message): \"\(text)\" contains \(stem)", file: file, line: line)
        }
    }

    func test_GivenFinalFormFiveMillionShortOfItsLimit_WhenBuildingTheHomeCaption_ThenItIsTheLimitCaptionWithThatAmountAndNoGraduationWording() async throws {
        let s = try open(v2State(party: [slot("venu", venusaur())], rep: "venu"))
        await loadLine(s)
        XCTAssertTrue(s.isFinalStage)
        s.applyUsage(s.threshold - 5_000_000)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toGrowthLimit(5_000_000))
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let text = try XCTUnwrap(HomeProgressCaption.toGrowthLimit(5_000_000).text(l))
            XCTAssertEqual(text, l.toGrowthLimit(TokenFormatter.compact(5_000_000)))
            XCTAssertTrue(text.contains(TokenFormatter.compact(5_000_000)), "\(lang)")
            assertNoGraduation(text, "\(lang)")
        }
    }

    func test_GivenFinalFormAnotherAmountShortOfItsLimit_WhenBuildingTheHomeCaption_ThenItCarriesThatAmountNotTheFirstOne() async throws {
        let s = try open(v2State(party: [slot("venu", venusaur())], rep: "venu"))
        await loadLine(s)
        s.applyUsage(s.threshold - 1_234_567)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toGrowthLimit(1_234_567))
    }

    func test_GivenFinalFormAtItsGrowthLimit_WhenBuildingTheHomeCaption_ThenItIsFullyGrownWithoutGraduationWording() async throws {
        let s = try open(v2State(party: [slot("venu", venusaur())], rep: "venu"))
        await loadLine(s)
        s.applyUsage(s.threshold + 1_000)
        XCTAssertEqual(s.tokensToNext, 0)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .fullyGrown)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let text = try XCTUnwrap(HomeProgressCaption.fullyGrown.text(l))
            XCTAssertEqual(text, l.fullyGrown)
            assertNoGraduation(text, "\(lang)")
        }
    }

    func test_GivenIvysaurAndAnEggRepresentative_WhenBuildingTheHomeCaption_ThenNextEvolutionAndEggCaptions() async throws {
        let s = try open(v2State(party: [slot("ivy", ivysaur(used: 1_200_000)), eggSlot("egg")], rep: "ivy"))
        await loadLine(s)
        XCTAssertFalse(s.isFinalStage)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toNextEvolution(s.threshold - 1_200_000))
        let l = L(.en)
        XCTAssertEqual(HomeProgressCaption.toNextEvolution(42_000).text(l), l.toNextEvolution(TokenFormatter.compact(42_000)))
        XCTAssertTrue(s.setRepresentative(slotID: "egg"))
        XCTAssertEqual(HomeProgressCaption.make(store: s), .egg)
        XCTAssertNil(HomeProgressCaption.egg.text(l))
    }

    func test_GivenCandyPlansThatReachTheLimitCarryOverOrDoNothingSpecial_WhenBuildingTheBagPreviewNotes_ThenLimitNoteReplacesGraduationInEveryLanguage() {
        let reaches = CompanionStore.RareCandyUsePlan(count: 3, evolves: true, graduates: true, carryoverXP: 0, discardedXP: 123_000)
        let carries = CompanionStore.RareCandyUsePlan(count: 1, evolves: true, graduates: false, carryoverXP: 45_000, discardedXP: 0)
        let plain = CompanionStore.RareCandyUsePlan(count: 1, evolves: false, graduates: false, carryoverXP: 0, discardedXP: 0)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let limitNotes = CandyPreview.notes(for: reaches, l: l)
            XCTAssertEqual(limitNotes, [l.candyReachesLimit, l.candyDiscardedXP(TokenFormatter.compact(123_000))], "\(lang)")
            limitNotes.forEach { assertNoGraduation($0, "\(lang)") }
            XCTAssertEqual(CandyPreview.notes(for: carries, l: l), [l.candyCarryoverXP(TokenFormatter.compact(45_000))], "\(lang)")
            XCTAssertEqual(CandyPreview.notes(for: plain, l: l), [], "\(lang)")
        }
    }

    func test_GivenLimitReachingPlanWithNothingDiscarded_WhenBuildingTheBagPreviewNotes_ThenOnlyTheLimitNote() {
        let plan = CompanionStore.RareCandyUsePlan(count: 1, evolves: false, graduates: true, carryoverXP: 0, discardedXP: 0)
        let l = L(.ko)
        XCTAssertEqual(CandyPreview.notes(for: plan, l: l), [l.candyReachesLimit])
    }
}

// MARK: - AC10 layout (frames only; no OCR, no AppKit class search)

@MainActor
final class HomePartyStripRenderScenarioTests: XCTestCase {
    private final class LayoutBox { var layout: PartyStripLayout? }

    private func makeStore(count: Int, language: AppLanguage) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-party-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let species: [(String) -> String] = [{ ivysaur($0) }, { bulbasaur($0) }, { rattata($0) },
                                            { charmeleon($0, shiny: true) }, { venusaur($0) }, { ivysaur($0, shiny: true) }]
        let party = (0..<count).map { i in slot("s\(i)", species[i]("s\(i)")) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(v2State(party: party, rep: "s0", language: language).utf8).write(to: file)
        let suite = "home-party-render-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: bulbLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func spriteStore() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-party-sprites-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        // The mounted views fill the shared NSCache (countLimit 64); NSCache then evicts other tests' entries.
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        return SpriteStore(directory: dir)
    }

    private func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat = 600) -> (NSHostingView<AnyView>, NSWindow) {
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

    func test_GivenOneOrSixPartyCellsInEveryLanguage_WhenMountingTheStripAt320_ThenSixCellsFitTheWidthAndDoNotMoveWhenACellIsSelected() async throws {
        let width = PopoverMetrics.scrollContentWidth
        XCTAssertLessThanOrEqual(width, 320)
        for lang in AppLanguage.allCases {
            for count in [1, 6] {
                let tag = "\(lang)/\(count) cells"
                let store = try makeStore(count: count, language: lang)
                let controller = PartyStripController(store: store)
                let box = LayoutBox()
                let (host, window) = mount(PartyStripView(store: store, controller: controller, spriteStore: try spriteStore(),
                                                          onLayout: { box.layout = $0 }), width: width)
                defer { window.close() }
                let appeared = await waitUntil { box.layout?.cells.count == 6 }
                XCTAssertTrue(appeared, tag)
                host.layoutSubtreeIfNeeded()
                let before = try XCTUnwrap(box.layout, tag)
                XCTAssertNil(before.actionArea, "\(tag): nothing selected yet")

                controller.select(count == 1 ? "s0" : "s1")   // the lone representative / a non-representative
                let shown = await waitUntil { box.layout?.actionArea != nil }
                XCTAssertTrue(shown, tag)
                host.layoutSubtreeIfNeeded()
                let after = try XCTUnwrap(box.layout, tag)

                for layout in [before, after] {
                    XCTAssertEqual(layout.cells.count, 6, tag)
                    for (i, c) in layout.cells.enumerated() {
                        XCTAssertGreaterThan(c.width, 0, "\(tag) cell \(i)")
                        XCTAssertGreaterThanOrEqual(c.minX, -0.5, "\(tag) cell \(i)")
                        XCTAssertLessThanOrEqual(c.maxX, width + 0.5, "\(tag) cell \(i)")
                        if i > 0 { XCTAssertLessThanOrEqual(layout.cells[i - 1].maxX, c.minX + 0.5, "\(tag) cell \(i) overlaps") }
                    }
                }
                XCTAssertEqual(before.cells.count, after.cells.count, tag)
                for i in 0..<6 {
                    XCTAssertEqual(before.cells[i].minX, after.cells[i].minX, accuracy: 0.5, "\(tag) cell \(i) x moved")
                    XCTAssertEqual(before.cells[i].minY, after.cells[i].minY, accuracy: 0.5, "\(tag) cell \(i) y moved")
                    XCTAssertEqual(before.cells[i].width, after.cells[i].width, accuracy: 0.5, "\(tag) cell \(i) width changed")
                }
                let area = try XCTUnwrap(after.actionArea, tag)
                XCTAssertGreaterThanOrEqual(area.minX, -0.5, tag)
                XCTAssertLessThanOrEqual(area.maxX, width + 0.5, "\(tag): action area overflows")
                XCTAssertGreaterThanOrEqual(area.minY, (after.cells.map(\.maxY).max() ?? 0) - 0.5, "\(tag): action area sits under the strip")

                // the release confirmation replaces the actions in the same place and width
                if count == 6 {
                    controller.requestRelease()
                    let confirming = await waitUntil { controller.stage == .confirmingRelease }
                    XCTAssertTrue(confirming, tag)
                    try await Task.sleep(for: .milliseconds(100))
                    host.layoutSubtreeIfNeeded()
                    let confirm = try XCTUnwrap(box.layout?.actionArea, tag)
                    XCTAssertLessThanOrEqual(confirm.maxX, width + 0.5, "\(tag): release confirmation overflows")
                    for i in 0..<6 { XCTAssertEqual(box.layout?.cells[i].minX ?? -1, before.cells[i].minX, accuracy: 0.5, tag) }
                }
            }
        }
    }

    // PR images (illustrations of sample data, not assertions). Set PTB_PARTY_STRIP_RENDER_DIR to write PNGs.
    func test_GivenRenderDirIsSet_WhenRenderingHomeHeaderAndShopEggCard_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_PARTY_STRIP_RENDER_DIR"] else {
            throw XCTSkip("set PTB_PARTY_STRIP_RENDER_DIR to write the PR images")
        }
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let width = PopoverMetrics.contentWidth
        let sprites = try spriteStore()

        func write<V: View>(_ view: V, _ name: String) async throws {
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
            try png.write(to: out.appendingPathComponent(name))
            XCTAssertGreaterThan(png.count, 1000, name)
        }

        let one = try makeStore(count: 1, language: .en)
        try await write(CompanionHeader(store: one, spriteStore: sprites), "home-party-1.png")
        let six = try makeStore(count: 6, language: .en)
        try await write(CompanionHeader(store: six, spriteStore: sprites), "home-party-6.png")
        let selectedStore = try makeStore(count: 6, language: .en)
        let selected = PartyStripController(store: selectedStore)
        selected.select("s1")
        try await write(CompanionHeader(store: selectedStore, spriteStore: sprites, partyStrip: selected), "home-party-selected.png")
        let confirmStore = try makeStore(count: 6, language: .en)
        let confirm = PartyStripController(store: confirmStore)
        confirm.select("s2")
        confirm.requestRelease()
        try await write(CompanionHeader(store: confirmStore, spriteStore: sprites, partyStrip: confirm), "home-party-release-confirm.png")
        try await write(EggCard(store: six, nav: PopoverNavigation(), tier: nil, spriteStore: sprites), "shop-egg-card.png")
    }
}
