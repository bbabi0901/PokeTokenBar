import XCTest
@testable import PokeTokenBar

// Internal unit tests (issue #7 rework): a growth-difficulty change or the launch-time range migration
// reprices banked progress of EVERY cell that carries progress — party individuals and eggs, boxed
// individuals and eggs — not just the representative.
@MainActor
final class GrowthRescaleSlotsTests: XCTestCase {
    private let eggBase = PokemonBalance.eggHatchThreshold

    private func mon(stage: Int = 0, fraction: Double, growth: Double) -> MonState {
        var m = MonState(baseID: 1, pathIDs: Array([1, 2, 3].prefix(stage + 1)), plannedPathIDs: [1, 2, 3],
                         stageIndex: stage, usedAtStage: 0, rarity: .common, totalForms: 3)
        m.usedAtStage = Int(Double(m.phaseThreshold) * growth * fraction)
        return m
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
        s.party = [PartySlot(id: "p-rep", mon: mon(fraction: 0.6, growth: growth)),
                   PartySlot(id: "p-mon", mon: mon(stage: 1, fraction: 0.25, growth: growth)),
                   PartySlot(id: "p-egg1", mon: nil, egg: egg(fraction: 0.5, growth: growth)),
                   PartySlot(id: "p-egg2", mon: nil, egg: egg(fraction: 0.9, growth: growth))]
        s.representativeID = "p-rep"
        s.boxes = [Box(mons: [mon(stage: 2, fraction: 0.75, growth: growth), mon(fraction: 0.1, growth: growth)],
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

    private func fraction(_ m: MonState, growth: Double) -> Double {
        Double(m.usedAtStage) / Double(PokemonBalance.scaled(m.phaseThreshold, by: growth))
    }

    private func fraction(_ e: EggState, growth: Double) -> Double {
        Double(e.usage) / Double(PokemonBalance.scaled(eggBase, by: growth))
    }

    private func assertEveryCellKeepsItsFraction(_ s: CompanionStore, growth: Double,
                                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let p = s.state.party, b = s.state.boxes[0]
        let acc = 0.0001
        XCTAssertEqual(fraction(try XCTUnwrap(p[0].mon), growth: growth), 0.6, accuracy: acc, "representative", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(p[1].mon), growth: growth), 0.25, accuracy: acc, "party individual", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(p[2].egg), growth: growth), 0.5, accuracy: acc, "party egg", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(p[3].egg), growth: growth), 0.9, accuracy: acc, "second party egg", file: file, line: line)
        XCTAssertEqual(fraction(b.mons[0], growth: growth), 0.75, accuracy: acc, "boxed individual", file: file, line: line)
        XCTAssertEqual(fraction(b.mons[1], growth: growth), 0.1, accuracy: acc, "second boxed individual", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(b.eggs[0].egg), growth: growth), 0.4, accuracy: acc, "boxed egg", file: file, line: line)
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
        s.setGrowthDifficulty(0.1)
        try assertEveryCellKeepsItsFraction(s, growth: 0.1)
        s.setGrowthDifficulty(2.0)
        try assertEveryCellKeepsItsFraction(s, growth: 2.0)
    }

    func test_nothingIsCutWhenDifficultyRisesFromALowSetting() throws {
        let s = try makeStore(state(growth: 0.1), storedGrowth: 0.1)
        s.setGrowthDifficulty(1.5)
        try assertEveryCellKeepsItsFraction(s, growth: 1.5)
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

    func test_aCompletedEggAndStageStayCompletedInTheirCells() throws {
        var st = state(growth: 1)
        st.party[2].egg?.usage = eggBase * 2                         // already past its threshold
        st.boxes[0].mons[0].usedAtStage = st.boxes[0].mons[0].phaseThreshold
        let s = try makeStore(st, storedGrowth: 1)
        s.setGrowthDifficulty(0.1)
        XCTAssertEqual(s.state.party[2].egg?.usage, PokemonBalance.scaled(eggBase, by: 0.1) * 2)
        let boxed = s.state.boxes[0].mons[0]
        XCTAssertEqual(boxed.usedAtStage, PokemonBalance.scaled(boxed.phaseThreshold, by: 0.1))
    }

    // Launch-time path: UserDefaults holds a value from the pre-narrowing range, the save holds progress
    // priced in that range. Both must be repriced into the clamped range for every cell.
    func test_launchMigrationRepricesEveryCellForBothOutOfRangeEnds() throws {
        for (stored, clamped) in [(20.0, 2.0), (0.01, 0.1)] {
            let s = try makeStore(state(growth: stored), storedGrowth: stored)
            XCTAssertEqual(s.growthDifficulty, clamped)
            try assertEveryCellKeepsItsFraction(s, growth: clamped)
        }
    }

    func test_launchWithAnInRangeStoredDifficultyLeavesEveryCellUntouched() throws {
        let st = state(growth: 0.5)
        let s = try makeStore(st, storedGrowth: 0.5)
        XCTAssertEqual(s.state.party[2].egg?.usage, st.party[2].egg?.usage)
        XCTAssertEqual(s.state.party[1].mon?.usedAtStage, st.party[1].mon?.usedAtStage)
        XCTAssertEqual(s.state.boxes[0].mons[0].usedAtStage, st.boxes[0].mons[0].usedAtStage)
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
