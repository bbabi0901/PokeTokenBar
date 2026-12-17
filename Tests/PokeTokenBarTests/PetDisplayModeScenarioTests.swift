import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #41 (floating pet: show the representative or a random party member; D35).
//
// Interface these tests assume (see report):
//   enum PetDisplayMode: String, CaseIterable, Sendable { case representative, randomParty }
//   struct PetSubjectPicker {
//       struct Slot: Equatable { let id: String; let isEgg: Bool }
//       struct Shown: Equatable { let slotID: String; let switchedAt: Date }
//       static let defaultPeriod: TimeInterval            // 600
//       static func pick(mode:, party: [Slot], representativeID: String, lastShown: Shown?, now: Date,
//                        period: TimeInterval = defaultPeriod, random: (Int) -> Int) -> Shown
//   }                                                       // random(n) -> index in 0..<n over the candidates
//   UsageStore.floatingPetDisplayMode: PetDisplayMode       // UserDefaults key "floatingPetDisplayMode", default .representative
//   CompanionStore.petDisplayMode: PetDisplayMode           // mirror of the setting (like alwaysFacesBack); setting it re-picks
//   CompanionStore.petSlotID: String?                       // party slot the pet shows
//   CompanionStore.petSubject: RepresentativeSubject        // what the pet draws; menu bar keeps representativeSubject
//   CompanionStore.refreshPetSubject()                      // re-evaluates with the store clock (time-based switch)
//   L.floatingPetDisplayModeLabel / floatingPetDisplayModeRepresentative / floatingPetDisplayModeRandom

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
private func after(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

private typealias Slot = PetSubjectPicker.Slot
private func mon(_ id: String) -> Slot { Slot(id: id, isEgg: false) }
private func egg(_ id: String) -> Slot { Slot(id: id, isEgg: true) }

/// Fake RNG: records the candidate count it was asked about and answers with a scripted index.
private final class FakeRandom {
    var asked: [Int] = []
    var answers: [Int]
    init(_ answers: [Int] = [0]) { self.answers = answers }
    func callAsFunction(_ n: Int) -> Int {
        asked.append(n)
        return min(answers.isEmpty ? 0 : answers.removeFirst(), n - 1)
    }
}

private func pick(_ mode: PetDisplayMode, _ party: [Slot], rep: String, last: PetSubjectPicker.Shown? = nil,
                  now: Date = t0, period: TimeInterval? = nil, _ rnd: FakeRandom) -> PetSubjectPicker.Shown {
    if let period {
        return PetSubjectPicker.pick(mode: mode, party: party, representativeID: rep, lastShown: last,
                                     now: now, period: period, random: { rnd($0) })
    }
    return PetSubjectPicker.pick(mode: mode, party: party, representativeID: rep, lastShown: last,
                                 now: now, random: { rnd($0) })
}

// MARK: store-level fixtures (raw JSON saves so the Given does not drift with the implementation)

private func monSlot(_ id: String, stage: Int) -> String {
    let path = Array([1, 2, 3].prefix(stage + 1))
    return #"{"id":"\#(id)","mon":{"baseID":1,"pathIDs":\#(path),"plannedPathIDs":[1,2,3],"stageIndex":\#(stage),"usedAtStage":1200000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1200000,"moves":[]}}}"#
}
private func eggSlot(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":10}}"# }
private func save(party: [String], rep: String) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)"}"#
}

private final class ClockBox: @unchecked Sendable { var now = t0 }

@MainActor
final class PetDisplayModeScenarioTests: XCTestCase {
    private func makeStore(_ json: String, clock: ClockBox = ClockBox()) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pet-mode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "pet-mode-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: [EvoNode(speciesID: 2, children: [EvoNode(speciesID: 3, children: [])])]),
                           rarity: .common, names: [1: ["en": "A"], 2: ["en": "B"], 3: ["en": "C"]])
        return CompanionStore(provider: StubProvider(value: line), clock: { clock.now }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    /// Advance the clock one period at a time until the pet shows `target` (bounded, so a bug cannot hang).
    private func advance(until target: String, _ store: CompanionStore, _ clock: ClockBox) {
        for _ in 0..<40 where store.petSlotID != target {
            clock.now = clock.now.addingTimeInterval(PetSubjectPicker.defaultPeriod)
            store.refreshPetSubject()
        }
    }

    // MARK: AC1

    func test_GivenRepresentativeMode_WhenAskedAcrossTimeAndRandom_ThenAlwaysTheRepresentative() {
        let party = [mon("ivy"), mon("char"), mon("squirt")]
        for (rep, last) in [("ivy", nil), ("char", PetSubjectPicker.Shown(slotID: "squirt", switchedAt: t0))] as [(String, PetSubjectPicker.Shown?)] {
            let rnd = FakeRandom([2, 1, 0])
            let shown = pick(.representative, party, rep: rep, last: last, now: after(5_000), rnd)
            XCTAssertEqual(shown.slotID, rep)
        }
    }

    // MARK: AC2

    func test_GivenRandomModeWithAnEgg_WhenEveryRandomIndexIsInjected_ThenAnEggIsNeverPicked() {
        let party = [mon("ivy"), egg("egg1"), mon("char"), mon("squirt")]
        var seen = Set<String>()
        for answer in 0..<6 {
            let rnd = FakeRandom([answer])
            let shown = pick(.randomParty, party, rep: "ivy", last: nil, rnd)   // launch: nothing shown yet
            XCTAssertNotEqual(shown.slotID, "egg1", "random index \(answer)")
            XCTAssertEqual(rnd.asked, [3], "candidates are the three individuals only")
            seen.insert(shown.slotID)
        }
        XCTAssertEqual(seen, ["ivy", "char", "squirt"], "every individual is reachable")
    }

    // MARK: AC3 (and: opening the app picks)

    func test_GivenRandomModeShowingChar_WhenNinePeriodMinutesPass_ThenStillChar() {
        let party = [mon("ivy"), mon("char"), mon("squirt")]
        let rnd = FakeRandom([0])
        let last = PetSubjectPicker.Shown(slotID: "char", switchedAt: t0)
        let shown = pick(.randomParty, party, rep: "ivy", last: last, now: after(9 * 60), period: 600, rnd)
        XCTAssertEqual(shown, last)
        XCTAssertTrue(rnd.asked.isEmpty, "no pick before the period ends")
    }

    func test_GivenRandomModeShowingChar_WhenTenMinutesPass_ThenAnotherIndividualAndTheSwitchTimeMoves() {
        let party = [mon("ivy"), mon("char"), mon("squirt")]
        let last = PetSubjectPicker.Shown(slotID: "char", switchedAt: t0)
        for answer in 0..<2 {
            let rnd = FakeRandom([answer])
            let shown = pick(.randomParty, party, rep: "ivy", last: last, now: after(600), period: 600, rnd)
            XCTAssertNotEqual(shown.slotID, "char", "the previous individual is not drawn twice in a row (index \(answer))")
            XCTAssertEqual(shown.switchedAt, after(600))
            XCTAssertEqual(rnd.asked, [2], "candidates exclude the previous one")
        }
    }

    func test_GivenRandomModeWithTwoIndividuals_WhenSwitchingRepeatedly_ThenItAlternates() {
        let party = [mon("ivy"), mon("char")]
        var last = PetSubjectPicker.Shown(slotID: "ivy", switchedAt: t0)
        var now = t0
        for expected in ["char", "ivy", "char", "ivy"] {
            now = now.addingTimeInterval(600)
            last = pick(.randomParty, party, rep: "ivy", last: last, now: now, period: 600, FakeRandom([1]))
            XCTAssertEqual(last.slotID, expected)
        }
    }

    func test_GivenRandomMode_WhenTheAppOpensWithNothingShownYet_ThenAnIndividualIsPickedAtNow() {
        let rnd = FakeRandom([1])
        let shown = pick(.randomParty, [mon("ivy"), mon("char"), mon("squirt")], rep: "ivy", last: nil, now: after(42), rnd)
        XCTAssertEqual(shown.slotID, "char")
        XCTAssertEqual(shown.switchedAt, after(42))
        XCTAssertEqual(rnd.asked, [3], "no previous individual to exclude at launch")
    }

    // MARK: AC4

    func test_GivenPartyShapesWithAtMostOneIndividual_WhenRandom_ThenTheRepresentativeIsShown() {
        let cases: [(party: [Slot], rep: String)] = [
            ([mon("ivy")], "ivy"),
            ([egg("egg1")], "egg1"),
            ([egg("egg1"), mon("char")], "egg1"),
            ([egg("egg1"), egg("egg2")], "egg2"),
            ([mon("ivy"), egg("egg1")], "ivy"),
        ]
        for c in cases {
            for now in [t0, after(10_000)] {
                let rnd = FakeRandom([0])
                let shown = pick(.randomParty, c.party, rep: c.rep, last: nil, now: now, rnd)
                XCTAssertEqual(shown.slotID, c.rep, "\(c.party.map(\.id))")
            }
        }
    }

    // MARK: AC5

    func test_GivenAFreshSettingsStore_WhenReadAndChangedToRandom_ThenDefaultIsRepresentativeAndRandomSurvivesRecreation() throws {
        let suite = "pet-mode-settings-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UsageStore(providers: [], autoRefresh: false, defaults: defaults)
        XCTAssertEqual(first.floatingPetDisplayMode, .representative)
        first.floatingPetDisplayMode = .randomParty
        let second = UsageStore(providers: [], autoRefresh: false, defaults: defaults)
        XCTAssertEqual(second.floatingPetDisplayMode, .randomParty)
        second.floatingPetDisplayMode = .representative
        XCTAssertEqual(UsageStore(providers: [], autoRefresh: false, defaults: defaults).floatingPetDisplayMode, .representative)
    }

    func test_GivenTheSettingsOptions_WhenReadInEveryLanguage_ThenLabelsAreNonEmptyAndDistinct() {
        XCTAssertEqual(PetDisplayMode.allCases.count, 2)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let texts = [l.floatingPetDisplayModeLabel, l.floatingPetDisplayModeRepresentative, l.floatingPetDisplayModeRandom]
            XCTAssertTrue(texts.allSatisfy { !$0.isEmpty }, "\(lang)")
            XCTAssertEqual(Set(texts).count, 3, "\(lang)")
        }
    }

    // MARK: AC6 (failure path)

    func test_GivenRandomModeShowingAMemberWhoLeaves_WhenPickedIsTheShownSlotMovedToTheBox_ThenTheShownSlotIsOneOfTheRest() throws {
        let clock = ClockBox()
        let store = try makeStore(save(party: [monSlot("ivy", stage: 0), monSlot("char", stage: 1), monSlot("squirt", stage: 2)], rep: "ivy"), clock: clock)
        store.petDisplayMode = .randomParty
        advance(until: "char", store, clock)
        XCTAssertEqual(store.petSlotID, "char")
        XCTAssertTrue(store.moveToBox(slotID: "char"))
        // No refresh and no time passing: the shown slot must already be a member that is still in the party.
        let shown = try XCTUnwrap(store.petSlotID)
        XCTAssertNotEqual(shown, "char")
        XCTAssertTrue(store.state.party.contains { $0.id == shown })
        XCTAssertEqual(store.petSubject.speciesID, store.state.party.first { $0.id == shown }?.mon?.currentID)
    }

    func test_GivenRandomModeShowingCharInATwoMemberParty_WhenCharIsReleased_ThenThePetShowsTheRepresentative() throws {
        let clock = ClockBox()
        let store = try makeStore(save(party: [monSlot("ivy", stage: 1), monSlot("char", stage: 2)], rep: "ivy"), clock: clock)
        store.petDisplayMode = .randomParty
        advance(until: "char", store, clock)
        XCTAssertEqual(store.petSlotID, "char")
        XCTAssertTrue(store.release(slotID: "char"))
        XCTAssertEqual(store.petSlotID, "ivy")
        XCTAssertEqual(store.petSubject.speciesID, 2)
    }

    func test_GivenPetFollowsARepresentativeEgg_WhenTheOnlyOtherIndividualIsReleased_ThenThePetShowsTheEgg() throws {
        let store = try makeStore(save(party: [eggSlot("egg1"), monSlot("char", stage: 1)], rep: "egg1"))
        store.petDisplayMode = .randomParty
        XCTAssertEqual(store.petSlotID, "egg1", "one individual -> follow the representative (an egg)")
        XCTAssertTrue(store.release(slotID: "char"))
        XCTAssertEqual(store.petSlotID, "egg1")
        XCTAssertNil(store.petSubject.speciesID)
    }

    // MARK: AC7

    func test_GivenRandomModeWithThePetOnANonRepresentative_WhenTheMenuBarValueIsRead_ThenItIsTheRepresentative() throws {
        let clock = ClockBox()
        let store = try makeStore(save(party: [monSlot("ivy", stage: 1), monSlot("char", stage: 2)], rep: "ivy"), clock: clock)
        store.petDisplayMode = .randomParty
        advance(until: "char", store, clock)
        XCTAssertEqual(store.petSubject.speciesID, 3, "the pet draws the other member")
        XCTAssertEqual(store.representativeSubject.speciesID, 2, "the menu bar keeps the representative")
        store.petDisplayMode = .representative
        XCTAssertEqual(store.petSubject, store.representativeSubject)
    }
}
