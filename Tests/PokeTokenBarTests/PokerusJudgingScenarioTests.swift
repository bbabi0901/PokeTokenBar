import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 5: when `CompanionStore.update` judges a day, what a zero-token day looks like, and the
// events the store hands out (D58). Real stores on temp saves, scripted dice from PokerusScenarioTests.
//
// Interface these tests assume (already built; see the earlier parts):
//   CompanionStore.onPokerusEvents: (([PokerusEvent]) -> Void)?   // called once per judged update with the day's events, in order; never with []
//   Judging happens only with current provider data (non-empty map and hasUsageData) and a set install baseline.

private func pjNode(_ id: Int) -> EvoNode { EvoNode(speciesID: id, children: []) }
private struct PJProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        EvoLine(baseID: baseSpeciesID, tree: pjNode(baseSpeciesID), rarity: .common, names: [baseSpeciesID: ["en": "P\(baseSpeciesID)"]])
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}
private func pjSlot(_ id: String) -> String {
    #"{"id":"\#(id)","mon":{"baseID":335,"pathIDs":[335],"plannedPathIDs":[335],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":1,"isShiny":false,"nature":"hardy","friendship":0,"profile":{"instanceID":"\#(id)","seed":4242,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":10,"growthTokens":0,"experienceTokens":110000000,"evolutionCheckedLevel":10,"moves":[]}}}"#
}
/// `baseline` false = a save that never set the install baseline; `ledger` false = an old save without the per-provider ledger.
private func pjSave(party: [String], baseline: Bool = true, ledger: Bool = true) -> String {
    let ledgerJSON = ledger ? #""claimedTodayTokensByProvider":{"t":0},"# : ""
    return #"{"saveVersion":2,"installBaselineSet":\#(baseline),"lastDate":"2026-12-01",\#(ledgerJSON)"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"a","dex":[],"friendshipDate":"2026-12-01","candyFeatureSeeded":true}"#
}
private final class EventLog: @unchecked Sendable {
    var calls: [[PokerusEvent]] = []
}

@MainActor
final class PokerusJudgingScenarioTests: XCTestCase {
    private let d1 = "2026-12-01", d2 = "2026-12-02"

    private func open(_ json: String, dice: PokerusDice = PokerusDice()) throws -> (store: CompanionStore, log: EventLog) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-judging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "pokerus-judging-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: PJProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults, pokerusRandom: dice)
        let log = EventLog()
        store.onPokerusEvents = { log.calls.append($0) }
        return (store, log)
    }
    private func set(_ s: CompanionStore, _ statuses: [String: PokerusStatus], day: String?, used: Bool) {
        s.mutateState { state in
            for (id, status) in statuses {
                guard var mon = state.individual(id: id) else { return XCTFail("no \(id)") }
                mon.pokerus = status
                state.setIndividual(id: id, mon)
            }
            state.pokerusDate = day
            state.pokerusTokensUsed = used
        }
        s.save()
    }
    private func push(_ s: CompanionStore, _ total: Int, on day: String, data: Bool = true, map: [String: Int]? = nil) {
        s.update(todayTokensByProvider: map ?? ["t": total], todayDate: day, monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: data)
    }
    private func status(_ s: CompanionStore, _ id: String) -> PokerusStatus? { s.state.individual(id: id)?.pokerus }
    private let three = ["a", "b", "c"]
    private func threeMons() -> String { pjSave(party: three.map(pjSlot)) }

    // MARK: A day without any token

    func test_Given_ADayWhoseTicksAllBroughtNoTokens_When_TheNextDayArrivesWithEveryRollHitting_Then_ItIsANoTokenDayAndTheFlagStayedOff() throws {
        let dice = PokerusDice()
        let (s, _) = try open(threeMons(), dice: dice)
        set(s, ["b": inf(4, 3)], day: d1, used: false)
        push(s, 0, on: d1); push(s, 0, on: d1)
        XCTAssertFalse(s.state.pokerusTokensUsed, "nothing was used while the day accumulated")
        dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        push(s, 0, on: d2)
        XCTAssertEqual(status(s, "b"), inf(4, 2))
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0)
        XCTAssertFalse(s.state.pokerusTokensUsed)
    }

    func test_Given_AnInstallBaselineTick_When_ItBringsData_Then_TodayStartsAccumulatingWithTheFlagOff() throws {
        let (s, _) = try open(pjSave(party: three.map(pjSlot), baseline: false))
        push(s, 7_000_000, on: d2)   // the baseline: tokens used before the install are not counted
        XCTAssertTrue(s.state.installBaselineSet)
        XCTAssertEqual(s.state.pokerusDate, d2)
        XCTAssertFalse(s.state.pokerusTokensUsed, "no token of this tick counted")
    }

    func test_Given_AnOldSaveWithoutTheProviderLedger_When_ItsFirstTickSeedsTheLedger_Then_TheSeededTokensDoNotMakeTodayATokenDay() throws {
        let (s, _) = try open(pjSave(party: three.map(pjSlot), ledger: false))
        set(s, [:], day: d1, used: false)
        push(s, 9_000_000, on: d2)   // seeds the ledger; nothing is earned
        XCTAssertEqual(s.state.pokerusDate, d2)
        XCTAssertFalse(s.state.pokerusTokensUsed)
    }

    // MARK: Judging needs current provider data

    func test_Given_ARolloverTickWithAnEmptyProviderMap_When_UpdatedWithEveryRollHitting_Then_NothingIsJudgedAndTheDayStaysAccumulating() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let (s, log) = try open(threeMons(), dice: dice)
        set(s, ["b": inf(4, 3)], day: d1, used: true)
        push(s, 0, on: d2, map: [:])
        XCTAssertEqual(status(s, "b"), inf(4, 3))
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
        XCTAssertEqual(s.state.pokerusDate, d1)
        XCTAssertTrue(s.state.pokerusTokensUsed)
        XCTAssertTrue(log.calls.isEmpty)
        push(s, 1_000_000, on: d2)
        XCTAssertEqual(status(s, "b"), inf(4, 2), "the next tick with data judges the ended day")
        XCTAssertEqual(status(s, "a"), inf(4, 4)); XCTAssertEqual(status(s, "c"), inf(4, 4))
        XCTAssertEqual(s.state.pokerusDate, d2)
    }

    func test_Given_ARolloverTickWithoutUsageData_When_UpdatedWithEveryRollHitting_Then_NothingIsJudged() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let (s, _) = try open(threeMons(), dice: dice)
        set(s, ["b": inf(3, 2)], day: d1, used: true)
        push(s, 5_000_000, on: d2, data: false)
        XCTAssertEqual(status(s, "b"), inf(3, 2))
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
        XCTAssertEqual(s.state.pokerusDate, d1)
        push(s, 5_000_000, on: d2)
        XCTAssertEqual(status(s, "b"), inf(3, 1))
        XCTAssertEqual(s.state.pokerusDate, d2)
    }

    // MARK: Events for the next issue's notifications

    func test_Given_AnOnsetOnTheJudgedDay_When_TheNextDayArrives_Then_TheHookGetsOneCallWithTheOnset() throws {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let (s, log) = try open(threeMons(), dice: dice)
        set(s, [:], day: d1, used: true)
        push(s, 0, on: d2)
        XCTAssertEqual(log.calls, [[.onset(slotID: "a")]])
    }

    func test_Given_ASpreadAndACureOnTheJudgedDay_When_TheNextDayArrives_Then_TheHookGetsTheSpreadBeforeTheCure() throws {
        let dice = PokerusDice(); dice.spreadPairs = ["1>2"]
        let (s, log) = try open(threeMons(), dice: dice)
        set(s, ["b": inf(3, 1)], day: d1, used: true)
        push(s, 0, on: d2)
        XCTAssertEqual(log.calls, [[.spread(from: "b", to: "c"), .cured(slotID: "b")]])
    }

    func test_Given_NoDayEnds_When_TicksComeOnTheSameDay_Then_TheHookIsNeverCalled() throws {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 3; dice.alwaysSpread = true
        let (s, log) = try open(threeMons(), dice: dice)
        set(s, ["b": inf(3, 1)], day: d1, used: true)
        push(s, 1_000_000, on: d1)
        push(s, 2_000_000, on: d1)
        XCTAssertTrue(log.calls.isEmpty)
    }

    func test_Given_ADayThatChangesNothingVisible_When_TheNextDayArrives_Then_TheHookIsNotCalledWithAnEmptyList() throws {
        let (s, log) = try open(threeMons())
        set(s, [:], day: d1, used: true)
        push(s, 0, on: d2)
        XCTAssertTrue(log.calls.isEmpty)
    }
}
