import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 1: the pure Pokérus day (D58). Spread / cure / onset on a party, no store, no clock.
// Neighbours follow the HOME DISPLAY order, not the array order: position 0 = the representative, then the other party slots in
// array order (`HomePartyMenu.lead` + `rows`). `PokerusRandom.spreads(fromIndex:toIndex:)` indices are display positions.
// `processDay` takes the party in array order and returns it in array order; `representativeIndex == nil` -> plain array order.
//
// Interface these tests assume (new; see report). Neighbours are display position - 1 / + 1.
//   Core/Pokerus.swift
//     enum PokerusStatus: Codable, Equatable, Hashable, Sendable { case infected(strainDays: Int, daysLeft: Int), cured }
//     enum PokerusEvent: Equatable, Hashable, Sendable { case onset(slotID: String), spread(from: String, to: String), cured(slotID: String) }
//     protocol PokerusRandom { mutating func spreads(fromIndex: Int, toIndex: Int) -> Bool   // one roll per (infected, neighbour) pair, 1/3; DISPLAY positions
//                              mutating func onsetHits() -> Bool                              // 1/64, asked only when an onset is possible
//                              mutating func strainDays() -> Int }                            // 1...4
//     struct SystemPokerusRandom: PokerusRandom { init() }
//     enum Pokerus {
//         static func processDay<R: PokerusRandom>(party: [PartySlot], representativeIndex: Int?, tokensUsed: Bool,
//                                                  random: inout R) -> (party: [PartySlot], events: [PokerusEvent])
//     }
//   Core/CompanionModel.swift: MonState.pokerus: PokerusStatus?   (nil = none)
// Day order: spread (tokens only) -> every infected party individual loses 1 day, 0 = cured -> onset (tokens only; judged AFTER the
// countdown, so someone cured the same day no longer blocks it). Wire / save form of a status is Swift's synthesized Codable:
//   {"infected":{"strainDays":4,"daysLeft":2}} and {"cured":{}}; an out-of-range one (strain not 1...4, daysLeft < 1 or > strain) decodes to none.

/// A scripted random source: each (from, to) spread roll, the onset roll and the strain are separate Givens. Records every roll.
final class PokerusDice: PokerusRandom {
    var spreadPairs: Set<String> = []     // "from>to" that spread
    var alwaysSpread = false
    var onset = false
    var strain = 1
    private(set) var spreadAsked: [String] = []
    private(set) var onsetAsked = 0
    func spreads(fromIndex: Int, toIndex: Int) -> Bool {
        spreadAsked.append("\(fromIndex)>\(toIndex)")
        return alwaysSpread || spreadPairs.contains("\(fromIndex)>\(toIndex)")
    }
    func onsetHits() -> Bool { onsetAsked += 1; return onset }
    func strainDays() -> Int { strain }
}

func pkSlot(_ id: String, _ status: PokerusStatus? = nil) -> PartySlot {
    var mon = MonState(baseID: 1, pathIDs: [1], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
    mon.pokerus = status
    return PartySlot(id: id, mon: mon)
}
func pkEgg(_ id: String) -> PartySlot { PartySlot(id: id, mon: nil) }
func pkStatuses(_ party: [PartySlot]) -> [PokerusStatus?] { party.map { $0.mon?.pokerus } }
func inf(_ strain: Int, _ left: Int) -> PokerusStatus { .infected(strainDays: strain, daysLeft: left) }

final class PokerusScenarioTests: XCTestCase {
    private func day(_ party: [PartySlot], rep: Int = 0, tokens: Bool = true, _ dice: PokerusDice) -> (party: [PartySlot], events: [PokerusEvent]) {
        var random = dice
        return Pokerus.processDay(party: party, representativeIndex: rep, tokensUsed: tokens, random: &random)
    }
    private func five(_ at: [Int: PokerusStatus]) -> [PartySlot] { (0..<5).map { pkSlot("p\($0)", at[$0]) } }

    // MARK: AC2 - spreading

    func test_Given_Slot3InfectedAndBothNeighboursSpread_When_ATokenDay_Then_BothGetTheStrainWithFullDaysAndTheSourceLosesADay() {
        let dice = PokerusDice(); dice.spreadPairs = ["2>1", "2>3"]
        let r = day(five([2: inf(3, 2)]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(3, 3), inf(3, 1), inf(3, 3), nil])
        XCTAssertEqual(Set(r.events), [.spread(from: "p2", to: "p1"), .spread(from: "p2", to: "p3")])
    }

    func test_Given_OnlyTheFrontNeighbourSpreads_When_ATokenDay_Then_OnlyTheFrontOneIsInfectedWithStrain4() {
        let dice = PokerusDice(); dice.spreadPairs = ["2>1"]
        let r = day(five([2: inf(4, 3)]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(4, 4), inf(4, 2), nil, nil])
        XCTAssertEqual(r.events, [.spread(from: "p2", to: "p1")])
    }

    func test_Given_OnlyTheBackNeighbourSpreads_When_ATokenDay_Then_OnlyTheBackOneIsInfectedWithStrain2() {
        let dice = PokerusDice(); dice.spreadPairs = ["2>3"]
        let r = day(five([2: inf(2, 2)]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, inf(2, 1), inf(2, 2), nil])
        XCTAssertEqual(r.events, [.spread(from: "p2", to: "p3")])
    }

    func test_Given_NeitherNeighbourSpreads_When_ATokenDay_Then_NobodyIsInfectedAndOnlyTheSourceCountsDown() {
        let r = day(five([2: inf(3, 2)]), rep: 0, PokerusDice())
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, inf(3, 1), nil, nil])
        XCTAssertTrue(r.events.isEmpty)
    }

    // MARK: AC3 / AC5 - the countdown

    func test_Given_3DaysLeft_When_ADayPasses_Then_2DaysLeft() {
        let r = day(five([1: inf(4, 3)]), rep: 0, PokerusDice())
        XCTAssertEqual(pkStatuses(r.party)[1], inf(4, 2))
    }

    func test_Given_1DayLeft_When_ADayPasses_Then_CuredAndTheEventSaysSo() {
        let r = day(five([1: inf(2, 1)]), rep: 0, PokerusDice())
        XCTAssertEqual(pkStatuses(r.party)[1], .cured)
        XCTAssertEqual(r.events, [.cured(slotID: "p1")])
    }

    func test_Given_1DayLeftAndTheBackNeighbourSpreads_When_ADayPasses_Then_ItSpreadsFirstWithItsOriginalStrainThenIsCured() throws {
        let dice = PokerusDice(); dice.spreadPairs = ["1>2"]
        let r = day(five([1: inf(3, 1)]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, .cured, inf(3, 3), nil, nil])
        let spread = try XCTUnwrap(r.events.firstIndex(of: .spread(from: "p1", to: "p2")))
        let cured = try XCTUnwrap(r.events.firstIndex(of: .cured(slotID: "p1")))
        XCTAssertLessThan(spread, cured)
    }

    // MARK: AC4 - onset

    func test_Given_NoInfectionAndTheOnsetRollHitsWithStrain4_When_ATokenDay_Then_TheRepresentativeInSlot3IsInfectedFor4Days() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 4
        let r = day(five([:]), rep: 2, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, inf(4, 4), nil, nil])
        XCTAssertEqual(r.events, [.onset(slotID: "p2")])
    }

    func test_Given_NoInfectionAndTheOnsetRollHitsWithStrain2_When_ATokenDay_Then_TheRepresentativeInSlot1IsInfectedFor2Days() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let r = day(five([:]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(2, 2), nil, nil, nil, nil])
    }

    func test_Given_NoInfectionAndTheOnsetRollMisses_When_ATokenDay_Then_NothingHappens() {
        let dice = PokerusDice(); dice.strain = 3
        let r = day(five([:]), rep: 1, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, nil, nil, nil])
        XCTAssertTrue(r.events.isEmpty)
    }

    func test_Given_ACuredIndividualInThePartyAndAnOnsetHit_When_ATokenDay_Then_TheNonInfectedRepresentativeIsInfected() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 3
        let r = day(five([0: .cured]), rep: 1, dice)
        XCTAssertEqual(pkStatuses(r.party), [.cured, inf(3, 3), nil, nil, nil])
    }

    // MARK: AC8 - failure paths

    func test_Given_AnEggBetweenAnInfectedAndAnIndividual_When_EveryRollSpreads_Then_TheEggStaysAnEggAndTheFarSideIsNotReached() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = day([pkSlot("a", inf(3, 3)), pkEgg("egg"), pkSlot("c")], rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(3, 2), nil, nil])
        XCTAssertNil(r.party[1].mon)
        XCTAssertEqual(r.events, [])
    }

    func test_Given_ACuredIndividualBetweenAnInfectedAndAnIndividual_When_EveryRollSpreads_Then_ItStaysCuredAndTheFarSideIsNotReached() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = day([pkSlot("a", inf(2, 2)), pkSlot("b", .cured), pkSlot("c")], rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(2, 1), .cured, nil])
    }

    func test_Given_AnInfectedInTheLastSlotOfASmallParty_When_EveryRollSpreads_Then_OnlyTheExistingNeighbourIsInfected() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = day([pkSlot("a"), pkSlot("b"), pkSlot("c", inf(4, 4))], rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(4, 4), inf(4, 3)])
        XCTAssertEqual(r.party.count, 3)
    }

    func test_Given_EveryRollSpreads_When_ADayRuns_Then_TheNewlyInfectedNeitherSpreadNorCountDownThatDay() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = day(five([2: inf(4, 4)]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(4, 4), inf(4, 3), inf(4, 4), nil])
        XCTAssertEqual(r.events.count, 2)
    }

    func test_Given_ADayWithoutTokensAndEveryRollHitting_When_ADayRuns_Then_OnlyTheCountdownHappens() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        let r = day(five([1: inf(3, 3)]), rep: 3, tokens: false, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, inf(3, 2), nil, nil, nil])
        XCTAssertTrue(r.events.isEmpty)
    }

    func test_Given_ADayWithoutTokensNoInfectionAndTheOnsetHitting_When_ADayRuns_Then_NobodyFalls() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let r = day(five([:]), rep: 0, tokens: false, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, nil, nil, nil])
        XCTAssertTrue(r.events.isEmpty)
    }

    func test_Given_AnInfectedElsewhereInThePartyAndTheOnsetHitting_When_ATokenDay_Then_TheRepresentativeIsNotInfected() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 4
        let r = day(five([3: inf(3, 3)]), rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, nil, inf(3, 2), nil])
        XCTAssertFalse(r.events.contains(.onset(slotID: "p0")))
    }

    func test_Given_TheRepresentativeIsAnEggAndTheOnsetHitting_When_ATokenDay_Then_NobodyIsInfected() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 3
        let r = day([pkSlot("a"), pkEgg("egg"), pkSlot("c")], rep: 1, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, nil, nil])
        XCTAssertTrue(r.events.isEmpty)
    }

    func test_Given_TheRepresentativeIsCuredAndTheOnsetHitting_When_ATokenDay_Then_NobodyIsInfected() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 3
        let r = day([pkSlot("a"), pkSlot("b", .cured), pkSlot("c")], rep: 1, dice)
        XCTAssertEqual(pkStatuses(r.party), [nil, .cured, nil])
        XCTAssertTrue(r.events.isEmpty)
    }

    func test_Given_AnInfectedNonRepresentativeOn1DayLeftAndTheOnsetHitting_When_ATokenDay_Then_ItIsCuredFirstAndTheRepresentativeIsThenInfected() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let r = day([pkSlot("a", inf(3, 1)), pkSlot("b")], rep: 1, dice)
        XCTAssertEqual(pkStatuses(r.party), [.cured, inf(2, 2)])
        XCTAssertTrue(r.events.contains(.cured(slotID: "a")))
        XCTAssertTrue(r.events.contains(.onset(slotID: "b")))
    }

    func test_Given_TheRepresentativeIsTheOneCuredTodayAndTheOnsetHitting_When_ATokenDay_Then_ItIsImmuneAndNobodyIsInfected() {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 4
        let r = day([pkSlot("a", inf(3, 1)), pkSlot("b")], rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [.cured, nil])
        XCTAssertEqual(r.events, [.cured(slotID: "a")])
    }

    // MARK: AC8 - neighbours follow the Home display order

    func test_Given_TheRepresentativeIsStoredAtArrayIndex2OfAFourPartyAndIsInfected_When_EveryRollSpreads_Then_OnlyDisplayPosition1WhichIsArrayIndex0IsInfected() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let party = [pkSlot("m0"), pkSlot("m1"), pkSlot("m2", inf(3, 3)), pkSlot("m3")]
        let r = day(party, rep: 2, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(3, 3), nil, inf(3, 2), nil], "m1 and m3 sit beside it in the array but not on the screen")
        XCTAssertEqual(r.events, [.spread(from: "m2", to: "m0")])
    }

    func test_Given_AnInfectedAtDisplayPosition1_When_OnlyThePairsToPosition0And2Spread_Then_TheRepresentativeAndPosition2AreInfected() {
        let dice = PokerusDice(); dice.spreadPairs = ["1>0", "1>2"]
        // array [a, b, c], representative c -> display [c, a, b]; a is at display position 1
        let r = day([pkSlot("a", inf(2, 2)), pkSlot("b"), pkSlot("c")], rep: 2, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(2, 1), inf(2, 2), inf(2, 2)])
        XCTAssertEqual(Set(r.events), [.spread(from: "a", to: "c"), .spread(from: "a", to: "b")])
    }

    func test_Given_TheInfectedIsFirstInTheArrayAndTheRepresentativeIsTheFirst_When_EveryRollSpreads_Then_OnlyItsBackNeighbourIsInfected() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let r = day([pkSlot("m0", inf(3, 3)), pkSlot("m1"), pkSlot("m2"), pkSlot("m3")], rep: 0, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(3, 2), inf(3, 3), nil, nil])
    }

    func test_Given_TheSameInfectedButTheRepresentativeIsArrayIndex2_When_EveryRollSpreads_Then_ItIsInfectedOnBothSidesOnTheScreen() {
        let dice = PokerusDice(); dice.alwaysSpread = true
        // display [m2, m0, m1, m3]: m0 is at position 1 between m2 (the representative) and m1
        let r = day([pkSlot("m0", inf(3, 3)), pkSlot("m1"), pkSlot("m2"), pkSlot("m3")], rep: 2, dice)
        XCTAssertEqual(pkStatuses(r.party), [inf(3, 2), inf(3, 3), inf(3, 3), nil])
    }

    func test_Given_NoRepresentative_When_EveryRollSpreads_Then_NeighboursFollowThePlainArrayOrder() {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        var random = dice
        let r = Pokerus.processDay(party: [pkSlot("a", inf(3, 3)), pkSlot("b"), pkSlot("c")], representativeIndex: nil, tokensUsed: true, random: &random)
        XCTAssertEqual(pkStatuses(r.party), [inf(3, 2), inf(3, 3), nil])
    }

    func test_Given_TwoInfectedWhoseArrayOrderDiffersFromTheDisplayOrder_When_RollsAreMade_Then_RollsAndEventsFollowTheDisplayOrder() {
        let dice = PokerusDice(); dice.spreadPairs = ["0>1", "2>3"]
        // array [m0 .. m4], representative m3 -> display [m3, m0, m1, m2, m4]; the infected are m3 (position 0) and m1 (position 2)
        let party = [pkSlot("m0"), pkSlot("m1", inf(3, 3)), pkSlot("m2"), pkSlot("m3", inf(3, 3)), pkSlot("m4")]
        let r = day(party, rep: 3, dice)
        XCTAssertEqual(dice.spreadAsked, ["0>1", "2>3"], "m3 rolls first; m0 is already infected when m1 would roll on it")
        XCTAssertEqual(r.events, [.spread(from: "m3", to: "m0"), .spread(from: "m1", to: "m2")])
        XCTAssertEqual(pkStatuses(r.party), [inf(3, 3), inf(3, 2), inf(3, 3), inf(3, 2), nil])
    }
}
