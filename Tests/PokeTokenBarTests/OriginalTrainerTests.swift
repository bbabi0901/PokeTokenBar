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

@MainActor
final class TradeNearbyDisplayNameTests: XCTestCase {
    private func me(_ nearby: TradeNearby) -> [TradePeer] {
        nearby.transports.compactMap { ($0 as? TradeNetworkTransport)?.me ?? ($0 as? TradeMultipeerTransport)?.me }
    }

    func test_TransportsAdvertiseTheTrainerNameAndAnExplicitNameWins() throws {
        let name = "ot-nearby-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        TrainerName.set("윤수", defaults: d)
        let nearby = TradeNearby.live(defaults: d, useNetwork: true, useMultipeer: true)
        XCTAssertEqual(nearby.transports.count, 2)
        XCTAssertEqual(me(nearby).count, 2)
        for peer in me(nearby) {
            XCTAssertEqual(peer.displayName, "윤수")
            XCTAssertEqual(peer.deviceID, nearby.deviceID)
        }
        let explicit = TradeNearby.live(defaults: d, displayName: "Fixed", useNetwork: true, useMultipeer: true)
        XCTAssertEqual(me(explicit).map(\.displayName), ["Fixed", "Fixed"])
    }

    func test_PartsSplitTheLineIntoLabelAndName() {
        let l = L(.en)
        let p = OriginalTrainerText.parts(for: OriginalTrainer(id: "d", name: "Yunsu"), myName: "Jiu", l: l)
        XCTAssertEqual(p.label, l.originalTrainerLabel)
        XCTAssertEqual(p.name, "Yunsu")
        XCTAssertEqual(OriginalTrainerText.parts(for: nil, myName: "Jiu", l: l).name, "Jiu")
        XCTAssertEqual(OriginalTrainerText.parts(for: OriginalTrainer(id: "d", name: ""), myName: "Jiu", l: l).name, l.trainerUnknown)
        XCTAssertEqual(OriginalTrainerText.line(for: nil, myName: "Jiu", l: l), "\(p.label) Jiu")
    }
}
