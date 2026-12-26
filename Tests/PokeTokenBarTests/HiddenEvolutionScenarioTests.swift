import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #68 (hidden evolution conditions: friendship, time of day, move levels, party, gender and stats;
// the evolution section of the detail view; D8, D16, D18, D23, D24, D36, D42).
// Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (new; see report):
//   Core/HiddenEvolutions.swift   (data only, generated once from PokeAPI; header comment says how)
//     enum HiddenEvolutionCategory: CaseIterable { case friendship, timeOfDay, move, party, genderStats }   // hint categories
//       func hint(_ language: AppLanguage) -> String              // one line, every language non-empty, distinct per category
//     enum StatsComparison { case attackGreater, defenseGreater, equal }                    // physical Attack vs Defense of the individual
//     struct HiddenEvolution: Equatable, Sendable   // memberwise init, every field has a default (nil / false) so `HiddenEvolution(to: 25, friendship: true)` compiles
//       var to: Int
//       var minLevel: Int? = nil              // level-up threshold. For a move row: the level the species learns the move (latest main-series generation)
//       var friendship: Bool = false          // friendship >= 6 required
//       var timeOfDay: EvolutionTimeOfDay? = nil          // (EvolutionTimeOfDay is #65's: day = 06:00..<18:00 local)
//       var move: String? = nil               // PokeAPI move name, e.g. "mimic"
//       var partySpecies: Int? = nil          // another party individual of this species (#223 Remoraid)
//       var partyType: PokemonType? = nil     // another party individual with this type (.fairy, .dark)
//       var gender: PokemonGender? = nil
//       var stats: StatsComparison? = nil
//       var shed: Bool = false                // the extra Shedinja edge: spawns in an empty party slot, else in the first box with room (D60) when the main Nincada edge fires
//       var category: HiddenEvolutionCategory { get }   // friendship if friendship; else move if move; else party if partySpecies/partyType/shed;
//                                                       // else genderStats if gender/stats; else timeOfDay
//       func conditionText(_ language: AppLanguage) -> String   // the revealed condition, every language non-empty
//     enum HiddenEvolutions { static let table: [Int: [HiddenEvolution]]; static func edges(from: Int) -> [HiddenEvolution] }
//       // species 1...1025 plain forms only; the D42 species and the D24 next-piece species have NO entries; plain level / item rows are not repeated here
//   Core/CompanionModel.swift
//     MonState.friendship: Int            // save key "friendship"; absent / non-number -> 0; sanitized into 0...10 by SaveTransfer.sanitized
//     CompanionState.friendshipDate: String?   // save key "friendshipDate": the todayDate on which the day's friendship was granted (nil = never)
//   Core/CompanionStore.swift (an extension is fine)
//     func friendship(of instanceID: String) -> Int      // party or box individual; 0 when unknown
//       // On an update that adds tokens (delta > 0) while todayDate != state.friendshipDate: representative +2, other PARTY individuals +1
//       // (never boxes, never eggs), each capped at 10, then friendshipDate = todayDate. A new day with 0 tokens grants nothing.
//     Level evolution (evolveByLevel and the Exp. Share path) additionally applies HiddenEvolutions on a level-up (or at Lv.100 on the next update):
//       friendship rows need friendship >= 6 (any individual, representative or not); a row with timeOfDay needs the representative and the
//       clock time of day; party rows look at the OTHER party individuals' current species / types (SpeciesTypes), never the box;
//       an Everstone blocks all of it; a row with `shed` additionally creates a Shedinja in an empty party slot or, with a full party, the first box with room (D60). The planned path (hatch roll)
//       is not used for hidden or item branches (D8). Nymphia (#700: friendship + fairy in party) wins over Espeon / Umbreon.
//     struct EvolutionRow: Equatable { let speciesID: Int; let condition: EvolutionCondition }
//     enum EvolutionCondition: Equatable { case level(Int); case item(EvolutionItem, inBag: Bool); case trade
//                                          case hidden(HiddenEvolutionCategory); case revealed(HiddenEvolution) }
//     struct EvolutionSection: Equatable { let rows: [EvolutionRow]; let holdsEverstone: Bool }   // rows ascending by speciesID
//     func evolutionSection(for instanceID: String) -> EvolutionSection?
//       // party or box individual; nil for an egg, an unknown id, or a species without any next evolution (the view hides the section).
//       // level rows from SpeciesGrowth, item rows from ItemEvolutions (inBag = itemCount >= 1), a trade row for each trade-only evolution
//       // (Onix, Graveler, Kadabra, ...; data is the implementer's), a hidden row from HiddenEvolutions: `.revealed(edge)` when
//       // state.ownsSpecies(edge.to), otherwise `.hidden(edge.category)`.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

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
    4: line(4, node(4, [node(5, [node(6)])])),
    172: line(172, node(172, [node(25, [node(26)])])),
    175: line(175, node(175, [node(176, [node(468)])])),
    133: line(133, node(133, [node(134), node(135), node(136), node(196), node(197), node(470), node(471), node(700)])),
    173: line(173, node(173, [node(35, [node(36)])])),
    261: line(261, node(261, [node(262)])),
    696: line(696, node(696, [node(697)])),
    698: line(698, node(698, [node(699)])),
    439: line(439, node(439, [node(122)])),
    761: line(761, node(761, [node(762, [node(763)])])),
    203: line(203, node(203, [node(981)])),
    206: line(206, node(206, [node(982)])),
    458: line(458, node(458, [node(226)])),
    223: line(223, node(223, [node(224)])),
    674: line(674, node(674, [node(675)])),
    290: line(290, node(290, [node(291), node(292)])),
    415: line(415, node(415, [node(416)])),
    757: line(757, node(757, [node(758)])),
    236: line(236, node(236, [node(106), node(107), node(237)])),
    921: line(921, node(921, [node(922, [node(923)])])),
    686: line(686, node(686, [node(687)])),
    95: line(95, node(95, [node(208)])),
    840: line(840, node(840, [node(841), node(842), node(1011, [node(1019)])])),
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

private func at(_ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
}

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
/// Raw tokens that take an individual of `species` from `level` to `level + 1` exactly.
private func oneLevel(_ level: Int, _ species: Int) -> Int { start(level + 1, species) - start(level, species) }

/// Individual at the start of `level`. Neutral nature on purpose (stats comparisons). `held`: raw "heldItem" value, `friendship`: raw key (nil = key absent).
private func monBody(_ id: String, path: [Int], planned: [Int]? = nil, level: Int, gender: String = "male", held: String? = nil,
                     friendship: String? = nil, attackIV: Int = 2, defenseIV: Int = 3) -> String {
    let planned = planned ?? path
    let exp = start(level, path.last!)
    let heldKey = held.map { #","heldItem":\#($0)"# } ?? ""
    let friendKey = friendship.map { #","friendship":\#($0)"# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"hardy"\#(heldKey)\#(friendKey),"profile":{"instanceID":"\#(id)","seed":42,"gender":"\#(gender)","ivs":{"hp":1,"attack":\#(attackIV),"defense":\#(defenseIV),"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func mon(_ id: String, path: [Int], planned: [Int]? = nil, level: Int, gender: String = "male", held: String? = nil,
                 friendship: Int? = nil, attackIV: Int = 2, defenseIV: Int = 3) -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, planned: planned, level: level, gender: gender, held: held, friendship: friendship.map(String.init), attackIV: attackIV, defenseIV: defenseIV))}"#
}
private func egg(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }

/// `friendshipDate: "d1"` (default) means today's friendship was already granted, so level-up tests are not disturbed by the daily grant.
private func save(party: [String], rep: String, boxMons: [String] = [], inventory: [String: Int] = [:], used: Int = 0,
                  expShare: Bool = false, friendshipDate: String? = "d1") -> String {
    var inv = inventory
    if expShare { inv["expShare"] = 1 }
    let invJSON = inv.sorted { $0.key < $1.key }.map { #""\#($0.key)":\#($0.value)"# }.joined(separator: ",")
    let dateKey = friendshipDate.map { #","friendshipDate":"\#($0)""# } ?? ""
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[],"inventory":{\#(invJSON)}\#(expShare ? #","expShareEnabled":true"# : "")\#(dateKey)}"#
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private func edge(_ from: Int, _ to: Int) -> HiddenEvolution? { HiddenEvolutions.edges(from: from).first { $0.to == to } }

@MainActor
final class HiddenEvolutionScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hidden-evo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func launch(file: URL, clock: ClockBox = ClockBox()) throws -> CompanionStore {
        let suite = "hidden-evo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: Provider(), clock: { clock.date }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, clock: ClockBox = ClockBox()) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try launch(file: file, clock: clock), file)
    }

    private func push(_ s: CompanionStore, _ total: Int, date: String = "d1") {
        s.update(todayTokensByProvider: ["t": total], todayDate: date, monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
    }

    /// Time for a "does not happen" assertion to have had its chance.
    private func quiet() async { try? await Task.sleep(nanoseconds: 150_000_000) }

    private func party(_ s: CompanionStore, _ i: Int) -> MonState? { s.state.party[i].mon }

    /// Representative `path.last` (id "r") at `level` takes exactly one level-up at `hour`; returns the store after the dust settles.
    private func repLevelUp(path: [Int], planned: [Int]? = nil, level: Int, gender: String = "male", held: String? = nil,
                            friendship: Int = 0, hour: Int = 10, others: [String] = [], boxMons: [String] = [],
                            attackIV: Int = 2, defenseIV: Int = 3) async throws -> CompanionStore {
        let clock = ClockBox(); clock.date = at(hour)
        let f = try open(save(party: [mon("r", path: path, planned: planned, level: level, gender: gender, held: held,
                                          friendship: friendship, attackIV: attackIV, defenseIV: defenseIV)] + others,
                              rep: "r", boxMons: boxMons), clock: clock)
        let s = f.store
        await settle(s)
        push(s, oneLevel(level, path.last!))
        let leveled = await waitUntil { s.state.party.first?.mon?.profile?.level == level + 1 }
        XCTAssertTrue(leveled, "the level-up itself happened")
        await quiet()
        return s
    }

    private func rep(_ s: CompanionStore) -> Int? { s.state.party[0].mon?.currentID }

    // MARK: AC1 — friendship grows on token days

    func test_Given_RepPichuPartyEeveeBoxedTogepi_When_TokensAreUsedTwiceOnDay1ThenOnDay2_Then_2_1_0_Then_4_2_0() throws {
        let f = try open(save(party: [mon("pi", path: [172], level: 5), mon("ee", path: [133], level: 5)], rep: "pi",
                              boxMons: [monBody("to", path: [175], level: 5)], friendshipDate: nil))
        let s = f.store
        push(s, 0)
        XCTAssertEqual([s.friendship(of: "pi"), s.friendship(of: "ee"), s.friendship(of: "to")], [0, 0, 0], "a day without tokens grants nothing")
        push(s, 100)
        XCTAssertEqual([s.friendship(of: "pi"), s.friendship(of: "ee"), s.friendship(of: "to")], [2, 1, 0])
        push(s, 250)
        XCTAssertEqual([s.friendship(of: "pi"), s.friendship(of: "ee"), s.friendship(of: "to")], [2, 1, 0], "not twice on one day")
        push(s, 0, date: "d2")
        XCTAssertEqual([s.friendship(of: "pi"), s.friendship(of: "ee"), s.friendship(of: "to")], [2, 1, 0], "a new day without tokens grants nothing")
        push(s, 100, date: "d2")
        XCTAssertEqual([s.friendship(of: "pi"), s.friendship(of: "ee"), s.friendship(of: "to")], [4, 2, 0])
    }

    func test_Given_FriendshipsAt9And9And10_When_ADayOfTokensArrives_Then_ItStopsAtTen() throws {
        let f = try open(save(party: [mon("a", path: [172], level: 5, friendship: 9), mon("b", path: [133], level: 5, friendship: 9),
                                      mon("c", path: [175], level: 5, friendship: 10)], rep: "a", friendshipDate: nil))
        let s = f.store
        push(s, 100)
        XCTAssertEqual([s.friendship(of: "a"), s.friendship(of: "b"), s.friendship(of: "c")], [10, 10, 10])
        push(s, 50, date: "d2")
        XCTAssertEqual([s.friendship(of: "a"), s.friendship(of: "b"), s.friendship(of: "c")], [10, 10, 10])
    }

    func test_Given_FriendshipGrantedOnDay1_When_TheAppIsReopenedAndTokensArriveOnDay1AndThenDay2_Then_ItIsKeptAndNotGrantedTwice() throws {
        let f = try open(save(party: [mon("pi", path: [172], level: 5), mon("ee", path: [133], level: 5)], rep: "pi", friendshipDate: nil))
        push(f.store, 100)
        let reopened = try launch(file: f.file)
        XCTAssertEqual([reopened.friendship(of: "pi"), reopened.friendship(of: "ee")], [2, 1], "persisted")
        push(reopened, 400)
        XCTAssertEqual([reopened.friendship(of: "pi"), reopened.friendship(of: "ee")], [2, 1], "the same day stays granted after reopening")
        push(reopened, 100, date: "d2")
        XCTAssertEqual([reopened.friendship(of: "pi"), reopened.friendship(of: "ee")], [4, 2])
    }

    // MARK: AC2 — friendship evolution on a level-up

    func test_Given_RepPichuFriendship6_When_ItLevelsUp_Then_Pikachu() async throws {
        let s = try await repLevelUp(path: [172], planned: [172, 25, 26], level: 5, friendship: 6)
        XCTAssertEqual(rep(s), 25)
        XCTAssertEqual(party(s, 0)?.pathIDs, [172, 25])
    }

    func test_Given_RepPichuFriendship5_When_ItLevelsUp_Then_StillPichu() async throws {
        let s = try await repLevelUp(path: [172], planned: [172, 25, 26], level: 5, friendship: 5)
        XCTAssertEqual(rep(s), 172)
    }

    func test_Given_RepTogepiFriendship6AndAnotherTogepiAt0_When_EachLevelsUp_Then_OnlyTheFriendlyOneBecomesTogetic() async throws {
        let friendly = try await repLevelUp(path: [175], planned: [175, 176, 468], level: 5, friendship: 6)
        XCTAssertEqual(rep(friendly), 176)
        let cold = try await repLevelUp(path: [175], planned: [175, 176, 468], level: 5, friendship: 0)
        XCTAssertEqual(rep(cold), 175)
    }

    func test_Given_RepPichuFriendship6_When_TokensArriveWithoutALevelUp_Then_StillPichu() async throws {
        let f = try open(save(party: [mon("r", path: [172], level: 5, friendship: 6)], rep: "r"))
        await settle(f.store)
        push(f.store, 10)
        await quiet()
        XCTAssertEqual(rep(f.store), 172, "friendship alone is not enough, it needs a level-up")
    }

    func test_Given_NonRepPichuFriendship6AndTheExpShare_When_ItLevelsUp_Then_PikachuAndTheRepresentativeIsUntouched() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pi", path: [172], planned: [172, 25, 26], level: 5, friendship: 6)],
                              rep: "bulb", expShare: true))
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(5, 172))
        let evolved = await waitUntil { self.party(s, 1)?.currentID == 25 }
        XCTAssertTrue(evolved, "friendship evolution needs no representative (Exp. Share levels it up)")
        XCTAssertEqual(party(s, 0)?.currentID, 1)
    }

    func test_Given_NonRepPichuFriendship5AndTheExpShare_When_ItLevelsUp_Then_StillPichu() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pi", path: [172], level: 5, friendship: 5)], rep: "bulb", expShare: true))
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(5, 172))
        let leveled = await waitUntil { self.party(s, 1)?.profile?.level == 6 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(party(s, 1)?.currentID, 172)
    }

    func test_Given_RepPikachuAtFriendship10_When_ItLevelsUp_Then_StillPikachuBecauseRaichuNeedsAStone() async throws {
        let s = try await repLevelUp(path: [172, 25], planned: [172, 25, 26], level: 20, friendship: 10)
        XCTAssertEqual(rep(s), 25)
    }

    func test_Given_RepEeveeWhoseHatchPlanWasVaporeonAtFriendship5_When_ItLevelsUp_Then_StillEeveeNotTheStoneBranch() async throws {
        let s = try await repLevelUp(path: [133], planned: [133, 134], level: 10, friendship: 5)
        XCTAssertEqual(rep(s), 133, "a plain level-up never takes an item branch (D8)")
    }

    // MARK: AC3 — time of day

    func test_Given_RepEeveeFriendship6_When_ItLevelsUpAt10AndAt22_Then_EspeonThenUmbreon() async throws {
        let day = try await repLevelUp(path: [133], planned: [133, 134], level: 10, friendship: 6, hour: 10)
        XCTAssertEqual(rep(day), 196)
        let night = try await repLevelUp(path: [133], planned: [133, 135], level: 10, friendship: 6, hour: 22)
        XCTAssertEqual(rep(night), 197, "the hatch plan does not decide hidden branches")
    }

    func test_Given_RepEeveeFriendship5_When_ItLevelsUpByDayOrNight_Then_StillEevee() async throws {
        let day = try await repLevelUp(path: [133], level: 10, friendship: 5, hour: 10)
        XCTAssertEqual(rep(day), 133)
        let night = try await repLevelUp(path: [133], level: 10, friendship: 5, hour: 22)
        XCTAssertEqual(rep(night), 133)
    }

    func test_Given_ANonRepEeveeFriendship6AndTheExpShare_When_ItLevelsUpByDay_Then_StillEevee() async throws {
        let clock = ClockBox(); clock.date = at(10)
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("ee", path: [133], level: 10, friendship: 6)], rep: "bulb", expShare: true), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(10, 133))
        let leveled = await waitUntil { self.party(s, 1)?.profile?.level == 11 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(party(s, 1)?.currentID, 133, "a time-of-day condition needs the representative")
    }

    func test_Given_RepTyrunt38_When_ItReaches39ByDayOrByNight_Then_TyrantrumOnlyByDay() async throws {
        let day = try await repLevelUp(path: [696], level: 38, hour: 10)
        XCTAssertEqual(rep(day), 697)
        let night = try await repLevelUp(path: [696], level: 38, hour: 22)
        XCTAssertEqual(rep(night), 696)
    }

    func test_Given_RepAmaura38_When_ItReaches39ByNightOrByDay_Then_AurorusOnlyByNight() async throws {
        let night = try await repLevelUp(path: [698], level: 38, hour: 23)
        XCTAssertEqual(rep(night), 699)
        let day = try await repLevelUp(path: [698], level: 38, hour: 12)
        XCTAssertEqual(rep(day), 698)
    }

    func test_Given_RepTyrunt37_When_ItReaches38ByDay_Then_StillTyrunt() async throws {
        let s = try await repLevelUp(path: [696], level: 37, hour: 10)
        XCTAssertEqual(rep(s), 696, "below the evolution level")
    }

    func test_Given_RepTyrunt38_When_TheClockIs0559_0600_1759_1800_Then_DayIsSixToEighteen() async throws {
        for (hour, minute, evolves) in [(5, 59, false), (6, 0, true), (17, 59, true), (18, 0, false)] {
            let clock = ClockBox(); clock.date = at(hour, minute)
            let f = try open(save(party: [mon("r", path: [696], level: 38)], rep: "r"), clock: clock)
            await settle(f.store)
            push(f.store, oneLevel(38, 696))
            _ = await waitUntil { f.store.state.party[0].mon?.profile?.level == 39 }
            await quiet()
            XCTAssertEqual(rep(f.store), evolves ? 697 : 696, "\(hour):\(minute)")
        }
    }

    // MARK: AC4 — move conditions become learn levels

    func test_Given_RepSteenee27_When_ItReaches28_Then_TsareenaAndBelowThatNot() async throws {
        let on = try await repLevelUp(path: [761, 762], planned: [761, 762, 763], level: 27)
        XCTAssertEqual(rep(on), 763, "Stomp is learned at 28")
        let below = try await repLevelUp(path: [761, 762], planned: [761, 762, 763], level: 26)
        XCTAssertEqual(rep(below), 762)
    }

    func test_Given_RepMimeJr31_When_ItReaches32_Then_MrMimeAndBelowThatNot() async throws {
        let on = try await repLevelUp(path: [439], level: 31)
        XCTAssertEqual(rep(on), 122, "Mimic is learned at 32 in the latest generation")
        let below = try await repLevelUp(path: [439], level: 30)
        XCTAssertEqual(rep(below), 439)
    }

    func test_Given_RepGirafarig31AndRepDunsparce31_When_EachReaches32_Then_FarigirafAndDudunsparce() async throws {
        let giraffe = try await repLevelUp(path: [203], level: 31)
        XCTAssertEqual(rep(giraffe), 981)
        let snake = try await repLevelUp(path: [206], level: 31)
        XCTAssertEqual(rep(snake), 982)
    }

    func test_Given_RepGirafarig30_When_ItReaches31_Then_StillGirafarig() async throws {
        let s = try await repLevelUp(path: [203], level: 30)
        XCTAssertEqual(rep(s), 203)
    }

    func test_Given_NonRepGirafarig31AndTheExpShare_When_ItReaches32_Then_FarigirafLikeALevelEvolution() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("gi", path: [203], level: 31)], rep: "bulb", expShare: true))
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(31, 203))
        let evolved = await waitUntil { self.party(s, 1)?.currentID == 981 }
        XCTAssertTrue(evolved)
    }

    // MARK: AC5 — party, gender, stats

    func test_Given_RepMantyke_When_ItLevelsUpWithAndWithoutARemoraidInTheParty_Then_MantineOnlyWithIt() async throws {
        let with = try await repLevelUp(path: [458], level: 10, others: [mon("re", path: [223], level: 10)])
        XCTAssertEqual(rep(with), 226)
        let without = try await repLevelUp(path: [458], level: 10, others: [mon("sq", path: [4], level: 10)])
        XCTAssertEqual(rep(without), 458)
    }

    func test_Given_RepMantykeAndARemoraidOnlyInTheBox_When_ItLevelsUp_Then_StillMantyke() async throws {
        let s = try await repLevelUp(path: [458], level: 10, boxMons: [monBody("re", path: [223], level: 10)])
        XCTAssertEqual(rep(s), 458, "the party condition looks at the party")
    }

    func test_Given_RepPancham31_When_ItReaches32WithADarkTypeInThePartyOrWithout_Then_PangoroOnlyWithIt() async throws {
        let with = try await repLevelUp(path: [674], level: 31, others: [mon("po", path: [261], level: 10)])
        XCTAssertEqual(rep(with), 675)
        let without = try await repLevelUp(path: [674], level: 31, others: [mon("sq", path: [4], level: 10)])
        XCTAssertEqual(rep(without), 674)
    }

    func test_Given_RepPancham30AndADarkTypeInTheParty_When_ItReaches31_Then_StillPancham() async throws {
        let s = try await repLevelUp(path: [674], level: 30, others: [mon("po", path: [261], level: 10)])
        XCTAssertEqual(rep(s), 674, "below Lv.32")
    }

    func test_Given_RepNincada19AndAnEmptyPartySlot_When_ItReaches20_Then_NinjaskAndShedinjaInTheNewSlot() async throws {
        let s = try await repLevelUp(path: [290], planned: [290, 291], level: 19)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(rep(s), 291)
        XCTAssertEqual(party(s, 1)?.currentID, 292)
        XCTAssertTrue(s.state.ownsSpecies(292), "registered in the Pokedex")
    }

    // D60: with a full party the Shedinja goes to the first box with room. The "party and every box full -> Ninjask only,
    // no Shedinja" case is covered by StorageFullScenarioTests.test_Given_PartyAndTheOnlyBoxFull_When_NincadaReachesLv20_Then_NoShedinjaAndNothingElseChanges.
    func test_Given_RepNincada19AndAFullPartyAndABoxWithRoom_When_ItReaches20_Then_NinjaskInThePartyAndShedinjaInTheBox() async throws {
        let others = (1...5).map { mon("o\($0)", path: [4], level: 3) }
        let s = try await repLevelUp(path: [290], planned: [290, 291], level: 19, others: others)
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(rep(s), 291)
        XCTAssertFalse(s.state.party.contains { $0.mon?.currentID == 292 })
        XCTAssertEqual(s.state.boxes[0].mons.map(\.currentID), [292], "the Shedinja lands in the first box")
        XCTAssertTrue(s.state.ownsSpecies(292), "registered in the Pokedex")
    }

    func test_Given_RepCombeeMaleAndFemale_When_EachReaches21_Then_VespiquenOnlyForTheFemale() async throws {
        let female = try await repLevelUp(path: [415], level: 20, gender: "female")
        XCTAssertEqual(rep(female), 416)
        let male = try await repLevelUp(path: [415], level: 20, gender: "male")
        XCTAssertEqual(rep(male), 415)
    }

    func test_Given_RepSalanditFemaleAndMale_When_EachReaches33_Then_SalazzleOnlyForTheFemale() async throws {
        let female = try await repLevelUp(path: [757], level: 32, gender: "female")
        XCTAssertEqual(rep(female), 758)
        let male = try await repLevelUp(path: [757], level: 32, gender: "male")
        XCTAssertEqual(rep(male), 757)
    }

    func test_Given_RepTyrogue19WithAttackAboveDefenseOrBelowOrEqual_When_ItReaches20_Then_HitmonleeHitmonchanHitmontop() async throws {
        let attack = try await repLevelUp(path: [236], level: 19, attackIV: 31, defenseIV: 0)
        XCTAssertEqual(rep(attack), 106)
        let defense = try await repLevelUp(path: [236], level: 19, attackIV: 0, defenseIV: 31)
        XCTAssertEqual(rep(defense), 107)
        let equal = try await repLevelUp(path: [236], level: 19, attackIV: 12, defenseIV: 12)
        XCTAssertEqual(rep(equal), 237)
    }

    func test_Given_RepTyrogue18_When_ItReaches19_Then_StillTyrogue() async throws {
        let s = try await repLevelUp(path: [236], level: 18, attackIV: 31, defenseIV: 0)
        XCTAssertEqual(rep(s), 236)
    }

    func test_Given_RepEeveeFriendship6AndAFairyInTheParty_When_ItLevelsUpByNightAndByDay_Then_SylveonBothTimes() async throws {
        let night = try await repLevelUp(path: [133], level: 10, friendship: 6, hour: 22, others: [mon("cl", path: [173, 35], level: 10)])
        XCTAssertEqual(rep(night), 700, "Sylveon beats Umbreon")
        let day = try await repLevelUp(path: [133], level: 10, friendship: 6, hour: 10, others: [mon("cl", path: [173, 35], level: 10)])
        XCTAssertEqual(rep(day), 700, "Sylveon beats Espeon")
    }

    func test_Given_RepEeveeFairyInThePartyButFriendship5_Or_FriendshipWithoutAFairy_When_ItLevelsUpAtNight_Then_StillEeveeThenUmbreon() async throws {
        let cold = try await repLevelUp(path: [133], level: 10, friendship: 5, hour: 22, others: [mon("cl", path: [173, 35], level: 10)])
        XCTAssertEqual(rep(cold), 133)
        let noFairy = try await repLevelUp(path: [133], level: 10, friendship: 6, hour: 22, others: [mon("sq", path: [4], level: 10)])
        XCTAssertEqual(rep(noFairy), 197)
    }

    // MARK: AC7 — failure paths and Lv.100

    func test_Given_RepPichuFriendship10HoldingAnEverstone_When_ItLevelsUpAndLaterTheStoneIsTakenBack_Then_PichuThenPikachuOnTheNextLevelUp() async throws {
        let f = try open(save(party: [mon("r", path: [172], planned: [172, 25, 26], level: 5, held: #""everstone""#, friendship: 10)], rep: "r"))
        let s = f.store
        await settle(s)
        push(s, oneLevel(5, 172))
        _ = await waitUntil { self.party(s, 0)?.profile?.level == 6 }
        await quiet()
        XCTAssertEqual(rep(s), 172)
        XCTAssertEqual(s.heldItem(of: "r"), .everstone)
        XCTAssertTrue(s.takeBackItem(from: "r"))
        push(s, oneLevel(5, 172) + oneLevel(6, 172))
        let evolved = await waitUntil { self.rep(s) == 25 }
        XCTAssertTrue(evolved)
    }

    func test_Given_EverstoneOnGirafarigAndOnATyruntByDay_When_TheyLevelUpIntoTheirEvolution_Then_NeitherEvolves() async throws {
        let giraffe = try await repLevelUp(path: [203], level: 31, held: #""everstone""#)
        XCTAssertEqual(rep(giraffe), 203)
        let tyrunt = try await repLevelUp(path: [696], level: 38, held: #""everstone""#, hour: 10)
        XCTAssertEqual(rep(tyrunt), 696)
    }

    func test_Given_Pawmo99AndInkay_When_EachReachesLv100AndTokensKeepComing_Then_NeitherEvolvesD42() async throws {
        let pawmo = try await repLevelUp(path: [921, 922], level: 99)
        XCTAssertEqual(rep(pawmo), 922)
        push(pawmo, 50_000_000_000)
        await quiet()
        XCTAssertEqual(rep(pawmo), 922, "Lv.100 and still no steps-walked evolution")
        let inkay = try await repLevelUp(path: [686], level: 99)
        XCTAssertEqual(rep(inkay), 686)
        push(inkay, 50_000_000_000)
        await quiet()
        XCTAssertEqual(rep(inkay), 686)
    }

    func test_Given_ASaveWithoutAFriendshipField_When_Opening_Then_ZeroForEveryone() throws {
        let f = try open(save(party: [mon("a", path: [172], level: 5), mon("b", path: [133], level: 5)], rep: "a",
                              boxMons: [monBody("c", path: [175], level: 5)], friendshipDate: nil))
        XCTAssertEqual([f.store.friendship(of: "a"), f.store.friendship(of: "b"), f.store.friendship(of: "c")], [0, 0, 0])
    }

    func test_Given_ImportedFriendshipsOfIntMaxMinusFiveAndAString_When_SanitizedAndADayOfTokensArrives_Then_InsideZeroToTenAndNoCrash() throws {
        let f = try open(save(party: [mon("a", path: [172], level: 5, friendship: Int.max), mon("b", path: [133], level: 5, friendship: -5),
                                      #"{"id":"c","mon":\#(monBody("c", path: [175], level: 5, friendship: #""banana""#))}"#],
                              rep: "a", friendshipDate: nil))
        let s = f.store
        XCTAssertEqual([s.friendship(of: "a"), s.friendship(of: "b"), s.friendship(of: "c")], [10, 0, 0], "clamped on the way in, a string reads as 0")
        push(s, 100)
        XCTAssertEqual([s.friendship(of: "a"), s.friendship(of: "b"), s.friendship(of: "c")], [10, 1, 1])
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(save(party: [mon("a", path: [172], level: 5, friendship: Int.max)], rep: "a").utf8))
        XCTAssertEqual(SaveTransfer.sanitized(state).party[0].mon?.friendship, 10)
        let negative = try JSONDecoder().decode(CompanionState.self, from: Data(save(party: [mon("a", path: [172], level: 5, friendship: -7)], rep: "a").utf8))
        XCTAssertEqual(SaveTransfer.sanitized(negative).party[0].mon?.friendship, 0)
    }

    func test_Given_RepPichuLv100Friendship6_When_ATokenUpdateArrives_Then_PikachuAtOnce() async throws {
        let f = try open(save(party: [mon("r", path: [172], planned: [172, 25, 26], level: 100, friendship: 6)], rep: "r"))
        await settle(f.store)
        push(f.store, 5)
        let evolved = await waitUntil { self.rep(f.store) == 25 }
        XCTAssertTrue(evolved, "no level-up can come at Lv.100 (D18)")
    }

    func test_Given_RepPichuLv100Friendship5_When_ATokenUpdateArrives_Then_StillPichu() async throws {
        let f = try open(save(party: [mon("r", path: [172], level: 100, friendship: 5)], rep: "r"))
        await settle(f.store)
        push(f.store, 5)
        await quiet()
        XCTAssertEqual(rep(f.store), 172)
    }

    func test_Given_RepEeveeLv100Friendship6_When_ANightUpdateArrives_Then_UmbreonAtOnce() async throws {
        let clock = ClockBox(); clock.date = at(22)
        let f = try open(save(party: [mon("r", path: [133], level: 100, friendship: 6)], rep: "r"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, 5)
        let evolved = await waitUntil { self.rep(s) == 197 }
        XCTAssertTrue(evolved, "night update at Lv.100")
    }

    func test_Given_RepEeveeLv100AtFriendship6AndAt4_When_ADayUpdateArrives_Then_EspeonOnlyForTheFriendlyOne() async throws {
        let clock = ClockBox(); clock.date = at(10)
        let friendly = try open(save(party: [mon("r", path: [133], level: 100, friendship: 6)], rep: "r"), clock: clock)
        await settle(friendly.store)
        push(friendly.store, 5)
        let evolved = await waitUntil { self.rep(friendly.store) == 196 }
        XCTAssertTrue(evolved)
        let cold = try open(save(party: [mon("r", path: [133], level: 100, friendship: 4)], rep: "r"), clock: clock)
        await settle(cold.store)
        push(cold.store, 5)
        await quiet()
        XCTAssertEqual(rep(cold.store), 133, "friendship 4 never evolves, not even at Lv.100")
    }

    // MARK: AC6 — the evolution section of the detail view

    func test_Given_Charmander_When_ReadingTheEvolutionSection_Then_OneLevelRowAndNoEverstoneLine() throws {
        let f = try open(save(party: [mon("c", path: [4], level: 5)], rep: "c"))
        let section = f.store.evolutionSection(for: "c")
        XCTAssertEqual(section?.rows, [EvolutionRow(speciesID: 5, condition: .level(16))])
        XCTAssertEqual(section?.holdsEverstone, false)
    }

    func test_Given_Pikachu_When_TheBagHasNoStoneThenOne_Then_TheItemRowSaysWhetherItIsInTheBag() throws {
        let without = try open(save(party: [mon("p", path: [172, 25], level: 20)], rep: "p"))
        XCTAssertEqual(without.store.evolutionSection(for: "p")?.rows, [EvolutionRow(speciesID: 26, condition: .item(.thunderStone, inBag: false))])
        let with = try open(save(party: [mon("p", path: [172, 25], level: 20)], rep: "p", inventory: ["thunder-stone": 1]))
        XCTAssertEqual(with.store.evolutionSection(for: "p")?.rows, [EvolutionRow(speciesID: 26, condition: .item(.thunderStone, inBag: true))])
    }

    func test_Given_Onix_When_ReadingTheEvolutionSection_Then_ATradeRow() throws {
        let f = try open(save(party: [mon("o", path: [95], level: 20)], rep: "o"))
        XCTAssertEqual(f.store.evolutionSection(for: "o")?.rows, [EvolutionRow(speciesID: 208, condition: .trade)])
    }

    func test_Given_AnUnregisteredEevee_When_ReadingTheSection_Then_ItemRowsAndHiddenRowsWithFriendshipHintsSortedBySpecies() throws {
        let f = try open(save(party: [mon("e", path: [133], level: 5)], rep: "e"))
        XCTAssertEqual(f.store.evolutionSection(for: "e")?.rows, [
            EvolutionRow(speciesID: 134, condition: .item(.waterStone, inBag: false)),
            EvolutionRow(speciesID: 135, condition: .item(.thunderStone, inBag: false)),
            EvolutionRow(speciesID: 136, condition: .item(.fireStone, inBag: false)),
            EvolutionRow(speciesID: 196, condition: .hidden(.friendship)),
            EvolutionRow(speciesID: 197, condition: .hidden(.friendship)),
            EvolutionRow(speciesID: 470, condition: .item(.leafStone, inBag: false)),
            EvolutionRow(speciesID: 471, condition: .item(.iceStone, inBag: false)),
            EvolutionRow(speciesID: 700, condition: .hidden(.friendship)),
        ])
    }

    func test_Given_EspeonOwnedInTheBox_When_ReadingEeveesSection_Then_OnlyEspeonsRowIsRevealed() throws {
        let f = try open(save(party: [mon("e", path: [133], level: 5)], rep: "e", boxMons: [monBody("es", path: [133, 196], level: 20)]))
        let rows = f.store.evolutionSection(for: "e")?.rows ?? []
        XCTAssertEqual(rows.first { $0.speciesID == 196 }?.condition, .revealed(HiddenEvolution(to: 196, friendship: true, timeOfDay: .day)))
        XCTAssertEqual(rows.first { $0.speciesID == 197 }?.condition, .hidden(.friendship), "Umbreon is still unknown")
        XCTAssertEqual(rows.first { $0.speciesID == 700 }?.condition, .hidden(.friendship))
    }

    func test_Given_AUnregisteredGirafarigAndPancham_When_ReadingTheirSections_Then_MoveAndPartyHints() throws {
        let f = try open(save(party: [mon("g", path: [203], level: 5), mon("pa", path: [674], level: 5)], rep: "g"))
        XCTAssertEqual(f.store.evolutionSection(for: "g")?.rows, [EvolutionRow(speciesID: 981, condition: .hidden(.move))])
        XCTAssertEqual(f.store.evolutionSection(for: "pa")?.rows, [EvolutionRow(speciesID: 675, condition: .hidden(.party))])
    }

    func test_Given_ABoxedCharmanderAnEggAndAnUnknownId_When_ReadingSections_Then_TheBoxedOneHasOneAndTheOthersNone() throws {
        let f = try open(save(party: [mon("a", path: [1], level: 5), egg("egg1")], rep: "a", boxMons: [monBody("c", path: [4], level: 5)]))
        XCTAssertEqual(f.store.evolutionSection(for: "c")?.rows.map(\.speciesID), [5])
        XCTAssertNil(f.store.evolutionSection(for: "egg1"))
        XCTAssertNil(f.store.evolutionSection(for: "nobody"))
    }

    func test_Given_VenusaurAndRaichu_When_ReadingTheirSections_Then_NoSectionAtAll() throws {
        let f = try open(save(party: [mon("v", path: [1, 2, 3], level: 50), mon("r", path: [172, 25, 26], level: 50)], rep: "v"))
        XCTAssertNil(f.store.evolutionSection(for: "v"))
        XCTAssertNil(f.store.evolutionSection(for: "r"))
    }

    func test_Given_CharmanderHoldingAnEverstone_When_ReadingTheSection_Then_ItSaysSo() throws {
        let f = try open(save(party: [mon("c", path: [4], level: 5, held: #""everstone""#)], rep: "c"))
        XCTAssertEqual(f.store.evolutionSection(for: "c")?.holdsEverstone, true)
        XCTAssertEqual(f.store.evolutionSection(for: "c")?.rows, [EvolutionRow(speciesID: 5, condition: .level(16))])
    }

    func test_Given_TheFiveCategoriesAndEveryTableRow_When_ReadingHintsAndConditionTexts_Then_AllLanguagesAreFilledAndEnglishHintsDiffer() {
        XCTAssertEqual(HiddenEvolutionCategory.allCases.count, 6)   // #70 adds .special
        XCTAssertEqual(Set(HiddenEvolutionCategory.allCases.map { $0.hint(.en) }).count, 6)
        for category in HiddenEvolutionCategory.allCases {
            for language in AppLanguage.allCases { XCTAssertFalse(category.hint(language).isEmpty, "\(category) \(language)") }
        }
        for (from, edges) in HiddenEvolutions.table {
            for e in edges {
                for language in AppLanguage.allCases { XCTAssertFalse(e.conditionText(language).isEmpty, "\(from)->\(e.to) \(language)") }
            }
        }
        let texts = [196, 197, 700].map { edge(133, $0)!.conditionText(.en) }
        XCTAssertEqual(Set(texts).count, 3, "day, night and fairy-in-party read differently")
    }

    // MARK: Data spot checks

    func test_Given_TheHiddenTable_When_LookingUpFriendshipAndTimeRows_Then_PichuEeveeTyruntAmaura() {
        XCTAssertEqual(edge(172, 25), HiddenEvolution(to: 25, friendship: true))
        XCTAssertEqual(Set(HiddenEvolutions.edges(from: 133).map(\.to)), [196, 197, 700])
        XCTAssertEqual(edge(133, 196), HiddenEvolution(to: 196, friendship: true, timeOfDay: .day))
        XCTAssertEqual(edge(133, 197), HiddenEvolution(to: 197, friendship: true, timeOfDay: .night))
        XCTAssertEqual(edge(133, 700), HiddenEvolution(to: 700, friendship: true, partyType: .fairy))
        XCTAssertEqual(edge(696, 697), HiddenEvolution(to: 697, minLevel: 39, timeOfDay: .day))
        XCTAssertEqual(edge(698, 699), HiddenEvolution(to: 699, minLevel: 39, timeOfDay: .night))
    }

    func test_Given_TheHiddenTable_When_LookingUpMoveRows_Then_LearnLevelsFromPokeAPI() {
        XCTAssertEqual(edge(439, 122), HiddenEvolution(to: 122, minLevel: 32, move: "mimic"))
        XCTAssertEqual(edge(762, 763), HiddenEvolution(to: 763, minLevel: 28, move: "stomp"))
        XCTAssertEqual(edge(203, 981), HiddenEvolution(to: 981, minLevel: 32, move: "twin-beam"))
        XCTAssertEqual(edge(206, 982), HiddenEvolution(to: 982, minLevel: 32, move: "hyper-drill"))
    }

    func test_Given_TheHiddenTable_When_LookingUpPartyGenderAndStatsRows_Then_TheRulesOfTheIssue() {
        XCTAssertEqual(edge(458, 226), HiddenEvolution(to: 226, partySpecies: 223))
        XCTAssertEqual(edge(674, 675), HiddenEvolution(to: 675, minLevel: 32, partyType: .dark))
        XCTAssertEqual(edge(290, 292), HiddenEvolution(to: 292, minLevel: 20, shed: true))
        XCTAssertEqual(edge(415, 416), HiddenEvolution(to: 416, minLevel: 21, gender: .female))
        XCTAssertEqual(edge(757, 758)?.gender, .female)
        XCTAssertEqual(edge(412, 414)?.gender, .male, "Burmy: only males become Mothim")
        XCTAssertEqual(edge(236, 106), HiddenEvolution(to: 106, minLevel: 20, stats: .attackGreater))
        XCTAssertEqual(edge(236, 107), HiddenEvolution(to: 107, minLevel: 20, stats: .defenseGreater))
        XCTAssertEqual(edge(236, 237), HiddenEvolution(to: 237, minLevel: 20, stats: .equal))
    }

    func test_Given_TheHiddenTable_When_ReadingCategories_Then_TheHintRuleOfTheSection() {
        XCTAssertEqual(edge(172, 25)?.category, .friendship)
        XCTAssertEqual(edge(133, 196)?.category, .friendship, "friendship + time shows the friendship hint")
        XCTAssertEqual(edge(133, 700)?.category, .friendship)
        XCTAssertEqual(edge(696, 697)?.category, .timeOfDay)
        XCTAssertEqual(edge(203, 981)?.category, .move)
        XCTAssertEqual(edge(458, 226)?.category, .party)
        XCTAssertEqual(edge(674, 675)?.category, .party)
        XCTAssertEqual(edge(290, 292)?.category, .party)
        XCTAssertEqual(edge(415, 416)?.category, .genderStats)
        XCTAssertEqual(edge(236, 237)?.category, .genderStats)
    }

    func test_Given_TheHiddenTable_When_LookingUpD42AndD24NextPieceSpecies_Then_NoEdgesAndNoTargets() {
        let excluded = [922, 946, 953, 963, 999, 808, 686, 705]   // #70 took 625, 234, 57, 217 in
        for from in excluded { XCTAssertTrue(HiddenEvolutions.edges(from: from).isEmpty, "\(from)") }
        let targets = Set(HiddenEvolutions.table.values.flatMap { $0.map(\.to) })
        for to in [923, 947, 954, 964, 1000, 809, 687, 706] { XCTAssertFalse(targets.contains(to), "\(to)") }
    }

    func test_Given_TheHiddenTable_When_ScanningEveryRow_Then_IdsInRangeAndEveryRowHasAConditionAndLevelsAreSane() {
        XCTAssertFalse(HiddenEvolutions.table.isEmpty)
        for (from, edges) in HiddenEvolutions.table {
            XCTAssertTrue((1...1025).contains(from), "\(from)")
            XCTAssertFalse(edges.isEmpty, "\(from)")
            for e in edges {
                XCTAssertTrue((1...1025).contains(e.to), "\(from)->\(e.to)")
                XCTAssertTrue((2...100).contains(e.minLevel ?? 2), "\(from)->\(e.to) level")
                let hasCondition = e.friendship || e.timeOfDay != nil || e.move != nil || e.partySpecies != nil || e.partyType != nil
                    || e.gender != nil || e.stats != nil || e.shed || e.releasedCount != nil || e.usageSegments != nil || e.heavySegments != nil || e.peatBlock
                XCTAssertTrue(hasCondition, "\(from)->\(e.to) would be a plain level evolution, which lives in SpeciesGrowth")
            }
        }
    }

    // MARK: Rework 1 — Dipplin row (D42), non-representative Lv.100 re-check, Nincada planned for Shedinja

    func test_Given_TheHiddenTable_When_LookingUpDipplin_Then_HydrappleAtLv32() {
        XCTAssertEqual(edge(1011, 1019)?.minLevel, 32)
    }

    func test_Given_RepDipplin30And31_When_EachLevelsUp_Then_StillDipplinAt31AndHydrappleAt32() async throws {
        let s = try await repLevelUp(path: [840, 1011], planned: [840, 1011, 1019], level: 30)
        XCTAssertEqual(rep(s), 1011, "Lv.31 is below the Lv.32 rule")
        let t = try await repLevelUp(path: [840, 1011], planned: [840, 1011, 1019], level: 31)
        XCTAssertEqual(rep(t), 1019)
    }

    func test_Given_NonRepPichuLv100AndTheExpShare_When_ATokenUpdateArrivesAtFriendship6And5_Then_PikachuOnlyForTheFriendlyOne() async throws {
        let friendly = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pi", path: [172], planned: [172, 25, 26], level: 100, friendship: 6)],
                                     rep: "bulb", expShare: true))
        await settle(friendly.store)
        push(friendly.store, 5)
        let evolved = await waitUntil { self.party(friendly.store, 1)?.currentID == 25 }
        XCTAssertTrue(evolved, "Lv.100 re-check also runs on the Exp. Share path")
        XCTAssertEqual(party(friendly.store, 0)?.currentID, 1)

        let shy = try open(save(party: [mon("bulb", path: [1], level: 8), mon("pi", path: [172], planned: [172, 25, 26], level: 100, friendship: 5)],
                                rep: "bulb", expShare: true))
        await settle(shy.store)
        push(shy.store, 5)
        await quiet()
        XCTAssertEqual(party(shy.store, 1)?.currentID, 172)
    }

    func test_Given_RepNincada19PlannedForShedinja_When_ItReaches20_Then_NinjaskAndShedinjaAndThePlanFollowsNinjask() async throws {
        let s = try await repLevelUp(path: [290], planned: [290, 292], level: 19)
        XCTAssertEqual(rep(s), 291)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(s.state.party.dropFirst(1).first?.mon?.currentID, 292)
        XCTAssertEqual(Array(party(s, 0)?.plannedPathIDs.prefix(2) ?? []), [290, 291], "the plan no longer points at Shedinja")
    }

    func test_Given_NonRepNincada19PlannedForShedinjaAndTheExpShare_When_ItReaches20_Then_NinjaskAndShedinjaAndThePlanFollowsNinjask() async throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("n", path: [290], planned: [290, 292], level: 19)],
                              rep: "bulb", expShare: true))
        let s = f.store
        await settle(s)
        push(s, 2 * oneLevel(19, 290))
        let evolved = await waitUntil { self.party(s, 1)?.currentID == 291 }
        XCTAssertTrue(evolved, "Nincada takes the level edge, not the planned Shedinja")
        await quiet()
        XCTAssertEqual(s.state.party.count, 3)
        XCTAssertEqual(s.state.party.dropFirst(2).first?.mon?.currentID, 292)
        XCTAssertEqual(Array(party(s, 1)?.plannedPathIDs.prefix(2) ?? []), [290, 291])
    }
}
