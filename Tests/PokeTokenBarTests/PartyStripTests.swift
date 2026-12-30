import XCTest
@testable import PokeTokenBar

/// Internal branches of the party strip controller, the egg purchase status and the caption that the
/// scenario tests (HomePartyStripScenarioTests) do not reach.
@MainActor
final class PartyStripTests: XCTestCase {
    private struct NoLine: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    private func mon(_ id: String, base: Int = 19) -> String {
        #"{"id":"\#(id)","mon":{"baseID":\#(base),"pathIDs":[\#(base)],"stageIndex":0,"usedAtStage":1,"rarity":"common","totalForms":1,"profile":{"instanceID":"\#(id)","seed":1,"ivs":{"hp":1,"attack":1,"defense":1,"specialAttack":1,"specialDefense":1,"speed":1},"abilityIsHidden":false,"level":5,"growthTokens":1,"moves":[]}}}"#
    }

    private func store(party: [String], boxes: String = #"[{"mons":[],"eggs":[]}]"#, rep: String, balance: Int = 0) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("party-strip-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","usedSinceInstall":\#(balance),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":\#(boxes),"representativeID":"\#(rep)","dex":[]}"#
        try Data(json.utf8).write(to: file)
        let suite = "party-strip-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: NoLine(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 1), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    func test_GivenSelectedNonRepresentative_WhenPerformingRelease_ThenItOpensTheConfirmation() throws {
        let s = try store(party: [mon("a"), mon("b")], rep: "a")
        let c = PartyStripController(store: s)
        c.select("b")
        c.perform(.release)
        XCTAssertEqual(c.stage, .confirmingRelease)
    }

    func test_GivenRepresentativeSelected_WhenPerformingAnyAction_ThenNothingChangesAndSelectionStays() throws {
        let s = try store(party: [mon("a"), mon("b")], rep: "a")
        let c = PartyStripController(store: s)
        c.select("a")
        for kind in [PartyStripAction.Kind.makeRepresentative, .sendToBox, .release] { c.perform(kind) }
        XCTAssertEqual(s.state.party.map(\.id), ["a", "b"])
        XCTAssertEqual(c.selectedSlotID, "a")
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenNothingSelected_WhenCallingEveryMethod_ThenNothingHappens() throws {
        let s = try store(party: [mon("a"), mon("b")], rep: "a")
        let c = PartyStripController(store: s)
        c.perform(.makeRepresentative); c.requestRelease(); c.confirmRelease(); c.cancelRelease()
        c.select("nope")
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(s.state.party.count, 2)
    }

    func test_GivenSlotLeavesBeforeCancel_WhenCancelling_ThenSelectionIsCleared() throws {
        let s = try store(party: [mon("a"), mon("b")], rep: "a")
        let c = PartyStripController(store: s)
        c.select("b"); c.requestRelease()
        XCTAssertTrue(s.release(slotID: "b"))
        c.cancelRelease()
        XCTAssertNil(c.selectedSlotID)
    }

    func test_GivenNoBoxesAtAll_WhenReadingSendToBox_ThenItIsEnabledAndCreatesABox() throws {
        let s = try store(party: [mon("a"), mon("b")], boxes: "[]", rep: "a")
        XCTAssertNil(PartyStrip.actions(for: "b", in: s.state).first { $0.kind == .sendToBox }?.disabledReason)
        let c = PartyStripController(store: s)
        c.select("b"); c.perform(.sendToBox)
        XCTAssertEqual(s.state.party.map(\.id), ["a"])
    }

    func test_GivenUnsoldTierOrSoldTier_WhenReadingTheStatus_ThenUnsoldIsNeverBuyable() throws {
        let s = try store(party: [mon("a")], rep: "a", balance: 1_000_000_000_000)
        XCTAssertEqual(EggPurchase.status(tier: nil, store: s), .buyable)
        XCTAssertEqual(EggPurchase.status(tier: .legendary, store: s), .notEnoughTokens)
        let card = EggCardController(store: s, tier: .legendary)
        card.buy()
        XCTAssertEqual(card.stage, .idle)
    }

    func test_GivenEveryCaption_WhenReadingText_ThenOnlyEggHasNone() {
        let l = L(.en)
        XCTAssertNotNil(HomeProgressCaption.toNextEvolution(level: 16, tokens: 1).text(l))
        XCTAssertNotNil(HomeProgressCaption.toMaxLevel(1).text(l))
        XCTAssertNotNil(HomeProgressCaption.fullyGrown.text(l))
        XCTAssertNil(HomeProgressCaption.egg.text(l))
    }
}
