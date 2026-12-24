import XCTest
@testable import PokeTokenBar

final class PokerusTests: XCTestCase {
    func test_SystemRandomStaysInRangeAndSeesEveryStrain() {
        var random = SystemPokerusRandom()
        let strains = Set((0..<400).map { _ in random.strainDays() })
        XCTAssertEqual(strains, [1, 2, 3, 4])
        XCTAssertTrue((0..<400).contains { _ in random.spreads(fromIndex: 0, toIndex: 1) })
        XCTAssertFalse((0..<400).allSatisfy { _ in random.spreads(fromIndex: 0, toIndex: 1) })
    }

    func test_CatchUpKeepsOnlyTheMostRecent7Days() {
        // 20 ended days, strain 4 with 4 left: only 7 processed -> cured; a token flag on the dropped first day is not used
        var dice = PokerusDice(); dice.alwaysSpread = true
        let party = [pkSlot("a", inf(4, 4)), pkSlot("b")]
        let r = Pokerus.advance(party: party, representativeIndex: 0, accumulating: .init(day: "2026-12-01", tokensUsed: true),
                                today: "2026-12-21", tokensUsedNow: false, random: &dice)
        XCTAssertEqual(pkStatuses(r.party), [.cured, nil])
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0, "the token day fell out of the 7-day window")
    }

    func test_UnreadableTodayChangesNothing() {
        var dice = PokerusDice(); dice.alwaysSpread = true
        let party = [pkSlot("a", inf(4, 4))]
        let acc = PokerusAccumulation(day: "2026-12-01", tokensUsed: true)
        for bad in ["d1", "", "2026-13-01", "2026-02-30", "2026-1-01"] {
            let r = Pokerus.advance(party: party, representativeIndex: 0, accumulating: acc, today: bad, tokensUsedNow: true, random: &dice)
            XCTAssertEqual(pkStatuses(r.party), pkStatuses(party), bad)
            XCTAssertEqual(r.accumulating, acc, bad)
            XCTAssertFalse(Pokerus.isDay(bad))
        }
    }

    func test_StatusJSONShapeRoundTrips() throws {
        for s in [inf(4, 2), .cured] as [PokerusStatus] {
            let data = try JSONEncoder().encode(s)
            XCTAssertEqual(try JSONDecoder().decode(PokerusStatus.self, from: data), s)
        }
        XCTAssertEqual(String(data: try JSONEncoder().encode(PokerusStatus.cured), encoding: .utf8), #"{"cured":{}}"#)
    }
}
