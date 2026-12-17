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
    132: exlLine(132, exlNode(132)),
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
    #"{"id":"\#(id)","mon":\#(exlLegacyBody(id, base: base, path: path, planned: planned, level: level, boost: boost))}"#
}
/// The same mon without the party slot wrapper (how a box stores it).
private func exlLegacyBody(_ id: String, base: Int, path: [Int], planned: [Int], level: Int, boost: Bool = false) -> String {
    #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":123456,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","hasGrowthBoost":\#(boost),"profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":777000000,"moves":[]}}"#
}

/// A mon that already carries `experienceTokens` (a save written after this change).
private func exlMon(_ id: String, base: Int, path: [Int], planned: [Int], level: Int, exp: Int,
                    extra: String = "") -> String {
    #"{"id":"\#(id)","mon":\#(exlMonBody(id, base: base, path: path, planned: planned, level: level, exp: exp, extra: extra))}"#
}
/// `extra` is raw JSON members appended after `nature` (e.g. the Ditto disguise).
private func exlMonBody(_ id: String, base: Int, path: [Int], planned: [Int], level: Int, exp: Int,
                        extra: String = "") -> String {
    #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest"\#(extra),"profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"moves":[]}}"#
}

private func exlSave(party: [String], rep: String, box: [String] = []) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(box.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
}

private func perLevel(_ group: ExperienceGroup, _ difficulty: Double = 1, _ multiplier: Int = 1) -> Int {
    PokemonBalance.tokensPerLevel(group: group, difficulty: difficulty, growthMultiplier: multiplier)
}
private func levelStart(_ level: Int, _ group: ExperienceGroup, _ difficulty: Double = 1, _ multiplier: Int = 1) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: group, difficulty: difficulty, growthMultiplier: multiplier)
}

/// Experience that puts an individual `fraction` of the way through `level` at `difficulty`.
private func exlAt(_ level: Int, _ group: ExperienceGroup, _ fraction: Double, _ difficulty: Double) -> Int {
    levelStart(level, group, difficulty) + Int((Double(perLevel(group, difficulty)) * fraction).rounded(.down))
}

/// Three individuals at different levels, groups and fractions (R14): a representative Venusaur (medium slow), an
/// Ivysaur in the party (medium slow, other level and fraction) and a Gyarados in the box (slow).
private struct EXLCastMember {
    let id: String, level: Int, group: ExperienceGroup, fraction: Double, currentID: Int
}
private let exlCast: [EXLCastMember] = [
    EXLCastMember(id: "v", level: 50, group: .mediumSlow, fraction: 0.4, currentID: 3),
    EXLCastMember(id: "i", level: 31, group: .mediumSlow, fraction: 0.7, currentID: 2),
    EXLCastMember(id: "g", level: 61, group: .slow, fraction: 0.1, currentID: 130),
]
/// A save written after this change at `difficulty`: each member's experience is its level start plus its fraction.
/// `eggUsage` adds a party egg (id "egg") holding that many incubation tokens, stated at difficulty `d`.
private func exlCastSave(difficulty d: Double, eggUsage: Int? = nil) -> String {
    let exp = Dictionary(uniqueKeysWithValues: exlCast.map { ($0.id, exlAt($0.level, $0.group, $0.fraction, d)) })
    let egg = eggUsage.map { [#"{"id":"egg","egg":{"usage":\#($0)}}"#] } ?? []
    return exlSave(
        party: [exlMon("v", base: 1, path: [1, 2, 3], planned: [1, 2, 3], level: 50, exp: exp["v"]!),
                exlMon("i", base: 1, path: [1, 2], planned: [1, 2, 3], level: 31, exp: exp["i"]!)] + egg,
        rep: "v",
        box: [exlMonBody("g", base: 129, path: [129, 130], planned: [129, 130], level: 61, exp: exp["g"]!)])
}

/// Two individuals of different groups for the rebase-rounding scenarios (R14): a Venusaur Lv.50 (medium slow, 39M per
/// level at 1.0) and a boxed Gyarados Lv.61 (slow, 46M). `used` is how far into its level each one is, in tokens at 1.0.
private let exlRebaseCast: [(id: String, level: Int, group: ExperienceGroup)] = [("v", 50, .mediumSlow), ("g", 61, .slow)]
private func exlRebaseSave(used: [String: Int]) -> String {
    func exp(_ id: String) -> Int {
        let m = exlRebaseCast.first { $0.id == id }!
        return levelStart(m.level, m.group, 1) + used[id]!
    }
    return exlSave(party: [exlMon("v", base: 1, path: [1, 2, 3], planned: [1, 2, 3], level: 50, exp: exp("v"))], rep: "v",
                   box: [exlMonBody("g", base: 129, path: [129, 130], planned: [129, 130], level: 61, exp: exp("g"))])
}

/// An envelope exported by a device at `exporter` difficulty (cast and egg stated at that difficulty), then edited by hand:
/// `growthDifficulty` replaced by `edited` (nil = the field removed, as an older build wrote it).
private func exlEnvelope(exporter: Double, eggUsage: Int, edited: Double?) throws -> SaveEnvelope {
    let state = try JSONDecoder().decode(CompanionState.self, from: Data(exlCastSave(difficulty: exporter, eggUsage: eggUsage).utf8))
    let data = try SaveTransfer.encode(state: state, appVersion: "1.0", deviceName: "source-mac", now: exlEpoch, growthDifficulty: exporter)
    return try SaveTransfer.decode(try exlEditedEnvelopeData(data, difficulty: edited))
}
private func exlEditedEnvelopeData(_ data: Data, difficulty: Double?) throws -> Data {
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    object["growthDifficulty"] = difficulty.map { NSNumber(value: $0) }
    return try JSONSerialization.data(withJSONObject: object)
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
        return (try launch(file: file, difficulty: difficulty), dir)
    }

    /// Starts the app on an existing save file (a relaunch when the file was written by an earlier store).
    private func launch(file: URL, difficulty: Double = 1) throws -> CompanionStore {
        let suite = "exp-level-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(difficulty, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: EXLProvider(), clock: { exlEpoch }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        return store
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

    // MARK: Review rework (#59 PR #60)

    private func individual(_ s: CompanionStore, _ id: String) -> MonState? {
        s.state.party.first { $0.id == id }?.mon ?? s.state.boxes.flatMap(\.mons).first { $0.profile?.instanceID == id }
    }

    /// Every cast member keeps its level, species and progress fraction, with experience rebased to `d`.
    private func assertCastProgress(_ s: CompanionStore, difficulty d: Double, _ note: String,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(s.growthDifficulty, d, accuracy: 1e-9, note, file: file, line: line)
        for m in exlCast {
            let mon = try XCTUnwrap(individual(s, m.id), "\(m.id) \(note)", file: file, line: line)
            XCTAssertEqual(s.level(of: mon), m.level, "\(m.id) level \(note)", file: file, line: line)
            XCTAssertEqual(mon.currentID, m.currentID, "\(m.id) species \(note)", file: file, line: line)
            XCTAssertEqual(s.growthProgress(of: mon), m.fraction, accuracy: 1e-6, "\(m.id) bar \(note)", file: file, line: line)
            XCTAssertEqual(Double(mon.profile?.experienceTokens ?? -1), Double(exlAt(m.level, m.group, m.fraction, d)),
                           accuracy: 1, "\(m.id) experience \(note)", file: file, line: line)
        }
    }

    // MARK: AC7 — a migration keeps every individual's level, not only the representative's

    func test_GivenASaveInTodaysShapeWithRepPartyMemberAndBoxIndividualAtLv40Lv23Lv61_WhenOpened_ThenEachKeepsItsLevelAndOwnSpeciesExperienceImmediatelyAndAfterARelaunch() async throws {
        let json = exlSave(
            party: [exlLegacyMon("rep", base: 1, path: [1], planned: [1, 2, 3], level: 40),
                    exlLegacyMon("mem", base: 19, path: [19], planned: [19, 20], level: 23)],
            rep: "rep",
            box: [exlLegacyBody("bx", base: 129, path: [129, 130], planned: [129, 130], level: 61)])
        let (s, dir) = try makeStore(json: json)   // no usage tick, no settle
        func check(_ store: CompanionStore, _ when: String) throws {
            let rep = try XCTUnwrap(individual(store, "rep"))
            let member = try XCTUnwrap(individual(store, "mem"))
            let boxed = try XCTUnwrap(individual(store, "bx"))
            XCTAssertEqual(store.level(of: rep), 40, "rep \(when)")
            XCTAssertEqual(store.level(of: member), 23, "party member \(when)")
            XCTAssertEqual(store.level(of: boxed), 61, "box individual \(when)")
            XCTAssertEqual(rep.profile?.experienceTokens, 35 * 39 * exlM, "Bulbasaur: medium slow 39M, \(when)")
            XCTAssertEqual(member.profile?.experienceTokens, 18 * 37 * exlM, "Rattata: medium fast 37M, \(when)")
            XCTAssertEqual(boxed.profile?.experienceTokens, 56 * 46 * exlM, "Gyarados: slow 46M, \(when)")
            XCTAssertEqual([rep.currentID, member.currentID, boxed.currentID], [1, 19, 130], "nobody evolves \(when)")
        }
        try check(s, "on open")
        let relaunched = try launch(file: dir.appendingPathComponent("companion-state.json"))
        try check(relaunched, "after a relaunch")
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("companion-state.pre-levels-v1.json")), Data(json.utf8),
                       "the backup stays the untouched original across the relaunch")
    }

    // MARK: AC6/AC7 — the caption of an individual already past its evolution level

    func test_GivenAMigratedIvysaurLv60AndALv45IvysaurMidLevel_WhenBuildingTheCaption_ThenTheEvolutionIsAtTheNextLevelNotAtLv32() async throws {
        let migrated = try await opened([exlLegacyMon("old", base: 1, path: [1, 2], planned: [1, 2, 3], level: 60)], rep: "old")
        XCTAssertEqual(HomeProgressCaption.make(store: migrated), .toNextEvolution(level: 61, tokens: 39 * exlM))
        XCTAssertEqual(HomeProgressCaption.make(store: migrated).text(L(.en)), "\(TokenFormatter.compact(39 * exlM)) to Lv.61 evolution")

        let mid = try await opened([exlMon("mid", base: 1, path: [1, 2], planned: [1, 2, 3], level: 45, exp: 40 * 39 * exlM + 9 * exlM)],
                                   rep: "mid")
        XCTAssertEqual(HomeProgressCaption.make(store: mid), .toNextEvolution(level: 46, tokens: 30 * exlM))
        XCTAssertEqual(HomeProgressCaption.make(store: mid).text(L(.en)), "\(TokenFormatter.compact(30 * exlM)) to Lv.46 evolution")
    }

    func test_GivenIvysaurLv31_WhenBuildingTheCaption_ThenTheEvolutionLevelIsStillLv32() async throws {
        let s = try await opened([exlMon("iv", base: 1, path: [1, 2], planned: [1, 2, 3], level: 31, exp: 26 * 39 * exlM + 4 * exlM)], rep: "iv")
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toNextEvolution(level: 32, tokens: 35 * exlM))
    }

    // MARK: Difficulty keeps each individual's level and its progress inside the level

    func test_GivenThreeIndividualsAtDifferentLevelsAndFractions_WhenTheDifficultyBecomes2_ThenLevelsAndBarsStayAndExperienceIsRebased() async throws {
        let s = try await opened(from: exlCastSave(difficulty: 1))
        try assertCastProgress(s, difficulty: 1, "before")
        s.setGrowthDifficulty(2)
        try assertCastProgress(s, difficulty: 2, "after 1.0 -> 2.0")
        // The Venusaur at Lv.50 has no level evolution: its caption counts to Lv.100 from the rebased experience.
        let rep = try XCTUnwrap(individual(s, "v"))
        XCTAssertEqual(HomeProgressCaption.make(store: s),
                       .toMaxLevel(levelStart(100, .mediumSlow, 2) - (rep.profile?.experienceTokens ?? 0)))
    }

    func test_GivenIvysaurLv31At40Percent_WhenTheDifficultyBecomes2_ThenTheCaptionIs60PercentOfTheNewTokensPerLevel() async throws {
        let s = try await opened([exlMon("iv", base: 1, path: [1, 2], planned: [1, 2, 3], level: 31, exp: exlAt(31, .mediumSlow, 0.4, 1))],
                                 rep: "iv")
        s.setGrowthDifficulty(2)
        XCTAssertEqual(level(s), 31)
        XCTAssertEqual(s.progress, 0.4, accuracy: 1e-6)
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toNextEvolution(level: 32, tokens: 46_800_000), "60% of 78M")
    }

    func test_GivenThreeIndividualsAtDifferentLevelsAndFractions_WhenTheDifficultyBecomesHalf_ThenNobodyJumpsALevelOrEvolves() async throws {
        let s = try await opened(from: exlCastSave(difficulty: 1))
        s.setGrowthDifficulty(0.5)
        // At 19.5M per level the raw experience would have been far past Lv.32 for the Ivysaur; it must stay Lv.31 and Ivysaur.
        try assertCastProgress(s, difficulty: 0.5, "after 1.0 -> 0.5")
        XCTAssertEqual(s.state.active?.currentID, 3)
        XCTAssertNil(s.justEvolvedTo)
    }

    func test_GivenThreeIndividuals_WhenTheDifficultyGoesDownToTenthAndBackToOne_ThenLevelsAndFractionsAreTheSameNoFreeLevels() async throws {
        let s = try await opened(from: exlCastSave(difficulty: 1))
        s.setGrowthDifficulty(0.1)
        try assertCastProgress(s, difficulty: 0.1, "at 0.1")
        s.setGrowthDifficulty(1)
        try assertCastProgress(s, difficulty: 1, "back at 1.0")
        let original = Dictionary(uniqueKeysWithValues: exlCast.map { ($0.id, exlAt($0.level, $0.group, $0.fraction, 1)) })
        for m in exlCast {
            XCTAssertEqual(Double(individual(s, m.id)?.profile?.experienceTokens ?? -1), Double(original[m.id]!), accuracy: 1, m.id)
        }
    }

    func test_GivenASaveExportedAtHalfDifficulty_WhenImportedOnADeviceAtDifficulty2_ThenLevelsAndFractionsAreKept() async throws {
        let source = try await opened(from: exlCastSave(difficulty: 0.5), difficulty: 0.5)
        try assertCastProgress(source, difficulty: 0.5, "on the source device")
        let data = try source.exportedSaveData(appVersion: "1.0", deviceName: "source-mac")
        let envelope = try SaveTransfer.decode(data)

        let device = try await opened([exlMon("local", base: 19, path: [19], planned: [19, 20], level: 10, exp: 5 * 37 * exlM * 2)],
                                      rep: "local", difficulty: 2)
        try device.applySave(envelope, todayTokensByProvider: ["t": 0], todayDate: "d1", hasUsageData: true)
        try assertCastProgress(device, difficulty: 2, "after import at 2.0")
    }

    private func opened(from json: String, difficulty: Double = 1) async throws -> CompanionStore {
        let store = try makeStore(json: json, difficulty: difficulty).store
        await settle(store)
        return store
    }

    // MARK: Review rework 2 (#59 PR #60) — an imported difficulty is untrusted input

    private let eggUsage = 400_000   // incomplete at every exporter difficulty in the range (threshold 500k at 0.1)

    private func eggCredits(_ s: CompanionStore) -> Int? { s.state.party.first { $0.id == "egg" }?.egg?.usage }

    /// A device at 1.0 with its own individual, then `envelope` applied. Returns what the import left.
    private func importing(_ envelope: SaveEnvelope, deviceDifficulty: Double = 1) async throws -> CompanionStore {
        let device = try await opened([exlMon("local", base: 19, path: [19], planned: [19, 20], level: 10, exp: 5 * 37 * exlM)],
                                      rep: "local", difficulty: deviceDifficulty)
        try device.applySave(envelope, todayTokensByProvider: ["t": 0], todayDate: "d1", hasUsageData: true)
        return device
    }

    private func assertSameImport(_ a: CompanionStore, _ b: CompanionStore, _ note: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.growthDifficulty, b.growthDifficulty, note, file: file, line: line)
        XCTAssertEqual(eggCredits(a), eggCredits(b), "egg progress \(note)", file: file, line: line)
        for m in exlCast {
            XCTAssertEqual(individual(a, m.id)?.profile?.experienceTokens, individual(b, m.id)?.profile?.experienceTokens,
                           "\(m.id) experience \(note)", file: file, line: line)
            XCTAssertEqual(individual(a, m.id).map(a.level(of:)), individual(b, m.id).map(b.level(of:)),
                           "\(m.id) level \(note)", file: file, line: line)
        }
    }

    /// The reference import: the same save exported honestly at `bound`. An edited value must land exactly here.
    private func assertClampedImport(_ value: Double, to bound: Double, expectedEgg: Int,
                                     file: StaticString = #filePath, line: UInt = #line) async throws {
        let edited = try await importing(exlEnvelope(exporter: bound, eggUsage: eggUsage, edited: value))
        let reference = try await importing(exlEnvelope(exporter: bound, eggUsage: eggUsage, edited: bound))
        assertSameImport(edited, reference, "growthDifficulty \(value) = \(bound)", file: file, line: line)
        try assertCastProgress(edited, difficulty: 1, "after importing \(value)", file: file, line: line)
        XCTAssertEqual(Double(eggCredits(edited) ?? -1), Double(expectedEgg), accuracy: 1, "egg progress of \(value)", file: file, line: line)
    }

    func test_GivenAnExportedSaveWithAnEggAndIndividualsEditedToGrowthDifficulty1e300_WhenImported_ThenItDoesNotCrashAndEqualsTheUpperBound() async throws {
        // 400k of a 10M egg (2.0) is 4% of the egg: 200k of the importer's 5M.
        try await assertClampedImport(1e300, to: 2, expectedEgg: 200_000)
    }

    func test_GivenAnExportedSaveEditedToNegativeGrowthDifficulty_WhenImported_ThenEggAndIndividualsEqualTheLowerBound() async throws {
        // 400k of a 500k egg (0.1) is 80%: 4M of the importer's 5M, not an inflated, completed egg.
        try await assertClampedImport(-5, to: 0.1, expectedEgg: 4_000_000)
    }

    func test_GivenAnExportedSaveEditedToZeroGrowthDifficulty_WhenImported_ThenEggAndIndividualsEqualTheLowerBound() async throws {
        try await assertClampedImport(0, to: 0.1, expectedEgg: 4_000_000)
    }

    func test_GivenASnapshotFileEditedToAHugeOrNonPositiveGrowthDifficulty_WhenRestored_ThenItEqualsTheClampedBound() async throws {
        for (value, bound, egg) in [(1e300, 2.0, 200_000), (-5, 0.1, 4_000_000), (0, 0.1, 4_000_000)] {
            let device = try await opened([exlMon("local", base: 19, path: [19], planned: [19, 20], level: 10, exp: 5 * 37 * exlM)],
                                          rep: "local")
            let snapshot = try device.createManualSnapshot()
            let honest = try SaveTransfer.encode(
                state: JSONDecoder().decode(CompanionState.self, from: Data(exlCastSave(difficulty: bound, eggUsage: eggUsage).utf8)),
                appVersion: "1.0", deviceName: "source-mac", now: exlEpoch, growthDifficulty: bound)
            try exlEditedEnvelopeData(honest, difficulty: value).write(to: snapshot.fileURL)
            try device.restoreSnapshot(snapshot, todayTokensByProvider: ["t": 0], todayDate: "d1", hasUsageData: true)
            try assertCastProgress(device, difficulty: 1, "after restoring \(value)")
            XCTAssertEqual(Double(eggCredits(device) ?? -1), Double(egg), accuracy: 1, "egg progress after restoring \(value)")
        }
    }

    // MARK: A save from before the field existed is the importer's own difficulty

    func test_GivenAnOldEnvelopeWithoutGrowthDifficulty_WhenImportedOnADeviceAtHalfDifficulty_ThenEggProgressAndLevelsAreUnchanged() async throws {
        let envelope = try exlEnvelope(exporter: 0.5, eggUsage: eggUsage, edited: nil)
        XCTAssertNil(envelope.growthDifficulty, "the fixture is an old envelope")
        let device = try await importing(envelope, deviceDifficulty: 0.5)
        try assertCastProgress(device, difficulty: 0.5, "an old envelope is taken as this device's difficulty")
        XCTAssertEqual(eggCredits(device), eggUsage)
    }

    // MARK: Rebase rounding — the last token of a level and fractions that do not divide

    private func rebased(_ json: String, to d: Double) async throws -> CompanionStore {
        let s = try await opened(from: json)
        s.setGrowthDifficulty(d)
        XCTAssertEqual(s.growthDifficulty, d, accuracy: 1e-9)
        return s
    }

    func test_GivenIndividualsOneTokenShortOfTheNextLevel_WhenTheDifficultyChanges_ThenTheyStayInTheirLevelWithTheBarNotFull() async throws {
        let json = exlRebaseSave(used: ["v": perLevel(.mediumSlow) - 1, "g": perLevel(.slow) - 1])
        for d in [0.5, 0.1, 0.77, 2.0] {
            let s = try await rebased(json, to: d)
            for m in exlRebaseCast {
                let mon = try XCTUnwrap(individual(s, m.id))
                let exp = try XCTUnwrap(mon.profile?.experienceTokens)
                let next = levelStart(m.level + 1, m.group, d)
                XCTAssertEqual(s.level(of: mon), m.level, "\(m.id) level at \(d)")
                XCTAssertLessThan(s.growthProgress(of: mon), 1, "\(m.id) bar at \(d)")
                XCTAssertGreaterThanOrEqual(exp, levelStart(m.level, m.group, d), "\(m.id) not below its level at \(d)")
                XCTAssertLessThan(exp, next, "\(m.id) experience must stay below the next level's start at \(d)")
                XCTAssertGreaterThanOrEqual(exp, next - 2, "\(m.id) keeps its last token (within the integer loss) at \(d)")
            }
        }
    }

    func test_GivenAFractionOfALevelThatDoesNotDivide_WhenTheDifficultyChanges_ThenItIsKeptWithinOneToken() async throws {
        let used = ["v": 13_000_001, "g": 15_333_333]   // about a third of 39M and of 46M, each not a multiple of anything
        let json = exlRebaseSave(used: used)
        for d in [0.5, 0.1, 0.77, 2.0] {
            let s = try await rebased(json, to: d)
            for m in exlRebaseCast {
                let mon = try XCTUnwrap(individual(s, m.id))
                let expected = Double(levelStart(m.level, m.group, d))
                    + Double(used[m.id]!) / Double(perLevel(m.group)) * Double(perLevel(m.group, d))
                XCTAssertEqual(s.level(of: mon), m.level, "\(m.id) level at \(d)")
                XCTAssertEqual(Double(mon.profile?.experienceTokens ?? -1), expected, accuracy: 1, "\(m.id) experience at \(d)")
                XCTAssertEqual(s.growthProgress(of: mon), Double(used[m.id]!) / Double(perLevel(m.group)), accuracy: 1e-6,
                               "\(m.id) bar at \(d)")
            }
        }
    }

    // MARK: AC1 — level evolutions of species that are level-only in the main games

    func test_GivenTheTables_WhenReadingGenderNatureAndFormSplitEvolutions_ThenTheyAreLevelEvolutions() {
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 677), [LevelEvolution(to: 678, minLevel: 25)], "Espurr -> Meowstic")
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 915), [LevelEvolution(to: 916, minLevel: 18)], "Lechonk -> Oinkologne")
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 848), [LevelEvolution(to: 849, minLevel: 30)], "Toxel -> Toxtricity")
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 924), [LevelEvolution(to: 925, minLevel: 25)], "Tandemaus -> Maushold")
    }

    // MARK: Lv.100 records the line as collected only for a final form

    func test_GivenEeveeAtLv99_WhenItReachesLv100_ThenNoCollectedFinalIsRecordedForTheNonFinalForm() async throws {
        let s = try await hatched(133)
        s.applyUsage(levelStart(99, .mediumFast))
        s.applyUsage(perLevel(.mediumFast))
        XCTAssertEqual(level(s), 100)
        XCTAssertFalse(s.state.collectedFinals.contains("133:133"))
        XCTAssertEqual(s.state.collectedFinals.filter { $0.hasPrefix("133:") }, [])
    }

    func test_GivenVenusaurAtLv99_WhenItReachesLv100_ThenOneThreeIsRecordedAndNotBefore() async throws {
        let s = try await hatched(1)
        s.applyUsage(levelStart(99, .mediumSlow))
        XCTAssertEqual(level(s), 99)
        XCTAssertEqual(s.state.active?.currentID, 3)
        XCTAssertFalse(s.state.collectedFinals.contains("1:3"))
        s.applyUsage(perLevel(.mediumSlow))
        XCTAssertEqual(level(s), 100)
        XCTAssertTrue(s.state.collectedFinals.contains("1:3"))
    }

    // MARK: Ditto reveal when the disguise has no level evolution

    func test_GivenADittoDisguisedAsEeveeAtLv18_WhenItReachesLv19ThenLv20_ThenItIsRevealedOnlyAtLv20() async throws {
        let ditto = exlMon("dit", base: 133, path: [133], planned: [133, 134], level: 18, exp: levelStart(18, .mediumFast),
                           extra: #","dittoDisguise":133,"dittoRevealed":false"#)
        let s = try await opened([ditto], rep: "dit")
        s.applyUsage(perLevel(.mediumFast))
        XCTAssertEqual(level(s), 19)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(s.state.active?.dittoRevealed, false, "Lv.19 is below the fallback reveal level")
        XCTAssertEqual(s.state.active?.currentID, 133)

        s.applyUsage(perLevel(.mediumFast))
        XCTAssertEqual(level(s), 20)
        let deadline = Date().addingTimeInterval(3)
        while s.state.active?.dittoRevealed != true, Date() < deadline { try? await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertEqual(s.state.active?.dittoRevealed, true, "no level evolution -> the reveal comes at Lv.20")
        XCTAssertEqual(s.state.active?.baseID, 132)
        XCTAssertEqual(s.state.active?.currentID, 132)
    }
}
