import XCTest
@testable import PokeTokenBar

/// Unit tests for the branches of #159 Part B the scenarios do not reach.
@MainActor
final class EvolvedLookTests: XCTestCase {
    func test_Given_RockruffsThreeRows_When_ReadingTheCondition_Then_TheTimeRangesDoNotOverlap() {
        let texts = HiddenEvolutions.edges(from: 744).map { $0.conditionText(.en) }
        XCTAssertEqual(texts, ["Lv.25 · Daytime (06-17h)", "Lv.25 · Night (18-06h)", "Lv.25 · Dusk (17-18h)"])
        // Other day rows keep their own range.
        XCTAssertEqual(HiddenEvolutions.edges(from: 696).map { $0.conditionText(.en) }, ["Lv.39 · Daytime (06-18h)"])
    }

    func test_Given_OnlyAMidnightLycanroc_When_ReadingARockruffSection_Then_ItCountsAsRegistered() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("evolved-look-unit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        let rockruff = MonState(baseID: 744, pathIDs: [744], plannedPathIDs: [744], stageIndex: 0, usedAtStage: 0,
                                rarity: .common, totalForms: 1, isShiny: false, nature: .hardy,
                                profile: PokemonProfile.generate(seed: 1))
        var lycanroc = rockruff
        lycanroc.pathIDs = [744, 745]
        lycanroc.stageIndex = 1
        lycanroc.form = PokemonForm("midnight")
        lycanroc.profile = PokemonProfile.generate(seed: 2)
        var state = CompanionState()
        state.active = rockruff
        state.boxes = [Box()]
        state.boxes[0].mons = [lycanroc]
        try JSONEncoder().encode(state).write(to: file)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: dir.lastPathComponent))
        defer { defaults.removePersistentDomain(forName: dir.lastPathComponent) }
        let store = CompanionStore(fileURL: file, rng: SeededRNG(seed: 1), defaults: defaults)

        let id = try XCTUnwrap(store.state.active?.profile?.instanceID)
        XCTAssertEqual(store.evolutionSection(for: id)?.rows.count, 3)
    }
}
