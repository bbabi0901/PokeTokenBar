import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #59 (growth by level: experience groups and mainline evolution levels).
// Saves are raw JSON literals in today's on-disk shape so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/ExperienceGroup.swift
//     enum ExperienceGroup: String, CaseIterable, Sendable { erratic, fast, mediumFast, mediumSlow, slow, fluctuating
//         var tokensPerLevel: Int }   // difficulty 1.0: 22M, 29M, 37M, 39M, 46M, 60M
//   Core/SpeciesGrowth.swift (bundled tables, #1-1025; generation note in the file header)
//     struct LevelEvolution: Equatable, Sendable { let to: Int; let minLevel: Int }
//     enum SpeciesGrowth {
//         static let groupTable: [Int: ExperienceGroup]
//         static let levelEvolutionTable: [Int: [LevelEvolution]]
//         static func group(of number: Int) -> ExperienceGroup              // unknown number -> .mediumFast
//         static func levelEvolutions(from number: Int) -> [LevelEvolution] // plain level-up + min_level only
//     }
//   Core/CompanionModel.swift  extension PokemonBalance (defaults: difficulty 1.0, growthMultiplier 1)
//     static func tokensPerLevel(group:difficulty:growthMultiplier:) -> Int
//     static func level(cumulative:group:difficulty:growthMultiplier:) -> Int            // min(100, 5 + floor(cum / perLevel))
//     static func cumulativeAtStart(of level: Int, group:difficulty:growthMultiplier:) -> Int
//   Core/PokemonProfile.swift  PokemonProfile.experienceTokens: Int?   // raw tokens received; nil = a pre-levels save
//   Core/HomeProgressCaption.swift  cases .toNextEvolution(level:tokens:), .toMaxLevel(Int), .fullyGrown, .egg
//   Core/Localization.swift  L.toLevelEvolution(_ level: Int, _ amount: String), L.toMaxLevel(_ amount: String)
//   Save backup: companion-state.pre-levels-v1.json next to the save file (same scheme as pre-profiles-v1).

private let exlEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let exlM = 1_000_000

// MARK: Fixtures

private func exlNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func exlLine(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let exlLines: [Int: EvoLine] = [
    1: exlLine(1, exlNode(1, [exlNode(2, [exlNode(3)])])),
    19: exlLine(19, exlNode(19, [exlNode(20)])),
    25: exlLine(25, exlNode(25, [exlNode(26)])),
    129: exlLine(129, exlNode(129, [exlNode(130)])),
    133: exlLine(133, exlNode(133, [exlNode(134), exlNode(135), exlNode(136)])),
    265: exlLine(265, exlNode(265, [exlNode(266), exlNode(268)])),
    9999: exlLine(9999, exlNode(9999, [exlNode(10000)])),
]

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct EXLProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let line = exlLines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// A party mon exactly as today's build writes it (no `experienceTokens`). `growthTokens` is deliberately
/// not the level's token count, so a migration that derives from it instead of the level is caught.
private func exlLegacyMon(_ id: String, base: Int, path: [Int], planned: [Int], level: Int,
                          boost: Bool = false) -> String {
    let mon = #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":123456,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","hasGrowthBoost":\#(boost),"profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":777000000,"moves":[]}}"#
    return #"{"id":"\#(id)","mon":\#(mon)}"#
}

/// A mon that already carries `experienceTokens` (a save written after this change).
private func exlMon(_ id: String, base: Int, path: [Int], planned: [Int], level: Int, exp: Int) -> String {
    let mon = #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"moves":[]}}"#
    return #"{"id":"\#(id)","mon":\#(mon)}"#
}

private func exlSave(party: [String], rep: String) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
}

private func perLevel(_ group: ExperienceGroup, _ difficulty: Double = 1, _ multiplier: Int = 1) -> Int {
    PokemonBalance.tokensPerLevel(group: group, difficulty: difficulty, growthMultiplier: multiplier)
}
private func levelStart(_ level: Int, _ group: ExperienceGroup, _ difficulty: Double = 1, _ multiplier: Int = 1) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: group, difficulty: difficulty, growthMultiplier: multiplier)
}

@MainActor
final class ExperienceLevelScenarioTests: XCTestCase {
    // MARK: Store builders

    private func makeStore(json: String, difficulty: Double = 1) throws -> (store: CompanionStore, dir: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exp-level-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "exp-level-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(difficulty, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: EXLProvider(), clock: { exlEpoch }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        return (store, dir)
    }

    /// An egg-less install that hatches `base` right away: Lv.5, no usage yet, ledger open at 0 for provider "t".
    private func hatched(_ base: Int, difficulty: Double = 1) async throws -> CompanionStore {
        let json = #"{"installBaselineSet":true,"usedSinceInstall":0,"spentTokens":0,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"dex":[],"collectedFinals":[]}"#
        let store = try makeStore(json: json, difficulty: difficulty).store
        await store.hatch(baseID: base)
        XCTAssertEqual(store.state.active?.baseID, base)
        XCTAssertEqual(store.state.active?.profile?.level, 5, "a fresh hatch is Lv.5")
        return store
    }

    private func opened(_ party: [String], rep: String, difficulty: Double = 1) async throws -> CompanionStore {
        let store = try makeStore(json: exlSave(party: party, rep: rep), difficulty: difficulty).store
        await settle(store)
        return store
    }

    /// One zero-token tick, as the app's refresh does, so the representative's line loads.
    private func settle(_ s: CompanionStore) async {
        s.update(todayTokensByProvider: ["t": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        let deadline = Date().addingTimeInterval(3)
        while s.hasActive, s.currentLine == nil, Date() < deadline { try? await Task.sleep(nanoseconds: 1_000_000) }
    }

    private func level(_ s: CompanionStore) -> Int? { s.state.active?.profile?.level }

    // MARK: AC1 — the bundled tables

    func test_GivenTheTables_WhenReadingTheIssueSamples_ThenGroupsAndLevelEvolutionsMatch() {
        XCTAssertEqual(SpeciesGrowth.group(of: 1), .mediumSlow)
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 1), [LevelEvolution(to: 2, minLevel: 16)])
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 2), [LevelEvolution(to: 3, minLevel: 32)])
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 3), [])
        XCTAssertEqual(SpeciesGrowth.group(of: 4), .mediumSlow)
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 4), [LevelEvolution(to: 5, minLevel: 16)])
        XCTAssertEqual(SpeciesGrowth.group(of: 129), .slow)
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 129), [LevelEvolution(to: 130, minLevel: 20)])
        XCTAssertEqual(SpeciesGrowth.group(of: 133), .mediumFast)
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 133), [])
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 906), [LevelEvolution(to: 907, minLevel: 16)])
        // Other groups, so the table is not one value repeated.
        XCTAssertEqual(SpeciesGrowth.group(of: 35), .fast)
        XCTAssertEqual(SpeciesGrowth.group(of: 147), .slow)
    }

    func test_GivenTheTables_WhenReadingTheirKeys_ThenBothCover1To1025AndEverythingIsInRange() {
        XCTAssertEqual(Set(SpeciesGrowth.groupTable.keys), Set(1...1025))
        XCTAssertEqual(Set(SpeciesGrowth.groupTable.values), Set(ExperienceGroup.allCases),
                       "all six groups occur in the data")
        XCTAssertFalse(SpeciesGrowth.levelEvolutionTable.isEmpty)
        for (from, evolutions) in SpeciesGrowth.levelEvolutionTable {
            XCTAssertTrue((1...1025).contains(from), "from \(from)")
            for evolution in evolutions {
                XCTAssertTrue((1...1025).contains(evolution.to), "\(from) -> \(evolution.to)")
                XCTAssertTrue((2...100).contains(evolution.minLevel), "\(from) -> \(evolution.to) Lv.\(evolution.minLevel)")
            }
        }
    }

    func test_GivenEvolutionsWithAnExtraConditionOrANonLevelTrigger_WhenReadingTheLevelTable_ThenTheyAreNotThere() {
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 236), [], "Tyrogue: level 20 but also a stat condition")
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 744), [], "Rockruff: level 25 but also a time-of-day condition")
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 25), [], "Pikachu: stone")
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 172), [], "Pichu: friendship")
    }

    func test_GivenSixGroups_WhenReadingTheirTokensPerLevelAtDifficultyOne_ThenEachIsItsOwnDecidedAmount() {
        XCTAssertEqual(ExperienceGroup.erratic.tokensPerLevel, 22 * exlM)
        XCTAssertEqual(ExperienceGroup.fast.tokensPerLevel, 29 * exlM)
        XCTAssertEqual(ExperienceGroup.mediumFast.tokensPerLevel, 37 * exlM)
        XCTAssertEqual(ExperienceGroup.mediumSlow.tokensPerLevel, 39 * exlM)
        XCTAssertEqual(ExperienceGroup.slow.tokensPerLevel, 46 * exlM)
        XCTAssertEqual(ExperienceGroup.fluctuating.tokensPerLevel, 60 * exlM)
    }

    // MARK: AC2 — the level formula

    func test_GivenMediumSlowAndSlowAtDifficultyOne_WhenEachReceives390M_ThenBulbasaurIsLv15AndMagikarpLv13() {
        XCTAssertEqual(PokemonBalance.level(cumulative: 390 * exlM, group: SpeciesGrowth.group(of: 1),
                                            difficulty: 1, growthMultiplier: 1), 15)
        XCTAssertEqual(PokemonBalance.level(cumulative: 390 * exlM, group: SpeciesGrowth.group(of: 129),
                                            difficulty: 1, growthMultiplier: 1), 13)
    }

    func test_GivenEachGroup_WhenCumulativeIsOneTokenBelowAndAtTheFirstLevel_ThenLv5ThenLv6() {
        for group in ExperienceGroup.allCases {
            let n = group.tokensPerLevel
            XCTAssertEqual(PokemonBalance.level(cumulative: 0, group: group, difficulty: 1, growthMultiplier: 1), 5, "\(group)")
            XCTAssertEqual(PokemonBalance.level(cumulative: n - 1, group: group, difficulty: 1, growthMultiplier: 1), 5, "\(group)")
            XCTAssertEqual(PokemonBalance.level(cumulative: n, group: group, difficulty: 1, growthMultiplier: 1), 6, "\(group)")
            XCTAssertEqual(PokemonBalance.level(cumulative: 10 * n + n - 1, group: group, difficulty: 1, growthMultiplier: 1), 15, "\(group)")
        }
    }

    func test_GivenHalfDifficulty_WhenTheSame390MIsReceived_ThenTheLevelIsHigher() {
        XCTAssertEqual(PokemonBalance.level(cumulative: 390 * exlM, group: .mediumSlow, difficulty: 0.5, growthMultiplier: 1), 25)
        XCTAssertEqual(PokemonBalance.level(cumulative: 390 * exlM, group: .slow, difficulty: 0.5, growthMultiplier: 1), 21)
        XCTAssertEqual(PokemonBalance.level(cumulative: 390 * exlM, group: .mediumSlow, difficulty: 2, growthMultiplier: 1), 10)
    }

    func test_GivenARepeatedLine_WhenHalfTheTokensAreReceived_ThenTheLevelIsTheSame() {
        XCTAssertEqual(PokemonBalance.level(cumulative: 195 * exlM, group: .mediumSlow, difficulty: 1, growthMultiplier: 2), 15)
        XCTAssertEqual(PokemonBalance.level(cumulative: 195 * exlM, group: .mediumSlow, difficulty: 1, growthMultiplier: 1), 10)
        XCTAssertEqual(PokemonBalance.level(cumulative: 230 * exlM, group: .slow, difficulty: 0.5, growthMultiplier: 2), 25,
                       "difficulty and repeat compose: 46M x 0.5 / 2 = 11.5M")
    }

    func test_GivenCumulativeFarBeyondOrBelowTheRange_WhenComputingTheLevel_ThenItIsClampedTo100AndAtLeast5() {
        XCTAssertEqual(PokemonBalance.level(cumulative: Int.max / 2, group: .fluctuating, difficulty: 1, growthMultiplier: 1), 100)
        XCTAssertEqual(PokemonBalance.level(cumulative: -5, group: .fast, difficulty: 1, growthMultiplier: 1), 5)
    }

    func test_GivenAnyGroupDifficultyAndRepeat_WhenTakingTheLevelStart_ThenItIsTheFirstTokenOfThatLevel() {
        XCTAssertEqual(levelStart(16, .mediumSlow), 11 * 39 * exlM)
        XCTAssertEqual(levelStart(5, .slow), 0)
        for group in [ExperienceGroup.erratic, .mediumSlow, .fluctuating] {
            for (difficulty, multiplier) in [(1.0, 1), (0.5, 1), (2.0, 2)] {
                for target in [6, 16, 50, 100] {
                    let start = levelStart(target, group, difficulty, multiplier)
                    XCTAssertEqual(PokemonBalance.level(cumulative: start, group: group, difficulty: difficulty, growthMultiplier: multiplier),
                                   target, "\(group) d\(difficulty) x\(multiplier) Lv.\(target)")
                    XCTAssertEqual(PokemonBalance.level(cumulative: start - 1, group: group, difficulty: difficulty, growthMultiplier: multiplier),
                                   target - 1, "\(group) d\(difficulty) x\(multiplier) Lv.\(target) minus one token")
                }
            }
        }
    }

    func test_GivenARepeatedBulbasaurLineSave_WhenOneTokenShortOfLv16At19Point5MPerLevel_ThenItStaysThenEvolves() async throws {
        // Repeat boost on a Lv.5 save: 39M / 2 = 19.5M per level, so Lv.16 starts at 214.5M.
        let s = try await opened([exlLegacyMon("rep", base: 1, path: [1], planned: [1, 2, 3], level: 5, boost: true)], rep: "rep")
        s.applyUsage(214_500_000 - 1)
        XCTAssertEqual(level(s), 15)
        XCTAssertEqual(s.state.active?.currentID, 1)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 16)
        XCTAssertEqual(s.state.active?.currentID, 2)
    }

    // MARK: AC3 — evolving exactly at the level

    func test_GivenBulbasaurAtLv5_When11LevelsMinusOneTokenArrive_ThenStillBulbasaurLv15_AndOneMoreTokenEvolvesToIvysaur() async throws {
        let s = try await hatched(1)
        s.applyUsage(11 * 39 * exlM - 1)
        XCTAssertEqual(level(s), 15)
        XCTAssertEqual(s.state.active?.currentID, 1)
        XCTAssertNil(s.justEvolvedTo)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 16)
        XCTAssertEqual(s.state.active?.currentID, 2)
        XCTAssertEqual(s.state.active?.stageIndex, 1)
        XCTAssertNotNil(s.justEvolvedTo, "the evolution runs through the usual celebration path")
    }

    func test_GivenIvysaurAtLv31_WhenTheLastTokenOfLv32Arrives_ThenItBecomesVenusaurAndNotBefore() async throws {
        let s = try await hatched(1)
        s.applyUsage(levelStart(32, .mediumSlow) - 1)
        XCTAssertEqual(level(s), 31)
        XCTAssertEqual(s.state.active?.currentID, 2)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 32)
        XCTAssertEqual(s.state.active?.currentID, 3)
    }

    func test_GivenMagikarpAtLv5_WhenItReachesLv20_ThenItEvolvesAtItsOwnLevelAndGroup() async throws {
        let s = try await hatched(129)
        s.applyUsage(levelStart(20, .slow) - 1)
        XCTAssertEqual(level(s), 19)
        XCTAssertEqual(s.state.active?.currentID, 129)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 20)
        XCTAssertEqual(s.state.active?.currentID, 130)
    }

    func test_GivenHalfDifficulty_WhenBulbasaurIsOneTokenShortOfLv16_ThenItIsStillBulbasaur() async throws {
        let s = try await hatched(1, difficulty: 0.5)
        s.applyUsage(214_500_000 - 1)
        XCTAssertEqual(level(s), 15)
        XCTAssertEqual(s.state.active?.currentID, 1)
        s.applyUsage(1)
        XCTAssertEqual(s.state.active?.currentID, 2)
    }

    func test_GivenBulbasaurAtLv5_WhenOneBigUsageJumpsToLv40_ThenItPassesBothEvolutionLevelsAndIsVenusaur() async throws {
        let s = try await hatched(1)
        s.applyUsage(35 * 39 * exlM + 5 * exlM)
        XCTAssertEqual(level(s), 40)
        XCTAssertEqual(s.state.active?.currentID, 3)
        XCTAssertEqual(s.state.active?.stageIndex, 2)
    }

    func test_GivenABranchingLinePlannedForTheSecondChild_WhenTheLevelEvolutionLevelIsReached_ThenItFollowsThePlannedPath() async throws {
        // Wurmple evolves at Lv.7 into either child; the path chosen at hatch decides.
        let s = try await opened([exlLegacyMon("wu", base: 265, path: [265], planned: [265, 268], level: 5)], rep: "wu")
        s.applyUsage(levelStart(7, SpeciesGrowth.group(of: 265)) - 1)
        XCTAssertEqual(s.state.active?.currentID, 265)
        s.applyUsage(1)
        XCTAssertEqual(s.state.active?.currentID, 268)
    }

    // MARK: AC4 — evolutions that are not level-ups do not happen here

    func test_GivenEeveeAtLv99_WhenItReachesLv100AndKeepsReceivingTokens_ThenItStaysEevee() async throws {
        let s = try await hatched(133)
        s.applyUsage(levelStart(99, .mediumFast))
        XCTAssertEqual(level(s), 99)
        XCTAssertEqual(s.state.active?.currentID, 133)
        s.applyUsage(perLevel(.mediumFast))
        XCTAssertEqual(level(s), 100)
        XCTAssertEqual(s.state.active?.currentID, 133)
        s.applyUsage(10_000 * exlM)
        XCTAssertEqual(s.state.active?.currentID, 133)
        XCTAssertEqual(s.state.active?.stageIndex, 0)
    }

    func test_GivenPikachuAtLv5_WhenItIsRaisedToLv100InOneJump_ThenItStaysPikachu() async throws {
        let s = try await hatched(25)
        s.applyUsage(levelStart(100, SpeciesGrowth.group(of: 25)))
        XCTAssertEqual(level(s), 100)
        XCTAssertEqual(s.state.active?.currentID, 25)
    }

    // MARK: AC5 — Lv.100 receives no more experience, the wallet keeps growing

    func test_GivenALv100Representative_WhenUsageKeepsArriving_ThenLevelAndExperienceStayAndTheWalletGrows() async throws {
        let s = try await hatched(133)
        let toMax = levelStart(100, .mediumFast)
        func tick(_ total: Int) {
            s.update(todayTokensByProvider: ["t": total], todayDate: "d1", monthTotal: 0,
                     burnTier: .idle, limitWarning: false, hasUsageData: true)
        }
        tick(toMax)
        XCTAssertEqual(level(s), 100)
        let experience = s.state.active?.profile?.experienceTokens
        let bar = s.progress
        let wallet = s.availableTokens
        XCTAssertEqual(wallet, toMax, "every token reaches the wallet")

        tick(toMax + 500 * exlM)
        XCTAssertEqual(level(s), 100)
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, experience, "no experience is taken at Lv.100")
        XCTAssertEqual(s.progress, bar, accuracy: 1e-12)
        XCTAssertEqual(s.availableTokens, wallet + 500 * exlM)
    }

    // MARK: AC6 — the Home bar and caption

    func test_GivenBulbasaurAtLv10WithOneMillionIntoTheLevel_WhenBuildingTheCaptionAndBar_ThenTokensToLv16AndTheBarIsTheLevelProgress() async throws {
        let s = try await hatched(1)
        s.applyUsage(5 * 39 * exlM + exlM)
        XCTAssertEqual(level(s), 10)
        let remaining = 6 * 39 * exlM - exlM
        let caption = HomeProgressCaption.make(store: s)
        XCTAssertEqual(caption, .toNextEvolution(level: 16, tokens: remaining))
        XCTAssertEqual(caption.text(L(.en)), "\(TokenFormatter.compact(remaining)) to Lv.16 evolution")
        XCTAssertEqual(s.progress, Double(exlM) / Double(39 * exlM), accuracy: 1e-9)
        XCTAssertEqual(HomePartyMenu.lead(store: s).progress, s.progress, accuracy: 1e-12)
    }

    func test_GivenMagikarpAtLv8WithFourMillionIntoTheLevel_WhenBuildingTheCaptionAndBar_ThenItUsesItsOwnLevelAndGroup() async throws {
        let s = try await hatched(129)
        s.applyUsage(3 * 46 * exlM + 4 * exlM)
        XCTAssertEqual(level(s), 8)
        let remaining = 12 * 46 * exlM - 4 * exlM
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toNextEvolution(level: 20, tokens: remaining))
        XCTAssertEqual(HomeProgressCaption.make(store: s).text(L(.en)), "\(TokenFormatter.compact(remaining)) to Lv.20 evolution")
        XCTAssertEqual(s.progress, 4.0 / 46.0, accuracy: 1e-9)
    }

    func test_GivenVenusaurAtLv40_WhenBuildingTheCaption_ThenTokensToLv100() async throws {
        let s = try await hatched(1)
        s.applyUsage(35 * 39 * exlM + 5 * exlM)
        XCTAssertEqual(s.state.active?.currentID, 3)
        let remaining = 60 * 39 * exlM - 5 * exlM
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toMaxLevel(remaining))
        XCTAssertEqual(HomeProgressCaption.make(store: s).text(L(.en)), "\(TokenFormatter.compact(remaining)) to Lv.100")
    }

    func test_GivenEeveeAtLv20_WhenBuildingTheCaption_ThenItCountsToLv100BecauseItHasNoLevelEvolution() async throws {
        let s = try await hatched(133)
        s.applyUsage(15 * 37 * exlM + 3 * exlM)
        XCTAssertEqual(level(s), 20)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toMaxLevel(80 * 37 * exlM - 3 * exlM))
    }

    func test_GivenALv100Individual_WhenBuildingTheCaption_ThenItIsFullyGrown() async throws {
        let s = try await hatched(133)
        s.applyUsage(levelStart(100, .mediumFast) + exlM)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .fullyGrown)
        XCTAssertEqual(HomeProgressCaption.make(store: s).text(L(.en)), "Fully grown")
    }

    func test_GivenALeadAndAMemberWithDifferentLevelProgress_WhenBuildingTheMenu_ThenEachBarIsItsOwnProgressWithinItsLevel() async throws {
        let bulb = exlMon("bulb", base: 1, path: [1], planned: [1, 2, 3], level: 10, exp: 5 * 39 * exlM + 13 * exlM)
        let carp = exlMon("carp", base: 129, path: [129], planned: [129, 130], level: 20, exp: 15 * 46 * exlM + 10 * exlM)
        let s = try await opened([bulb, carp], rep: "bulb")
        let lead = HomePartyMenu.lead(store: s)
        let row = try XCTUnwrap(HomePartyMenu.rows(store: s).first { $0.slotID == "carp" })
        XCTAssertEqual(lead.progress, 13.0 / 39.0, accuracy: 1e-9)
        XCTAssertEqual(row.progress, 10.0 / 46.0, accuracy: 1e-9)
        XCTAssertEqual(row.level, 20)
        let member = try XCTUnwrap(s.state.party.first { $0.id == "carp" }?.mon)
        XCTAssertEqual(s.growthProgress(of: member), row.progress, accuracy: 1e-12)
    }

    // MARK: AC7 — existing saves and out-of-range species (failure paths)

    func test_GivenASaveInTodaysShapeWithALv40Bulbasaur_WhenOpened_ThenABackupExistsTheLevelIsKeptAndItDoesNotEvolveYet() async throws {
        let json = exlSave(party: [exlLegacyMon("old", base: 1, path: [1], planned: [1, 2, 3], level: 40)], rep: "old")
        let (s, dir) = try makeStore(json: json)
        let backup = dir.appendingPathComponent("companion-state.pre-levels-v1.json")
        XCTAssertEqual(try Data(contentsOf: backup), Data(json.utf8), "the backup is the untouched original")
        await settle(s)
        XCTAssertEqual(level(s), 40)
        XCTAssertEqual(s.state.active?.currentID, 1, "already past Lv.16 but not evolved on open")
        XCTAssertEqual(s.state.active?.stageIndex, 0)
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 35 * 39 * exlM, "cumulative = (level - 5) x tokens per level")
    }

    func test_GivenTheMigratedLv40Bulbasaur_WhenTheNextLevelIsReached_ThenItEvolvesAndNotOneTokenEarlier() async throws {
        let s = try await opened([exlLegacyMon("old", base: 1, path: [1], planned: [1, 2, 3], level: 40)], rep: "old")
        s.applyUsage(39 * exlM - 1)
        XCTAssertEqual(level(s), 40)
        XCTAssertEqual(s.state.active?.currentID, 1)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 41)
        XCTAssertTrue([2, 3].contains(s.state.active?.currentID ?? 0), "evolved at the next level-up")
        XCTAssertNotEqual(s.state.active?.currentID, 1)
    }

    func test_GivenALv40RattataSave_WhenOpenedAndTheNextLevelArrives_ThenItIsRaticateAfterItsOwnGroupsTokens() async throws {
        let s = try await opened([exlLegacyMon("rat", base: 19, path: [19], planned: [19, 20], level: 40)], rep: "rat")
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 35 * 37 * exlM, "Rattata is medium fast: 37M per level")
        XCTAssertEqual(s.state.active?.currentID, 19)
        s.applyUsage(37 * exlM - 1)
        XCTAssertEqual(s.state.active?.currentID, 19)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 41)
        XCTAssertEqual(s.state.active?.currentID, 20)
    }

    func test_GivenALv19RattataSave_WhenOpened_ThenItWaitsForLv20LikeAnyoneElse() async throws {
        let s = try await opened([exlLegacyMon("rat", base: 19, path: [19], planned: [19, 20], level: 19)], rep: "rat")
        XCTAssertEqual(level(s), 19)
        XCTAssertEqual(s.state.active?.currentID, 19)
        s.applyUsage(37 * exlM - 1)
        XCTAssertEqual(s.state.active?.currentID, 19)
        s.applyUsage(1)
        XCTAssertEqual(level(s), 20)
        XCTAssertEqual(s.state.active?.currentID, 20)
    }

    func test_GivenSpeciesNumbersOutsideTheTables_WhenAskingForTheirGroupAndEvolutions_ThenMediumFastAndNone() {
        for number in [0, -3, 1026, 10_001, 99_999] {
            XCTAssertEqual(SpeciesGrowth.group(of: number), .mediumFast, "#\(number)")
            XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: number), [], "#\(number)")
        }
    }

    func test_GivenAnOutOfRangeSpeciesInTheParty_WhenItGrows_ThenItUsesTheMediumFastGroupAndNeverEvolves() async throws {
        let s = try await opened([exlLegacyMon("odd", base: 9999, path: [9999], planned: [9999, 10000], level: 20)], rep: "odd")
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 15 * 37 * exlM)
        s.applyUsage(10 * 37 * exlM)
        XCTAssertEqual(level(s), 30, "37M per level (a 39M group would give 29)")
        XCTAssertEqual(s.state.active?.currentID, 9999)
        s.applyUsage(10_000 * exlM)
        XCTAssertEqual(level(s), 100)
        XCTAssertEqual(s.state.active?.currentID, 9999, "no table entry, no evolution, no crash")
    }
}
