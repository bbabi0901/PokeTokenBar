import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #159 Part A (D67): app conditions for the evolutions that could not happen, three use items,
// 10 segments for Wyrdeer / Annihilape, 500M evolution items and 1B extra boxes.
//
// Interface these tests assume (new):
//   HiddenEvolution.leadTokens: Int?            // tokens used while the individual was the representative
//   MonState.leadTokens: Int                    // save key "leadTokens", absent / malformed -> 0, clamped by SaveTransfer.sanitized;
//                                               // counted on every update with delta > 0, BEFORE that update's level-up check
//   CompanionStore.leadTokens(of:) -> Int       // party or box individual; 0 when unknown
//   evolutionProgress(of:toward:)               // also answers for leadTokens rows (current capped at the goal)
//   EvolutionItem.strawberrySweet / .scrollOfDarkness / .scrollOfWaters, ItemEvolution.evolvedForm, EvolutionRow.form for the scrolls

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private func chain(_ ids: [Int]) -> EvoNode { node(ids[0], ids.count > 1 ? [chain(Array(ids.dropFirst()))] : []) }
private let lines: [Int: EvoLine] = Dictionary(uniqueKeysWithValues: [
    [1, 2, 3], [7, 8, 9], [56, 57, 979], [234, 899], [686, 687], [704, 705, 706], [808, 809], [868, 869], [891, 892],
    [921, 922, 923], [946, 947], [953, 954], [963, 964], [999, 1000],
].map { ($0[0], line($0[0], chain($0))) })

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private final class ClockBox: @unchecked Sendable { var date: Date; init(_ date: Date) { self.date = date } }

private func at(_ hour: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour))!
}
/// A segment key for "the segment running at `date`" and one for a segment a day earlier.
private func key(_ date: Date) -> String { "t:\(Int(date.timeIntervalSince1970))" }
private func oldKey() -> String { key(at(10).addingTimeInterval(-86_400)) }

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
private func oneLevel(_ level: Int, _ species: Int) -> Int { start(level + 1, species) - start(level, species) }

/// Individual at the start of `level`. `extra`: raw extra mon keys with a leading comma.
private func monBody(_ id: String, _ path: [Int], _ level: Int, _ extra: String = "") -> String {
    #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count),"isShiny":false,"nature":"hardy"\#(extra),"profile":{"instanceID":"\#(id)","seed":42,"gender":"male","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(start(level, path.last!)),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func mon(_ id: String, _ path: [Int], _ level: Int, _ extra: String = "") -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path, level, extra))}"#
}
private func segments(_ n: Int, _ k: String) -> String { #","usageSegments":\#(n),"usageSegmentKey":"\#(k)""# }
private let everstone = #","heldItem":"everstone""#

private func save(_ party: [String], rep: String = "r", box: [String] = [], inventory: [String: Int] = [:], used: Int = 0,
                  expShare: Bool = false) -> String {
    var inv = inventory
    if expShare { inv["expShare"] = 1 }
    let invJSON = inv.sorted { $0.key < $1.key }.map { #""\#($0.key)":\#($0.value)"# }.joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(box.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[],"inventory":{\#(invJSON)},"friendshipDate":"d1","candyFeatureSeeded":true\#(expShare ? #","expShareEnabled":true"# : "")}"#
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private let gholdengoGoal = 999_000_000

@MainActor
final class MissingEvolutionScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("missing-evo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func launch(_ file: URL, hour: Int = 10, language: AppLanguage? = nil) throws -> CompanionStore {
        let suite = "missing-evo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let clock = ClockBox(at(hour))
        let store = CompanionStore(provider: Provider(), clock: { clock.date }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        if let language { store.setLanguage(language) }
        return store
    }

    private func open(_ json: String, hour: Int = 10, language: AppLanguage? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try launch(file, hour: hour, language: language), file)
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

    private func first(_ s: CompanionStore) -> MonState? { s.state.party[0].mon }

    /// The representative "r" (`path` at `level`) takes exactly one level-up.
    private func levelUp(_ path: [Int], _ level: Int, extra: String = "", others: [String] = [], box: [String] = [],
                         hour: Int = 10) async throws -> CompanionStore {
        let s = try open(save([mon("r", path, level, extra)] + others, box: box), hour: hour).store
        await settle(s)
        push(s, oneLevel(level, path.last!))
        let leveled = await waitUntil { s.state.party[0].mon?.profile?.level == level + 1 }
        XCTAssertTrue(leveled, "the level-up itself happened: \(path)")
        await quiet()
        return s
    }

    // MARK: AC1 / AC6 — Malamar

    func test_Given_RepInkayLv29_When_ItReaches30At20And12_Then_MalamarOnlyAtNight() async throws {
        let night = try await levelUp([686], 29, hour: 20)
        XCTAssertEqual(first(night)?.currentID, 687)
        let day = try await levelUp([686], 29, hour: 12)
        XCTAssertEqual(first(day)?.currentID, 686)
    }

    func test_Given_RepInkayLv28OrHoldingAnEverstone_When_ItLevelsUpAtNight_Then_StillInkay() async throws {
        let short = try await levelUp([686], 28, hour: 20)
        XCTAssertEqual(first(short)?.currentID, 686, "Lv.29 is one short")
        let stone = try await levelUp([686], 29, extra: everstone, hour: 20)
        XCTAssertEqual(first(stone)?.currentID, 686)
    }

    func test_Given_ANonRepInkayLv29AndTheExpShare_When_ItReaches30AtNight_Then_StillInkay() async throws {
        let s = try open(save([mon("r", [1], 8), mon("in", [686], 29)], expShare: true), hour: 20).store
        await settle(s)
        push(s, 2 * oneLevel(29, 686))
        let leveled = await waitUntil { s.state.party[1].mon?.profile?.level == 30 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(s.state.party[1].mon?.currentID, 686, "needs the representative")
    }

    // MARK: AC1 / AC6 — Goodra

    func test_Given_SliggooLv49AndASquirtleInTheParty_When_ItReaches50_Then_Goodra() async throws {
        let s = try await levelUp([704, 705], 49, others: [mon("sq", [7], 5)])
        XCTAssertEqual(first(s)?.currentID, 706)
    }

    func test_Given_AHisuianSliggooLv49AndASquirtleInTheParty_When_ItReaches50_Then_HisuianGoodra() async throws {
        let s = try await levelUp([704, 705], 49, extra: #","form":"hisui""#, others: [mon("sq", [7], 5)])
        XCTAssertEqual(first(s)?.currentID, 706)
        XCTAssertEqual(PokemonForm.resolved(speciesID: 706, form: first(s)?.form)?.rawValue, "hisui")
    }

    func test_Given_NoOtherWaterTypeInTheParty_When_SliggooReaches50_Then_StillSliggoo() async throws {
        let boxed = try await levelUp([704, 705], 49, box: [monBody("sq", [7], 5)])
        XCTAssertEqual(first(boxed)?.currentID, 705, "the Squirtle sits in a box")
        let alone = try await levelUp([704, 705], 49)
        XCTAssertEqual(first(alone)?.currentID, 705, "Sliggoo itself does not count")
        let other = try await levelUp([704, 705], 49, others: [mon("bulb", [1], 5), mon("sl", [704, 705], 5)])
        XCTAssertEqual(first(other)?.currentID, 705, "a Grass type and a second Sliggoo are not Water")
        let short = try await levelUp([704, 705], 48, others: [mon("sq", [7], 5)])
        XCTAssertEqual(first(short)?.currentID, 705, "Lv.49 is one short")
    }

    // MARK: AC1 / AC6 — Palafin

    func test_Given_RepFinizenLv37AndAnotherFinizenInTheParty_When_ItReaches38_Then_Palafin() async throws {
        let s = try await levelUp([963], 37, others: [mon("f2", [963], 5)])
        XCTAssertEqual(first(s)?.currentID, 964)
    }

    func test_Given_OneFinizenAloneOrTheOtherInABoxOrLevelShort_When_ItLevelsUp_Then_StillFinizen() async throws {
        let alone = try await levelUp([963], 37, others: [mon("sq", [7], 5)])
        XCTAssertEqual(first(alone)?.currentID, 963)
        let boxed = try await levelUp([963], 37, box: [monBody("f2", [963], 5)])
        XCTAssertEqual(first(boxed)?.currentID, 963)
        let short = try await levelUp([963], 36, others: [mon("f2", [963], 5)])
        XCTAssertEqual(first(short)?.currentID, 963)
    }

    // MARK: AC1 / AC6 — segment counters (Pawmot, Brambleghast, Rabsca, Melmetal)

    /// `have` segments, the last one being the segment running now: the level-up's tokens open no new one.
    private func levelUpWithSegments(_ path: [Int], _ have: Int, extra: String = "") async throws -> Int? {
        let s = try await levelUp(path, 20, extra: segments(have, key(at(10))) + extra)
        XCTAssertEqual(s.usageSegments(of: "r"), have, "the Given holds: \(path)")
        return first(s)?.currentID
    }

    func test_Given_RepPawmoWith2And3CountedSegments_When_ItLevelsUp_Then_PawmotOnlyWith3() async throws {
        let two = try await levelUpWithSegments([921, 922], 2)
        XCTAssertEqual(two, 922)
        let three = try await levelUpWithSegments([921, 922], 3)
        XCTAssertEqual(three, 923)
    }

    func test_Given_RepBramblinWith2And3CountedSegments_When_ItLevelsUp_Then_BrambleghastOnlyWith3() async throws {
        let two = try await levelUpWithSegments([946], 2)
        XCTAssertEqual(two, 946)
        let three = try await levelUpWithSegments([946], 3)
        XCTAssertEqual(three, 947)
    }

    func test_Given_RepRellorWith2And3CountedSegments_When_ItLevelsUp_Then_RabscaOnlyWith3() async throws {
        let two = try await levelUpWithSegments([953], 2)
        XCTAssertEqual(two, 953)
        let three = try await levelUpWithSegments([953], 3)
        XCTAssertEqual(three, 954)
    }

    func test_Given_RepMeltanWith9And10CountedSegments_When_ItLevelsUp_Then_MelmetalOnlyWith10() async throws {
        let nine = try await levelUpWithSegments([808], 9)
        XCTAssertEqual(nine, 808)
        let ten = try await levelUpWithSegments([808], 10)
        XCTAssertEqual(ten, 809)
    }

    func test_Given_PawmoWith3SegmentsHoldingAnEverstone_When_ItLevelsUp_Then_StillPawmo() async throws {
        let id = try await levelUpWithSegments([921, 922], 3, extra: everstone)
        XCTAssertEqual(id, 922)
    }

    func test_Given_RepPawmoWith2OldSegments_When_TokensOpenTheThirdAndItLevelsUp_Then_Pawmot() async throws {
        let s = try await levelUp([921, 922], 20, extra: segments(2, oldKey()))
        XCTAssertEqual(s.usageSegments(of: "r"), 3)
        XCTAssertEqual(first(s)?.currentID, 923)
    }

    // MARK: AC4 — 10 segments for Wyrdeer and Annihilape

    func test_Given_RepStantlerWith9And10Segments_When_ItLevelsUp_Then_WyrdeerOnlyWith10() async throws {
        let nine = try await levelUpWithSegments([234], 9)
        XCTAssertEqual(nine, 234)
        let ten = try await levelUpWithSegments([234], 10)
        XCTAssertEqual(ten, 899)
    }

    func test_Given_RepPrimeapeWith9And10HeavySegments_When_ItLevelsUp_Then_AnnihilapeOnlyWith10() async throws {
        for (have, expected) in [(9, 57), (10, 979)] {
            let heavy = #","heavySegments":\#(have),"heavySegmentKey":"\#(key(at(10)))""#
            let s = try await levelUp([56, 57], 50, extra: heavy)
            XCTAssertEqual(s.heavySegments(of: "r"), have)
            XCTAssertEqual(first(s)?.currentID, expected, "\(have) heavy segments")
        }
    }

    // MARK: AC1 / AC2 — Gholdengo

    /// Counted total after the level-up's own tokens is exactly `total`.
    private func gimmighoul(total: Int, extra: String = "") async throws -> CompanionStore {
        try await levelUp([999], 20, extra: #","leadTokens":\#(total - oneLevel(20, 999))"# + extra)
    }

    func test_Given_998_999_999CountedTokens_When_GimmighoulLevelsUp_Then_Nothing() async throws {
        let s = try await gimmighoul(total: gholdengoGoal - 1)
        XCTAssertEqual(s.leadTokens(of: "r"), gholdengoGoal - 1)
        XCTAssertEqual(first(s)?.currentID, 999)
    }

    func test_Given_999_000_000CountedTokens_When_GimmighoulLevelsUp_Then_Gholdengo() async throws {
        let s = try await gimmighoul(total: gholdengoGoal)
        XCTAssertEqual(first(s)?.currentID, 1000)
    }

    func test_Given_999MCountedAndAnEverstone_When_GimmighoulLevelsUp_Then_StillGimmighoul() async throws {
        let s = try await gimmighoul(total: gholdengoGoal, extra: everstone)
        XCTAssertEqual(first(s)?.currentID, 999)
    }

    func test_Given_TwoGimmighoulAndOneInABox_When_TheRepresentativeChanges_Then_OnlyTheRepresentativeOfTheMomentCounts() async throws {
        let f = try open(save([mon("r", [999], 5), mon("b", [999], 5)], box: [monBody("x", [999], 5)]))
        let s = f.store
        XCTAssertEqual([s.leadTokens(of: "r"), s.leadTokens(of: "b"), s.leadTokens(of: "x")], [0, 0, 0], "an older save starts at 0")
        await settle(s)
        push(s, 100)
        XCTAssertEqual([s.leadTokens(of: "r"), s.leadTokens(of: "b"), s.leadTokens(of: "x")], [100, 0, 0])
        XCTAssertTrue(s.setRepresentative(slotID: "b"))
        push(s, 350)
        XCTAssertEqual([s.leadTokens(of: "r"), s.leadTokens(of: "b"), s.leadTokens(of: "x")], [100, 250, 0])
        XCTAssertEqual(s.leadTokens(of: "nobody"), 0)
    }

    func test_Given_CountedTokens_When_TheAppIsRelaunched_Then_TheCountIsKeptAndGoesOn() async throws {
        let f = try open(save([mon("r", [999], 5)]))
        await settle(f.store)
        push(f.store, 100)
        let again = try launch(f.file)
        XCTAssertEqual(again.leadTokens(of: "r"), 100)
        push(again, 130)
        XCTAssertEqual(again.leadTokens(of: "r"), 130)
    }

    func test_Given_ImportedCountersOfIntMaxNegativeAndAString_When_SanitizedAndTokensArrive_Then_InRangeAndNoCrash() async throws {
        let json = save([mon("r", [999], 5, #","leadTokens":\#(Int.max)"#), mon("n", [999], 5, #","leadTokens":-5"#),
                         mon("s", [999], 5, #","leadTokens":"banana""#)])
        let clean = SaveTransfer.sanitized(try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8)))
        XCTAssertEqual(clean.party.map { $0.mon?.leadTokens }, [SaveTransfer.maxTokenValue, 0, 0])
        let s = try open(json).store
        await settle(s)
        push(s, 10)
        XCTAssertGreaterThanOrEqual(s.leadTokens(of: "r"), SaveTransfer.maxTokenValue, "a counter at the ceiling does not trap")
    }

    func test_Given_GholdengoRegisteredAnd345_6MCounted_When_TheSectionIsRendered_Then_TheRowShowsShortTokenProgress() async throws {
        let s = try open(save([mon("r", [999], 5, #","leadTokens":345600000"#)], box: [monBody("g", [999, 1000], 40)]), language: .en).store
        let section = try XCTUnwrap(s.evolutionSection(for: "r"))
        XCTAssertEqual(section.rows.map(\.condition), [.revealed(HiddenEvolution(to: 1000, leadTokens: gholdengoGoal))])
        XCTAssertEqual(s.evolutionProgress(of: "r", toward: 1000), EvolutionProgress(current: 345_600_000, goal: gholdengoGoal))
        let dir = try tempDir()
        let text = try await ocr(EvolutionSectionView(store: s, section: section, instanceID: "r", baseID: 999,
                                                      spriteStore: SpriteStore(directory: dir)))
        XCTAssertTrue(text.contains("345.6M/999M"), text)
        XCTAssertFalse(text.contains("345600000"), text)
        XCTAssertFalse(text.contains("999000000"), text)
    }

    private func ocr<V: View>(_ view: V) async throws -> String {
        let width = PopoverMetrics.scrollContentWidth
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: 200, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 200)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close() }
        try await Task.sleep(for: .milliseconds(800))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        return try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
            .compactMap { $0.topCandidates(1).first?.string }.joined(separator: "|").replacingOccurrences(of: " ", with: "")
    }

    // MARK: AC1 — the table and the hidden rows

    func test_Given_TheHiddenTable_When_LookingUpTheTenNewEvolutions_Then_TheD67Conditions() {
        let expected: [(Int, HiddenEvolution)] = [
            (686, HiddenEvolution(to: 687, minLevel: 30, timeOfDay: .night)),
            (705, HiddenEvolution(to: 706, minLevel: 50, partyType: .water)),
            (963, HiddenEvolution(to: 964, minLevel: 38, partySpecies: 963)),
            (922, HiddenEvolution(to: 923, usageSegments: 3)),
            (946, HiddenEvolution(to: 947, usageSegments: 3)),
            (953, HiddenEvolution(to: 954, usageSegments: 3)),
            (808, HiddenEvolution(to: 809, usageSegments: 10)),
            (999, HiddenEvolution(to: 1000, leadTokens: gholdengoGoal)),
        ]
        for (from, edge) in expected { XCTAssertEqual(HiddenEvolutions.edges(from: from), [edge], "\(from)") }
        XCTAssertEqual(HiddenEvolution(to: 1000, leadTokens: gholdengoGoal).category, .special)
        for language in AppLanguage.allCases {
            XCTAssertFalse(HiddenEvolution(to: 1000, leadTokens: gholdengoGoal).conditionText(language).isEmpty, "\(language)")
        }
    }

    func test_Given_UnregisteredGholdengo_When_ReadingTheSection_Then_HiddenWithoutProgress() throws {
        let hidden = try open(save([mon("r", [999], 5)])).store
        XCTAssertEqual(hidden.evolutionSection(for: "r")?.rows.map(\.condition), [.hidden(.special)])
        XCTAssertNil(hidden.evolutionProgress(of: "r", toward: 1000), "no progress while hidden")
    }

    // MARK: AC3 — the three items

    private let newItems: [EvolutionItem] = [.strawberrySweet, .scrollOfDarkness, .scrollOfWaters]

    func test_Given_TheShop_When_BuyingTheThreeItems_Then_TheyAreUseItemsInTheShopBagAndSearch() throws {
        let s = try open(save([mon("r", [1], 5)], used: 1_500_000_000), language: .ko).store
        XCTAssertEqual(newItems.map(\.rawValue), ["strawberry-sweet", "scroll-of-darkness", "scroll-of-waters"])
        for item in newItems {
            XCTAssertEqual(item.role, .use)
            XCTAssertEqual(item.spriteName, item.rawValue)
            XCTAssertTrue(EvolutionItemGroup.useItems.items.contains(item), "\(item)")
            XCTAssertTrue(s.shopEntries.contains(.evolutionItem(item)), "\(item)")
            XCTAssertTrue(s.buy(item), "\(item)")
            XCTAssertEqual(s.itemCount(item), 1)
        }
        XCTAssertEqual(s.availableTokens, 0)
        let bag = s.bagEvolutionSections()
        XCTAssertEqual(bag.map(\.group), [.useItems])
        XCTAssertEqual(Set(bag.flatMap(\.items)), Set(newItems))
        XCTAssertEqual(Set(s.shopSearchResults("족자")), [.evolutionItem(.scrollOfDarkness), .evolutionItem(.scrollOfWaters)])
        XCTAssertEqual(s.shopSearchResults("딸기"), [.evolutionItem(.strawberrySweet)])
        XCTAssertEqual(s.bagSearchResults("물의 족자"), [.evolutionItem(.scrollOfWaters)])
    }

    func test_Given_The8Languages_When_ReadingNamesAndDescriptions_Then_EveryItemHasItsOwnAndPtRuUseEnglishNames() {
        XCTAssertEqual(newItems.map { $0.displayName(.en) }, ["Strawberry Sweet", "Scroll of Darkness", "Scroll of Waters"])
        XCTAssertEqual(newItems.map { $0.displayName(.ko) }, ["딸기사탕공예", "악의 족자", "물의 족자"])
        for language in AppLanguage.allCases {
            XCTAssertEqual(Set(newItems.map { $0.displayName(language) }).count, 3, "\(language)")
            XCTAssertEqual(Set(newItems.map { L(language).evolutionItemDescription($0) }).count, 3, "\(language)")
            for item in newItems {
                XCTAssertFalse(item.displayName(language).isEmpty, "\(item) \(language)")
                XCTAssertFalse(L(language).evolutionItemDescription(item).isEmpty, "\(item) \(language)")
            }
        }
        for item in newItems {
            XCTAssertEqual(Set(AppLanguage.allCases.map { L($0).evolutionItemDescription(item) }).count, 8, "\(item): translated, not copied")
            for language in [AppLanguage.pt, .ru] { XCTAssertEqual(item.displayName(language), item.displayName(.en)) }
            for language in [AppLanguage.ko, .ja] { XCTAssertNotEqual(item.displayName(language), item.displayName(.en)) }
        }
    }

    func test_Given_AMilceryAndAStrawberrySweet_When_Using_Then_AlcremieAndTheSweetIsGone() async throws {
        let s = try open(save([mon("r", [868], 5)], inventory: ["strawberry-sweet": 1])).store
        await settle(s)
        let ok = await s.useItem(.strawberrySweet, on: "r")
        XCTAssertTrue(ok)
        XCTAssertEqual(first(s)?.currentID, 869)
        XCTAssertEqual(s.itemCount(.strawberrySweet), 0)
    }

    /// Kubfu hatched with `carried` uses `scroll`, then is fed Max Soup.
    private func kubfu(carried: String, scroll: EvolutionItem) async throws -> CompanionStore {
        let s = try open(save([mon("r", [891], 5, #","form":"\#(carried)""#)], inventory: [scroll.rawValue: 1, "max-soup": 1])).store
        await settle(s)
        let ok = await s.useItem(scroll, on: "r")
        XCTAssertTrue(ok)
        XCTAssertEqual(first(s)?.currentID, 892)
        XCTAssertEqual(s.itemCount(scroll), 0)
        XCTAssertTrue(s.feedMaxSoup(to: "r"))
        return s
    }

    func test_Given_AKubfuHatchedRapidStrike_When_AScrollOfDarknessIsUsed_Then_SingleStrikeUrshifuAndItsGigantamax() async throws {
        let s = try await kubfu(carried: "rapid-strike", scroll: .scrollOfDarkness)
        XCTAssertEqual(PokemonForm.resolved(speciesID: 892, form: first(s)?.form)?.rawValue, "single-strike")
        XCTAssertEqual(first(s)?.gmax, "single-strike-gmax")
    }

    func test_Given_AKubfuHatchedSingleStrike_When_AScrollOfWatersIsUsed_Then_RapidStrikeUrshifuAndItsGigantamax() async throws {
        let s = try await kubfu(carried: "single-strike", scroll: .scrollOfWaters)
        XCTAssertEqual(PokemonForm.resolved(speciesID: 892, form: first(s)?.form)?.rawValue, "rapid-strike")
        XCTAssertEqual(first(s)?.gmax, "rapid-strike-gmax")
    }

    func test_Given_ARapidStrikeKubfu_When_ReadingItsSection_Then_BothScrollsAreListedWithTheirOwnLook() throws {
        let s = try open(save([mon("r", [891], 5, #","form":"rapid-strike""#)], inventory: ["scroll-of-darkness": 1])).store
        let rows = try XCTUnwrap(s.evolutionSection(for: "r")?.rows)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.condition == .item(.scrollOfDarkness, inBag: true) },
                       EvolutionRow(speciesID: 892, condition: .item(.scrollOfDarkness, inBag: true), form: PokemonForm("single-strike")))
        XCTAssertEqual(rows.first { $0.condition == .item(.scrollOfWaters, inBag: false) },
                       EvolutionRow(speciesID: 892, condition: .item(.scrollOfWaters, inBag: false), form: PokemonForm("rapid-strike")))
    }

    // MARK: AC6 — a scroll or sweet on the wrong species

    func test_Given_OtherSpecies_When_AScrollOrSweetIsUsed_Then_RefusedAndNotConsumed() async throws {
        for (species, item) in [(1, EvolutionItem.scrollOfDarkness), (868, .scrollOfWaters), (891, .strawberrySweet)] {
            let s = try open(save([mon("r", [species], 5)], inventory: [item.rawValue: 1])).store
            await settle(s)
            XCTAssertFalse(s.canUseItem(item, on: "r"), "\(item) on \(species)")
            let ok = await s.useItem(item, on: "r")
            XCTAssertFalse(ok, "\(item) on \(species)")
            XCTAssertEqual(s.itemCount(item), 1)
            XCTAssertEqual(first(s)?.currentID, species)
        }
    }

    // MARK: AC5 — prices

    func test_Given_ANewSave_When_ReadingEvolutionItemPrices_Then_500MEachAndOtherPricesStay() throws {
        let s = try open(save([mon("r", [1], 5)])).store
        for item: EvolutionItem in [.fireStone, .everstone, .metalCoat, .peatBlock, .scrollOfDarkness, .scrollOfWaters] {
            XCTAssertEqual(s.price(of: item), 500_000_000, "\(item)")
        }
        for item in EvolutionItem.allCases { XCTAssertEqual(item.basePrice, 500_000_000, "\(item)") }
        XCTAssertEqual(s.maxSoupPrice, 1_250_000_000)
        XCTAssertEqual(s.price(of: ShopEntry.egg(nil)), 500_000_000)
    }

    func test_Given_0_1_4_5And8ExtraBoxesBought_When_ReadingTheNextBoxPrice_Then_1BEach() throws {
        for bought in [0, 1, 4, 5, 8] {
            let box = #"{"mons":[],"eggs":[]},"#
            let json = save([mon("r", [1], 5)], used: 1_000_000_000)
                .replacingOccurrences(of: #""boxes":["#, with: #""boxes":["# + String(repeating: box, count: bought))
            let s = try open(json).store
            XCTAssertEqual(s.state.boxes.count, bought + 1, "the Given")
            XCTAssertEqual(s.extraBoxPrice, 1_000_000_000, "box #\(bought + 1)")
            XCTAssertEqual(ExtraBox.price(forPurchased: bought), 1_000_000_000)
            XCTAssertTrue(s.buyExtraBox())
            XCTAssertEqual(s.availableTokens, 0)
        }
    }
}
