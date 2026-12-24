import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 3: the store side of Pokérus (D58): experience, saving, the day tick inside `update`.
// Real `CompanionStore`s on temp saves (never the real save), throwaway UserDefaults suites, scripted dice from PokerusScenarioTests.
//
// Interface these tests assume (new; see report):
//   Core/CompanionModel.swift
//     MonState.pokerus: PokerusStatus?        // optional save key; absent / unreadable = nil. Survives evolution and box moves untouched.
//     CompanionState.pokerusDate: String?        // the day being accumulated ("yyyy-MM-dd"); saved; nil in old saves
//     CompanionState.pokerusTokensUsed: Bool      // whether tokens were used on that day; saved; absent = false
//     A status read from a save that is out of range (strainDays not 1...4, daysLeft < 1 or > strainDays) reads as nil.
//       Save form is the synthesized Codable: "pokerus":{"infected":{"strainDays":3,"daysLeft":3}} / {"cured":{}}.
//   Core/CompanionStore.swift
//     CompanionStore.init(..., pokedexEntryDirectory: URL? = nil, pokerusRandom: any PokerusRandom = SystemPokerusRandom())
//     update(...), when `hasCurrentProviderData` and the baseline is set, in THIS order (boundary order):
//       1. judge the ended day: Pokerus.advance(party: state.party, representativeIndex: state.representativeIndex,
//            accumulating: state.pokerusDate.map { PokerusAccumulation(day: $0, tokensUsed: state.pokerusTokensUsed) },
//            today: todayDate, tokensUsedNow: <this tick's delta > 0>, random:) -> store party, pokerusDate, pokerusTokensUsed;
//       2. apply the tick's tokens (experience, Exp. Share) under the state the judgment left: a mon cured by the judgment gets x1,
//          one infected by it gets x2, one that merely counted down (still infected) gets x2;
//       3. the day's "tokens used" flag is on after a tick with tokens (advance already returns `tokensUsedNow` for a new day;
//          for the same day it is `flag || tokensUsedNow`).
//       Spread indices handed to the random source are Home display positions (see PokerusScenarioTests).
//       A todayDate that is not a "yyyy-MM-dd" day changes nothing. Boxes are never touched by the tick.
//     Experience: an infected individual receives double experience in its level (representative and Exp. Share share alike),
//       multiplied with `hasGrowthBoost`. It must not jump a level when it becomes infected (level only moves by what is received).

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let lines: [Int: EvoLine] = [335: line(335, node(335)), 1: line(1, node(1, [node(2, [node(3)])]))]
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private let zangoose = 335   // erratic: 22M tokens a level (11M with a doubling, 5.5M with both)
private let perLevel = 22_000_000
private func cumulative(_ level: Int, species: Int = zangoose, multiplier: Int = 1) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: multiplier)
}
private func slotJSON(_ id: String, species: Int = zangoose, level: Int = 10, boost: Bool = false) -> String {
    let exp = cumulative(level, species: species, multiplier: boost ? 2 : 1)
    let body = #"{"baseID":\#(species),"pathIDs":[\#(species)],"plannedPathIDs":[\#(species)],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":1,"isShiny":false,"nature":"hardy","friendship":0,"hasGrowthBoost":\#(boost),"profile":{"instanceID":"\#(id)","seed":4242,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
    return #"{"id":"\#(id)","mon":\#(body)}"#
}
private func monOnly(_ id: String, level: Int = 10) -> String {
    let s = slotJSON(id, level: level)
    return String(s.dropFirst(#"{"id":"\#(id)","mon":"#.count).dropLast())
}
private func saveJSON(party: [String], rep: String, box: [String] = [], expShare: Bool = false) -> String {
    let inv = expShare ? #","inventory":{"expShare":1},"expShareEnabled":true"# : ""
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"2026-12-01","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(box.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[],"friendshipDate":"2026-12-01","candyFeatureSeeded":true\#(inv)}"#
}

@MainActor
final class PokerusStoreScenarioTests: XCTestCase {
    private let d1 = "2026-12-01", d2 = "2026-12-02"

    private func open(_ json: String, dice: PokerusDice = PokerusDice(), file existing: URL? = nil) throws -> (store: CompanionStore, file: URL) {
        let file: URL
        if let existing { file = existing } else {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
            file = dir.appendingPathComponent("companion-state.json")
            try Data(json.utf8).write(to: file)
        }
        let suite = "pokerus-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(1.0, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults, pokerusRandom: dice)
        return (store, file)
    }

    /// Sets statuses by instance id (party or box) and the day being accumulated (`processed`, with its token flag `used`), then saves.
    private func infect(_ s: CompanionStore, _ statuses: [String: PokerusStatus], processed: String? = "2026-12-01", used: Bool = false) {
        s.mutateState { state in
            for (id, status) in statuses {
                guard var mon = state.individual(id: id) else { return XCTFail("no \(id)") }
                mon.pokerus = status
                state.setIndividual(id: id, mon)
            }
            state.pokerusDate = processed
            state.pokerusTokensUsed = used
        }
        s.save()
    }
    private func push(_ s: CompanionStore, _ total: Int, on day: String) {
        s.update(todayTokensByProvider: ["t": total], todayDate: day, monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
    }
    private func status(_ s: CompanionStore, _ id: String) -> PokerusStatus? { s.state.individual(id: id)?.pokerus }
    private func level(_ s: CompanionStore, _ id: String) -> Int? { s.state.individual(id: id)?.profile?.level }

    /// A one-individual party whose representative has `status` (and the boost), after `tokens` tokens on the same day.
    private func levelAfter(_ tokens: Int, status: PokerusStatus?, boost: Bool = false) throws -> Int {
        let (s, _) = try open(saveJSON(party: [slotJSON("a", boost: boost)], rep: "a"))
        infect(s, status.map { ["a": $0] } ?? [:], processed: d1)
        push(s, tokens, on: d1)
        return try XCTUnwrap(level(s, "a"))
    }

    // MARK: AC1 - experience

    func test_Given_NoPokerus_When_3LevelsOfTokens_Then_Level13() throws {
        XCTAssertEqual(try levelAfter(3 * perLevel, status: nil), 13)
    }
    func test_Given_Cured_When_3LevelsOfTokens_Then_Level13() throws {
        XCTAssertEqual(try levelAfter(3 * perLevel, status: .cured), 13)
    }
    func test_Given_Infected_When_3LevelsOfTokens_Then_Level16() throws {
        XCTAssertEqual(try levelAfter(3 * perLevel, status: inf(3, 3)), 16)
    }
    func test_Given_InfectedWithGrowthBoost_When_3LevelsOfTokens_Then_Level22BecauseTheTwoMultiply() throws {
        XCTAssertEqual(try levelAfter(3 * perLevel, status: inf(2, 2), boost: true), 22)
    }

    func test_Given_ExpShareOnAndFourPartnersOfDifferentStates_When_6LevelsOfTokens_Then_EachSharesHalfWithItsOwnMultiplier() throws {
        let party = [slotJSON("rep"), slotJSON("inf"), slotJSON("cur"), slotJSON("non"), slotJSON("both", boost: true)]
        let (s, _) = try open(saveJSON(party: party, rep: "rep", expShare: true))
        infect(s, ["inf": inf(4, 4), "cur": .cured, "both": inf(3, 2)], processed: d1)
        push(s, 6 * perLevel, on: d1)
        XCTAssertEqual(level(s, "rep"), 16, "the representative gets all of it")
        XCTAssertEqual(level(s, "inf"), 16, "half = 3 levels, doubled")
        XCTAssertEqual(level(s, "cur"), 13)
        XCTAssertEqual(level(s, "non"), 13)
        XCTAssertEqual(level(s, "both"), 22, "half = 3 levels, x2 boost x2 pokerus")
    }

    func test_Given_InfectedAtLevel100_When_Tokens_Then_ExperienceDoesNotGrow() throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a", level: 100)], rep: "a"))
        infect(s, ["a": inf(3, 3)], processed: d1)
        let before = s.state.individual(id: "a")?.profile?.experienceTokens
        push(s, 5 * perLevel, on: d1)
        XCTAssertEqual(level(s, "a"), 100)
        XCTAssertEqual(s.state.individual(id: "a")?.profile?.experienceTokens, before)
    }

    // MARK: AC7 - saving, old saves, evolution, boxes

    func test_Given_InfectedAndCuredIndividualsInPartyAndBox_When_SavedAndReopened_Then_TheSameStatesAndDay() throws {
        let (s, file) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a", box: [monOnly("c"), monOnly("d")]))
        infect(s, ["a": inf(4, 2), "b": .cured, "c": inf(2, 1)], processed: "2026-12-01")
        let reopened = try open("", file: file).store
        XCTAssertEqual(status(reopened, "a"), inf(4, 2))
        XCTAssertEqual(status(reopened, "b"), .cured)
        XCTAssertEqual(status(reopened, "c"), inf(2, 1))
        XCTAssertNil(status(reopened, "d"))
        XCTAssertEqual(reopened.state.pokerusDate, "2026-12-01")
    }

    func test_Given_AnOldSaveWithoutThePokerusField_When_Opened_Then_EveryoneIsNone() throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a", box: [monOnly("c")]))
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "b")); XCTAssertNil(status(s, "c"))
        XCTAssertNil(s.state.pokerusDate)
    }

    func test_Given_AnInfectedBulbasaurAtLevel15_When_ItEvolvesByLevel_Then_ItIsIvysaurAndStillInfectedWithTheSameDays() async throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a", species: 1, level: 15)], rep: "a"))
        infect(s, ["a": inf(3, 3)], processed: d1)
        push(s, 0, on: d1)
        let deadline = Date().addingTimeInterval(3)
        while s.currentLine == nil, Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        push(s, 80_000_000, on: d1)
        XCTAssertEqual(s.state.individual(id: "a")?.currentID, 2, "it evolved")
        XCTAssertEqual(status(s, "a"), inf(3, 3))
    }

    func test_Given_AnInfectedPartnerAndACuredOne_When_SentToTheBoxAndBack_Then_TheirStatesAreTheSame() throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c")], rep: "a"))
        infect(s, ["b": inf(4, 3), "c": .cured], processed: d1)
        XCTAssertTrue(s.moveToBox(slotID: "b")); XCTAssertTrue(s.moveToBox(slotID: "c"))
        XCTAssertEqual(status(s, "b"), inf(4, 3)); XCTAssertEqual(status(s, "c"), .cured)
        XCTAssertTrue(s.moveToParty(slotID: "b")); XCTAssertTrue(s.moveToParty(slotID: "c"))
        XCTAssertEqual(status(s, "b"), inf(4, 3)); XCTAssertEqual(status(s, "c"), .cured)
    }

    // MARK: AC2-AC5 wired through update(): a day is judged after it ends

    func test_Given_ATokenDayAccumulatedAndAnInfectedMiddleIndividual_When_TheNextDayArrivesAndOnlyTheBackSpreads_Then_TheBackIsInfectedTheDayCountsDownAndTheNewDayIsSaved() throws {
        let dice = PokerusDice(); dice.spreadPairs = ["1>2"]   // display [a, b, c] (a is the representative): b is at position 1, its back neighbour is c
        let (s, file) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c")], rep: "a"), dice: dice)
        infect(s, ["b": inf(3, 3)], used: true)
        push(s, 1_000_000, on: d2)
        XCTAssertNil(status(s, "a"))
        XCTAssertEqual(status(s, "b"), inf(3, 2))
        XCTAssertEqual(status(s, "c"), inf(3, 3))
        XCTAssertEqual(s.state.pokerusDate, d2)
        XCTAssertTrue(s.state.pokerusTokensUsed, "today's first tick used tokens")
        let reopened = try open("", file: file).store
        XCTAssertEqual(status(reopened, "c"), inf(3, 3))
        XCTAssertEqual(reopened.state.pokerusDate, d2)
        XCTAssertTrue(reopened.state.pokerusTokensUsed)
    }

    func test_Given_ATokenDayAccumulatedAndNoInfectionAndAnOnsetHitWithStrain2_When_TheNextDayArrives_Then_TheRepresentativeIsInfectedFor2DaysWithoutCountingDown() throws {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "b"), dice: dice)
        infect(s, [:], used: true)
        push(s, 0, on: d2)
        XCTAssertEqual(status(s, "b"), inf(2, 2))
        XCTAssertNil(status(s, "a"))
        XCTAssertFalse(s.state.pokerusTokensUsed, "the new day starts without tokens")
    }

    func test_Given_ANoTokenDayAccumulatedAndEveryRollHitting_When_TheNextDayArrives_Then_OnlyTheCountdownHappens() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c")], rep: "a"), dice: dice)
        infect(s, ["b": inf(3, 3)], used: false)
        push(s, 5_000_000, on: d2)
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
        XCTAssertEqual(status(s, "b"), inf(3, 2))
        XCTAssertEqual(s.state.pokerusDate, d2)
    }

    func test_Given_TheDayStartedWithATickOf0TokensAndALaterTickUsedTokens_When_TheNextDayArrivesWithEveryRollSpreading_Then_ThatDayWasATokenDay() throws {
        let dice = PokerusDice()
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c")], rep: "a"), dice: dice)
        infect(s, ["b": inf(4, 3)], used: false)
        push(s, 0, on: d1)
        XCTAssertFalse(s.state.pokerusTokensUsed)
        push(s, 1_000_000, on: d1)
        XCTAssertTrue(s.state.pokerusTokensUsed)
        XCTAssertEqual(status(s, "b"), inf(4, 3), "nothing is judged before the date moves")
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
        dice.alwaysSpread = true
        push(s, 0, on: d2)
        XCTAssertEqual(status(s, "a"), inf(4, 4)); XCTAssertEqual(status(s, "c"), inf(4, 4))
        XCTAssertEqual(status(s, "b"), inf(4, 2))
    }

    func test_Given_TheDayIsNotOverAndEveryRollHitting_When_TokensAreUsedTodayAgainAndAgain_Then_NothingIsJudgedAndTheFlagIsSaved() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true; dice.strain = 4
        let (s, file) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c")], rep: "a"), dice: dice)
        infect(s, ["b": inf(4, 3)], used: false)
        push(s, 1_000_000, on: d1)
        push(s, 2_000_000, on: d1)
        XCTAssertEqual(status(s, "b"), inf(4, 3))
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
        XCTAssertEqual(dice.spreadAsked.count + dice.onsetAsked, 0)
        XCTAssertEqual(s.state.pokerusDate, d1)
        XCTAssertTrue(try open("", file: file).store.state.pokerusTokensUsed)
    }

    func test_Given_AnOldSaveThatNeverAccumulatedADay_When_TheFirstUpdateArrives_Then_NothingIsJudgedAndTodayStartsWithTheTicksFlag() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a"), dice: dice)
        s.mutateState { state in
            guard var m = state.individual(id: "b") else { return }
            m.pokerus = inf(3, 3); state.setIndividual(id: "b", m)
        }
        XCTAssertNil(s.state.pokerusDate)
        push(s, 1_000_000, on: d2)
        XCTAssertEqual(status(s, "b"), inf(3, 3))
        XCTAssertNil(status(s, "a"))
        XCTAssertEqual(s.state.pokerusDate, d2)
        XCTAssertTrue(s.state.pokerusTokensUsed)
    }

    func test_Given_TheNewDayWasJudged_When_AnotherTickComesTheSameNewDayWithEveryRollHitting_Then_NothingChanges() throws {
        let dice = PokerusDice()
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c")], rep: "a"), dice: dice)
        infect(s, ["b": inf(4, 3)], used: true)
        push(s, 1_000_000, on: d2)
        XCTAssertEqual(status(s, "b"), inf(4, 2))
        dice.alwaysSpread = true; dice.onset = true
        push(s, 2_000_000, on: d2)
        XCTAssertEqual(status(s, "b"), inf(4, 2))
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "c"))
    }

    func test_Given_TheClockGoesBackADay_When_UpdatedWithEveryRollHitting_Then_PokerusIsUntouchedAndTheAccumulatedDayAndFlagStay() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a"), dice: dice)
        infect(s, ["b": inf(3, 3)], processed: "2026-12-05", used: false)
        push(s, 1_000_000, on: "2026-12-04")
        XCTAssertEqual(status(s, "b"), inf(3, 3))
        XCTAssertNil(status(s, "a"))
        XCTAssertEqual(s.state.pokerusDate, "2026-12-05")
        XCTAssertFalse(s.state.pokerusTokensUsed)
    }

    func test_Given_AnInfectedInTheBoxAndOneInTheParty_When_ATokenDayEndsWithEveryRollSpreading_Then_TheBoxedOneKeepsItsDaysAndNoOneBoxedIsInfected() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a", box: [monOnly("boxed-inf"), monOnly("boxed-none")]), dice: dice)
        infect(s, ["boxed-inf": inf(4, 4), "b": inf(2, 2)], used: true)
        push(s, 1_000_000, on: d2)
        XCTAssertEqual(status(s, "boxed-inf"), inf(4, 4), "frozen in the box")
        XCTAssertNil(status(s, "boxed-none"), "a boxed individual is not infected")
        XCTAssertEqual(status(s, "b"), inf(2, 1))
        XCTAssertEqual(status(s, "a"), inf(2, 2), "the party neighbour still catches it")
    }

    func test_Given_AnInfectedOnlyInTheBox_When_ATokenDayEndsWithEveryRollHitting_Then_ItDoesNotSpreadToTheParty() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a", box: [monOnly("boxed-inf")]), dice: dice)
        infect(s, ["boxed-inf": inf(3, 3)], used: true)
        push(s, 1_000_000, on: d2)
        XCTAssertNil(status(s, "a")); XCTAssertNil(status(s, "b"))
        XCTAssertEqual(status(s, "boxed-inf"), inf(3, 3))
    }

    // MARK: Boundary order: the ended day is judged before the first tick of the new day earns experience

    func test_Given_ARepresentativeOnItsLastInfectedDay_When_TheFirstTickOfTheNextDayBrings3Levels_Then_ItIsCuredAndTheTokensCountOnce() throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a")], rep: "a"))
        infect(s, ["a": inf(1, 1)], used: true)
        push(s, 3 * perLevel, on: d2)
        XCTAssertEqual(status(s, "a"), .cured)
        XCTAssertEqual(level(s, "a"), 13, "x1, not x2")
    }

    func test_Given_ARepresentativeInfectedByTheEndedDaysOnset_When_TheFirstTickOfTheNextDayBrings3Levels_Then_TheTokensCountDouble() throws {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 3
        let (s, _) = try open(saveJSON(party: [slotJSON("a")], rep: "a"), dice: dice)
        infect(s, [:], used: true)
        push(s, 3 * perLevel, on: d2)
        XCTAssertEqual(status(s, "a"), inf(3, 3), "infected by the judgment, not counted down by the new day")
        XCTAssertEqual(level(s, "a"), 16, "x2 from the very first token")
    }

    func test_Given_ARepresentativeOn2DaysLeft_When_TheFirstTickOfTheNextDayBringsTokens_Then_ItStillCountsDoubleAndHas1DayLeft() throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a")], rep: "a"))
        infect(s, ["a": inf(3, 2)], used: true)
        push(s, 3 * perLevel, on: d2)
        XCTAssertEqual(status(s, "a"), inf(3, 1))
        XCTAssertEqual(level(s, "a"), 16)
    }

    func test_Given_AnExpSharePartnerInfectedByTheEndedDaysSpread_When_TheFirstTickOfTheNextDayBringsTokens_Then_ItsShareCountsDouble() throws {
        let dice = PokerusDice(); dice.spreadPairs = ["0>1"]
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a", expShare: true), dice: dice)
        infect(s, ["a": inf(3, 3)], used: true)
        push(s, 6 * perLevel, on: d2)
        XCTAssertEqual(status(s, "b"), inf(3, 3))
        XCTAssertEqual(level(s, "a"), 22, "the infected representative: 6 levels x2")
        XCTAssertEqual(level(s, "b"), 16, "half = 3 levels, x2 from the first token (x1 would be 13)")
    }

    func test_Given_AnExpSharePartnerOnItsLastInfectedDay_When_TheFirstTickOfTheNextDayBringsTokens_Then_ItIsCuredAndItsShareCountsOnce() throws {
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b")], rep: "a", expShare: true))
        infect(s, ["b": inf(2, 1)], used: true)
        push(s, 6 * perLevel, on: d2)
        XCTAssertEqual(status(s, "b"), .cured)
        XCTAssertEqual(level(s, "a"), 16)
        XCTAssertEqual(level(s, "b"), 13, "half = 3 levels, x1")
    }

    // MARK: Neighbours follow the Home display order

    func test_Given_TheRepresentativeIsInTheMiddleOfTheArrayAndInfected_When_TheDayEndsWithOnlyDisplayPair0To1Spreading_Then_OnlyArrayIndex0IsInfected() throws {
        let dice = PokerusDice(); dice.spreadPairs = ["0>1"]
        let (s, _) = try open(saveJSON(party: [slotJSON("a"), slotJSON("b"), slotJSON("c"), slotJSON("d")], rep: "c"), dice: dice)
        infect(s, ["c": inf(3, 3)], used: true)
        push(s, 0, on: d2)
        XCTAssertEqual(status(s, "a"), inf(3, 3), "display position 1")
        XCTAssertNil(status(s, "b")); XCTAssertNil(status(s, "d"))
        XCTAssertEqual(status(s, "c"), inf(3, 2))
    }

    // MARK: Validation of a saved status

    func test_Given_ASaveWithAValidAndFiveOutOfRangeStatuses_When_Opened_Then_OnlyTheValidOneSurvivesAndTheIndividualsStayIntact() throws {
        func withStatus(_ id: String, _ json: String) -> String {
            slotJSON(id).replacingOccurrences(of: #""friendship":0,"#, with: #""friendship":0,"pokerus":\#(json),"#)
        }
        let party = [withStatus("ok", #"{"infected":{"strainDays":3,"daysLeft":3}}"#),
                     withStatus("strain9", #"{"infected":{"strainDays":9,"daysLeft":1}}"#),
                     withStatus("left0", #"{"infected":{"strainDays":2,"daysLeft":0}}"#),
                     withStatus("over", #"{"infected":{"strainDays":1,"daysLeft":2}}"#),
                     withStatus("zero", #"{"infected":{"strainDays":0,"daysLeft":1}}"#),
                     withStatus("negative", #"{"infected":{"strainDays":-1,"daysLeft":1}}"#)]
        let (s, _) = try open(saveJSON(party: party, rep: "ok"))
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(status(s, "ok"), inf(3, 3))
        XCTAssertNil(status(s, "strain9")); XCTAssertNil(status(s, "left0")); XCTAssertNil(status(s, "over"))
        XCTAssertNil(status(s, "zero")); XCTAssertNil(status(s, "negative"))
    }
}
