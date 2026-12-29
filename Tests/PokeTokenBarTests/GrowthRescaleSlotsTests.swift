import XCTest
@testable import PokeTokenBar

// Internal unit tests (issue #7 rework, levels since #59, launch-time only since #151): re-pricing a stored growth scale
// reaches EVERY cell that carries progress — party individuals and eggs, boxed individuals and eggs — not just the
// representative. An egg keeps its earned fraction; an individual keeps its level and the fraction of it already earned
// (its experience is re-priced, nobody gains or loses a level).
@MainActor
final class GrowthRescaleSlotsTests: XCTestCase {
    private let eggBase = PokemonBalance.eggHatchThreshold

    /// A Bulbasaur-line individual at `level`, `fraction` of the way through it at scale `growth`.
    private func mon(stage: Int = 0, level: Int, fraction: Double, growth: Double) -> MonState {
        let perLevel = Int(Double(ExperienceGroup.mediumSlow.tokensPerLevel) * growth)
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
        s.costsFixed = false   // a save from before D65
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

    private func makeStore(_ state: CompanionState, storedGrowth: Double, defaults: UserDefaults? = nil,
                           readOnlyDir: URL? = nil, stateDirOverride: String? = nil) throws -> CompanionStore {
        let dir = readOnlyDir ?? FileManager.default.temporaryDirectory.appendingPathComponent("growth-rescale-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: url)
        let suite = "growth-rescale-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(defaults ?? UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        defaults.set(storedGrowth, forKey: "growthDifficulty")
        if readOnlyDir != nil {
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
            addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        }
        let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [:])
        return CompanionStore(provider: StubProvider(value: line),
                              clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                              fileURL: url, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false,
                              defaults: defaults, stateDirOverride: stateDirOverride)
    }

    private func fraction(_ e: EggState) -> Double { Double(e.usage) / Double(eggBase) }

    private let startLevels = [20, 33, 50, 8]   // party rep, party member, boxed, second boxed
    private let startFractions = [0.6, 0.25, 0.75, 0.1]

    private func assertEveryCellKeepsItsFraction(_ s: CompanionStore,
                                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let p = s.state.party, b = s.state.boxes[0]
        let acc = 0.0001
        let cells = [try XCTUnwrap(p[0].mon), try XCTUnwrap(p[1].mon), b.mons[0], b.mons[1]]
        for (cell, name) in zip(cells.indices, ["representative", "party individual", "boxed individual", "second boxed individual"]) {
            let m = cells[cell]
            XCTAssertEqual(m.profile?.level, startLevels[cell], "\(name): level kept", file: file, line: line)
            XCTAssertEqual(s.growthProgress(of: m), startFractions[cell], accuracy: acc, "\(name): fraction kept", file: file, line: line)
            XCTAssertEqual(m.usedAtStage, 0, "\(name): the legacy usage counter is not touched", file: file, line: line)
        }
        XCTAssertEqual(fraction(try XCTUnwrap(p[2].egg)), 0.5, accuracy: acc, "party egg", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(p[3].egg)), 0.9, accuracy: acc, "second party egg", file: file, line: line)
        XCTAssertEqual(fraction(try XCTUnwrap(b.eggs[0].egg)), 0.4, accuracy: acc, "boxed egg", file: file, line: line)
    }

    // The reviewer's repro: an egg that is not the representative must not hatch from the re-pricing alone.
    func test_eggThatIsNotTheRepresentativeKeepsItsProgressAfterRepricingAndBeingChosen() async throws {
        let s = try makeStore(state(growth: 0.1), storedGrowth: 0.1)
        XCTAssertTrue(s.setRepresentative(slotID: s.state.party[2].id))
        XCTAssertEqual(s.eggProgress, 0.5, accuracy: 0.0001)
        XCTAssertTrue(s.isEgg)
        // let the prefetch task started by `setRepresentative` finish before the test ends
        _ = await waitUntil { s.state.pendingHatchID != nil }
    }

    // 20 and 0.01 are outside the last settings range; older releases banked progress there.
    func test_launchRepricesEveryCellFromEveryStoredScale() throws {
        for stored in [0.0001, 0.01, 0.1, 2.0, 20.0] {
            let s = try makeStore(state(growth: stored), storedGrowth: stored)
            try assertEveryCellKeepsItsFraction(s)
        }
    }

    func test_anIncompleteEggStaysIncompleteInEveryCellAfterRounding() throws {
        var st = state(growth: 2)
        let oneShort = eggBase * 2 - 1
        st.party[2].egg?.usage = oneShort
        st.boxes[0].eggs[0].egg?.usage = oneShort
        let s = try makeStore(st, storedGrowth: 2)
        XCTAssertLessThan(try XCTUnwrap(s.state.party[2].egg).usage, eggBase)
        XCTAssertLessThan(try XCTUnwrap(s.state.boxes[0].eggs[0].egg).usage, eggBase)
    }

    func test_aCompletedEggAndALv100StayCompletedInTheirCells() throws {
        var st = state(growth: 0.1)
        st.party[2].egg?.usage = eggBase / 5                         // twice its threshold at 0.1
        st.boxes[0].mons[0].profile?.level = 100
        let s = try makeStore(st, storedGrowth: 0.1)
        XCTAssertEqual(s.state.party[2].egg?.usage, eggBase * 2)
        XCTAssertEqual(s.state.boxes[0].mons[0].profile?.level, 100, "a fully grown individual stays fully grown")
    }

    func test_aStateDirOverrideRunLeavesTheStoredScaleForTheRealSave() throws {
        let suite = "growth-rescale-override-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let s = try makeStore(state(growth: 0.1), storedGrowth: 0.1, defaults: defaults, stateDirOverride: "/tmp/qa-state")
        try assertEveryCellKeepsItsFraction(s)
        XCTAssertEqual(defaults.object(forKey: "growthDifficulty") as? Double, 0.1)
    }

    func test_aFailedSaveKeepsTheStoredScaleUntilTheRepricedProgressIsOnDisk() throws {
        let suite = "growth-rescale-keys-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("growth-rescale-locked-\(UUID().uuidString)")
        let s = try makeStore(state(growth: 0.1), storedGrowth: 0.1, defaults: defaults, readOnlyDir: dir)
        XCTAssertEqual(defaults.object(forKey: "growthDifficulty") as? Double, 0.1,
                       "the file is still at 0.1, so the next launch must know it")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        s.save()
        XCTAssertNil(defaults.object(forKey: "growthDifficulty"))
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
