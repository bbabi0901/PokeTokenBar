import XCTest
@testable import PokeTokenBar

// Internal unit tests (issue #7 rework): what `setRepresentative` must drop when the one being raised changes.
@MainActor
final class RepresentativeSwitchTests: XCTestCase {
    private func twoMonState() -> CompanionState {
        var s = CompanionState()
        s.installBaselineSet = true
        s.lastDate = "d1"
        s.claimedTodayTokensByProvider = ["test": 0]
        // Same species on purpose: a late line load for the old representative would still pass the
        // `latest.baseID == a.baseID` check, so only the generation bump rejects it.
        func mon() -> MonState {
            MonState(baseID: 1, pathIDs: [1], plannedPathIDs: [1, 2, 3], stageIndex: 0, usedAtStage: 0,
                     rarity: .common, totalForms: 3)
        }
        s.party = [PartySlot(id: "p-a", mon: mon()), PartySlot(id: "p-b", mon: mon())]
        s.representativeID = "p-a"
        s.inventory[ItemKind.mint.rawValue] = 1
        s.inventory[ItemKind.rareCandy.rawValue] = 1
        return s
    }

    private func makeStore(_ state: CompanionState, provider: any PokeProviding) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rep-switch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: url)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "rep-switch-\(UUID().uuidString)"))
        return CompanionStore(provider: provider, clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                              fileURL: url, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false,
                              defaults: defaults)
    }

    private let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: [
        EvoNode(speciesID: 2, children: [EvoNode(speciesID: 3, children: [])])]), rarity: .common, names: [:])

    func test_switchingRepresentativeDropsTheOldOnesOneShotCandyAndMintFeedback() async throws {
        let s = try makeStore(twoMonState(), provider: StubProvider(value: line))
        let other = s.state.party[1].id
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        let loaded = await waitUntil { s.currentLine != nil }   // candies need the evolution line
        XCTAssertTrue(loaded)
        XCTAssertNotNil(s.useMint())
        s.useRareCandy()
        XCTAssertNotNil(s.mintFeedbackNature)
        XCTAssertGreaterThan(s.candyFeedbackAmount, 0)
        XCTAssertTrue(s.setRepresentative(slotID: other))
        XCTAssertNil(s.mintFeedbackNature)
        XCTAssertEqual(s.candyFeedbackAmount, 0)
        _ = await waitUntil { s.currentLine != nil }   // let the line load started by the switch finish
    }

    // A line load for the old representative is still suspended when the representative changes; its late
    // result must not be applied to the new one (same species, so only the generation bump rejects it).
    func test_aLineLoadStartedForTheOldRepresentativeIsNotAppliedAfterTheSwitch() async throws {
        let provider = GatedLineProvider(value: line)
        let s = try makeStore(twoMonState(), provider: provider)
        let other = s.state.party[1].id
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        let deadline = Date().addingTimeInterval(2)
        while !(await provider.isSuspended()), Date() < deadline { try? await Task.sleep(nanoseconds: 1_000_000) }
        let suspended = await provider.isSuspended()
        XCTAssertTrue(suspended)

        XCTAssertTrue(s.setRepresentative(slotID: other))
        await provider.resume()
        // Give the released load every chance to run; the new representative's own load is held off by
        // the old one's lock until the next update tick, so nothing may have been published.
        _ = await waitUntil(timeout: 0.3) { s.currentLine != nil }
        XCTAssertNil(s.currentLine)
    }

    func test_eggTierAndPrayersWriteThroughToTheRepresentativeEggOnly() {
        var s = CompanionState()
        s.party = [PartySlot(id: "e1", mon: nil), PartySlot(id: "e2", mon: nil)]
        s.representativeID = "e2"
        s.eggTier = .rare
        s.eggPrayers = PrayerRecord(count: 4)
        XCTAssertNil(s.party[0].egg?.tier)
        XCTAssertNil(s.party[0].egg?.prayers)
        XCTAssertEqual(s.party[1].egg?.tier, .rare)
        XCTAssertEqual(s.party[1].egg?.prayers?.count, 4)
        XCTAssertEqual(s.eggTier, .rare)
        XCTAssertEqual(s.eggPrayers?.count, 4)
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

private actor GatedLineProvider: PokeProviding {
    private let value: EvoLine
    private var continuation: CheckedContinuation<EvoLine, Never>?
    private var suspended = false

    init(value: EvoLine) { self.value = value }

    func line(baseSpeciesID: Int) async throws -> EvoLine {
        await withCheckedContinuation { continuation in
            precondition(self.continuation == nil, "only one line request may be suspended")
            self.continuation = continuation
            suspended = true
        }
    }

    func baseSpeciesIndex() async throws -> [BaseSpecies] { [BaseSpecies(id: value.baseID, captureRate: 255)] }

    func isSuspended() -> Bool { suspended }

    func resume() {
        let pending = continuation
        continuation = nil
        suspended = false
        pending?.resume(returning: value)
    }
}
