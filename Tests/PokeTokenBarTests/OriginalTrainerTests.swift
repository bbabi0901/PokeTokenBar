import XCTest
@testable import PokeTokenBar

final class OriginalTrainerTests: XCTestCase {
    func test_StoredNameIsEmptyWhenUnsetAndTrimmedWhenSet() throws {
        let name = "ot-unit-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        XCTAssertEqual(TrainerName.stored(defaults: d), "")
        TrainerName.set("  윤수 ", defaults: d)
        XCTAssertEqual(TrainerName.stored(defaults: d), "윤수")
        TrainerName.set("   ", defaults: d)
        XCTAssertEqual(TrainerName.stored(defaults: d), "")
    }

    func test_DexEntryAndGraduatedMonCarryTheOriginalTrainer() {
        var mon = MonState(baseID: 1, pathIDs: [1], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
        mon.originalTrainer = OriginalTrainer(id: "d", name: "윤수")
        let entry = DexEntry(mon, id: "x")
        XCTAssertEqual(entry.originalTrainer, OriginalTrainer(id: "d", name: "윤수"))
        XCTAssertEqual(MonState(graduated: entry).originalTrainer, OriginalTrainer(id: "d", name: "윤수"))
        let decoded = try? JSONDecoder().decode(DexEntry.self, from: JSONEncoder().encode(entry))
        XCTAssertEqual(decoded?.originalTrainer, OriginalTrainer(id: "d", name: "윤수"))
    }

    func test_MalformedOriginalTrainerDecodesToNilWithoutLosingTheIndividual() throws {
        let mon = MonState(baseID: 1, pathIDs: [1], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(mon)) as? [String: Any])
        object["originalTrainer"] = "garbage"
        let decoded = try JSONDecoder().decode(MonState.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.originalTrainer)
    }
}
