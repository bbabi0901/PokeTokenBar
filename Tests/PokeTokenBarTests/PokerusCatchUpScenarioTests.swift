import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 2: calendar days, catch-up and "once per day" (D58). Uses the helpers of PokerusScenarioTests.
//
// Interface these tests assume (new; see report):
//   Core/Pokerus.swift
//     enum Pokerus {
//         static let maxCatchUpDays = 7
//         /// Days are "yyyy-MM-dd" keys (`LocalUsageReader.todayKey()` form). `lastDay` = the last day processed (nil = never).
//         /// today <= lastDay (same day, or the clock went back) -> nothing changes, nothing rolls, `lastDay` is returned as it was.
//         /// Otherwise the most recent min(7, days since lastDay) days up to and including `today` are processed in order; every day
//         /// before today counts as a day WITHOUT tokens (the app was off), `today` uses `tokensUsedToday`. lastDay nil -> only `today`.
//         static func advance<R: PokerusRandom>(party: [PartySlot], representativeIndex: Int?, lastDay: String?, today: String,
//                                               tokensUsedToday: Bool, random: inout R)
//             -> (party: [PartySlot], events: [PokerusEvent], lastDay: String)
//     }
final class PokerusCatchUpScenarioTests: XCTestCase {
    private func advance(_ party: [PartySlot], rep: Int = 4, from last: String?, to today: String, tokens: Bool = false, _ dice: PokerusDice = PokerusDice())
        -> (party: [PartySlot], events: [PokerusEvent], lastDay: String) {
        var random = dice
        return Pokerus.advance(party: party, representativeIndex: rep, lastDay: last, today: today, tokensUsedToday: tokens, random: &random)
    }
    private func five(_ at: [Int: PokerusStatus]) -> [PartySlot] { (0..<5).map { pkSlot("p\($0)", at[$0]) } }

    // MARK: AC3

    func test_Given_3DaysLeft_When_TheNextDayArrivesWithoutTokens_Then_2DaysLeftAndTheDayIsRecorded() {
        let r = advance(five([1: inf(4, 3)]), from: "2026-12-09", to: "2026-12-10")
        XCTAssertEqual(pkStatuses(r.party)[1], inf(4, 2))
        XCTAssertEqual(r.lastDay, "2026-12-10")
    }

    func test_Given_3DaysLeft_When_ThreeDaysPassAcrossAMonthEnd_Then_Cured() {
        let r = advance(five([1: inf(4, 3)]), from: "2026-12-30", to: "2027-01-02")
        XCTAssertEqual(pkStatuses(r.party)[1], .cured)
        XCTAssertEqual(r.events, [.cured(slotID: "p1")])
        XCTAssertEqual(r.lastDay, "2027-01-02")
    }

    func test_Given_4DaysLeft_When_ThreeDaysPass_Then_1DayLeftNotCured() {
        let r = advance(five([1: inf(4, 4)]), from: "2026-12-30", to: "2027-01-02")
        XCTAssertEqual(pkStatuses(r.party)[1], inf(4, 1))
    }

    func test_Given_4DaysLeft_When_TenDaysPass_Then_Cured() {
        let r = advance(five([1: inf(4, 4)]), from: "2026-12-01", to: "2026-12-11")
        XCTAssertEqual(pkStatuses(r.party)[1], .cured)
        XCTAssertEqual(r.events, [.cured(slotID: "p1")])
    }

    func test_Given_NoDayEverProcessed_When_TheFirstDayArrives_Then_OnlyThatOneDayCountsDown() {
        let r = advance(five([1: inf(3, 3)]), from: nil, to: "2026-12-10")
        XCTAssertEqual(pkStatuses(r.party)[1], inf(3, 2))
        XCTAssertEqual(r.lastDay, "2026-12-10")
    }

    // MARK: AC8 - once a day, never backwards, skipped days have no tokens

    func test_Given_TheDayWasAlreadyProcessed_When_TheSameDayComesAgainEvenWithTokensAndHittingRolls_Then_NothingChanges() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        let first = advance(five([2: inf(3, 3)]), from: "2026-12-09", to: "2026-12-10", tokens: true, dice)
        let second = advance(first.party, from: first.lastDay, to: "2026-12-10", tokens: true, dice)
        XCTAssertEqual(pkStatuses(second.party), pkStatuses(first.party))
        XCTAssertTrue(second.events.isEmpty)
        XCTAssertEqual(second.lastDay, "2026-12-10")
        XCTAssertNotEqual(pkStatuses(first.party), pkStatuses(five([2: inf(3, 3)])), "the first run did change something")
    }

    func test_Given_TheClockWentBackTwoDays_When_Advancing_Then_NothingChangesAndTheLastDayStays() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let party = five([2: inf(3, 3)])
        let r = advance(party, from: "2026-12-10", to: "2026-12-08", tokens: true, dice)
        XCTAssertEqual(pkStatuses(r.party), pkStatuses(party))
        XCTAssertTrue(r.events.isEmpty)
        XCTAssertEqual(r.lastDay, "2026-12-10")
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0, "no roll was made")
    }

    func test_Given_TheAppWasOffFor3Days_When_ItOpensOnATokenDayWithEveryRollSpreading_Then_OnlyTodayCanSpread() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = advance(five([2: inf(4, 4)]), from: "2026-12-07", to: "2026-12-10", tokens: true, dice)
        // two skipped days count down (4 -> 2), today spreads at 2 days left (neighbours start at their full 4) and counts down to 1
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(4, 4), inf(4, 1), inf(4, 4), nil])
    }
}
