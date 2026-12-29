import XCTest
@testable import PokeTokenBar

private struct GrowthProfileProvider: PokeProviding, PokemonDetailProviding {
    var forms = 3
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        var node = EvoNode(speciesID: forms, children: [])
        if forms > 1 {
            for id in (1..<forms).reversed() { node = EvoNode(speciesID: id, children: [node]) }
        }
        return EvoLine(baseID: 1, tree: node, rarity: .common,
                       names: Dictionary(uniqueKeysWithValues: (1...forms).map { ($0, ["en": "P\($0)"]) }))
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        PokemonDetails(speciesID: speciesID, name: "p", height: 1, weight: 1,
                       baseExperience: nil, genderRate: -1, types: [], baseStats: [:], abilities: [])
    }
}

@MainActor
final class ProfileGrowthIntegrationTests: XCTestCase {
    nonisolated(unsafe) private var paths: [URL] = []
    nonisolated(unsafe) private var suites: [String] = []
    override func tearDown() {
        for path in paths { try? FileManager.default.removeItem(at: path) }
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        super.tearDown()
    }
    private func fixture(_ state: CompanionState = CompanionState(),
                         forms: Int = 3) throws -> (CompanionStore, URL, UserDefaults) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("profile-integration-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        paths.append(dir)
        let file = dir.appendingPathComponent("state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "profile-integration-\(UUID())"
        suites.append(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (CompanionStore(provider: GrowthProfileProvider(forms: forms), fileURL: file,
                               dittoDisguiseRollingEnabled: false, defaults: defaults), file, defaults)
    }

    func testEveryRepeatHatchReachesLevel100AtTheLimit() async throws {
        for forms in 1...3 {
            let (s, _, _) = try fixture(forms: forms)
            for repeated in [false, true] {
                await s.hatch(baseID: 1)
                XCTAssertEqual(s.state.active?.hasGrowthBoost, repeated)
                XCTAssertEqual(s.state.active?.profile?.level, 5)
                await s.loadPokemonDetails(speciesID: forms)
                for _ in 0..<forms { s.applyUsage(s.tokensToNextStage) }
                XCTAssertNotNil(s.state.active, "stays in the party at the limit")
                XCTAssertEqual(s.state.active?.profile?.level, 100)
                XCTAssertEqual(s.state.active?.profile?.experienceTokens,
                               PokemonBalance.cumulativeAtStart(of: 100, group: .mediumSlow,
                                                                growthMultiplier: repeated ? 2 : 1))
            }
        }
    }

    func testRestartNeverUndoesEarnedLevels() async throws {
        var seed = CompanionState()
        seed.collectedFinals = ["1:1"]
        let (s, file, defaults) = try fixture(seed, forms: 1)
        await s.hatch(baseID: 1)
        s.applyUsage(204_750_000)   // 19.5M a level (39M / 2): ten and a half levels
        let profile = try XCTUnwrap(s.state.active?.profile)
        XCTAssertEqual(profile.level, 15)
        let reloaded = CompanionStore(provider: GrowthProfileProvider(forms: 1), fileURL: file, defaults: defaults)
        XCTAssertEqual(reloaded.state.active?.profile?.instanceID, profile.instanceID)
        XCTAssertEqual(reloaded.state.active?.profile?.ivs, profile.ivs)
        XCTAssertEqual(reloaded.state.active?.profile?.level, 15)
        XCTAssertEqual(s.progress, 0.5, accuracy: 0.000001)
        s.applyUsage(s.tokensToMaxLevel)
        XCTAssertNotNil(s.state.active, "stays in the party at the limit")
        XCTAssertEqual(s.state.active?.profile?.level, 100)
    }

    func testSmallUsageChunksMatchSingleDelta() async throws {
        let (small, _, _) = try fixture()
        let (large, _, _) = try fixture()
        await small.hatch(baseID: 1)
        await large.hatch(baseID: 1)
        for _ in 0..<20 { small.applyUsage(1) }
        large.applyUsage(20)
        XCTAssertEqual(small.state.active?.profile?.experienceTokens, 20)
        XCTAssertEqual(small.state.active?.profile?.experienceTokens, large.state.active?.profile?.experienceTokens)
        XCTAssertEqual(small.state.active?.profile?.level, large.state.active?.profile?.level)
    }

    /// The usage counter of an old save is not experience: a lost profile is rebuilt from the forms reached.
    func testALostProfileIsRebuiltFromTheFormsReachedAtTheCurrentBoost() throws {
        var seed = CompanionState()
        seed.active = MonState(baseID: 1, pathIDs: [1, 2], plannedPathIDs: [1, 2, 3],
                               stageIndex: 1, usedAtStage: 6_250_000, rarity: .common,
                               totalForms: 3, hasGrowthBoost: true)
        let (s, _, _) = try fixture(seed)
        XCTAssertEqual(s.state.active?.profile?.level, 16, "Ivysaur was reached")
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 11 * 19_500_000, "39M / 2 a level")
    }

    func testOfflineOverflowCatchesUpWhenLineLoads() async throws {
        var seed = CompanionState()
        seed.active = MonState(baseID: 1, pathIDs: [1], plannedPathIDs: [1, 2, 3],
                               stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 3)
        let (s, _, _) = try fixture(seed)
        s.applyUsage(4_000_000_000)   // 39M a level: far past Lv.100 while the line is not loaded
        XCTAssertEqual(s.state.active?.profile?.experienceTokens, 4_000_000_000)
        XCTAssertEqual(s.state.active?.currentID, 1, "no line, no evolution yet")
        s.update(todayTokensByProvider: [:], todayDate: "day", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: false)
        for _ in 0..<200 {
            if s.state.active?.currentID == 3 { break }
            await Task.yield()
        }
        XCTAssertNotNil(s.state.active, "stays in the party at the limit")
        XCTAssertEqual(s.state.active?.profile?.level, 100)
        XCTAssertEqual(s.state.active?.currentID, 3, "the evolutions the line could not judge are caught up")
    }

    func testImportKeepsEarnedIdentityAndLevel() async throws {
        let (source, _, _) = try fixture(forms: 1)
        await source.hatch(baseID: 1)
        source.applyUsage(375_000_000)
        let original = try XCTUnwrap(source.state.active?.profile)
        XCTAssertEqual(original.level, 14, "375M at 39M a level")
        let data = try SaveTransfer.encode(state: source.state, appVersion: "test",
                                           deviceName: "source", now: Date())
        let (destination, _, _) = try fixture(forms: 1)
        try destination.applySave(SaveTransfer.decode(data), todayTokensByProvider: [:],
                                  todayDate: "day", hasUsageData: false)
        XCTAssertEqual(destination.state.active?.profile?.instanceID, original.instanceID)
        XCTAssertEqual(destination.state.active?.profile?.ivs, original.ivs)
        XCTAssertEqual(destination.state.active?.profile?.level, 14)
        for _ in 0..<200 {
            if destination.currentLine != nil { break }
            await Task.yield()
        }
        destination.applyUsage(destination.tokensToMaxLevel)
        XCTAssertEqual(destination.state.active?.profile?.level, 100)
    }

    func testReachingTheLimitFinalizesTheLimitProfile() async throws {
        let (s, _, _) = try fixture(CompanionState())
        await s.hatch(baseID: 1)
        await s.loadPokemonDetails(speciesID: 3)
        s.applyUsage(4_000_000_000)   // 4B against 3.705B to Lv.100 at 39M a level
        XCTAssertNotNil(s.state.active, "stays in the party at the limit")
        XCTAssertEqual(s.state.active?.profile?.level, 100)
    }
}
