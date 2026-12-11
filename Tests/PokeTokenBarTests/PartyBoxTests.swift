import XCTest
@testable import PokeTokenBar

/// Internal unit tests for the party/box model (the issue #2 scenarios live in SaveV2ScenarioTests).
final class PartyBoxTests: XCTestCase {
    private func mon(_ id: String, base: Int = 1) -> MonState {
        MonState(baseID: base, pathIDs: [base], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1,
                 profile: PokemonProfile.generate(seed: 1, instanceID: id))
    }

    func testFreshStateHasOneEggSlotThatIsTheRepresentative() {
        let s = CompanionState()
        XCTAssertEqual(s.saveVersion, 2)
        XCTAssertEqual(s.party.count, 1)
        XCTAssertNil(s.party[0].mon)
        XCTAssertEqual(s.representativeID, s.party[0].id)
        XCTAssertNil(s.active)
        XCTAssertEqual(s.boxes.count, 1)
    }

    func testSettingActiveKeepsSlotIDAndRepresentativeInSyncWithInstanceID() {
        var s = CompanionState()
        let eggID = s.party[0].id
        s.active = mon("inst-a")
        XCTAssertEqual(s.party.map(\.id), ["inst-a"])
        XCTAssertEqual(s.representativeID, "inst-a")
        s.active?.usedAtStage = 5   // read-modify-write must not disturb the identity
        XCTAssertEqual(s.party.map(\.id), ["inst-a"])
        s.active = nil
        XCTAssertNil(s.party[0].mon)
        XCTAssertNotEqual(s.party[0].id, "inst-a", "a released slot must not keep the individual's id")
        XCTAssertNotEqual(s.party[0].id, eggID)
        XCTAssertEqual(s.representativeID, s.party[0].id)
    }

    func testOnlyTheRepresentativeSlotIsActiveAndOtherPartyMonsStayRegistered() {
        var s = CompanionState()
        s.party = [PartySlot(id: "a", mon: mon("a", base: 1)), PartySlot(id: "b", mon: mon("b", base: 4))]
        s.representativeID = "b"
        XCTAssertEqual(s.active?.baseID, 4)
        s.active?.usedAtStage = 9
        XCTAssertEqual(s.party[0].mon?.usedAtStage, 0, "tokens only reach the representative")
        XCTAssertEqual(s.party[1].mon?.usedAtStage, 9)
        XCTAssertEqual(s.registeredEntries.map(\.baseID), [1], "the representative is synthesized by the store")
        XCTAssertTrue(s.ownsSpecies(1) && s.ownsSpecies(4))
    }

    func testMoreThan30GraduationRecordsSpillIntoFurtherBoxesWithoutLoss() throws {
        let records = (0..<31).map {
            #"{"id":"g\#($0)","baseID":1,"finalID":1,"chainOrder":[1],"rarity":"common","caughtAt":\#($0)}"#
        }.joined(separator: ",")
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(#"{"dex":[\#(records)]}"#.utf8))
        XCTAssertEqual(s.boxes.map(\.mons.count), [30, 1])
        XCTAssertEqual(s.boxMons.compactMap { $0.profile?.instanceID }, (0..<31).map { "g\($0)" })
        XCTAssertTrue(s.dex.isEmpty)
    }

    func testReleasedRecordsStayRegistrationsAndNeverBecomeIndividuals() throws {
        let json = #"{"dex":[{"id":"r","baseID":19,"finalID":20,"chainOrder":[19,20],"rarity":"common","isShiny":true,"releasedAt":5}]}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertTrue(s.boxMons.isEmpty)
        XCTAssertEqual(s.dex.map(\.id), ["r"])
        XCTAssertTrue(s.ownsShinySpecies(20))
        XCTAssertEqual(s.dexCount, 1)
    }

    func testCorruptPartySlotIsDroppedNotTurnedIntoAnEgg() throws {
        let json = #"{"saveVersion":2,"party":[{"id":"bad","mon":{"baseID":1}},"#
            + #"{"id":"ok"}],"boxes":[{"mons":[]}]}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.party.map(\.id), ["ok"])
        XCTAssertEqual(s.representativeID, "ok")
    }

    func testV2RoundTripKeepsPartyBoxAndRepresentative() throws {
        var s = CompanionState()
        s.party = [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "egg", mon: nil)]
        s.boxes = [Box(mons: [mon("boxed", base: 4)])]
        s.representativeID = "egg"
        let back = try JSONDecoder().decode(CompanionState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.party.map(\.id), ["a", "egg"])
        XCTAssertNil(back.party[1].mon)
        XCTAssertEqual(back.boxMons.compactMap { $0.profile?.instanceID }, ["boxed"])
        XCTAssertEqual(back.representativeID, "egg")
        XCTAssertNil(back.active)
    }

    func testSanitizedClampsBoxedAndNonRepresentativeMonsToo() {
        var s = CompanionState()
        var huge = mon("boxed")
        huge.totalForms = 10_000
        huge.usedAtStage = Int.max
        s.boxes = [Box(mons: [huge])]
        var other = mon("p2")
        other.totalForms = 10_000
        s.party.append(PartySlot(id: "p2", mon: other))
        let clean = SaveTransfer.sanitized(s)
        XCTAssertEqual(clean.boxMons[0].totalForms, 12)
        XCTAssertEqual(clean.boxMons[0].usedAtStage, SaveTransfer.maxTokenValue)
        XCTAssertEqual(clean.party[1].mon?.totalForms, 12)
    }
}
