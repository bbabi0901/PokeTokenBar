import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #159 Part B (AC7-AC10, D67): the looks of Lycanroc (clock) and Dudunsparce (1 %).
// Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (new):
//   EvolutionTimeOfDay.dusk               // rows only; EvolutionTimeOfDay.at(_:) still answers day or night
//   PokemonForm catalog: 745 midday (default) / midnight (10228, 10126) / dusk (10311, 10152);
//                        982 two-segment (default) / three-segment (10424, 10255)
//   Rockruff's evolution section: one `.hidden(.timeOfDay)` row, or three `.revealed(edge)` rows with `edge.timeOfDay`
//   .day / .night / .dusk and `row.form` resolving to midday / midnight / dusk.

private let midday = PokemonForm("midday"), midnight = PokemonForm("midnight"), dusk = PokemonForm("dusk")
private let twoSegment = PokemonForm("two-segment"), threeSegment = PokemonForm("three-segment")

private func line(_ base: Int, _ next: Int, _ baseName: String, _ nextName: String) -> EvoLine {
    EvoLine(baseID: base, tree: EvoNode(speciesID: base, children: [EvoNode(speciesID: next, children: [])]), rarity: .common,
            names: [base: ["en": baseName], next: ["en": nextName]])
}
private let lines: [Int: EvoLine] = [
    1: line(1, 2, "Bulbasaur", "Ivysaur"),
    744: line(744, 745, "Rockruff", "Lycanroc"),
    206: line(206, 982, "Dunsparce", "Dudunsparce"),
    203: line(203, 981, "Girafarig", "Farigiraf"),
    696: line(696, 697, "Tyrunt", "Tyrantrum"),
    698: line(698, 699, "Amaura", "Aurorus"),
]

private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Every draw is `value`, so `value % 100` decides the Three-Segment draw.
private struct ConstantRNG: RandomNumberGenerator {
    let value: UInt64
    mutating func next() -> UInt64 { value }
}
/// Together these pin the divisor of `draw % d == 0` to exactly 100, so 1 % is measured and not just "some multiples hit":
/// a `d` that accepts both hits divides 100; 701 rules out 1, 750 rules out 2, 5, 10, 25 and 50, 720 rules out 4 and 20.
/// A larger divisor such as 200 fails on 700. The same value feeds every other draw of the run too.
private let hitDraws: [UInt64] = [700, 100], missDraws: [UInt64] = [701, 750, 720]

private final class ClockBox: @unchecked Sendable { var date: Date; init(_ date: Date) { self.date = date } }

private func at(_ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
}
private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
private func oneLevel(_ level: Int, _ species: Int) -> Int { start(level + 1, species) - start(level, species) }

private func monBody(_ id: String, path: [Int], level: Int, held: String? = nil) -> String {
    let exp = start(level, path.last!)
    let heldKey = held.map { #","heldItem":"\#($0)""# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count),"isShiny":false,"nature":"hardy"\#(heldKey),"profile":{"instanceID":"\#(id)","seed":42,"gender":"male","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func mon(_ id: String, path: [Int], level: Int, held: String? = nil) -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, level: level, held: held))}"#
}
private func save(party: [String], rep: String, boxMons: [String] = [], expShare: Bool = false) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","friendshipDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[],"inventory":{\#(expShare ? #""expShare":1"# : "")}\#(expShare ? #","expShareEnabled":true"# : "")}"#
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

@MainActor
final class EvolvedLookScenarioTests: XCTestCase {
    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("evolved-look-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state.json")
    }

    private func launch(_ file: URL, hour: Int = 10, minute: Int = 0,
                        rng: any RandomNumberGenerator = SeededRNG(seed: 7)) throws -> CompanionStore {
        let suite = "evolved-look-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let clock = ClockBox(at(hour, minute))
        return CompanionStore(provider: Provider(), clock: { clock.date }, fileURL: file,
                              rng: rng, dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, hour: Int = 10, minute: Int = 0,
                      rng: any RandomNumberGenerator = SeededRNG(seed: 7)) throws -> (store: CompanionStore, file: URL) {
        let file = try tempFile()
        try Data(json.utf8).write(to: file)
        return (try launch(file, hour: hour, minute: minute, rng: rng), file)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["t": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }
    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
    }
    private func quiet() async { try? await Task.sleep(nanoseconds: 150_000_000) }

    private func party(_ s: CompanionStore, _ i: Int) -> MonState? { s.state.party[i].mon }
    private func look(_ s: CompanionStore, _ i: Int = 0) -> PokemonForm? {
        guard let m = party(s, i) else { return nil }
        return PokemonForm.resolved(speciesID: m.currentID, form: m.form)
    }
    private func sprite(_ s: CompanionStore, _ i: Int = 0) -> String {
        guard let m = party(s, i) else { return "" }
        return PokemonForm.assetName(speciesID: m.currentID, form: m.form)
    }

    /// Representative (id "r") of `species` at `level` takes exactly one level-up.
    private func repLevelUp(_ species: Int, level: Int, hour: Int = 10, minute: Int = 0, held: String? = nil,
                            rng: any RandomNumberGenerator = SeededRNG(seed: 7)) async throws -> (store: CompanionStore, file: URL) {
        let f = try open(save(party: [mon("r", path: [species], level: level, held: held)], rep: "r"), hour: hour, minute: minute, rng: rng)
        let s = f.store
        await settle(s)
        push(s, oneLevel(level, species))
        let leveled = await waitUntil { s.state.party.first?.mon?.profile?.level == level + 1 }
        XCTAssertTrue(leveled, "the level-up itself happened")
        await quiet()
        return f
    }

    /// Party member "m" (not the representative) levels up once through the Exp. Share.
    private func sharedLevelUp(_ species: Int, level: Int, hour: Int = 10,
                               rng: any RandomNumberGenerator = SeededRNG(seed: 7)) async throws -> CompanionStore {
        let s = try open(save(party: [mon("bulb", path: [1], level: 8), mon("m", path: [species], level: level)],
                              rep: "bulb", expShare: true), hour: hour, rng: rng).store
        await settle(s)
        push(s, 2 * oneLevel(level, species))
        let leveled = await waitUntil { (self.party(s, 1)?.profile?.level ?? 0) > level }
        XCTAssertTrue(leveled, "the shared level-up happened")
        await quiet()
        return s
    }

    // MARK: AC7 - Lycanroc's look comes from the clock

    private func assertRockruff(at hour: Int, _ minute: Int, becomes form: PokemonForm, sprite asset: String,
                                line: UInt = #line) async throws {
        let s = try await repLevelUp(744, level: 24, hour: hour, minute: minute).store
        XCTAssertEqual(party(s, 0)?.currentID, 745, line: line)
        XCTAssertEqual(look(s), form, line: line)
        XCTAssertEqual(sprite(s), asset, line: line)
    }

    func test_Given_RepRockruff_When_ItEvolvesAt1659_Then_Midday() async throws { try await assertRockruff(at: 16, 59, becomes: midday, sprite: "745") }
    func test_Given_RepRockruff_When_ItEvolvesAt1700_Then_Dusk() async throws { try await assertRockruff(at: 17, 0, becomes: dusk, sprite: "10152") }
    func test_Given_RepRockruff_When_ItEvolvesAt1759_Then_Dusk() async throws { try await assertRockruff(at: 17, 59, becomes: dusk, sprite: "10152") }
    func test_Given_RepRockruff_When_ItEvolvesAt1800_Then_Midnight() async throws { try await assertRockruff(at: 18, 0, becomes: midnight, sprite: "10126") }
    func test_Given_RepRockruff_When_ItEvolvesAt0559_Then_Midnight() async throws { try await assertRockruff(at: 5, 59, becomes: midnight, sprite: "10126") }
    func test_Given_RepRockruff_When_ItEvolvesAt0600_Then_Midday() async throws { try await assertRockruff(at: 6, 0, becomes: midday, sprite: "745") }

    func test_Given_RepRockruff23_When_ItReaches24AtDusk_Then_StillRockruffWithNoLook() async throws {
        let s = try await repLevelUp(744, level: 23, hour: 17).store
        XCTAssertEqual(party(s, 0)?.currentID, 744)
        XCTAssertNil(look(s))
    }

    func test_Given_ANonRepRockruffAndTheExpShare_When_ItReaches25AtDusk_Then_StillRockruff() async throws {
        let s = try await sharedLevelUp(744, level: 24, hour: 17)
        XCTAssertEqual(party(s, 1)?.currentID, 744, "the time condition still needs the representative")
    }

    func test_Given_1730_When_ADayAndANightEvolutionAreDue_Then_DuskIsStillDayForThem() async throws {
        XCTAssertEqual(EvolutionTimeOfDay.at(at(17, 30)), .day)
        let tyrunt = try await repLevelUp(696, level: 38, hour: 17, minute: 30).store
        XCTAssertEqual(party(tyrunt, 0)?.currentID, 697, "day-only evolution works at 17:30")
        let amaura = try await repLevelUp(698, level: 38, hour: 17, minute: 30).store
        XCTAssertEqual(party(amaura, 0)?.currentID, 698, "night-only evolution does not")
    }

    func test_Given_TheLycanrocAndDudunsparceCatalog_When_ReadingEntriesAndSprites_Then_TheirPokeAPIIDs() {
        let lycanroc = PokemonForm.entries(speciesID: 745)
        XCTAssertEqual(lycanroc.map(\.form), [midday, midnight, dusk])
        XCTAssertEqual(lycanroc.map(\.formID), [745, 10228, 10311])
        XCTAssertEqual(lycanroc.map(\.pokemonID), [nil, 10126, 10152])
        let dudunsparce = PokemonForm.entries(speciesID: 982)
        XCTAssertEqual(dudunsparce.map(\.form), [twoSegment, threeSegment])
        XCTAssertEqual(dudunsparce.map(\.formID), [982, 10424])
        XCTAssertEqual(dudunsparce.map(\.pokemonID), [nil, 10255])
        for (species, form, id) in [(745, midnight, "10126"), (745, dusk, "10152"), (982, threeSegment, "10255")] {
            XCTAssertEqual(PokemonForm.assetName(speciesID: species, form: form), id)
            XCTAssertEqual(PokemonForm.staticAssetName(speciesID: species, form: form), id)
            XCTAssertTrue(SpriteStore.spriteURL(speciesID: species, animated: true, shiny: false, form: form)
                .absoluteString.hasSuffix("/\(id).gif"))
            XCTAssertTrue(SpriteStore.spriteURL(speciesID: species, animated: false, shiny: true, form: form)
                .absoluteString.hasSuffix("/shiny/\(id).png"))
        }
        XCTAssertEqual(PokemonForm.assetName(speciesID: 745, form: midday), "745")
        XCTAssertEqual(PokemonForm.assetName(speciesID: 982, form: twoSegment), "982")
    }

    func test_Given_ARockruffThatEvolvedAtMidnight_When_ReadingNameAndPokedex_Then_TheLookIsNamedAndOnlyItIsRegistered() async throws {
        let s = try await repLevelUp(744, level: 24, hour: 23).store
        let name = s.formDisplayName("Lycanroc", speciesID: 745, form: party(s, 0)?.form)
        XCTAssertTrue(name.hasPrefix("Lycanroc ["), name)
        XCTAssertEqual(s.state.collectedForms(speciesID: 745), [midnight])
        XCTAssertTrue(s.state.ownsSpecies(745, form: midnight))
        XCTAssertFalse(s.state.ownsSpecies(745, form: dusk))
    }

    func test_Given_ARockruffThatEvolvedAtDusk_When_TheAppIsReopenedAtNoon_Then_StillTheDuskLook() async throws {
        let f = try await repLevelUp(744, level: 24, hour: 17)
        let reopened = try launch(f.file, hour: 12)
        await settle(reopened)
        XCTAssertEqual(party(reopened, 0)?.currentID, 745)
        XCTAssertEqual(look(reopened), dusk)
        XCTAssertEqual(sprite(reopened), "10152")
    }

    // MARK: AC8 - Three-Segment Dudunsparce is a 1 % draw

    func test_Given_RepDunsparceAndADrawThatHits_When_ItEvolves_Then_ThreeSegmentAndItSurvivesAReload() async throws {
        for draw in hitDraws {
            let f = try await repLevelUp(206, level: 31, rng: ConstantRNG(value: draw))
            XCTAssertEqual(party(f.store, 0)?.currentID, 982, "\(draw)")
            XCTAssertEqual(look(f.store), threeSegment, "\(draw)")
            XCTAssertEqual(sprite(f.store), "10255", "\(draw)")
            let reopened = try launch(f.file)
            await settle(reopened)
            XCTAssertEqual(look(reopened), threeSegment, "\(draw)")
        }
    }

    func test_Given_RepDunsparceAndADrawNextToAHit_When_ItEvolves_Then_TwoSegment() async throws {
        for draw in missDraws {
            let s = try await repLevelUp(206, level: 31, rng: ConstantRNG(value: draw)).store
            XCTAssertEqual(party(s, 0)?.currentID, 982, "\(draw)")
            XCTAssertEqual(look(s), twoSegment, "\(draw)")
            XCTAssertEqual(sprite(s), "982", "\(draw)")
        }
    }

    func test_Given_ASharedDunsparceAndADrawThatHits_When_ItEvolves_Then_ThreeSegment() async throws {
        for draw in hitDraws {
            let s = try await sharedLevelUp(206, level: 31, rng: ConstantRNG(value: draw))
            XCTAssertEqual(party(s, 1)?.currentID, 982, "\(draw)")
            XCTAssertEqual(look(s, 1), threeSegment, "\(draw)")
        }
    }

    func test_Given_ASharedDunsparceAndADrawThatMisses_When_ItEvolves_Then_TwoSegment() async throws {
        for draw in missDraws {
            let s = try await sharedLevelUp(206, level: 31, rng: ConstantRNG(value: draw))
            XCTAssertEqual(party(s, 1)?.currentID, 982, "\(draw)")
            XCTAssertEqual(look(s, 1), twoSegment, "\(draw)")
        }
    }

    func test_Given_Dunsparce_When_ItEvolvesOrIsHeldByAnEverstone_Then_ExactlyOneDrawMoreAndOtherEvolutionsDrawNone() async throws {
        func draws(_ species: Int, level: Int, held: String? = nil) async throws -> Int {
            let rng = CountingRNG(seed: 7)
            _ = try await repLevelUp(species, level: level, held: held, rng: rng)
            return rng.callCount
        }
        let dunsparce = try await draws(206, level: 31), held = try await draws(206, level: 31, held: "everstone")
        XCTAssertEqual(dunsparce - held, 1)
        let girafarig = try await draws(203, level: 31), heldGirafarig = try await draws(203, level: 31, held: "everstone")
        XCTAssertEqual(girafarig - heldGirafarig, 0)
    }

    // MARK: AC9 - looks come from evolving only

    func test_Given_RockruffAndDunsparceEggs_When_RollingTheLineForm_Then_NoFormAndNoDraw() throws {
        for base in [744, 206] {
            let rng = CountingRNG(seed: 7)
            let file = try tempFile()
            try JSONEncoder().encode(CompanionState()).write(to: file)
            let s = try launch(file, rng: rng)
            let before = rng.callCount
            XCTAssertNil(s.rollLineForm(baseID: base), "\(base)")
            XCTAssertEqual(rng.callCount, before, "\(base)")
        }
    }

    func test_Given_TheSameSeed_When_RockruffOrDunsparceHatches_Then_AsManyDrawsAsAFormlessLineAndNoLookLabel() async throws {
        func hatch(_ base: Int) async throws -> (draws: Int, mon: MonState, store: CompanionStore) {
            let rng = CountingRNG(seed: 11)
            let file = try tempFile()
            try JSONEncoder().encode(CompanionState()).write(to: file)
            let s = try launch(file, rng: rng)
            await s.hatch(baseID: base)
            return (rng.callCount, try XCTUnwrap(s.state.active), s)
        }
        for (base, formless, name) in [(744, 696, "Rockruff"), (206, 203, "Dunsparce")] {
            let h = try await hatch(base), reference = try await hatch(formless)
            XCTAssertEqual(h.draws, reference.draws, name)
            XCTAssertEqual(h.mon.profile?.seed, reference.mon.profile?.seed, name)
            XCTAssertEqual(h.mon.nature, reference.mon.nature, name)
            XCTAssertNil(h.mon.form, name)
            XCTAssertEqual(h.store.formDisplayName(name, speciesID: base, form: h.mon.form), name)
        }
    }

    func test_Given_AnOldSaveWithLycanrocAndDudunsparceWithoutAForm_When_ItIsLoadedAtNight_Then_TheyStayMiddayAndTwoSegment() async throws {
        let s = try open(save(party: [mon("l", path: [744, 745], level: 30), mon("d", path: [206, 982], level: 40)], rep: "l"),
                         hour: 23, rng: ConstantRNG(value: hitDraws[0])).store
        await settle(s)
        push(s, oneLevel(30, 745))
        await quiet()
        XCTAssertEqual(party(s, 0)?.currentID, 745)
        XCTAssertEqual(look(s, 0), midday)
        XCTAssertEqual(sprite(s, 0), "745")
        XCTAssertEqual(party(s, 1)?.currentID, 982)
        XCTAssertEqual(look(s, 1), twoSegment)
        XCTAssertEqual(sprite(s, 1), "982")
        XCTAssertEqual(s.formDisplayName("Lycanroc", speciesID: 745, form: party(s, 0)?.form), "Lycanroc")
        XCTAssertEqual(s.formDisplayName("Dudunsparce", speciesID: 982, form: party(s, 1)?.form), "Dudunsparce")
    }

    // MARK: AC10 - evolution section

    func test_Given_LycanrocNotRegistered_When_ReadingARockruffSection_Then_OneHiddenRow() throws {
        let s = try open(save(party: [mon("r", path: [744], level: 10)], rep: "r"), hour: 17).store
        XCTAssertEqual(s.evolutionSection(for: "r")?.rows, [EvolutionRow(speciesID: 745, condition: .hidden(.timeOfDay))])
    }

    func test_Given_ABoxedLycanroc_When_ReadingARockruffSection_Then_ThreeRevealedRowsWithTheirOwnLookAndTime() throws {
        let s = try open(save(party: [mon("r", path: [744], level: 10)], rep: "r",
                              boxMons: [monBody("l", path: [744, 745], level: 30)])).store
        let rows = try XCTUnwrap(s.evolutionSection(for: "r")).rows
        XCTAssertEqual(rows.map(\.speciesID), [745, 745, 745])
        var looks: [String: PokemonForm?] = [:]
        for row in rows {
            guard case .revealed(let edge) = row.condition else { XCTFail("\(row.condition)"); continue }
            XCTAssertEqual(edge.to, 745)
            XCTAssertEqual(edge.minLevel, 25)
            looks["\(String(describing: edge.timeOfDay))"] = PokemonForm.resolved(speciesID: 745, form: row.form)
        }
        XCTAssertEqual(looks, ["\(String(describing: EvolutionTimeOfDay?.some(.day)))": midday,
                               "\(String(describing: EvolutionTimeOfDay?.some(.night)))": midnight,
                               "\(String(describing: EvolutionTimeOfDay?.some(.dusk)))": dusk])
    }
}
