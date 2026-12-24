import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #117 (part 2): the notifications for Pokérus onset and spread (D58). Cured is never announced.
//
// Interface these tests assume (new; see report):
//   Core/PokerusText.swift
//     struct PokerusNotification: Equatable { let title: String; let body: String }
//     PokerusText.notifications(for events: [PokerusEvent], names: [String: String], l: L) -> [PokerusNotification]
//       // `names`: slotID -> the individual's display name. One notification per kind present: at most one onset (all onsets' names, joined ", ")
//       // and one spread (the names of the `to` slots, joined ", ", in event order); `.cured` and an empty list give none.
//       // Order: onset first, then spread.
//   Core/CompanionStore.swift  (the smallest seam to see what the store sends, no UNUserNotificationCenter)
//     @ObservationIgnored var companionNotificationSink: ((_ title: String, _ body: String) -> Void)?
//       // When non-nil, `notifyCompanionEvent` hands (title, body) to it instead of the AppEnv.isBundledApp guard + UNUserNotificationCenter.
//       // The `companionNotifications` switch is read from the store's own injected `defaults` (not UserDefaults.standard) and is checked
//       // BEFORE the sink: off (false) = the sink is never called; unset = on.
//     The store wires `onPokerusEvents` itself (init) to: PokerusText.notifications(for:, names: <display name per party slot id>, l:)
//       -> notifyCompanionEvent(title, body, showsOnPet: <the implementer's choice>) for each.
// Saves live in temp files; the dice are scripted (`PokerusDice` from PokerusScenarioTests); nothing touches UserDefaults.standard.

private struct NoLineProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private final class Sent: @unchecked Sendable { var all: [(title: String, body: String)] = [] }

@MainActor
final class PokerusNotificationScenarioTests: XCTestCase {
    private let ko = L(.ko)

    // MARK: Pure content

    func test_Given_AnOnsetOfGhost_When_TheNotificationsAreBuilt_Then_OneKoreanNotificationWithTheExactTitleAndBody() {
        let n = PokerusText.notifications(for: [.onset(slotID: "a")], names: ["a": "고오스", "b": "헌터"], l: ko)
        XCTAssertEqual(n, [PokerusNotification(title: "포케러스!", body: "고오스이(가) 포케러스에 걸렸습니다. 걸려 있는 동안 경험치를 2배로 받습니다.")])
    }

    func test_Given_AnOnsetOfAnotherName_When_TheNotificationsAreBuilt_Then_TheBodyHasThatNameAndNotTheFirstOne() {
        let n = PokerusText.notifications(for: [.onset(slotID: "b")], names: ["a": "고오스", "b": "피카츄"], l: ko)
        XCTAssertEqual(n.count, 1)
        XCTAssertTrue(n[0].body.contains("피카츄"))
        XCTAssertFalse(n[0].body.contains("고오스"), "the other party member is not named")
    }

    func test_Given_ASpreadToTwoMonsFromOneSource_When_TheNotificationsAreBuilt_Then_OneNotificationNamesBothTargetsAndNotTheSource() {
        let names = ["src": "팬텀", "x": "고오스", "y": "고우스트"]
        let n = PokerusText.notifications(for: [.spread(from: "src", to: "x"), .spread(from: "src", to: "y")], names: names, l: ko)
        XCTAssertEqual(n.count, 1, "one notification for the whole judgment")
        XCTAssertEqual(n[0].body, "포케러스가 고오스, 고우스트에게 옮았습니다.")
        XCTAssertFalse(n[0].title.isEmpty)
        XCTAssertFalse(n[0].body.contains("팬텀"), "the source is not announced")
    }

    func test_Given_ASpreadToOneMon_When_TheNotificationsAreBuilt_Then_TheBodyNamesOnlyThatMon() {
        let n = PokerusText.notifications(for: [.spread(from: "src", to: "y")], names: ["src": "팬텀", "x": "고오스", "y": "피죤"], l: ko)
        XCTAssertEqual(n.map(\.body), ["포케러스가 피죤에게 옮았습니다."])
    }

    func test_Given_AnOnsetAndASpreadInOneJudgment_When_TheNotificationsAreBuilt_Then_TwoNotificationsOneEachOnsetFirst() {
        let names = ["a": "고오스", "b": "피죤", "c": "꼬렛"]
        let n = PokerusText.notifications(for: [.spread(from: "a", to: "b"), .onset(slotID: "c")], names: names, l: ko)
        XCTAssertEqual(n.count, 2)
        XCTAssertEqual(n[0].title, "포케러스!")
        XCTAssertTrue(n[0].body.contains("꼬렛")); XCTAssertFalse(n[0].body.contains("피죤"))
        XCTAssertEqual(n[1].body, "포케러스가 피죤에게 옮았습니다.")
    }

    func test_Given_OnlyACuredResult_When_TheNotificationsAreBuilt_Then_ThereAreNone() {
        XCTAssertEqual(PokerusText.notifications(for: [.cured(slotID: "a")], names: ["a": "고오스"], l: ko), [])
        XCTAssertEqual(PokerusText.notifications(for: [.cured(slotID: "a"), .cured(slotID: "b")], names: ["a": "고오스", "b": "피죤"], l: ko), [])
    }

    func test_Given_ACuredAlongsideAnOnset_When_TheNotificationsAreBuilt_Then_OnlyTheOnsetIsAnnounced() {
        let n = PokerusText.notifications(for: [.cured(slotID: "b"), .onset(slotID: "a")], names: ["a": "고오스", "b": "피죤"], l: ko)
        XCTAssertEqual(n.count, 1)
        XCTAssertFalse(n[0].body.contains("피죤"), "the cured one is not named")
    }

    func test_Given_AnEmptyResultList_When_TheNotificationsAreBuilt_Then_ThereAreNone() {
        XCTAssertEqual(PokerusText.notifications(for: [], names: ["a": "고오스"], l: ko), [])
    }

    func test_Given_EachOfTheEightLanguages_When_TheNotificationsAreBuilt_Then_TitleAndBodiesAreNotEmptyAndCarryTheNames() {
        for language in AppLanguage.allCases {
            let l = L(language)
            let onset = PokerusText.notifications(for: [.onset(slotID: "a")], names: ["a": "Zubat"], l: l)
            XCTAssertEqual(onset.count, 1, "\(language)")
            XCTAssertFalse(onset[0].title.isEmpty, "\(language)")
            XCTAssertTrue(onset[0].body.contains("Zubat"), "\(language): \(onset[0].body)")
            let spread = PokerusText.notifications(for: [.spread(from: "s", to: "x"), .spread(from: "s", to: "y")],
                                                    names: ["s": "Source", "x": "Gastly", "y": "Rattata"], l: l)
            XCTAssertEqual(spread.count, 1, "\(language)")
            XCTAssertFalse(spread[0].title.isEmpty, "\(language)")
            XCTAssertTrue(spread[0].body.contains("Gastly") && spread[0].body.contains("Rattata"), "\(language): \(spread[0].body)")
            XCTAssertFalse(spread[0].body.contains("Source"), "\(language)")
        }
    }

    // MARK: The store hands the judged events to the notification path

    private func slotJSON(_ id: String, name: String) throws -> String {
        var m = MonState(baseID: 92, pathIDs: [92], plannedPathIDs: [92], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
        m.names = [92: ["ko": name, "en": name]]
        m.nature = .hardy
        m.profile = PokemonProfile.generate(seed: 4242, instanceID: id)
        m.profile?.experienceTokens = 110_000_000
        return String(decoding: try JSONEncoder().encode(PartySlot(id: id, mon: m)), as: UTF8.self)
    }

    /// Party a (lead, "고오스"), b ("피죤"), c ("꼬렛") accumulating 2026-12-01; a push on 2026-12-02 judges that day.
    private func open(dice: PokerusDice, notificationsOn: Bool?) throws -> (store: CompanionStore, sent: Sent) {
        let party = [try slotJSON("a", name: "고오스"), try slotJSON("b", name: "피죤"), try slotJSON("c", name: "꼬렛")].joined(separator: ",")
        let json = #"{"saveVersion":2,"language":"ko","installBaselineSet":true,"lastDate":"2026-12-01","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party)],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"a","dex":[],"friendshipDate":"2026-12-01","candyFeatureSeeded":true}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-notif-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "pokerus-notif-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let notificationsOn { defaults.set(notificationsOn, forKey: "companionNotifications") }
        let store = CompanionStore(provider: NoLineProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults, pokerusRandom: dice)
        let sent = Sent()
        store.companionNotificationSink = { sent.all.append(($0, $1)) }
        return (store, sent)
    }

    private func arm(_ s: CompanionStore, _ statuses: [String: PokerusStatus], tokensUsed: Bool) {
        s.mutateState { state in
            for (id, status) in statuses {
                guard var mon = state.individual(id: id) else { return XCTFail("no \(id)") }
                mon.pokerus = status
                state.setIndividual(id: id, mon)
            }
            state.pokerusDate = "2026-12-01"
            state.pokerusTokensUsed = tokensUsed
        }
        s.save()
    }

    private func nextDay(_ s: CompanionStore) {
        s.update(todayTokensByProvider: ["t": 1_000_000], todayDate: "2026-12-02", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    func test_Given_AnOnsetOnTheJudgedDayOfTheKoreanSave_When_TheNextDayArrives_Then_TheStoreSendsOneNotificationWithTheLeadsName() throws {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let (s, sent) = try open(dice: dice, notificationsOn: nil)
        arm(s, [:], tokensUsed: true)
        nextDay(s)
        XCTAssertEqual(sent.all.count, 1, "\(sent.all)")
        XCTAssertEqual(sent.all.first?.title, "포케러스!")
        XCTAssertTrue(sent.all.first?.body.contains("고오스") == true, "\(sent.all)")
    }

    func test_Given_ASpreadToTheTwoNeighboursOfB_When_TheNextDayArrives_Then_TheStoreSendsOneNotificationNamingBothTargetsAndNotB() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true
        let (s, sent) = try open(dice: dice, notificationsOn: true)
        arm(s, ["b": inf(4, 3)], tokensUsed: true)
        nextDay(s)
        XCTAssertEqual(sent.all.count, 1, "\(sent.all)")
        let body = try XCTUnwrap(sent.all.first?.body)
        XCTAssertTrue(body.contains("고오스") && body.contains("꼬렛"), body)
        XCTAssertFalse(body.contains("피죤"), "the source is not named: \(body)")
    }

    func test_Given_OnlyACureOnTheJudgedDay_When_TheNextDayArrives_Then_TheStoreSendsNothing() throws {
        let dice = PokerusDice(); dice.alwaysSpread = true; dice.onset = true
        let (s, sent) = try open(dice: dice, notificationsOn: nil)
        arm(s, ["b": inf(4, 1)], tokensUsed: false)   // a no-token day: no spread, no onset, the last day is counted down
        nextDay(s)
        XCTAssertEqual(s.state.individual(id: "b")?.pokerus, .cured, "Given: the cure really happened")
        XCTAssertTrue(sent.all.isEmpty, "\(sent.all)")
    }

    func test_Given_CompanionNotificationsSwitchedOff_When_AnOnsetIsJudged_Then_NothingIsSent() throws {
        let dice = PokerusDice(); dice.onset = true; dice.strain = 2
        let (s, sent) = try open(dice: dice, notificationsOn: false)
        arm(s, [:], tokensUsed: true)
        nextDay(s)
        XCTAssertNotNil(s.state.individual(id: "a")?.pokerus, "Given: the onset really happened")
        XCTAssertTrue(sent.all.isEmpty, "\(sent.all)")
    }
}
