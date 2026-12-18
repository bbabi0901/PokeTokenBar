import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #70 (special evolutions: Bisharp -> Kingambit, Stantler -> Wyrdeer, Primeape -> Annihilape,
// Ursaring -> Ursaluna with the Peat Block; D18, D22, D24, D43).
// Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (new; see report). Everything from #61 / #67 / #68 stays as it is.
//   Core/MoonPhase.swift
//     enum MoonPhase { static func isFullMoonNight(_ date: Date) -> Bool }
//       // pure, offline. Uses the device's local calendar date of `date`: true when that date is within one day of a full moon
//       // (a 3-day window, +-1 day tolerance on the astronomical date) AND the local hour is 18...23 or 0..<6 (night = not 06:00..<18:00).
//   Core/EvolutionItems.swift
//     EvolutionItem.peatBlock     // rawValue "peat-block" (also the inventory key), role .use, basePrice 2_000_000_000 (20B x shop difficulty),
//                                 // displayName en "Peat Block", ko "피트블록", every language non-empty
//       // The item list is now 26 items (22 of role .use). Peat Block has NO row in `ItemEvolutions` (it is gated by the moon, not by a species table).
//     canUseItem(.peatBlock, on:) / useItem(.peatBlock, on:) / itemTargets(for: .peatBlock) additionally require:
//       the target is an individual whose current species has a HiddenEvolution with `peatBlock == true` (Ursaring), no Everstone held,
//       and `MoonPhase.isFullMoonNight(clock())` (the store's injected clock). A failed use changes nothing (the bag keeps its count).
//   Core/HiddenEvolutions.swift
//     HiddenEvolutionCategory.special                // 6th category; hint(_:) non-empty in every language, ko reads "특별한 경험이 필요할 것 같다…"
//     HiddenEvolution gains (declare AFTER `shed`, all default nil / false):
//       var releasedCount: Int? = nil     // releases of the evolving species itself (save-wide) needed
//       var usageSegments: Int? = nil     // segments as representative with tokens used
//       var heavySegments: Int? = nil     // segments as representative with >= 50% of the 5-hour limit (or >= 100M x difficulty tokens without limit info)
//       var peatBlock: Bool = false       // needs the Peat Block on a full-moon night
//       category == .special when any of the four is set (checked before the old rules)
//     table rows: 625 -> HiddenEvolution(to: 983, releasedCount: 3)      234 -> HiddenEvolution(to: 899, usageSegments: 20)
//                 57  -> HiddenEvolution(to: 979, heavySegments: 20)     217 -> HiddenEvolution(to: 901, peatBlock: true)
//   Core/CompanionModel.swift
//     CompanionState.releasedBySpecies: [Int: Int]  // save key "releasedBySpecies": {"625": 3} (species id as a string key); counts individuals by their
//                                                   // CURRENT species at release time, never eggs, only releases after this change; absent / malformed -> [:]
//     MonState.usageSegments: Int / usageSegmentKey: String?     // save keys "usageSegments", "usageSegmentKey"  (absent -> 0 / nil)
//     MonState.heavySegments: Int / heavySegmentKey: String?     // save keys "heavySegments", "heavySegmentKey"
//     CompanionState.tokenSegmentStart: Date?                    // save key "tokenSegmentStart" (the fallback segment start); lenient decode
//     SaveTransfer.sanitized clamps every new counter into 0...maxTokenValue (negative -> 0), drops non-positive releasedBySpecies entries.
//   Core/CompanionStore.swift (an extension is fine)
//     func releasedCount(ofSpecies speciesID: Int) -> Int
//     func usageSegments(of instanceID: String) -> Int           // party or box individual; 0 when unknown
//     func heavySegments(of instanceID: String) -> Int
//     struct EvolutionProgress: Equatable { let current: Int; let goal: Int }
//     func evolutionProgress(of instanceID: String, toward speciesID: Int) -> EvolutionProgress?
//       // only for a REVEALED row with a counter: Bisharp (releasedBySpecies[625], 3), Stantler (usageSegments, 20), Primeape (heavySegments, 20).
//       // nil for a still hidden row, the Peat Block row, a species without such a row, an egg, an unknown id.
//     Segment counting, on every update() with delta > 0 (tokens added), for the REPRESENTATIVE at that moment only:
//       segment key = the session ("kind == .session") window of the latest `grantCandies(from:limitsReady: true)` call that had one (its epoch);
//                     with no such window: the fallback segment, which starts at the clock time of the first token use and lasts 5 hours
//                     (a use at >= start + 5h opens the next segment starting at THAT use's time).
//       usageSegments += 1 when the key differs from usageSegmentKey (then usageSegmentKey = key). A 0-token update counts nothing.
//       heavySegments += 1 when the key differs from heavySegmentKey AND (with a session window: its utilization >= 50;
//                          without: the tokens used in the segment so far, summed over all providers, >= 100_000_000 x growth difficulty).
//       Tests only use difficulty 1.0 for the 100M rule. Counting happens BEFORE the level-evolution check of the same update.
//       A session window being known makes the token fallback irrelevant. `grantCandies` records the window even before `candyFeatureSeeded`.
//     Level evolution (evolveByLevel and the Exp. Share path, Lv.100 re-check) applies the four new HiddenEvolution fields:
//       releasedCount: releasedBySpecies[from] >= n (any individual, representative or not);
//       usageSegments / heavySegments: the individual's own counter >= n (a non-representative simply has not been counting);
//       an Everstone blocks all of it. peatBlock rows never evolve by level.
//   Also assumed: HiddenEvolutionScenarioTests / EvolutionItemsScenarioTests lines about D24 next-piece species, 25 items and the 21 use items are
//   updated in this same commit (the four species now have rows; peat-block is an item).

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let billion = 1_000_000_000
private let hour: TimeInterval = 3600

// MARK: Fixtures

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let lines: [Int: EvoLine] = [
    1: line(1, node(1, [node(2, [node(3)])])),
    172: line(172, node(172, [node(25, [node(26)])])),
    624: line(624, node(624, [node(625, [node(983)])])),
    234: line(234, node(234, [node(899)])),
    56: line(56, node(56, [node(57, [node(979)])])),
    216: line(216, node(216, [node(217, [node(901)])])),
]

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private final class ClockBox: @unchecked Sendable { var date = epoch }

private func cal(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }

/// The local clock all segment scenarios start from (a Tuesday 09:00).
private let t0 = cal(2026, 12, 1, 9)
/// Persisted start of a segment counted a day before `t0` ("t:<unix>"), so any segment in the scenarios is a new one.
private let oldKey = "t:\(Int(t0.timeIntervalSince1970) - 86_400)"

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
private func oneLevel(_ level: Int, _ species: Int) -> Int { start(level + 1, species) - start(level, species) }

/// Individual at the start of `level`. `held`: raw "heldItem" value. `extra`: raw extra mon keys, e.g. `,"usageSegments":19` (leading comma).
private func monBody(_ id: String, path: [Int], level: Int, held: String? = nil, extra: String = "") -> String {
    let exp = start(level, path.last!)
    let heldKey = held.map { #","heldItem":\#($0)"# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count),"isShiny":false,"nature":"hardy"\#(heldKey)\#(extra),"profile":{"instanceID":"\#(id)","seed":42,"gender":"male","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func mon(_ id: String, path: [Int], level: Int, held: String? = nil, extra: String = "") -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, level: level, held: held, extra: extra))}"#
}
private func egg(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }

/// `extraState`: raw extra top-level keys with a leading comma. The friendship day is pre-granted and the limit detection pre-seeded,
/// so neither disturbs the scenarios.
private func save(party: [String], rep: String, boxMons: [String] = [], boxEggs: [String] = [], inventory: [String: Int] = [:], used: Int = 0,
                  expShare: Bool = false, extraState: String = "") -> String {
    var inv = inventory
    if expShare { inv["expShare"] = 1 }
    let invJSON = inv.sorted { $0.key < $1.key }.map { #""\#($0.key)":\#($0.value)"# }.joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[\#(boxEggs.joined(separator: ","))]}],"representativeID":"\#(rep)","dex":[],"inventory":{\#(invJSON)},"friendshipDate":"d1","candyFeatureSeeded":true\#(expShare ? #","expShareEnabled":true"# : "")\#(extraState)}"#
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private func session(_ epoch: String, _ utilization: Double) -> CandyWindow {
    CandyWindow(key: "claude.session", name: "5h", kind: .session, utilization: utilization, epoch: epoch)
}
/// A real five-hour window as the providers report it: the epoch is the ISO-8601 reset instant, window start + 5h.
private func win(_ start: Date, _ utilization: Double) -> CandyWindow { session(iso(start.addingTimeInterval(5 * hour)), utilization) }
/// A weekly window; its reset is a week after `start`.
private func weekly(_ start: Date, _ utilization: Double) -> CandyWindow {
    CandyWindow(key: "claude.weekly", name: "7d", kind: .weekly, utilization: utilization, epoch: iso(start.addingTimeInterval(7 * 24 * hour)))
}

private let bisharp = [624, 625]
private let stantler = [234]
private let primeape = [56, 57]
private let ursaring = [216, 217]

@MainActor
final class SpecialEvolutionScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("special-evo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func launch(file: URL, clock: ClockBox = ClockBox(), shopDifficulty: Double? = nil, growthDifficulty: Double? = nil) throws -> CompanionStore {
        let suite = "special-evo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let shopDifficulty { defaults.set(shopDifficulty, forKey: "shopDifficulty") }
        if let growthDifficulty { defaults.set(growthDifficulty, forKey: "growthDifficulty") }
        return CompanionStore(provider: Provider(), clock: { clock.date }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, clock: ClockBox = ClockBox(), shopDifficulty: Double? = nil, growthDifficulty: Double? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try launch(file: file, clock: clock, shopDifficulty: shopDifficulty, growthDifficulty: growthDifficulty), file)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["t": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    private func push(_ s: CompanionStore, _ total: Int, day: String) {
        s.update(todayTokensByProvider: ["t": total], todayDate: day, monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
    }

    private func quiet() async { try? await Task.sleep(nanoseconds: 150_000_000) }
    private func party(_ s: CompanionStore, _ i: Int) -> MonState? { s.state.party[i].mon }
    private func rep(_ s: CompanionStore) -> Int? { s.state.party[0].mon?.currentID }

    private func feed(_ s: CompanionStore, _ windows: [CandyWindow]) { s.grantCandies(from: windows, limitsReady: true) }

    private func clock(at date: Date = t0.addingTimeInterval(60)) -> ClockBox { let c = ClockBox(); c.date = date; return c }

    // MARK: AC1 — Kingambit (released Bisharp)

    func test_Given_ThreeBoxedBisharpReleasedAndAPartyBisharpLv52_When_ItLevelsUp_Then_KingambitAndTheCountPersists() async throws {
        let f = try open(save(party: [mon("r", path: bisharp, level: 52)], rep: "r",
                              boxMons: [monBody("b1", path: bisharp, level: 5), monBody("b2", path: bisharp, level: 5), monBody("b3", path: bisharp, level: 5)]))
        let s = f.store
        for id in ["b1", "b2", "b3"] { XCTAssertTrue(s.release(slotID: id)) }
        XCTAssertEqual(s.releasedCount(ofSpecies: 625), 3)
        XCTAssertEqual(try launch(file: f.file).releasedCount(ofSpecies: 625), 3, "saved")
        await settle(s)
        push(s, oneLevel(52, 983))
        let evolved = await waitUntil { self.rep(s) == 983 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(party(s, 0)?.pathIDs, [624, 625, 983])
    }

    func test_Given_TwoBisharpReleased_When_ThePartyBisharpLevelsUp_Then_StillBisharp() async throws {
        let f = try open(save(party: [mon("r", path: bisharp, level: 52)], rep: "r",
                              boxMons: [monBody("b1", path: bisharp, level: 5), monBody("b2", path: bisharp, level: 5)]))
        let s = f.store
        for id in ["b1", "b2"] { XCTAssertTrue(s.release(slotID: id)) }
        await settle(s)
        push(s, oneLevel(52, 625))
        let leveled = await waitUntil { s.state.party[0].mon?.profile?.level == 53 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(s), 625)
    }

    func test_Given_TwoBisharpAPawniardAPichuAndAnEggReleased_When_ThePartyBisharpLevelsUp_Then_OnlyBisharpWereCountedSoStillBisharp() async throws {
        let f = try open(save(party: [mon("r", path: bisharp, level: 52)], rep: "r",
                              boxMons: [monBody("b1", path: bisharp, level: 5), monBody("b2", path: bisharp, level: 5),
                                        monBody("pw", path: [624], level: 5), monBody("pi", path: [172], level: 5)],
                              boxEggs: [egg("eg")]))
        let s = f.store
        for id in ["b1", "b2", "pw", "pi", "eg"] { XCTAssertTrue(s.release(slotID: id)) }
        XCTAssertEqual(s.releasedCount(ofSpecies: 625), 2)
        XCTAssertEqual(s.releasedCount(ofSpecies: 624), 1, "a Pawniard is counted under its own species")
        XCTAssertEqual(s.releasedCount(ofSpecies: 172), 1)
        await settle(s)
        push(s, oneLevel(52, 625))
        let leveled = await waitUntil { s.state.party[0].mon?.profile?.level == 53 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(s), 625)
    }

    func test_Given_ASaveWithManyOldReleasesButNoPerSpeciesCount_When_ThePartyBisharpLevelsUp_Then_StillBisharpBecauseOnlyReleasesAfterThisChangeCount() async throws {
        let f = try open(save(party: [mon("r", path: bisharp, level: 52)], rep: "r", extraState: #","releasedMonCount":10"#))
        let s = f.store
        XCTAssertEqual(s.releasedCount(ofSpecies: 625), 0)
        await settle(s)
        push(s, oneLevel(52, 625))
        let leveled = await waitUntil { s.state.party[0].mon?.profile?.level == 53 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(s), 625)
    }

    func test_Given_NonRepBisharpAndTheExpShareAndThreeReleased_When_ItLevelsUp_Then_KingambitAndTheRepresentativeIsUntouched() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("bi", path: bisharp, level: 52)], rep: "bulb", expShare: true,
                              extraState: #","releasedBySpecies":{"625":3}"#))
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(52, 625))
        let evolved = await waitUntil { self.party(s, 1)?.currentID == 983 }
        XCTAssertTrue(evolved, "the learning device levels it up and the released count decides")
        XCTAssertEqual(party(s, 0)?.currentID, 1)
    }

    // MARK: AC2 — Wyrdeer (representative token segments)

    private func stantlerSave(count: Int, key: String = oldKey, level: Int = 50, held: String? = nil, extraState: String = "") -> String {
        save(party: [mon("r", path: stantler, level: level, held: held, extra: #","usageSegments":\#(count),"usageSegmentKey":"\#(key)""#)], rep: "r",
             extraState: extraState)
    }

    func test_Given_RepStantlerAt19InANewWindow_When_TokensAreUsedWithoutALevelUpAndLaterItLevelsUp_Then_20ThenWyrdeerOnlyAtTheLevelUp() async throws {
        let f = try open(stantlerSave(count: 19), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 10)])
        push(s, 1)
        XCTAssertEqual(s.usageSegments(of: "r"), 20)
        await quiet()
        XCTAssertEqual(rep(s), 234, "the check is made at the next level-up")
        push(s, oneLevel(50, 234))
        let evolved = await waitUntil { self.rep(s) == 899 }
        XCTAssertTrue(evolved)
    }

    func test_Given_RepStantlerAt19_When_ANewWindowsTokensAreTheLevelUpItself_Then_Wyrdeer() async throws {
        let f = try open(stantlerSave(count: 19), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 10)])
        push(s, oneLevel(50, 234))
        let evolved = await waitUntil { self.rep(s) == 899 }
        XCTAssertTrue(evolved, "the segment is counted before the level-up is judged")
    }

    func test_Given_RepStantlerAt18InANewWindow_When_ItUsesTokensAndLevelsUp_Then_19AndStillStantler() async throws {
        let f = try open(stantlerSave(count: 18), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 10)])
        push(s, oneLevel(50, 234))
        let leveled = await waitUntil { s.state.party[0].mon?.profile?.level == 51 }
        XCTAssertTrue(leveled)
        XCTAssertEqual(s.usageSegments(of: "r"), 19)
        await quiet()
        XCTAssertEqual(rep(s), 234)
    }

    func test_Given_RepStantlerAt5_When_TokensAreUsedTwiceInTheSameWindowAndThenInANewOne_Then_6Then7() async throws {
        let c = clock()
        let f = try open(stantlerSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 10)])
        push(s, 10)
        XCTAssertEqual(s.usageSegments(of: "r"), 6)
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "r"), 6, "the same window is counted once")
        c.date = t0.addingTimeInterval(5 * hour + 60)
        feed(s, [win(t0.addingTimeInterval(5 * hour), 10)])
        push(s, 31)
        XCTAssertEqual(s.usageSegments(of: "r"), 7)
        feed(s, [win(t0.addingTimeInterval(5 * hour), 90)])
        push(s, 40)
        XCTAssertEqual(s.usageSegments(of: "r"), 7, "utilization does not matter for this counter")
        let reopened = try launch(file: f.file, clock: c)
        XCTAssertEqual(reopened.usageSegments(of: "r"), 7, "saved")
    }

    func test_Given_StantlerThatIsNotTheRepresentative_When_TokensAreUsedInTwoWindowsAndLaterItBecomesRep_Then_OnlyTheRepresentativeWindowCounts() async throws {
        let c = clock()
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("st", path: stantler, level: 50, extra: #","usageSegments":5,"usageSegmentKey":"\#(oldKey)""#)],
                              rep: "bulb"), clock: c)
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 10)])
        push(s, 10)
        c.date = t0.addingTimeInterval(5 * hour + 60)
        feed(s, [win(t0.addingTimeInterval(5 * hour), 10)])
        push(s, 20)
        XCTAssertEqual(s.usageSegments(of: "st"), 5, "not the representative: nothing counts")
        XCTAssertEqual(s.usageSegments(of: "bulb"), 2, "the representative's own counter runs")
        XCTAssertTrue(s.setRepresentative(slotID: "st"))
        c.date = t0.addingTimeInterval(10 * hour + 60)
        feed(s, [win(t0.addingTimeInterval(10 * hour), 10)])
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "st"), 6)
        XCTAssertEqual(s.usageSegments(of: "bulb"), 2, "per individual")
    }

    func test_Given_RepStantlerAndNoLimitInfo_When_TokensAreUsedAtT_T4h59_T5h01_AndLater_Then_TheSegmentStartsAtTheFirstUseAndRollsEveryFiveHours() async throws {
        let clock = ClockBox()
        let t0 = cal(2026, 12, 1, 9)
        clock.date = t0
        let f = try open(stantlerSave(count: 5), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 0)
        XCTAssertEqual(s.usageSegments(of: "r"), 5, "no tokens, no segment")
        push(s, 10)
        XCTAssertEqual(s.usageSegments(of: "r"), 6)
        clock.date = t0.addingTimeInterval(4 * 3600 + 59 * 60)
        push(s, 20)
        XCTAssertEqual(s.usageSegments(of: "r"), 6, "4h59m after the first use is still the same segment")
        clock.date = t0.addingTimeInterval(5 * 3600 + 60)
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "r"), 7, "5h01m: a new segment starting at this first use")
        clock.date = t0.addingTimeInterval(5 * 3600 + 60 + 4 * 3600)
        push(s, 40)
        XCTAssertEqual(s.usageSegments(of: "r"), 7, "the second segment runs from ITS start, not from a fixed grid")
        clock.date = t0.addingTimeInterval(5 * 3600 + 60 + 5 * 3600 + 60)
        push(s, 50)
        XCTAssertEqual(s.usageSegments(of: "r"), 8)
    }

    func test_Given_RepStantlerAndOnlyAWeeklyWindowKnown_When_TokensAreUsedWithinFiveHours_Then_TheTokenFallbackCountsOneSegment() async throws {
        let clock = ClockBox()
        clock.date = cal(2026, 12, 1, 9)
        let f = try open(stantlerSave(count: 5), clock: clock)
        let s = f.store
        await settle(s)
        feed(s, [weekly(t0, 10)])
        push(s, 10)
        clock.date = cal(2026, 12, 1, 11)
        push(s, 20)
        feed(s, [weekly(t0.addingTimeInterval(2 * hour), 10)])
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "r"), 6, "a weekly window is not a 5-hour segment")
    }

    // MARK: AC3 — Annihilape (heavy segments)

    private func primeapeSave(count: Int, key: String = oldKey, level: Int = 50, held: String? = nil, extraState: String = "") -> String {
        save(party: [mon("r", path: primeape, level: level, held: held, extra: #","heavySegments":\#(count),"heavySegmentKey":"\#(key)""#)], rep: "r",
             extraState: extraState)
    }

    func test_Given_RepPrimeapeAt19AndA52PercentWindow_When_ItLevelsUp_Then_Annihilape() async throws {
        let f = try open(primeapeSave(count: 19), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 52)])
        push(s, 1)
        XCTAssertEqual(s.heavySegments(of: "r"), 20)
        await quiet()
        XCTAssertEqual(rep(s), 57)
        push(s, oneLevel(50, 57))
        let evolved = await waitUntil { self.rep(s) == 979 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(party(s, 0)?.pathIDs, [56, 57, 979])
    }

    func test_Given_RepPrimeapeAt19AndA49PercentWindow_When_ItUsesTokensAndLevelsUp_Then_Still19AndPrimeape() async throws {
        let f = try open(primeapeSave(count: 19), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 49)])
        push(s, oneLevel(50, 57))
        let leveled = await waitUntil { s.state.party[0].mon?.profile?.level == 51 }
        XCTAssertTrue(leveled)
        XCTAssertEqual(s.heavySegments(of: "r"), 19)
        await quiet()
        XCTAssertEqual(rep(s), 57)
    }

    func test_Given_RepPrimeapeInAWindowThatStartsAt49_When_ItClimbsTo50AndTokensKeepComing_Then_CountedOnceAtTheCrossing() async throws {
        let f = try open(primeapeSave(count: 5), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 49)])
        push(s, 10)
        XCTAssertEqual(s.heavySegments(of: "r"), 5)
        XCTAssertEqual(s.usageSegments(of: "r"), 1, "the plain counter runs independently of the heavy one")
        feed(s, [win(t0, 50)])
        push(s, 20)
        XCTAssertEqual(s.heavySegments(of: "r"), 6, "exactly 50% counts")
        XCTAssertEqual(s.usageSegments(of: "r"), 1, "heavy eligibility does not touch the plain counter")
        feed(s, [win(t0, 90)])
        push(s, 30)
        XCTAssertEqual(s.heavySegments(of: "r"), 6)
        XCTAssertEqual(s.usageSegments(of: "r"), 1)
    }

    func test_Given_APrimeapeWithNoCountedSegmentYet_When_ItsFirstWindowRisesFrom49To50AndTheNextWindowDoesTheSame_Then_EachWindowCountsOnceAtTheCrossing() async throws {
        let c = clock()
        let f = try open(save(party: [mon("r", path: primeape, level: 50)], rep: "r"), clock: c)
        let s = f.store
        await settle(s)
        let steps: [(TimeInterval, CandyWindow, Int, Int, Int?)] = [
            (60, win(t0, 49), 10, 0, 1),
            (hour, win(t0, 50), 20, 1, nil),
            (2 * hour, win(t0, 90), 30, 1, nil),
            (5 * hour + 60, win(t0.addingTimeInterval(5 * hour), 49), 40, 1, 2),
            (6 * hour, win(t0.addingTimeInterval(5 * hour), 50), 50, 2, 2),
        ]
        for (i, st) in steps.enumerated() {
            c.date = t0.addingTimeInterval(st.0)
            feed(s, [st.1])
            push(s, st.2)
            XCTAssertEqual(s.heavySegments(of: "r"), st.3, "step \(i) heavy")
            if let u = st.4 { XCTAssertEqual(s.usageSegments(of: "r"), u, "step \(i) usage") }
        }
    }

    func test_Given_APrimeapeInAKnown40PercentWindow_When_ARefreshCarriesOnlyAWeeklyWindowAnd120MTokensArriveBeforeItEnds_Then_TheKnownWindowDecidesAndNothingIsHeavy() async throws {
        let c = clock()
        let f = try open(primeapeSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 40)])
        push(s, 10)
        XCTAssertEqual(s.heavySegments(of: "r"), 5)
        c.date = t0.addingTimeInterval(4 * hour + 40 * 60)
        feed(s, [weekly(t0, 10)])
        push(s, 10 + 120_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 5, "the known window still decides; no token fallback")
        XCTAssertEqual(s.usageSegments(of: "r"), 1)
        c.date = t0.addingTimeInterval(5 * hour + 2 * 60)
        feed(s, [win(t0.addingTimeInterval(5 * hour), 60)])
        push(s, 20 + 120_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6)
        XCTAssertEqual(s.usageSegments(of: "r"), 2)
    }

    func test_Given_RepPrimeapeAndNoLimitInfo_When_ASegmentUses120MThen90M_Then_OnlyThe120MSegmentCounts() async throws {
        let clock = ClockBox()
        clock.date = cal(2026, 12, 1, 9)
        let f = try open(primeapeSave(count: 5), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 120_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6, "1.2e8 in a segment")
        clock.date = cal(2026, 12, 1, 20)
        push(s, 120_000_000 + 90_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6, "0.9e8 in the next segment does not count")
    }

    func test_Given_RepPrimeapeAndNoLimitInfo_When_TwoUpdatesOf60MFallInOneSegment_Then_CountedOnceWhenTheSumReaches100M() async throws {
        let clock = ClockBox()
        clock.date = cal(2026, 12, 1, 9)
        let f = try open(primeapeSave(count: 5), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 60_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 5)
        clock.date = cal(2026, 12, 1, 10)
        push(s, 120_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6)
        push(s, 200_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6, "the same segment is not counted again")
    }

    func test_Given_RepPrimeapeAndAWindowAt40Percent_When_2BTokensArrive_Then_TheLimitInfoWinsAndNothingCounts() async throws {
        let f = try open(primeapeSave(count: 5), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 40)])
        push(s, 2 * billion)
        XCTAssertEqual(s.heavySegments(of: "r"), 5, "with limit info the token fallback is off")
    }

    func test_Given_NonRepPrimeapeAndALimitWindowAt90Percent_When_TokensAreUsed_Then_NotCounted() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pr", path: primeape, level: 50, extra: #","heavySegments":5,"heavySegmentKey":"\#(oldKey)""#)], rep: "bulb"), clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 90)])
        push(s, 10)
        XCTAssertEqual(s.heavySegments(of: "pr"), 5)
        XCTAssertEqual(s.heavySegments(of: "bulb"), 1)
    }

    // MARK: AC4 — Ursaluna (Peat Block on a full-moon night) and the moon

    private func ursaringSave(peat: Int = 1, held: String? = nil, extraParty: [String] = []) -> String {
        save(party: [mon("u", path: ursaring, level: 40, held: held)] + extraParty, rep: "u", inventory: peat > 0 ? ["peat-block": peat] : [:])
    }

    private func peatUse(at date: Date, peat: Int = 1) async throws -> (store: CompanionStore, ok: Bool) {
        let clock = ClockBox(); clock.date = date
        let f = try open(ursaringSave(peat: peat), clock: clock)
        await settle(f.store)
        let ok = await f.store.useItem(.peatBlock, on: "u")
        return (f.store, ok)
    }

    func test_Given_FullMoonDateAt2200AndARepUrsaringWithOnePeatBlock_When_Using_ThenUrsalunaAndNoBlocksLeft() async throws {
        let clock = ClockBox(); clock.date = cal(2025, 1, 13, 22)
        let f = try open(ursaringSave(), clock: clock)
        let s = f.store
        await settle(s)
        let before = s.latestEvent?.seq ?? 0
        XCTAssertTrue(s.canUseItem(.peatBlock, on: "u"))
        let ok = await s.useItem(.peatBlock, on: "u")
        XCTAssertTrue(ok)
        XCTAssertEqual(rep(s), 901)
        XCTAssertEqual(party(s, 0)?.pathIDs, [216, 217, 901])
        XCTAssertEqual(s.itemCount(.peatBlock), 0)
        XCTAssertGreaterThan(s.latestEvent?.seq ?? 0, before, "the representative's evolution reaches the pet like any evolution")
        XCTAssertEqual(try launch(file: f.file).state.party[0].mon?.currentID, 901, "saved")
    }

    func test_Given_TheDayAfterTheFullMoonAt2300_When_Using_ThenUrsaluna() async throws {
        let r = try await peatUse(at: cal(2025, 1, 14, 23))
        XCTAssertTrue(r.ok)
        XCTAssertEqual(rep(r.store), 901)
    }

    func test_Given_FullMoonDatesOf2025Jul10And2026Dec23And24At2200_When_Using_ThenUrsalunaEachTime() async throws {
        for date in [cal(2025, 7, 10, 22), cal(2025, 7, 11, 22), cal(2026, 12, 23, 22), cal(2026, 12, 24, 22)] {
            let r = try await peatUse(at: date)
            XCTAssertTrue(r.ok, "\(date)")
            XCTAssertEqual(rep(r.store), 901, "\(date)")
        }
    }

    func test_Given_FullMoonDateAtNoon_When_Using_ThenItFailsAndTheBlockStays() async throws {
        let r = try await peatUse(at: cal(2025, 1, 13, 12))
        XCTAssertFalse(r.ok)
        XCTAssertEqual(rep(r.store), 217)
        XCTAssertEqual(r.store.itemCount(.peatBlock), 1)
        XCTAssertFalse(r.store.canUseItem(.peatBlock, on: "u"))
    }

    func test_Given_FirstQuarterAndLastQuarterAndFarFromFullDates_When_UsingAt2200_Then_ItFailsAndTheBlockStays() async throws {
        for date in [cal(2025, 1, 6, 22), cal(2025, 1, 21, 22), cal(2025, 1, 10, 22), cal(2025, 1, 17, 22), cal(2026, 12, 16, 22)] {
            let r = try await peatUse(at: date)
            XCTAssertFalse(r.ok, "\(date)")
            XCTAssertEqual(rep(r.store), 217, "\(date)")
            XCTAssertEqual(r.store.itemCount(.peatBlock), 1, "\(date)")
        }
    }

    func test_Given_TheFullMoonDateAt1759_1800_0559_0600_When_Using_ThenNightIsEighteenToSix() async throws {
        let expect: [(Int, Int, Bool)] = [(17, 59, false), (18, 0, true), (5, 59, true), (6, 0, false)]
        for (h, m, ok) in expect {
            let r = try await peatUse(at: cal(2025, 1, 13, h, m))
            XCTAssertEqual(r.ok, ok, "\(h):\(m)")
            XCTAssertEqual(rep(r.store), ok ? 901 : 217, "\(h):\(m)")
        }
    }

    func test_Given_TwoPeatBlocksAndAFullMoonNight_When_UsingOnOneUrsaring_Then_OneBlockLeft() async throws {
        let r = try await peatUse(at: cal(2025, 1, 13, 22), peat: 2)
        XCTAssertTrue(r.ok)
        XCTAssertEqual(r.store.itemCount(.peatBlock), 1)
    }

    func test_Given_APichuAndABoxedUrsaringAndAFullMoonNight_When_ListingTargetsAndUsing_Then_OnlyUrsaringsAreEligibleAndThePichuFails() async throws {
        let clock = ClockBox(); clock.date = cal(2025, 1, 13, 22)
        let f = try open(save(party: [mon("pi", path: [172], level: 5)], rep: "pi", boxMons: [monBody("bx", path: ursaring, level: 40)],
                              inventory: ["peat-block": 1]), clock: clock)
        let s = f.store
        await settle(s)
        XCTAssertEqual(s.itemTargets(for: .peatBlock), [ItemTarget(instanceID: "pi", isEligible: false), ItemTarget(instanceID: "bx", isEligible: true)])
        let wrong = await s.useItem(.peatBlock, on: "pi")
        XCTAssertFalse(wrong)
        XCTAssertEqual(s.itemCount(.peatBlock), 1)
        let before = s.latestEvent?.seq ?? 0
        let ok = await s.useItem(.peatBlock, on: "bx")
        XCTAssertTrue(ok)
        XCTAssertEqual(s.state.boxes[0].mons[0].currentID, 901)
        XCTAssertEqual(s.itemCount(.peatBlock), 0)
        XCTAssertEqual(s.latestEvent?.seq ?? 0, before, "a non-representative never feeds the pet bubble")
    }

    func test_Given_NoPeatBlockInTheBagOnAFullMoonNight_When_Using_ThenItFails() async throws {
        let r = try await peatUse(at: cal(2025, 1, 13, 22), peat: 0)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(rep(r.store), 217)
    }

    func test_Given_Dates_When_AskingIsFullMoonNight_Then_TheFullMoonWindowAtNightOnly() {
        XCTAssertTrue(MoonPhase.isFullMoonNight(cal(2025, 1, 13, 22)))
        XCTAssertTrue(MoonPhase.isFullMoonNight(cal(2025, 1, 14, 23)))
        XCTAssertTrue(MoonPhase.isFullMoonNight(cal(2025, 1, 13, 3)), "03:00 is night")
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 1, 13, 12)))
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 1, 14, 9)))
        XCTAssertTrue(MoonPhase.isFullMoonNight(cal(2025, 7, 10, 22)))
        XCTAssertTrue(MoonPhase.isFullMoonNight(cal(2026, 12, 24, 22)))
        XCTAssertTrue(MoonPhase.isFullMoonNight(cal(2026, 12, 23, 22)))
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 1, 6, 22)), "first quarter")
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 1, 21, 22)), "last quarter")
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 1, 28, 22)), "new moon")
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 7, 2, 22)), "first quarter")
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2025, 7, 18, 22)), "last quarter")
        XCTAssertFalse(MoonPhase.isFullMoonNight(cal(2026, 12, 9, 22)), "new moon")
        XCTAssertFalse(MoonPhase.isFullMoonNight(epoch), "an ordinary instant does not crash and is not a hit here")
    }

    // MARK: AC4 — the shop

    func test_Given_25BTokens_When_BuyingAPeatBlock_Then_500MLeftAndOneInTheBag() throws {
        let f = try open(save(party: [mon("u", path: ursaring, level: 40)], rep: "u", used: 2_500_000_000))
        let s = f.store
        XCTAssertEqual(EvolutionItem.peatBlock.basePrice, 2 * billion)
        XCTAssertEqual(EvolutionItem.peatBlock.role, .use)
        XCTAssertEqual(EvolutionItem.peatBlock.rawValue, "peat-block")
        XCTAssertTrue(s.shopEntries.contains(.evolutionItem(.peatBlock)))
        XCTAssertTrue(s.buy(.peatBlock))
        XCTAssertEqual(s.availableTokens, 500_000_000)
        XCTAssertEqual(s.itemCount(.peatBlock), 1)
        XCTAssertEqual(s.itemCount(.razorClaw), 0, "a different item is untouched")
        XCTAssertEqual(try launch(file: f.file).itemCount(.peatBlock), 1)
    }

    func test_Given_ShopDifficultyHalfAnd19BTokens_When_BuyingPeatBlocks_Then_10BEachAndTheSecondFailsFor19B() throws {
        let f = try open(save(party: [mon("u", path: ursaring, level: 40)], rep: "u", used: 1_900_000_000), shopDifficulty: 0.5)
        let s = f.store
        XCTAssertEqual(s.price(of: EvolutionItem.peatBlock), 1 * billion)
        XCTAssertTrue(s.buy(.peatBlock))
        XCTAssertEqual(s.availableTokens, 900_000_000)
        XCTAssertFalse(s.buy(.peatBlock))
        XCTAssertEqual(s.itemCount(.peatBlock), 1)
        XCTAssertEqual(s.availableTokens, 900_000_000)
    }

    func test_Given_19BTokens_When_BuyingAPeatBlockAtDifficulty1_Then_ItFailsAndNothingChanges() throws {
        let f = try open(save(party: [mon("u", path: ursaring, level: 40)], rep: "u", used: 1_900_000_000))
        let s = f.store
        XCTAssertFalse(s.canBuy(.peatBlock))
        XCTAssertFalse(s.buy(.peatBlock))
        XCTAssertEqual(s.availableTokens, 1_900_000_000)
        XCTAssertEqual(s.itemCount(.peatBlock), 0)
    }

    func test_Given_6BTokens_When_BuyingTwoPeatBlocks_Then_BothAreKeptAndTheShopStillSellsOne() throws {
        let f = try open(save(party: [mon("u", path: ursaring, level: 40)], rep: "u", used: 6 * billion))
        let s = f.store
        XCTAssertTrue(s.buy(.peatBlock))
        XCTAssertTrue(s.buy(.peatBlock))
        XCTAssertEqual(s.itemCount(.peatBlock), 2)
        XCTAssertEqual(s.availableTokens, 2 * billion)
        XCTAssertTrue(s.shopEntries.contains(.evolutionItem(.peatBlock)))
    }

    func test_Given_Languages_When_ReadingThePeatBlockName_Then_EnglishAndKoreanAreRealAndEveryLanguageHasOne() {
        XCTAssertEqual(EvolutionItem.peatBlock.displayName(.en), "Peat Block")
        XCTAssertEqual(EvolutionItem.peatBlock.displayName(.ko), "피트블록")
        for language in AppLanguage.allCases { XCTAssertFalse(EvolutionItem.peatBlock.displayName(language).isEmpty, "\(language)") }
    }

    // MARK: AC5 — the evolution section

    func test_Given_UnregisteredPrimeapeStantlerBisharpAndUrsaring_When_ReadingTheirSections_Then_QuestionMarksWithTheSpecialHint() throws {
        let f = try open(save(party: [mon("pr", path: primeape, level: 5), mon("st", path: stantler, level: 5), mon("bi", path: bisharp, level: 5),
                                      mon("us", path: ursaring, level: 5)], rep: "pr"))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "pr")?.rows, [EvolutionRow(speciesID: 979, condition: .hidden(.special))])
        XCTAssertEqual(s.evolutionSection(for: "st")?.rows, [EvolutionRow(speciesID: 899, condition: .hidden(.special))])
        XCTAssertEqual(s.evolutionSection(for: "bi")?.rows, [EvolutionRow(speciesID: 983, condition: .hidden(.special))])
        XCTAssertEqual(s.evolutionSection(for: "us")?.rows, [EvolutionRow(speciesID: 901, condition: .hidden(.special))])
        XCTAssertNil(s.evolutionProgress(of: "pr", toward: 979), "a hidden row leaks no progress")
        XCTAssertNil(s.evolutionProgress(of: "st", toward: 899))
    }

    func test_Given_AnnihilapeRegisteredAndHeavySegments12_When_ReadingPrimeapesSection_Then_TheConditionIsRevealedWith12Of20() throws {
        let f = try open(save(party: [mon("pr", path: primeape, level: 5, extra: #","heavySegments":12,"heavySegmentKey":"\#(oldKey)""#)], rep: "pr",
                              boxMons: [monBody("an", path: [56, 57, 979], level: 50)]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "pr")?.rows, [EvolutionRow(speciesID: 979, condition: .revealed(HiddenEvolution(to: 979, heavySegments: 20)))])
        XCTAssertEqual(s.evolutionProgress(of: "pr", toward: 979), EvolutionProgress(current: 12, goal: 20))
    }

    func test_Given_WyrdeerRegisteredAndUsageSegments7_When_ReadingStantlersSection_Then_RevealedWith7Of20() throws {
        let f = try open(save(party: [mon("st", path: stantler, level: 5, extra: #","usageSegments":7,"usageSegmentKey":"\#(oldKey)""#)], rep: "st",
                              boxMons: [monBody("wy", path: [234, 899], level: 50)]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "st")?.rows, [EvolutionRow(speciesID: 899, condition: .revealed(HiddenEvolution(to: 899, usageSegments: 20)))])
        XCTAssertEqual(s.evolutionProgress(of: "st", toward: 899), EvolutionProgress(current: 7, goal: 20))
    }

    func test_Given_KingambitRegisteredAndOneBisharpReleased_When_ReadingBisharpsSection_Then_RevealedWith1Of3() throws {
        let f = try open(save(party: [mon("bi", path: bisharp, level: 5)], rep: "bi",
                              boxMons: [monBody("ki", path: [624, 625, 983], level: 60), monBody("b1", path: bisharp, level: 5)]))
        let s = f.store
        XCTAssertTrue(s.release(slotID: "b1"))
        XCTAssertEqual(s.evolutionSection(for: "bi")?.rows, [EvolutionRow(speciesID: 983, condition: .revealed(HiddenEvolution(to: 983, releasedCount: 3)))])
        XCTAssertEqual(s.evolutionProgress(of: "bi", toward: 983), EvolutionProgress(current: 1, goal: 3))
    }

    func test_Given_UrsalunaRegistered_When_ReadingUrsaringsSection_Then_RevealedWithoutAProgressCount() throws {
        let f = try open(save(party: [mon("us", path: ursaring, level: 5)], rep: "us", boxMons: [monBody("ul", path: [216, 217, 901], level: 50)]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "us")?.rows, [EvolutionRow(speciesID: 901, condition: .revealed(HiddenEvolution(to: 901, peatBlock: true)))])
        XCTAssertNil(s.evolutionProgress(of: "us", toward: 901))
        XCTAssertNil(s.evolutionProgress(of: "us", toward: 123), "an unknown target")
        XCTAssertNil(s.evolutionProgress(of: "nobody", toward: 901))
    }

    func test_Given_TheSpecialCategoryAndTheFourRows_When_ReadingHintsAndConditionTexts_Then_AllLanguagesAreFilledAndTheRowsDiffer() {
        XCTAssertEqual(HiddenEvolutionCategory.allCases.count, 6)
        XCTAssertEqual(Set(HiddenEvolutionCategory.allCases.map { $0.hint(.en) }).count, 6)
        for language in AppLanguage.allCases { XCTAssertFalse(HiddenEvolutionCategory.special.hint(language).isEmpty, "\(language)") }
        XCTAssertTrue(HiddenEvolutionCategory.special.hint(.ko).contains("특별한 경험"))
        let rows = [HiddenEvolution(to: 983, releasedCount: 3), HiddenEvolution(to: 899, usageSegments: 20),
                    HiddenEvolution(to: 979, heavySegments: 20), HiddenEvolution(to: 901, peatBlock: true)]
        for row in rows {
            XCTAssertEqual(row.category, .special, "\(row.to)")
            for language in AppLanguage.allCases { XCTAssertFalse(row.conditionText(language).isEmpty, "\(row.to) \(language)") }
        }
        XCTAssertEqual(Set(rows.map { $0.conditionText(.en) }).count, 4)
        XCTAssertTrue(rows[3].conditionText(.en).contains("Peat Block"))
        XCTAssertTrue(rows[3].conditionText(.ko).contains("피트블록"))
    }

    func test_Given_TheHiddenTable_When_LookingUpTheFourSpecialRows_Then_TheD24Conditions() {
        XCTAssertEqual(HiddenEvolutions.edges(from: 625), [HiddenEvolution(to: 983, releasedCount: 3)])
        XCTAssertEqual(HiddenEvolutions.edges(from: 234), [HiddenEvolution(to: 899, usageSegments: 20)])
        XCTAssertEqual(HiddenEvolutions.edges(from: 57), [HiddenEvolution(to: 979, heavySegments: 20)])
        XCTAssertEqual(HiddenEvolutions.edges(from: 217), [HiddenEvolution(to: 901, peatBlock: true)])
        for from in [624, 56, 216] { XCTAssertTrue(HiddenEvolutions.edges(from: from).isEmpty, "\(from): the earlier stage has no special row") }
        XCTAssertTrue(ItemEvolutions.edges(from: 217).isEmpty, "the Peat Block is not an item-table row")
    }

    // MARK: AC6 — failure paths

    func test_Given_EverstoneOnBisharpStantlerAndPrimeapeWhoseConditionsAreMet_When_EachLevelsUp_Then_NoneEvolves() async throws {
        let bi = try open(save(party: [mon("r", path: bisharp, level: 52, held: #""everstone""#)], rep: "r", extraState: #","releasedBySpecies":{"625":3}"#))
        let st = try open(stantlerSave(count: 20, held: #""everstone""#))
        let pr = try open(primeapeSave(count: 20, held: #""everstone""#))
        for (f, path) in [(bi, 625), (st, 234), (pr, 57)] {
            await settle(f.store)
            push(f.store, oneLevel(50 + (path == 625 ? 2 : 0), path))
            let leveled = await waitUntil { (f.store.state.party[0].mon?.profile?.level ?? 0) > (path == 625 ? 52 : 50) }
            XCTAssertTrue(leveled, "\(path)")
            await quiet()
            XCTAssertEqual(rep(f.store), path, "\(path) holds an Everstone")
        }
    }

    func test_Given_StantlerAt20HoldingAnEverstone_When_TheStoneIsTakenBackAndItLevelsUpAgain_Then_Wyrdeer() async throws {
        let f = try open(stantlerSave(count: 20, held: #""everstone""#))
        let s = f.store
        await settle(s)
        push(s, oneLevel(50, 234))
        _ = await waitUntil { s.state.party[0].mon?.profile?.level == 51 }
        await quiet()
        XCTAssertEqual(rep(s), 234)
        XCTAssertTrue(s.takeBackItem(from: "r"))
        push(s, oneLevel(50, 234) + oneLevel(51, 234))
        let evolved = await waitUntil { self.rep(s) == 899 }
        XCTAssertTrue(evolved)
    }

    func test_Given_UrsaringHoldingAnEverstoneOnAFullMoonNight_When_UsingAPeatBlock_Then_ItFailsAndTheBlockStays() async throws {
        let clock = ClockBox(); clock.date = cal(2025, 1, 13, 22)
        let f = try open(ursaringSave(held: #""everstone""#), clock: clock)
        let s = f.store
        await settle(s)
        XCTAssertFalse(s.canUseItem(.peatBlock, on: "u"))
        let ok = await s.useItem(.peatBlock, on: "u")
        XCTAssertFalse(ok)
        XCTAssertEqual(rep(s), 217)
        XCTAssertEqual(s.itemCount(.peatBlock), 1)
        XCTAssertEqual(s.itemTargets(for: .peatBlock), [ItemTarget(instanceID: "u", isEligible: false)])
    }

    func test_Given_ASaveWithoutAnyOfTheNewCounters_When_Opening_Then_ZeroEverywhere() throws {
        let f = try open(save(party: [mon("st", path: stantler, level: 5), mon("pr", path: primeape, level: 5)], rep: "st",
                              boxMons: [monBody("bi", path: bisharp, level: 5)]))
        let s = f.store
        XCTAssertEqual([s.usageSegments(of: "st"), s.heavySegments(of: "st"), s.usageSegments(of: "pr"), s.heavySegments(of: "pr"),
                        s.usageSegments(of: "bi"), s.heavySegments(of: "bi")], [0, 0, 0, 0, 0, 0])
        XCTAssertEqual(s.releasedCount(ofSpecies: 625), 0)
        XCTAssertEqual(s.usageSegments(of: "nobody"), 0)
    }

    func test_Given_ImportedCountersOfIntMaxAndNegativeAndGarbage_When_SanitizedAndTokensArrive_Then_InsideRangeAndNoCrash() async throws {
        let json = save(party: [mon("st", path: stantler, level: 50, extra: #","usageSegments":\#(Int.max),"usageSegmentKey":"\#(oldKey)","heavySegments":-5"#),
                                mon("pr", path: primeape, level: 50, extra: #","heavySegments":\#(Int.max),"heavySegmentKey":"\#(oldKey)","usageSegments":"banana""#)],
                        rep: "st", extraState: #","releasedBySpecies":{"625":\#(Int.max),"624":-3,"oops":4,"57":"x"}"#)
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        let clean = SaveTransfer.sanitized(state)
        XCTAssertEqual(clean.party[0].mon?.usageSegments, SaveTransfer.maxTokenValue)
        XCTAssertEqual(clean.party[0].mon?.heavySegments, 0)
        XCTAssertEqual(clean.party[1].mon?.heavySegments, SaveTransfer.maxTokenValue)
        XCTAssertEqual(clean.party[1].mon?.usageSegments, 0)
        XCTAssertEqual(clean.releasedBySpecies[625], SaveTransfer.maxTokenValue)
        XCTAssertNil(clean.releasedBySpecies[624])
        XCTAssertNil(clean.releasedBySpecies[57])
        let f = try open(json, clock: clock())
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 60)])
        push(s, 10)
        XCTAssertGreaterThanOrEqual(s.usageSegments(of: "st"), SaveTransfer.maxTokenValue, "a counter at the ceiling does not trap on +1")
        XCTAssertEqual(s.releasedCount(ofSpecies: 625), SaveTransfer.maxTokenValue)
    }

    func test_Given_RepBisharpLv100WithThreeReleased_When_ATokenUpdateArrives_Then_KingambitAtOnce() async throws {
        let f = try open(save(party: [mon("r", path: bisharp, level: 100)], rep: "r", extraState: #","releasedBySpecies":{"625":3}"#))
        await settle(f.store)
        push(f.store, 5)
        let evolved = await waitUntil { self.rep(f.store) == 983 }
        XCTAssertTrue(evolved, "no level-up can come at Lv.100 (D18)")
    }

    func test_Given_RepBisharpLv100WithTwoReleased_When_ATokenUpdateArrives_Then_StillBisharp() async throws {
        let f = try open(save(party: [mon("r", path: bisharp, level: 100)], rep: "r", extraState: #","releasedBySpecies":{"625":2}"#))
        await settle(f.store)
        push(f.store, 5)
        await quiet()
        XCTAssertEqual(rep(f.store), 625)
    }

    func test_Given_RepStantlerLv100At19AndAt20_When_ANewWindowsTokensArrive_Then_WyrdeerOnlyWhenTheCountReaches20() async throws {
        let ready = try open(stantlerSave(count: 19, level: 100), clock: clock())
        await settle(ready.store)
        feed(ready.store, [win(t0, 10)])
        push(ready.store, 5)
        let evolved = await waitUntil { self.rep(ready.store) == 899 }
        XCTAssertTrue(evolved, "the 20th segment is counted and Lv.100 evolves on that update")
        let short = try open(stantlerSave(count: 18, level: 100), clock: clock())
        await settle(short.store)
        feed(short.store, [win(t0, 10)])
        push(short.store, 5)
        await quiet()
        XCTAssertEqual(rep(short.store), 234)
        XCTAssertEqual(short.store.usageSegments(of: "r"), 19)
    }

    func test_Given_RepPrimeapeLv100At20_When_ATokenUpdateArrives_Then_AnnihilapeAtOnce() async throws {
        let f = try open(primeapeSave(count: 20, level: 100), clock: clock())
        await settle(f.store)
        feed(f.store, [win(t0, 80)])
        push(f.store, 5)
        let evolved = await waitUntil { self.rep(f.store) == 979 }
        XCTAssertTrue(evolved)
    }

    // MARK: Rework — the same real five-hour window counts once (AC2 / AC3)
    // Windows are in production format: the epoch is the ISO-8601 reset instant, window start + 5h (see `win`). Scenario clocks sit
    // inside the window (never at the exact start) so the reset is never more than 5h ahead of "now".

    func test_Given_AStantlerCountedInWindowS_When_TheAppRelaunchesAndTheFirstUpdateComesBeforeAnyWindowIsRecorded_Then_SIsNotCountedAgain() async throws {
        let c = clock()
        let f = try open(stantlerSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [win(t0, 10)])
        push(f.store, 10)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6)
        let relaunched = try launch(file: f.file, clock: c)
        await settle(relaunched)
        c.date = t0.addingTimeInterval(600)
        push(relaunched, 20)   // production order: update() runs before grantCandies
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 6, "no window known yet: the same real window is not a new segment")
        feed(relaunched, [win(t0, 12)])
        push(relaunched, 30)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 6)
        XCTAssertEqual(try launch(file: f.file, clock: c).usageSegments(of: "r"), 6, "saved")
    }

    func test_Given_AStantlerCountedInWindowS_When_TheAppRelaunchesAndSIsRecordedFirst_Then_SIsNotCountedAgainAndTheNextWindowIs() async throws {
        let c = clock()
        let f = try open(stantlerSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [win(t0, 10)])
        push(f.store, 10)
        let relaunched = try launch(file: f.file, clock: c)
        await settle(relaunched)
        feed(relaunched, [win(t0, 12)])
        push(relaunched, 20)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(5 * hour + 600)
        feed(relaunched, [win(t0.addingTimeInterval(5 * hour), 5)])
        push(relaunched, 30)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 7, "a real new window still counts after a relaunch")
    }

    func test_Given_AStantlerCountedInWindowSAndARelaunchAt4h40_When_TheFirstUpdateIsAFallbackThenSIsRecordedThenTheNextRealWindowComes_Then_OnlyTheNextWindowAddsOne() async throws {
        let c = clock()
        let f = try open(stantlerSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [win(t0, 10)])
        push(f.store, 10)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(4 * hour + 40 * 60)
        let relaunched = try launch(file: f.file, clock: c)
        await settle(relaunched)
        push(relaunched, 20)   // before any window is recorded: the token fallback
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 6, "20 minutes before S ends, the fallback must not open a second segment for S")
        feed(relaunched, [win(t0, 30)])
        push(relaunched, 30)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 6, "S is recorded: still the same segment")
        c.date = t0.addingTimeInterval(5 * hour + 120)
        feed(relaunched, [win(t0.addingTimeInterval(5 * hour), 5)])
        push(relaunched, 40)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 7, "two real windows are two segments")
        c.date = t0.addingTimeInterval(6 * hour)
        push(relaunched, 50)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 7)
    }

    func test_Given_APrimeapeCountedHeavyInWindowS_When_TheAppRelaunchesAndTheFirstUpdateComesBeforeTheWindow_Then_HeavyIsNotCountedAgain() async throws {
        let c = clock()
        let e = win(t0, 60)
        let f = try open(primeapeSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [e])
        push(f.store, 10)
        XCTAssertEqual(f.store.heavySegments(of: "r"), 6)
        let relaunched = try launch(file: f.file, clock: c)
        await settle(relaunched)
        push(relaunched, 200_000_000)   // enough tokens that the fallback would also call it heavy
        feed(relaunched, [win(t0, 62)])
        push(relaunched, 300_000_000)
        XCTAssertEqual(relaunched.heavySegments(of: "r"), 6)
        XCTAssertEqual(relaunched.usageSegments(of: "r"), 1, "the plain counter is also counted once for that window")
    }

    func test_Given_ASessionWindowWhoseResetTimeDriftsAFewMinutesPerPoll_When_TokensArriveEveryPoll_Then_OneSegmentAndARealResetCountsOneMore() async throws {
        let c = clock(at: t0.addingTimeInterval(hour))
        let f = try open(stantlerSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        var total = 0
        for (i, minutes) in [0, 4, 9, 15, 22].enumerated() {
            feed(s, [win(t0.addingTimeInterval(Double(minutes) * 60), 10)])
            total += 10
            push(s, total)
            XCTAssertEqual(s.usageSegments(of: "r"), 6, "poll \(i): drift is not a new segment")
        }
        c.date = t0.addingTimeInterval(5 * hour + 600)
        feed(s, [win(t0.addingTimeInterval(5 * hour), 10)])
        push(s, total + 10)
        XCTAssertEqual(s.usageSegments(of: "r"), 7, "a reset 5 hours on is a new window")
        feed(s, [win(t0.addingTimeInterval(5 * hour + 300), 10)])
        push(s, total + 20)
        XCTAssertEqual(s.usageSegments(of: "r"), 7)
    }

    func test_Given_APrimeapeAndADriftingSessionWindow_When_UtilizationCrossesFiftyMidWindowAndTheWindowThenResets_Then_HeavyIsCountedOncePerRealWindow() async throws {
        let c = clock(at: t0.addingTimeInterval(hour))
        let f = try open(primeapeSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 40)])
        push(s, 10)
        XCTAssertEqual(s.heavySegments(of: "r"), 5)
        feed(s, [win(t0.addingTimeInterval(4 * 60), 60)])
        push(s, 20)
        XCTAssertEqual(s.heavySegments(of: "r"), 6)
        feed(s, [win(t0.addingTimeInterval(9 * 60), 70)])
        push(s, 30)
        XCTAssertEqual(s.heavySegments(of: "r"), 6, "drift does not count the same window again")
        c.date = t0.addingTimeInterval(5 * hour + 600)
        feed(s, [win(t0.addingTimeInterval(5 * hour), 55)])
        push(s, 40)
        XCTAssertEqual(s.heavySegments(of: "r"), 7)
    }

    func test_Given_ATokenFallbackSegmentAndThenASessionWindowAppearsWithinTheSameFiveHours_When_TokensKeepComing_Then_TheRealWindowIsCountedOnce() async throws {
        let c = clock(at: t0)
        let f = try open(stantlerSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        push(s, 10)
        XCTAssertEqual(s.usageSegments(of: "r"), 6, "no window yet: the fallback segment")
        c.date = t0.addingTimeInterval(hour)
        feed(s, [win(t0.addingTimeInterval(-hour), 10)])   // the real window started an hour before the first use
        push(s, 20)
        XCTAssertEqual(s.usageSegments(of: "r"), 6, "the window that appears is the same real 5 hours")
        c.date = t0.addingTimeInterval(2 * hour)
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(5 * hour + 1800)
        feed(s, [win(t0.addingTimeInterval(4 * hour), 10)])
        push(s, 40)
        XCTAssertEqual(s.usageSegments(of: "r"), 7)
    }

    func test_Given_APrimeapeWhoseFallbackSegmentWasHeavy_When_ASessionWindowAppearsInTheSameFiveHours_Then_HeavyIsCountedOnce() async throws {
        let c = clock(at: t0)
        let f = try open(primeapeSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        push(s, 120_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(hour)
        feed(s, [win(t0.addingTimeInterval(-hour), 60)])
        push(s, 130_000_000)
        XCTAssertEqual(s.heavySegments(of: "r"), 6)
    }

    func test_Given_SessionWindowsThatStopArriving_When_TokensAreUsedMoreThanFiveHoursLater_Then_TheTokenFallbackCountsNewSegmentsInsteadOfFreezing() async throws {
        let c = clock(at: t0)
        let f = try open(stantlerSave(count: 5), clock: c)
        let s = f.store
        await settle(s)
        feed(s, [win(t0.addingTimeInterval(-2 * hour), 10)])   // resets at t0 + 3h
        push(s, 10)
        XCTAssertEqual(s.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(2 * hour)
        push(s, 20)
        XCTAssertEqual(s.usageSegments(of: "r"), 6, "still inside window S")
        c.date = t0.addingTimeInterval(6 * hour)
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "r"), 7, "S ended 3h ago and nothing replaced it")
        c.date = t0.addingTimeInterval(7 * hour)
        push(s, 40)
        XCTAssertEqual(s.usageSegments(of: "r"), 7)
        c.date = t0.addingTimeInterval(12 * hour)
        feed(s, [weekly(t0, 10)])
        push(s, 50)
        XCTAssertEqual(s.usageSegments(of: "r"), 8, "a weekly window does not revive the old session window")
    }

    func test_Given_ATokenSegmentStartInTheFuture_When_TokensAreUsedNowAndMoreThanFiveHoursLater_Then_ItIsClampedAndANewSegmentStarts() async throws {
        let c = clock(at: t0)
        let future = t0.addingTimeInterval(30 * 86400).timeIntervalSinceReferenceDate
        let f = try open(stantlerSave(count: 5, extraState: #","tokenSegmentStart":\#(future),"tokenSegmentTokens":5"#), clock: c)
        let s = f.store
        await settle(s)
        push(s, 10)
        XCTAssertEqual(s.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(2 * hour)
        push(s, 20)
        XCTAssertEqual(s.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(5 * hour + 60)
        push(s, 30)
        XCTAssertEqual(s.usageSegments(of: "r"), 7, "a start that is after now must not freeze the segment")
    }

    func test_Given_TheFirstTokenUpdateOfANewDay_When_ItArrives_Then_TheSegmentIsCountedOnTheDayRolloverPath() async throws {
        let c = clock(at: t0)
        let st = try open(stantlerSave(count: 5), clock: c)
        await settle(st.store)
        push(st.store, 10, day: "d2")
        XCTAssertEqual(st.store.usageSegments(of: "r"), 6)
        let pr = try open(primeapeSave(count: 5), clock: c)
        await settle(pr.store)
        push(pr.store, 120_000_000, day: "d2")
        XCTAssertEqual(pr.store.heavySegments(of: "r"), 6)
        let light = try open(primeapeSave(count: 5), clock: c)
        await settle(light.store)
        push(light.store, 90_000_000, day: "d2")
        XCTAssertEqual(light.store.heavySegments(of: "r"), 5)
    }

    // MARK: Rework 2 — thresholds and tolerance boundaries on production-format windows

    private func countsAfterOneWindow(utilization: Double) async throws -> (heavy: Int, usage: Int) {
        let f = try open(primeapeSave(count: 5), clock: clock())
        await settle(f.store)
        feed(f.store, [win(t0, utilization)])
        push(f.store, 10)
        return (f.store.heavySegments(of: "r"), f.store.usageSegments(of: "r"))
    }

    func test_Given_WindowsAt49And50And51Percent_When_APrimeapeUsesTokensInEach_Then_Only50And51CountAsHeavyAndTheUsageCountIsOneEachTime() async throws {
        let below = try await countsAfterOneWindow(utilization: 49)
        let exact = try await countsAfterOneWindow(utilization: 50)
        let above = try await countsAfterOneWindow(utilization: 51)
        XCTAssertEqual(below.heavy, 5, "49% is not heavy")
        XCTAssertEqual(exact.heavy, 6, "exactly 50% is heavy")
        XCTAssertEqual(above.heavy, 6, "51% is heavy")
        XCTAssertEqual([below.usage, exact.usage, above.usage], [1, 1, 1], "heavy eligibility does not touch the plain counter")
    }

    func test_Given_ACountedWindowAndAResetThatDriftsByPlusOrMinus20Minutes_When_TokensKeepComing_Then_ItIsTheSameSegment() async throws {
        for drift in [20.0, -20.0] {
            let c = clock(at: t0.addingTimeInterval(hour))
            let f = try open(stantlerSave(count: 5), clock: c)
            await settle(f.store)
            feed(f.store, [win(t0, 10)])
            push(f.store, 10)
            XCTAssertEqual(f.store.usageSegments(of: "r"), 6, "drift \(drift)")
            feed(f.store, [win(t0.addingTimeInterval(drift * 60), 10)])
            push(f.store, 20)
            XCTAssertEqual(f.store.usageSegments(of: "r"), 6, "a reset \(drift) minutes off is not a new window")
        }
    }

    func test_Given_ACountedWindowStartingAtS_When_TheNextWindowStartsExactlyFiveHoursLater_Then_ItCountsOnce() async throws {
        let c = clock()
        let f = try open(stantlerSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [win(t0, 10)])
        push(f.store, 10)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(5 * hour + 60)
        feed(f.store, [win(t0.addingTimeInterval(5 * hour), 10)])
        push(f.store, 20)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 7)
        push(f.store, 30)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 7)
    }

    func test_Given_AFallbackSegmentStartedAtT_When_AUseComesAtExactlyT5hAndOneSecondEarlier_Then_OnlyTheExactBoundaryOpensANewSegment() async throws {
        for (offset, expected) in [(5 * hour - 1, 6), (5 * hour, 7)] {
            let c = clock(at: t0)
            let f = try open(stantlerSave(count: 5), clock: c)
            await settle(f.store)
            push(f.store, 10)
            XCTAssertEqual(f.store.usageSegments(of: "r"), 6)
            c.date = t0.addingTimeInterval(offset)
            push(f.store, 20)
            XCTAssertEqual(f.store.usageSegments(of: "r"), expected, "use at T + \(offset)s")
        }
    }

    func test_Given_ACountedSessionWindow_When_ARefreshCarriesOnlyAWeeklyWindowBeforeItEnds_Then_TheKnownSessionWindowIsKept() async throws {
        let c = clock()
        let f = try open(stantlerSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [win(t0, 10)])
        push(f.store, 10)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6)
        c.date = t0.addingTimeInterval(4 * hour + 40 * 60)
        feed(f.store, [weekly(t0, 10)])
        push(f.store, 20)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6, "the session window is still the known one: no fallback segment opens 20 minutes before it ends")
        c.date = t0.addingTimeInterval(5 * hour + 120)
        feed(f.store, [weekly(t0, 10), win(t0.addingTimeInterval(5 * hour), 10)])
        push(f.store, 30)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 7)
    }

    func test_Given_AFallbackUseAndARealWindowResetting1230_When_AnAnomalousResetMoreThanFiveHoursAheadIsSeenAt0906_Then_NoSegmentIsAddedBeyondTheRealWindows() async throws {
        let c = clock(at: t0)   // 09:00
        let f = try open(stantlerSave(count: 5), clock: c)
        await settle(f.store)
        push(f.store, 10)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6, "no window yet: the fallback segment")
        c.date = t0.addingTimeInterval(5 * 60)   // 09:05
        feed(f.store, [session(iso(cal(2026, 12, 1, 12, 30)), 10)])
        push(f.store, 20)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6, "the real window 07:30-12:30 is the same 5 hours as the fallback")
        c.date = t0.addingTimeInterval(6 * 60)   // 09:06
        feed(f.store, [session(iso(cal(2026, 12, 1, 18, 5)), 10)])   // 8h59m ahead: not a window that can exist
        push(f.store, 30)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 6, "an anomalous reset is ignored")
        c.date = cal(2026, 12, 1, 12, 31)
        feed(f.store, [session(iso(cal(2026, 12, 1, 17, 30)), 10)])
        push(f.store, 40)
        XCTAssertEqual(f.store.usageSegments(of: "r"), 7, "the next real window still counts")
    }

    func test_Given_OnlyAnAnomalousSessionResetMoreThanFiveHoursAhead_When_APrimeapeUsesTokens_Then_TheTokenFallbackDecidesAndTheWindowsUtilizationIsIgnored() async throws {
        let c = clock(at: t0)
        let f = try open(primeapeSave(count: 5), clock: c)
        await settle(f.store)
        feed(f.store, [session(iso(t0.addingTimeInterval(12 * hour)), 80)])
        push(f.store, 10)
        XCTAssertEqual(f.store.heavySegments(of: "r"), 5, "80% of a window that cannot exist is not heavy; 10 tokens are not either")
        XCTAssertEqual(f.store.usageSegments(of: "r"), 1, "the token fallback still counts the use")
        c.date = t0.addingTimeInterval(hour)
        push(f.store, 120_000_000)
        XCTAssertEqual(f.store.heavySegments(of: "r"), 6, "120M tokens in the fallback segment are heavy")
        XCTAssertEqual(f.store.usageSegments(of: "r"), 1)
    }

    private func runSteps(windowFirst: Bool) async throws -> (usage: Int, heavy: Int) {
        let c = clock()
        let f = try open(primeapeSave(count: 5), clock: c)
        await settle(f.store)
        // (clock offset, window start offset + utilization or nil, total tokens)
        let steps: [(TimeInterval, (TimeInterval, Double)?, Int)] = [
            (60, (0, 60), 10), (hour, (5 * 60, 70), 20), (5 * hour + 60, (5 * hour, 40), 30), (6 * hour, (5 * hour, 55), 40),
            (7 * hour, nil, 50), (10 * hour + 120, (10 * hour, 20), 60), (11 * hour, nil, 70),
        ]
        for (at, window, total) in steps {
            c.date = t0.addingTimeInterval(at)
            if windowFirst, let window { feed(f.store, [win(t0.addingTimeInterval(window.0), window.1)]) }
            push(f.store, total)
            if !windowFirst, let window { feed(f.store, [win(t0.addingTimeInterval(window.0), window.1)]) }
        }
        return (f.store.usageSegments(of: "r"), f.store.heavySegments(of: "r"))
    }

    func test_Given_TheSameTokenUpdatesAndWindowRecordings_When_RunWindowFirstAndUpdateFirst_Then_TheCountersAreIdentical() async throws {
        let windowFirst = try await runSteps(windowFirst: true)
        let updateFirst = try await runSteps(windowFirst: false)
        XCTAssertEqual(windowFirst.usage, 3, "three real windows (a primeape starts at 0)")
        XCTAssertEqual(windowFirst.heavy, 7, "only the 60% window and the window that reaches 55% are heavy: 5 + 2")
        XCTAssertEqual(updateFirst.usage, windowFirst.usage)
        XCTAssertEqual(updateFirst.heavy, windowFirst.heavy)
    }

    // MARK: Rework 1 — heavy threshold scales with the growth difficulty (AC3)

    private func heavyAfter(tokens: Int, difficulty: Double) async throws -> Int {
        let clock = ClockBox(); clock.date = t0
        let f = try open(primeapeSave(count: 5), clock: clock, growthDifficulty: difficulty)
        XCTAssertEqual(f.store.growthDifficulty, difficulty)
        await settle(f.store)
        push(f.store, tokens)
        return f.store.heavySegments(of: "r")
    }

    func test_Given_GrowthDifficultyHalf_When_ASegmentUses60MAnd40M_Then_Only60MCounts() async throws {
        let sixty = try await heavyAfter(tokens: 60_000_000, difficulty: 0.5)
        let forty = try await heavyAfter(tokens: 40_000_000, difficulty: 0.5)
        XCTAssertEqual(sixty, 6)
        XCTAssertEqual(forty, 5)
    }

    func test_Given_GrowthDifficultyTwo_When_ASegmentUses150MAnd250M_Then_Only250MCounts() async throws {
        let small = try await heavyAfter(tokens: 150_000_000, difficulty: 2.0)
        let big = try await heavyAfter(tokens: 250_000_000, difficulty: 2.0)
        XCTAssertEqual(small, 5)
        XCTAssertEqual(big, 6)
    }

    func test_Given_DifficultyOne_When_ASegmentUsesExactly100MAnd99999999_Then_Only100MCounts() async throws {
        let exact = try await heavyAfter(tokens: 100_000_000, difficulty: 1.0)
        let below = try await heavyAfter(tokens: 99_999_999, difficulty: 1.0)
        XCTAssertEqual(exact, 6)
        XCTAssertEqual(below, 5)
    }

    // MARK: Rework 1 — the Peat Block row never evolves by level (AC4 / AC6)

    func test_Given_UrsaringOnAFullMoonNightWithAndWithoutAPeatBlockInTheBag_When_ItLevelsUp_Then_ItNeverEvolves() async throws {
        for peat in [0, 1] {
            let clock = ClockBox(); clock.date = cal(2025, 1, 13, 22)
            let f = try open(ursaringSave(peat: peat), clock: clock)
            let s = f.store
            await settle(s)
            push(s, oneLevel(40, 217) + oneLevel(41, 217))
            let leveled = await waitUntil { (s.state.party[0].mon?.profile?.level ?? 0) >= 42 }
            XCTAssertTrue(leveled, "peat \(peat)")
            await quiet()
            XCTAssertEqual(rep(s), 217, "peat \(peat)")
            XCTAssertEqual(s.itemCount(.peatBlock), peat)
        }
        let clock = ClockBox(); clock.date = cal(2025, 1, 13, 22)
        let max = try open(save(party: [mon("u", path: ursaring, level: 100)], rep: "u", inventory: ["peat-block": 1]), clock: clock)
        await settle(max.store)
        push(max.store, 5)
        await quiet()
        XCTAssertEqual(rep(max.store), 217, "Lv.100 re-check does not use the Peat Block row")
    }

    // MARK: Rework 1 — progress (AC5)

    func test_Given_OneBisharpAndTwoPichuReleased_When_ReadingBisharpsProgress_Then_OneOfThree() throws {
        let f = try open(save(party: [mon("bi", path: bisharp, level: 5)], rep: "bi",
                              boxMons: [monBody("ki", path: [624, 625, 983], level: 60), monBody("b1", path: bisharp, level: 5),
                                        monBody("p1", path: [172], level: 5), monBody("p2", path: [172], level: 5)]))
        let s = f.store
        for id in ["b1", "p1", "p2"] { XCTAssertTrue(s.release(slotID: id)) }
        XCTAssertEqual(s.evolutionProgress(of: "bi", toward: 983), EvolutionProgress(current: 1, goal: 3))
    }

    func test_Given_CountersPastTheirGoals_When_ReadingProgress_Then_NeverMoreThanTheGoal() throws {
        let f = try open(save(party: [mon("bi", path: bisharp, level: 5), mon("st", path: stantler, level: 5, extra: #","usageSegments":25,"usageSegmentKey":"\#(oldKey)""#),
                                      mon("pr", path: primeape, level: 5, extra: #","heavySegments":30,"heavySegmentKey":"\#(oldKey)""#)], rep: "bi",
                              boxMons: [monBody("ki", path: [624, 625, 983], level: 60), monBody("wy", path: [234, 899], level: 50),
                                        monBody("an", path: [56, 57, 979], level: 50)],
                              extraState: #","releasedBySpecies":{"625":5}"#))
        let s = f.store
        XCTAssertEqual(s.evolutionProgress(of: "bi", toward: 983), EvolutionProgress(current: 3, goal: 3))
        XCTAssertEqual(s.evolutionProgress(of: "st", toward: 899), EvolutionProgress(current: 20, goal: 20))
        XCTAssertEqual(s.evolutionProgress(of: "pr", toward: 979), EvolutionProgress(current: 20, goal: 20))
    }

    // MARK: Rework 1 — the moon is the true full moon (AC4)

    private func seoulNight(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 22) -> (Date, Calendar) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return (c.date(from: DateComponents(year: y, month: m, day: d, hour: h))!, c)
    }

    private func isFullMoonNightInSeoul(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 22) -> Bool {
        let (date, c) = seoulNight(y, m, d, h)
        return MoonPhase.isFullMoonNight(date, calendar: c)
    }

    func test_Given_TrueFullMoon2026Jan3At1903KST_When_AskingNights_Then_Jan2To4AreFullMoonNightsAndJan1AndJan5AreNot() {
        for d in [2, 3, 4] { XCTAssertTrue(isFullMoonNightInSeoul(2026, 1, d), "Jan \(d)") }
        for d in [1, 5] { XCTAssertFalse(isFullMoonNightInSeoul(2026, 1, d), "Jan \(d)") }
    }

    func test_Given_TrueFullMoon2026Mar3At2037KST_When_AskingNights_Then_Mar2To4AreFullMoonNightsAndMar1AndMar5AreNot() {
        for d in [2, 3, 4] { XCTAssertTrue(isFullMoonNightInSeoul(2026, 3, d), "Mar \(d)") }
        for d in [1, 5] { XCTAssertFalse(isFullMoonNightInSeoul(2026, 3, d), "Mar \(d)") }
    }

    func test_Given_TrueFullMoon2026Dec24At0128UTC_When_AskingNights_Then_Dec23To25AreFullMoonNightsAndDec22AndDec26AreNot() {
        for d in [23, 24, 25] { XCTAssertTrue(isFullMoonNightInSeoul(2026, 12, d), "Dec \(d)") }
        for d in [22, 26] { XCTAssertFalse(isFullMoonNightInSeoul(2026, 12, d), "Dec \(d)") }
    }

    private func localNight(_ zone: String, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 22) -> Bool {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return MoonPhase.isFullMoonNight(c.date(from: DateComponents(year: y, month: m, day: d, hour: h))!, calendar: c)
    }

    // Each case is a full moon whose exact instant (Meeus with every term) lies within a few hours of a local midnight, so dropping one
    // correction term moves a +-1 day edge. Expected nights come from the exact table; 22:00 local is always night.

    func test_Given_FullMoonsWhoseLocalDateHangsOnTheESinMTerm_When_AskingTheEdgeNights_Then_TheExactTableAnswers() {
        XCTAssertTrue(localNight("Asia/Seoul", 2026, 7, 28), "full 2026-07-29 23:35 KST: the day before")
        XCTAssertFalse(localNight("Asia/Seoul", 2026, 7, 31))
        XCTAssertTrue(localNight("America/Los_Angeles", 2026, 8, 26), "full 2026-08-27 21:18 PDT: the day before")
        XCTAssertFalse(localNight("America/Los_Angeles", 2026, 8, 29))
        XCTAssertTrue(localNight("UTC", 2026, 4, 3), "full 2026-04-02 02:11 UTC: the day after")
        XCTAssertFalse(localNight("UTC", 2026, 3, 31))
        XCTAssertTrue(localNight("Europe/Berlin", 2027, 2, 22), "full 2027-02-21 00:23 CET: the day after")
        XCTAssertFalse(localNight("Europe/Berlin", 2027, 2, 19))
    }

    func test_Given_AFullMoonWithin6MinutesOfLocalMidnightThatHangsOnTheSin2MPrimeTerm_When_AskingTheEdgeNights_Then_TheExactTableAnswers() {
        XCTAssertTrue(localNight("Asia/Seoul", 2026, 11, 23), "full 2026-11-24 23:53 KST: the day before")
        XCTAssertFalse(localNight("Asia/Seoul", 2026, 11, 26))
        XCTAssertTrue(localNight("Asia/Seoul", 2026, 11, 24))
        XCTAssertTrue(localNight("Asia/Seoul", 2026, 11, 25))
    }

    func test_Given_AFullMoonWithin4MinutesOfLocalMidnightThatHangsOnTheSin2FTerm_When_AskingTheEdgeNights_Then_TheExactTableAnswers() {
        XCTAssertTrue(localNight("UTC", 2026, 6, 28), "full 2026-06-29 23:56 UTC: the day before")
        XCTAssertFalse(localNight("UTC", 2026, 7, 1))
        XCTAssertTrue(localNight("UTC", 2026, 6, 29))
        XCTAssertTrue(localNight("UTC", 2026, 6, 30))
    }

    func test_Given_TrueFullMoon2026Sep27At0148KST_When_AskingNights_Then_Sep26To28AreFullMoonNightsAndSep25AndSep29AreNot() {
        for d in [26, 27, 28] { XCTAssertTrue(isFullMoonNightInSeoul(2026, 9, d), "Sep \(d)") }
        for d in [25, 29] { XCTAssertFalse(isFullMoonNightInSeoul(2026, 9, d), "Sep \(d)") }
    }
}
