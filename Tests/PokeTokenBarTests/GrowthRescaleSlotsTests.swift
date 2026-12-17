import XCTest
@testable import PokeTokenBar

// Internal unit tests (issue #7 rework, levels since #59): a growth-difficulty change or the launch-time range migration
// reaches EVERY cell that carries progress — party individuals and eggs, boxed individuals and eggs — not just the
// representative. An egg keeps its earned fraction; an individual keeps the experience it received and its level only
// ever goes up (an easier difficulty raises it, a harder one keeps it).
@MainActor
final class GrowthRescaleSlotsTests: XCTestCase {
    private let eggBase = PokemonBalance.eggHatchThreshold

    /// A Bulbasaur-line individual at `level`, `fraction` of the way through it at difficulty `growth`.
    private func mon(stage: Int = 0, level: Int, fraction: Double, growth: Double) -> MonState {
        let perLevel = PokemonBalance.tokensPerLevel(group: .mediumSlow, difficulty: growth)
        var profile = PokemonProfile.generate(seed: UInt64(level), instanceID: "cell-\(level)")
        profile.level = level
        profile.experienceTokens = (level - 5) * perLevel + Int(Double(perLevel) * fraction)
        profile.evolutionCheckedLevel = level
        return MonState(baseID: 1, pathIDs: Array([1, 2, 3].prefix(stage + 1)), plannedPathIDs: [1, 2, 3],
                        stageIndex: stage, usedAtStage: 0, rarity: .common, totalForms: 3, profile: profile)
    }

    private func egg(fraction: Double, growth: Double) -> EggState {
        var e = EggState()
        e.usage = Int(Double(eggBase) * growth * fraction)
        return e
    }

    /// Seven cells with a different earned fraction each, seeded for threshold scale `growth`.
    /// party: [representative individual, individual, egg, egg]   box: [individual, individual], [egg]
    private func state(growth: Double) -> CompanionState {
        var s = CompanionState()
        s.installBaselineSet = true
        s.lastDate = "d1"
        s.party = [PartySlot(id: "p-rep", mon: mon(level: 20, fraction: 0.6, growth: growth)),
                   PartySlot(id: "p-mon", mon: mon(stage: 1, level: 33, fraction: 0.25, growth: growth)),
                   PartySlot(id: "p-egg1", mon: nil, egg: egg(fraction: 0.5, growth: growth)),
                   PartySlot(id: "p-egg2", mon: nil, egg: egg(fraction: 0.9, growth: growth))]
        s.representativeID = "p-rep"
        s.boxes = [Box(mons: [mon(stage: 2, level: 50, fraction: 0.75, growth: growth), mon(level: 8, fraction: 0.1, growth: growth)],
                       eggs: [PartySlot(id: "b-egg", mon: nil, egg: egg(fraction: 0.4, growth: growth))])]
        return s
    }

    private func makeStore(_ state: CompanionState, storedGrowth: Double) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("growth-rescale-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: url)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "growth-rescale-\(UUID().uuidString)"))
        defaults.set(storedGrowth, forKey: "growthDifficulty")
        let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [:])
        return CompanionStore(provider: StubProvider(value: line),
                              clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                              fileURL: url, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false,
                              defaults: defaults)
    }

    /// The level an individual should have after the difficulties it went through (`seen`, in order): the highest level
    /// any of them bought, never lower than where it started.
    private func expectedLevel(_ m: MonState, started: Int, seen: [Double]) -> Int {
        let experience = m.profile?.experienceTokens ?? 0
        return seen.map { PokemonBalance.level(cumulative: experience, group: .mediumSlow, difficulty: $0) }.reduce(started, max)
    }

    private func fraction(_ e: EggState, growth: Double) -> Double {
        Double(e.usage) / Double(PokemonBalance.scaled(eggBase, by: growth))
    }

    private let startLevels = [20, 33, 50, 8]   // party rep, party member, boxed, second boxed

    private func assertEveryCellKeepsItsFraction(_ s: CompanionStore, seen: [Double],
                                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let p = s.state.party, b = s.state.boxes[0]
        let growth = try XCTUnwrap(seen.last)
        let acc = 0.0001
        let cells = [try XCTUnwrap(p[0].mon), try XCTUnwrap(p[1].mon), b.mons[0], b.mons[1]]
        for (cell, name) in zip(cells.indices, ["representative", "party individual", "boxed individual", "second boxed individual"]) {
            let m = cells[cell]
            XCTAssertEqual(m.profile?.level, expectedLevel(m, started: startLevels[cell], seen: seen), name, file: file, line: line)
            XCTAssertEqual(m.usedAtStage, 0, "\(name): the legacy usage counter is not touched", file: file, line: line)
        }
        XCTAssertEqual(fraction(try XCTUnwrap(p[2].egg), growth: growth), 0.5, accuracy: acc, "party egg", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(p[3].egg), growth: growth), 0.9, accuracy: acc, "second party egg", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(b.eggs[0].egg), growth: growth), 0.4, accuracy: acc, "boxed egg", file: file, line: line)
    }

    private func experiences(_ s: CompanionStore) -> [Int?] {
        let b = s.state.boxes[0]
        return [s.state.party[0].mon, s.state.party[1].mon, b.mons[0], b.mons[1]].map { $0?.profile?.experienceTokens }
    }

    // The reviewer's repro: an egg that is not the representative must not hatch from a Settings change alone.
    func test_eggTakenOffRepresentativeKeepsItsProgressWhenDifficultyDropsAndItIsChosenAgain() async throws {
        let s = try makeStore(state(growth: 1), storedGrowth: 1)
        let eggID = s.state.party[2].id
        s.setGrowthDifficulty(0.1)
        XCTAssertTrue(s.setRepresentative(slotID: eggID))
        XCTAssertEqual(s.eggProgress, 0.5, accuracy: 0.0001, "500K of a 500K threshold would hatch it")
        XCTAssertTrue(s.isEgg)
        // let the prefetch task started by `setRepresentative` finish before the test ends
        _ = await waitUntil { s.state.pendingHatchID != nil }
    }

    func test_everyCellKeepsItsFractionWhenDifficultyDropsThenRises() throws {
        let s = try makeStore(state(growth: 1), storedGrowth: 1)
        let received = experiences(s)
        s.setGrowthDifficulty(0.1)
        try assertEveryCellKeepsItsFraction(s, seen: [1, 0.1])
        XCTAssertEqual(experiences(s), received, "the experience received is not repriced")
        XCTAssertGreaterThan(s.state.party[1].mon?.profile?.level ?? 0, 33, "an easier difficulty raised the level of a non-representative too")
        s.setGrowthDifficulty(2.0)
        try assertEveryCellKeepsItsFraction(s, seen: [1, 0.1, 2.0])
        XCTAssertEqual(experiences(s), received)
    }

    func test_nothingIsCutWhenDifficultyRisesFromALowSetting() throws {
        let s = try makeStore(state(growth: 0.1), storedGrowth: 0.1)
        s.setGrowthDifficulty(1.5)
        try assertEveryCellKeepsItsFraction(s, seen: [0.1, 1.5])
        XCTAssertEqual(s.state.party[0].mon?.profile?.level, 20, "nothing is cut when it gets harder")
    }

    func test_anIncompleteEggStaysIncompleteInEveryCellAfterRounding() throws {
        var st = state(growth: 1)
        let oneShort = eggBase - 1
        st.party[2].egg?.usage = oneShort
        st.boxes[0].eggs[0].egg?.usage = oneShort
        let s = try makeStore(st, storedGrowth: 1)
        s.setGrowthDifficulty(0.1)
        let below = PokemonBalance.scaled(eggBase, by: 0.1)
        XCTAssertLessThan(try XCTUnwrap(s.state.party[2].egg).usage, below)
        XCTAssertLessThan(try XCTUnwrap(s.state.boxes[0].eggs[0].egg).usage, below)
    }

    func test_aCompletedEggAndALv100StayCompletedInTheirCells() throws {
        var st = state(growth: 1)
        st.party[2].egg?.usage = eggBase * 2                         // already past its threshold
        st.boxes[0].mons[0].profile?.level = 100
        let s = try makeStore(st, storedGrowth: 1)
        s.setGrowthDifficulty(0.1)
        XCTAssertEqual(s.state.party[2].egg?.usage, PokemonBalance.scaled(eggBase, by: 0.1) * 2)
        XCTAssertEqual(s.state.boxes[0].mons[0].profile?.level, 100, "a fully grown individual stays fully grown")
    }

    // Launch-time path: UserDefaults holds a value from the pre-narrowing range, the save holds progress
    // priced in that range. Both must be repriced into the clamped range for every cell.
    func test_launchMigrationRepricesEveryCellForBothOutOfRangeEnds() throws {
        for (stored, clamped) in [(20.0, 2.0), (0.01, 0.1)] {
            let s = try makeStore(state(growth: stored), storedGrowth: stored)
            XCTAssertEqual(s.growthDifficulty, clamped)
            try assertEveryCellKeepsItsFraction(s, seen: [clamped])
        }
    }

    func test_launchWithAnInRangeStoredDifficultyLeavesEveryCellUntouched() throws {
        let st = state(growth: 0.5)
        let s = try makeStore(st, storedGrowth: 0.5)
        XCTAssertEqual(s.state.party[2].egg?.usage, st.party[2].egg?.usage)
        XCTAssertEqual(s.state.party[1].mon?.profile, st.party[1].mon?.profile)
        XCTAssertEqual(s.state.boxes[0].mons[0].profile, st.boxes[0].mons[0].profile)
        XCTAssertEqual(s.state.boxes[0].eggs[0].egg?.usage, st.boxes[0].eggs[0].egg?.usage)
    }
}

private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}
