import XCTest
@testable import PokeTokenBar

/// The Mac name seam (#105 follow-up): looked up once, never asked for when a recorded trainer answers.
@MainActor
final class TrainerNameHostTests: XCTestCase {
    private struct NoProvider: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    private func store(trainer: OriginalTrainer?) throws -> CompanionStore {
        var mon = MonState(baseID: 25, pathIDs: [25], plannedPathIDs: [25], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1, isShiny: false)
        mon.profile = PokemonProfile.generate(seed: 5, instanceID: "lead")
        mon.originalTrainer = trainer
        var state = CompanionState()
        state.language = .en
        state.party = [PartySlot(id: "lead", mon: mon)]
        state.representativeID = "lead"
        state.boxes = [Box()]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tn-host-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "tn-host-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: NoProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 1), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    func test_Given_TheProcessHostName_When_AskedTwice_Then_ItIsNonEmptyAndTheSameValue() {
        XCTAssertFalse(TrainerName.hostName.isEmpty)
        XCTAssertEqual(TrainerName.hostName, TrainerName.hostName)
    }

    func test_Given_ASavedNameAndNone_When_CurrentIsAskedWithAHostName_Then_TheSavedNameWinsAndTheHostNameIsTheFallback() throws {
        let suite = "tn-host-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(TrainerName.current(defaults: defaults, hostName: "Host"), "Host")
        TrainerName.set("Jiwoo", defaults: defaults)
        XCTAssertEqual(TrainerName.current(defaults: defaults, hostName: "Host"), "Jiwoo")
    }

    func test_Given_ARecordedTrainerAndMyOwnLead_When_TheLineIsBuilt_Then_MyNameIsOnlyAskedForMyOwn() throws {
        var asked = 0
        let name: () -> String = { asked += 1; return "Me" }
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: try store(trainer: OriginalTrainer(id: "d", name: "Red")), myName: name()), "Original Trainer Red")
        XCTAssertEqual(asked, 0, "a recorded trainer answers without my name")
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: try store(trainer: nil), myName: name()), "Original Trainer Me")
        XCTAssertEqual(asked, 1, "my own individual asks once")
    }
}
