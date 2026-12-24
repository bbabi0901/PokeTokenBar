import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 2: a day is judged AFTER it ends; accumulation, catch-up, once per day (D58).
// Uses the helpers of PokerusScenarioTests.
//
// Interface these tests assume (new; see report):
//   Core/Pokerus.swift
//     struct PokerusAccumulation: Equatable, Sendable { var day: String; var tokensUsed: Bool }   // the day being accumulated ("yyyy-MM-dd")
//     enum Pokerus {
//         static let maxCatchUpDays = 7
//         static func advance<R: PokerusRandom>(party: [PartySlot], representativeIndex: Int?, accumulating: PokerusAccumulation?,
//                                               today: String, tokensUsedNow: Bool, random: inout R)
//             -> (party: [PartySlot], events: [PokerusEvent], accumulating: PokerusAccumulation)
//     }
//   Rules of `advance`:
//     accumulating nil (first run)  -> nothing is processed; returns (today, tokensUsedNow).
//     today == accumulating.day     -> nothing is processed, no roll; returns (day, tokensUsed || tokensUsedNow).
//     today <  accumulating.day     -> clock went back: nothing processed; returns `accumulating` exactly as given.
//     today >  accumulating.day     -> processes the accumulated day with its own flag, then every day strictly between it and today
//                                      as a day WITHOUT tokens, oldest first, keeping only the most recent 7 of those days in total;
//                                      today itself is NOT processed; returns (today, tokensUsedNow).
final class PokerusCatchUpScenarioTests: XCTestCase {
    private func advance(_ party: [PartySlot], rep: Int = 0, acc: PokerusAccumulation?, today: String, now: Bool = false,
                         _ dice: PokerusDice = PokerusDice())
        -> (party: [PartySlot], events: [PokerusEvent], accumulating: PokerusAccumulation) {
        var random = dice
        return Pokerus.advance(party: party, representativeIndex: rep, accumulating: acc, today: today, tokensUsedNow: now, random: &random)
    }
    private func five(_ at: [Int: PokerusStatus]) -> [PartySlot] { (0..<5).map { pkSlot("p\($0)", at[$0]) } }
    private func acc(_ day: String, _ used: Bool) -> PokerusAccumulation { PokerusAccumulation(day: day, tokensUsed: used) }

    // MARK: AC3 - countdown across days

    func test_Given_3DaysLeftAndANoTokenDayAccumulated_When_TheNextDayArrives_Then_2DaysLeftAndTheNewDayStartsAccumulating() {
        let r = advance(five([1: inf(4, 3)]), acc: acc("2026-12-09", false), today: "2026-12-10", now: true)
        XCTAssertEqual(pkStatuses(r.party)[1], inf(4, 2))
        XCTAssertEqual(r.accumulating, acc("2026-12-10", true))
    }

    func test_Given_3DaysLeft_When_ThreeDaysAreProcessedAcrossAMonthEnd_Then_CuredOnTheThirdAndTodayIsNotCounted() {
        // 12-30 (accumulated) + 12-31 + 01-01 skipped = 3 processed days; 01-02 is today
        let r = advance(five([1: inf(4, 3), 3: inf(4, 4)]), acc: acc("2026-12-30", false), today: "2027-01-02")
        XCTAssertEqual(pkStatuses(r.party)[1], .cured)
        XCTAssertEqual(pkStatuses(r.party)[3], inf(4, 1), "4 days left minus 3 processed days: today did not count")
        XCTAssertEqual(r.events, [.cured(slotID: "p1")])
        XCTAssertEqual(r.accumulating, acc("2027-01-02", false))
    }

    func test_Given_4DaysLeftAndAStrain4_When_TheGapIsTenDays_Then_Cured() {
        let r = advance(five([1: inf(4, 4)]), acc: acc("2026-12-01", false), today: "2026-12-11")
        XCTAssertEqual(pkStatuses(r.party)[1], .cured)
        XCTAssertEqual(r.events, [.cured(slotID: "p1")])
    }

    // MARK: AC8 - judged after the day ends

    func test_Given_TheFirstTickOfTheDayHadNoTokensAndALaterTickUsedThem_When_TheNextDayArrivesWithEveryRollSpreading_Then_ThatDayIsJudgedAsATokenDay() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let party = five([2: inf(3, 3)])
        let first = advance(party, acc: acc("2026-12-10", false), today: "2026-12-10", now: false, dice)
        XCTAssertEqual(first.accumulating, acc("2026-12-10", false))
        let later = advance(first.party, acc: first.accumulating, today: "2026-12-10", now: true, dice)
        XCTAssertEqual(later.accumulating, acc("2026-12-10", true), "the flag is switched on")
        XCTAssertEqual(pkStatuses(later.party), pkStatuses(party), "nothing is judged before the date moves")
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0, "no roll yet")
        let next = advance(later.party, acc: later.accumulating, today: "2026-12-11", now: false, dice)
        XCTAssertEqual(pkStatuses(next.party), [nil, inf(3, 3), inf(3, 2), inf(3, 3), nil])
        XCTAssertEqual(next.accumulating, acc("2026-12-11", false))
    }

    func test_Given_ANoTokenDayAccumulated_When_TheNextDayArrivesWithEveryRollHitting_Then_OnlyTheCountdownHappens() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        let r = advance(five([2: inf(3, 3)]), acc: acc("2026-12-10", false), today: "2026-12-11", now: true, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, inf(3, 2), nil, nil])
        XCTAssertTrue(r.events.isEmpty)
        XCTAssertEqual(r.accumulating, acc("2026-12-11", true))
    }

    func test_Given_ATokenDayAndTheTodayTicksUsingTokens_When_StillOnTheSameDay_Then_NoSpreadCountdownOrOnsetHappens() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 2
        let party = five([2: inf(3, 3)])
        let r = advance(party, acc: acc("2026-12-10", true), today: "2026-12-10", now: true, dice)
        XCTAssertEqual(pkStatuses(r.party), pkStatuses(party))
        XCTAssertTrue(r.events.isEmpty)
        XCTAssertEqual(r.accumulating, acc("2026-12-10", true))
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0)
    }

    func test_Given_ATokenDayAccumulatedAndATickWithoutTokens_When_StillOnTheSameDay_Then_TheFlagStaysOn() {
        let r = advance(five([:]), acc: acc("2026-12-10", true), today: "2026-12-10", now: false)
        XCTAssertEqual(r.accumulating, acc("2026-12-10", true))
    }

    func test_Given_NothingAccumulatedYet_When_TheFirstTickArrives_Then_NothingIsProcessedAndTodayStartsWithItsFlag() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let party = five([1: inf(3, 3)])
        let r = advance(party, acc: nil, today: "2026-12-10", now: true, dice)
        XCTAssertEqual(pkStatuses(r.party), pkStatuses(party))
        XCTAssertEqual(r.accumulating, acc("2026-12-10", true))
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0)
    }

    func test_Given_ADayWasJudgedAtTheRollover_When_TheSameNewDayComesAgainWithEveryRollHitting_Then_NothingChanges() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        let first = advance(five([2: inf(3, 3)]), acc: acc("2026-12-09", true), today: "2026-12-10", now: true, dice)
        XCTAssertNotEqual(pkStatuses(first.party), pkStatuses(five([2: inf(3, 3)])), "the rollover did change something")
        let asked = dice.spreadAsked.count + dice.onsetAsked
        let second = advance(first.party, acc: first.accumulating, today: "2026-12-10", now: true, dice)
        XCTAssertEqual(pkStatuses(second.party), pkStatuses(first.party))
        XCTAssertTrue(second.events.isEmpty)
        XCTAssertEqual(second.accumulating, first.accumulating)
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, asked, "no new roll")
    }

    func test_Given_TheClockWentBackTwoDays_When_Advancing_Then_NothingChangesAndTheAccumulatedDayAndFlagStay() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let party = five([2: inf(3, 3)])
        let r = advance(party, acc: acc("2026-12-10", false), today: "2026-12-08", now: true, dice)
        XCTAssertEqual(pkStatuses(r.party), pkStatuses(party))
        XCTAssertTrue(r.events.isEmpty)
        XCTAssertEqual(r.accumulating, acc("2026-12-10", false), "the tick's tokens are not written onto the future day")
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0)
    }

    func test_Given_ATokenDayAccumulatedAndAppOffTwoMoreDays_When_ItOpensWithEveryRollSpreading_Then_OnlyTheAccumulatedDayCanSpread() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = advance(five([2: inf(4, 4)]), acc: acc("2026-12-07", true), today: "2026-12-10", now: true, dice)
        // 12-07 spreads (source 3, neighbours start at 4); 12-08 and 12-09 are no-token days: source 1, neighbours 2; 12-10 is not processed
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(4, 2), inf(4, 1), inf(4, 2), nil])
        XCTAssertEqual(r.accumulating, acc("2026-12-10", true))
    }

    // MARK: The cap of 7 processed days (the most recent ones)

    func test_Given_ATokenDayAccumulatedAndEightEndedDays_When_ItOpensWithEveryRollSpreading_Then_OnlyTheMostRecent7NoTokenDaysCountSoNothingSpread() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        // accumulated 12-01 (tokens) .. today 12-09: 8 ended days, only 12-02 ... 12-08 are kept, all without tokens
        let r = advance(five([2: inf(4, 4)]), acc: acc("2026-12-01", true), today: "2026-12-09", now: false, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, .cured, nil, nil], "no spread: the token day fell off the 7 days")
        XCTAssertEqual(r.events, [.cured(slotID: "p2")])
        XCTAssertEqual(dice.spreadAsked.count, 0)
        XCTAssertEqual(r.accumulating, acc("2026-12-09", false))
    }

    func test_Given_ATokenDayAccumulatedAndExactly7EndedDays_When_ItOpensWithEveryRollSpreading_Then_TheTokenDayIsStillJudgedAndSpreads() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        // accumulated 12-01 (tokens) .. today 12-08: 7 ended days, the token day is the oldest of them
        let r = advance(five([2: inf(4, 4)]), acc: acc("2026-12-01", true), today: "2026-12-08", now: false, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, .cured, .cured, .cured, nil], "the neighbours caught it on day 1 and are cured by day 5")
        XCTAssertEqual(Set(r.events), [.spread(from: "p2", to: "p1"), .spread(from: "p2", to: "p3"),
                                       .cured(slotID: "p2"), .cured(slotID: "p1"), .cured(slotID: "p3")])
    }
}
