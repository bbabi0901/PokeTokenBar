import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #117 (part 1): which Pokérus mark a cell, a row or a card shows, and the detail text (D57, D58).
// Pure decisions only; the rendered views are in PokerusMarkRenderScenarioTests, the notifications in PokerusNotificationScenarioTests.
// Reuses the fixtures of PokerusScenarioTests (`pkSlot`, `pkEgg`, `inf`).
//
// Interface these tests assume (new; see report):
//   Core/PokerusText.swift       struct PokerusHelp: Equatable { title; effect };  PokerusText.help(slotID:in:l:) -> PokerusHelp?   (#137)
//   Core/PokerusMark.swift
//     enum PokerusMark: Equatable, Sendable { case infected, cured
//         static func of(_ status: PokerusStatus?, isEgg: Bool = false) -> PokerusMark? }   // nil = no mark (no status, or an egg)
//   Core/PokerusText.swift
//     enum PokerusText { static let badge = "PKRS"                                          // the same letters in every language
//                        static func detail(for status: PokerusStatus, l: L) -> String }     // detail screen line; also the label/help of the mark
//   Core/PartyStrip.swift         PartyStripCell (= BoxGridCell) gains  var pokerusMark: PokerusMark? = nil   // set by PartyStrip.cells / BoxGrid.cells
//   Core/HomePartyMenu.swift      HomePartyRow gains                    var pokerusMark: PokerusMark? = nil   // set by HomePartyMenu.lead / rows
// Saves live in temp files; nothing touches the real save.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private struct NoProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class PokerusMarkScenarioTests: XCTestCase {
    private func mon(_ id: String, _ status: PokerusStatus?, name: String) -> MonState {
        var m = MonState(baseID: 92, pathIDs: [92], plannedPathIDs: [92], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
        m.names = [92: ["en": name]]
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.pokerus = status
        return m
    }

    /// Party [lead, a, b, c, egg] and one box with the same three statuses; the lead's status is `lead`.
    private func store(lead: PokerusStatus?, others: [PokerusStatus?]) throws -> CompanionStore {
        var state = CompanionState()
        state.language = .en
        state.party = [PartySlot(id: "lead", mon: mon("lead", lead, name: "Lead"))]
            + others.enumerated().map { PartySlot(id: "p\($0.offset)", mon: mon("p\($0.offset)", $0.element, name: "Mon\($0.offset)")) }
            + [PartySlot(id: "egg", mon: nil, egg: EggState())]
        state.representativeID = "lead"
        state.boxes = [Box(mons: others.enumerated().map { mon("b\($0.offset)", $0.element, name: "Box\($0.offset)") }, eggs: [PartySlot(id: "boxegg", mon: nil, egg: EggState())])]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-mark-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "pokerus-mark-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: NoProvider(), clock: { epoch }, fileURL: file, rng: SeededRNG(seed: 7),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    // MARK: AC1 / AC5 - which mark (pure)

    func test_Given_InfectedCuredAndNoStatus_When_TheMarkIsDecided_Then_InfectedCuredAndNoMarkAndTheStrainDoesNotChangeIt() {
        XCTAssertEqual(PokerusMark.of(inf(3, 2)), .infected)
        XCTAssertEqual(PokerusMark.of(inf(1, 1)), .infected, "a different strain and day count: still infected")
        XCTAssertEqual(PokerusMark.of(inf(4, 4)), .infected)
        XCTAssertEqual(PokerusMark.of(.cured), .cured)
        XCTAssertNil(PokerusMark.of(nil))
    }

    func test_Given_AnEggOrAnEmptyCell_When_TheMarkIsDecided_Then_ThereIsNoMarkEvenIfAStatusWereGiven() {
        XCTAssertNil(PokerusMark.of(nil, isEgg: true))
        XCTAssertNil(PokerusMark.of(inf(3, 2), isEgg: true), "an egg never shows a mark")
        XCTAssertNil(PokerusMark.of(.cured, isEgg: true))
    }

    func test_Given_TheLetters_When_Read_Then_TheyArePKRSInEveryLanguage() {
        XCTAssertEqual(PokerusText.badge, "PKRS")
        XCTAssertEqual(AppLanguage.allCases.count, 8)
        for language in AppLanguage.allCases {
            XCTAssertEqual(PokerusText.badge, "PKRS", "\(language)")
        }
    }

    // MARK: AC2 - rows and cells carry the mark

    func test_Given_APartyOfInfectedCuredAndNoneBehindTheLead_When_TheHomeRowsAreBuilt_Then_OnlyTheFirstTwoCarryAMarkAndTheEggAndEmptyRowsNone() throws {
        let s = try store(lead: nil, others: [inf(3, 2), .cured, nil])
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows.map(\.pokerusMark), [.infected, .cured, nil, nil, nil], "rows: infected, cured, none, egg, empty")
        XCTAssertEqual(rows[3].kind, .egg)
        XCTAssertEqual(rows[4].kind, .empty)
    }

    func test_Given_TheLeadInfectedCuredAndNone_When_TheLeadRowIsBuilt_Then_ItFollowsTheLeadsOwnStatus() throws {
        XCTAssertEqual(HomePartyMenu.lead(store: try store(lead: inf(3, 2), others: [.cured])).pokerusMark, .infected)
        XCTAssertEqual(HomePartyMenu.lead(store: try store(lead: .cured, others: [inf(2, 1)])).pokerusMark, .cured)
        XCTAssertNil(HomePartyMenu.lead(store: try store(lead: nil, others: [inf(2, 1)])).pokerusMark, "the others' status is not the lead's")
    }

    func test_Given_PartyCellsAndBoxCellsWithInfectedCuredAndNone_When_TheCellsAreBuilt_Then_OnlyThoseWithAStatusCarryTheMarkAndEggAndEmptyCellsNone() throws {
        let s = try store(lead: .cured, others: [inf(3, 2), nil, .cured])
        let party = PartyStrip.cells(for: s.state)
        XCTAssertEqual(party.map(\.pokerusMark), [.cured, .infected, nil, .cured, nil, nil], "party: lead, three others, egg, empty")
        let box = BoxGrid.cells(forBoxAt: 0, in: s.state)
        XCTAssertEqual(box.count, 30)
        XCTAssertEqual(Array(box.prefix(3)).map(\.pokerusMark), [.infected, nil, .cured], "box cells follow their own individuals")
        XCTAssertTrue(box.dropFirst(3).allSatisfy { $0.pokerusMark == nil }, "the box's egg and the empty cells carry no mark")
    }

    // MARK: AC3 - the detail text

    func test_Given_InfectedWithOneAndWithFourDaysLeft_When_TheDetailTextIsBuilt_Then_EachShowsItsOwnDayCountInKorean() {
        let ko = L(.ko)
        XCTAssertEqual(PokerusText.detail(for: inf(4, 1), l: ko), "포케러스 · 1일 남음")
        XCTAssertEqual(PokerusText.detail(for: inf(4, 4), l: ko), "포케러스 · 4일 남음")
        XCTAssertNotEqual(PokerusText.detail(for: inf(4, 1), l: ko), PokerusText.detail(for: inf(4, 4), l: ko))
        XCTAssertEqual(PokerusText.detail(for: inf(2, 2), l: ko), "포케러스 · 2일 남음", "the days left, not the strain length (inf(2,2) vs inf(4,2) read the same)")
        XCTAssertEqual(PokerusText.detail(for: inf(4, 2), l: ko), "포케러스 · 2일 남음")
    }

    func test_Given_Cured_When_TheDetailTextIsBuilt_Then_ItIsTheCuredLineAndNotADayCount() {
        XCTAssertEqual(PokerusText.detail(for: .cured, l: L(.ko)), "포케러스 완치")
        XCTAssertNotEqual(PokerusText.detail(for: .cured, l: L(.en)), PokerusText.detail(for: inf(3, 2), l: L(.en)))
    }

    func test_Given_EachOfTheEightLanguages_When_TheDetailTextIsBuilt_Then_ItIsNotEmptyCarriesTheDayCountAndCuredDiffersFromInfected() {
        var seenCured = Set<String>()
        for language in AppLanguage.allCases {
            let l = L(language)
            let one = PokerusText.detail(for: inf(4, 1), l: l), four = PokerusText.detail(for: inf(4, 4), l: l)
            let cured = PokerusText.detail(for: .cured, l: l)
            XCTAssertFalse(one.isEmpty, "\(language) infected"); XCTAssertFalse(cured.isEmpty, "\(language) cured")
            XCTAssertTrue(one.contains("1"), "\(language): the 1 day left is in the text: \(one)")
            XCTAssertTrue(four.contains("4"), "\(language): the 4 days left is in the text: \(four)")
            XCTAssertFalse(one.contains("4"), "\(language): one day left does not read 4: \(one)")
            XCTAssertNotEqual(one, four, "\(language)")
            XCTAssertNotEqual(cured, one, "\(language)")
            XCTAssertFalse(cured.contains("1") || cured.contains("4"), "\(language): cured has no day count: \(cured)")
            seenCured.insert(cured)
        }
        XCTAssertGreaterThan(seenCured.count, 1, "the cured line is per language, not one string for all")
    }

    // MARK: #137 AC5 - the hover bubble's two lines (D61)

    func test_Given_OneInfectedWith3DaysLeftAndOneCured_When_TheHelpIsBuilt_Then_EachGivesItsOwnTitleAndEffectLine() throws {
        let s = try store(lead: inf(4, 3), others: [.cured])
        let ko = L(.ko)
        XCTAssertEqual(PokerusText.help(slotID: "lead", in: s.state, l: ko),
                       PokerusHelp(title: "포케러스 · 3일 남음", effect: "걸려 있는 동안 경험치를 2배로 받는다."))
        XCTAssertEqual(PokerusText.help(slotID: "p0", in: s.state, l: ko),
                       PokerusHelp(title: "포케러스 완치", effect: "다시 걸리지 않는다."))
    }

    func test_Given_BoxedIndividuals_When_TheHelpIsBuilt_Then_TheyReadByProfileIDWithTheirOwnDays() throws {
        let s = try store(lead: nil, others: [inf(4, 1), .cured])
        let ko = L(.ko)
        XCTAssertEqual(PokerusText.help(slotID: "b0", in: s.state, l: ko)?.title, "포케러스 · 1일 남음")
        XCTAssertEqual(PokerusText.help(slotID: "b1", in: s.state, l: ko)?.effect, "다시 걸리지 않는다.")
    }

    func test_Given_NoPokerusAnEggAnUnknownIDOrNoID_When_TheHelpIsBuilt_Then_ThereIsNoBubble() throws {
        let s = try store(lead: nil, others: [inf(4, 2)])
        for id in ["lead", "egg", "boxegg", "nobody", nil] as [String?] {
            XCTAssertNil(PokerusText.help(slotID: id, in: s.state, l: L(.ko)), "\(id ?? "nil")")
        }
    }

    func test_Given_EachOfTheEightLanguages_When_TheHelpIsBuilt_Then_TitleIsTheDetailLineAndTheEffectsAreFilledAndDistinct() throws {
        let s = try store(lead: inf(4, 3), others: [.cured])
        var infected = Set<String>(), cured = Set<String>()
        for language in AppLanguage.allCases {
            let l = L(language)
            let a = try XCTUnwrap(PokerusText.help(slotID: "lead", in: s.state, l: l))
            let b = try XCTUnwrap(PokerusText.help(slotID: "p0", in: s.state, l: l))
            XCTAssertEqual(a.title, PokerusText.detail(slotID: "lead", in: s.state, l: l), "\(language)")
            XCTAssertEqual(b.title, PokerusText.detail(slotID: "p0", in: s.state, l: l), "\(language)")
            XCTAssertFalse(a.effect.isEmpty, "\(language)"); XCTAssertFalse(b.effect.isEmpty, "\(language)")
            XCTAssertNotEqual(a.effect, b.effect, "\(language)")
            infected.insert(a.effect); cured.insert(b.effect)
        }
        XCTAssertEqual(infected.count, AppLanguage.allCases.count)
        XCTAssertEqual(cured.count, AppLanguage.allCases.count)
    }
}
