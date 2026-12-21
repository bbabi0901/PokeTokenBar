import XCTest
@testable import PokeTokenBar

private func levelNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let wooperLine = EvoLine(baseID: 194, tree: levelNode(194, [levelNode(195), levelNode(980)]), rarity: .common,
                                 names: [194: ["en": "Wooper"], 195: ["en": "Quagsire"], 980: ["en": "Clodsire"]])

private struct WooperProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { wooperLine }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Internal branches of the level evolution that the scenario file does not reach (#59).
@MainActor
final class LevelEvolutionTests: XCTestCase {
    private func store(planned: [Int]) async throws -> CompanionStore {
        let profile = #"{"instanceID":"wooper","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":5,"experienceTokens":0,"evolutionCheckedLevel":5,"moves":[]}"#
        let mon = #"{"baseID":194,"pathIDs":[194],"plannedPathIDs":\#(planned),"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","profile":\#(profile)}"#
        let json = #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[{"id":"wooper","mon":\#(mon)}],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"wooper","dex":[]}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("level-evo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "level-evo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: WooperProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                               rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["t": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let deadline = Date().addingTimeInterval(3)
        while s.currentLine == nil, Date() < deadline { try? await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertNotNil(s.currentLine)
        return s
    }

    func test_GivenAPlainWooperPlannedForARegionalOnlyEvolution_WhenItPassesLv20_ThenItEvolvesIntoQuagsireAndThePlanIsRepaired() async throws {
        // #84: Clodsire needs a Paldean Wooper; the plain Lv.20 row is Quagsire's.
        XCTAssertEqual(SpeciesGrowth.levelEvolutions(from: 194), [LevelEvolution(to: 195, minLevel: 20)])
        let s = try await store(planned: [194, 980])
        s.applyUsage(60 * SpeciesGrowth.group(of: 194).tokensPerLevel)
        XCTAssertEqual(s.activeLevel, 65)
        XCTAssertEqual(s.currentSpeciesID, 195)
        XCTAssertEqual(s.state.active?.plannedPathIDs, [194, 195], "the plan is repaired to a branch the individual can take")
    }

    func test_GivenWooperPlannedForQuagsire_WhenItReachesLv20_ThenItEvolvesAndNotAtLv19() async throws {
        let s = try await store(planned: [194, 195])
        let perLevel = SpeciesGrowth.group(of: 194).tokensPerLevel
        s.applyUsage(14 * perLevel)
        XCTAssertEqual(s.activeLevel, 19)
        XCTAssertEqual(s.currentSpeciesID, 194)
        s.applyUsage(perLevel)
        XCTAssertEqual(s.currentSpeciesID, 195)
    }

    func test_GivenNoActiveIndividual_WhenUsageIsApplied_ThenNothingHappens() {
        let s = CompanionStore(provider: WooperProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                               fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("level-evo-egg-\(UUID()).json"),
                               rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false)
        XCTAssertTrue(s.isEgg)
        s.applyUsage(1_000_000_000)
        XCTAssertTrue(s.isEgg)
        XCTAssertNil(s.state.active)
    }
}
