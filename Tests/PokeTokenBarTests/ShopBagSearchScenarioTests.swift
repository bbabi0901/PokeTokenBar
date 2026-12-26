import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #122 (item search in the shop and bag; D59).
//
// Interface these tests assume (see report):
//   Core/ShopBagSearch.swift
//     enum ShopSearch {
//       static func normalized(_ query: String) -> String?                   // trimmed; nil when empty or whitespace-only
//       static func matches(name: String, query: String) -> Bool             // case-insensitive contains after trimming `query`
//     }
//     struct ShopSearchState: Equatable {                                    // what the view keeps: the browsed tab and the query text
//       var tab: ShopTab
//       var query: String
//       init(tab: ShopTab = .basic, query: String = "")
//       var isSearching: Bool { get }                                        // ShopSearch.normalized(query) != nil; false = the tab row shows
//     }
//     extension CompanionStore {
//       func shopSearchResults(_ query: String) -> [ShopEntry]               // all shop entries whose name in `language` matches; shopEntries(for: .basic) then (for: .evolutionItems), original order within
//       func bagSearchResults(_ query: String) -> [ShopEntry]                // owned/held things only (.item, .evolutionItem, .megaStone, .maxSoup), basic then evolution
//     }                                                                      // a blank query's result is not pinned (the view does not call it then)
//   Core/Localization.swift  L.shopSearchPlaceholder ("도구 검색"), L.shopSearchNoResult ("결과 없음"): non-empty, distinct, in 8 languages
//   UI/ShopView.swift  ShopView(store:nav:initialTab:initialExpanded:initialQuery: String = "")
//   UI/BagView.swift   BagView(store:nav:initialTab:initialExpanded:initialChoosing:initialQuery: String = "")
//   A non-blank query replaces the tab row with one result list (same rows as on the tabs); no match shows `shopSearchNoResult`.

private let billion = 1_000_000_000

private struct NoNetwork: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Shared by the stone-section scenario file: window mount + OCR with polling anchors.
@MainActor
enum SearchRender {
    static func mount<V: View>(_ view: V, height: CGFloat = 520) -> (NSHostingView<AnyView>, NSWindow) {
        let width = PopoverMetrics.contentWidth
        let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        return (host, window)
    }

    static func text(_ host: NSHostingView<AnyView>, anchors: [String],
                     file: StaticString = #filePath, line: UInt = #line) async throws -> String {
        var text = ""
        for _ in 0..<16 {
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            let b = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = b.size
            host.cacheDisplay(in: b, to: bitmap)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US"]
            let results = try TestOCR.perform(request, on: try XCTUnwrap(bitmap.cgImage))
            text = results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            if anchors.allSatisfy({ text.localizedCaseInsensitiveContains($0) }) { return text }
        }
        let missing = anchors.filter { !text.localizedCaseInsensitiveContains($0) }
        XCTFail("anchors never read: \(missing)\n\(text)", file: file, line: line)
        return text
    }

    /// A save built from today's CompanionState in a temp dir; never the real save.
    static func store(_ test: XCTestCase, language: AppLanguage = .ko, used: Int = 0,
                      inventory: [String: Int] = [:], held: [(String, Int, EvolutionItem)] = []) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shop-bag-search-\(UUID()).json")
        test.addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        func mon(_ id: String, base: Int, held: EvolutionItem? = nil) -> MonState {
            var m = MonState(baseID: base, pathIDs: [base], plannedPathIDs: [base], stageIndex: 0, usedAtStage: 0,
                             rarity: .common, totalForms: 1)
            m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
            m.heldItem = held
            return m
        }
        var state = CompanionState()
        state.language = language
        state.usedSinceInstall = used
        state.boxes = [Box()]
        state.inventory = inventory
        state.party = [PartySlot(id: "rep", mon: mon("rep", base: 133))]   // an Eevee, to prove Pokemon names are not searched
        state.representativeID = "rep"
        for (id, base, item) in held { state.party.append(PartySlot(id: id, mon: mon(id, base: base, held: item))) }
        try JSONEncoder().encode(state).write(to: file)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "shop-bag-search-\(UUID())"))
        return CompanionStore(provider: NoNetwork(), fileURL: file, rng: SeededRNG(seed: 3),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }
}

@MainActor
final class ShopBagSearchScenarioTests: XCTestCase {
    private func store(_ language: AppLanguage = .ko, inventory: [String: Int] = [:],
                       held: [(String, Int, EvolutionItem)] = []) throws -> CompanionStore {
        try SearchRender.store(self, language: language, used: 30 * billion, inventory: inventory, held: held)
    }

    private func evolution(_ entries: [ShopEntry]) -> [EvolutionItem] {
        entries.compactMap { if case .evolutionItem(let i) = $0 { i } else { nil } }
    }

    private let koreanStones: [EvolutionItem] = [.fireStone, .waterStone, .thunderStone, .leafStone, .moonStone,
                                                 .sunStone, .shinyStone, .duskStone, .dawnStone, .iceStone]

    // MARK: AC3 shop

    func test_Given_TheKoreanShop_When_SearchingStone_Then_OnlyTheTwelveItemsWithDolInTheNameAppearInShopOrder() throws {
        let s = try store()
        let results = s.shopSearchResults("돌")
        let expected = koreanStones + [.ovalStone, .everstone]
        XCTAssertEqual(Set(evolution(results)), Set(expected))
        XCTAssertEqual(results.count, 12, "no egg, charm, box, soup or mega stone has 돌 in its Korean name")
        XCTAssertEqual(evolution(results), s.shopEntries(for: .evolutionItems).compactMap { entry -> EvolutionItem? in
            if case .evolutionItem(let i) = entry, expected.contains(i) { return i } else { return nil }
        }, "tab order and original order within the tab")
    }

    func test_Given_TheKoreanShop_When_SearchingStudyDeviceInsteadOfStone_Then_OnlyTheExpShareAppearsAndItDiffersFromTheStoneResult() throws {
        let s = try store()
        XCTAssertEqual(s.shopSearchResults("학습"), [.item(.expShare)])
        XCTAssertNotEqual(s.shopSearchResults("학습"), s.shopSearchResults("돌"))
    }

    func test_Given_TheKoreanShop_When_SearchingScaleAndTooth_Then_EachQueryGivesItsOwnItems() throws {
        let s = try store()
        XCTAssertEqual(Set(evolution(s.shopSearchResults("비늘"))), [.dragonScale, .prismScale, .deepSeaScale])
        XCTAssertEqual(Set(evolution(s.shopSearchResults("이빨"))), [.razorFang, .deepSeaTooth])
        XCTAssertEqual(s.shopSearchResults("비늘").count, 3)
        XCTAssertEqual(s.shopSearchResults("이빨").count, 2)
    }

    func test_Given_TheEnglishShop_When_SearchingAQueryBothTabsMatch_Then_OneListHasBasicEntriesBeforeEvolutionEntries() throws {
        let s = try store(.en)
        let basic = Set(s.shopEntries(for: .basic)), evo = Set(s.shopEntries(for: .evolutionItems))
        let results = s.shopSearchResults("a")
        let firstEvo = try XCTUnwrap(results.firstIndex { evo.contains($0) })
        let lastBasic = try XCTUnwrap(results.lastIndex { basic.contains($0) })
        XCTAssertLessThan(lastBasic, firstEvo, "basic -> evolution")
        XCTAssertTrue(results.contains(.item(.expShare)), "Exp. Share is on the basic tab and has an a")
        XCTAssertTrue(results.contains(.evolutionItem(.tartApple)), "Tart Apple is on the evolution tab and has an a")
        XCTAssertFalse(results.contains(.evolutionItem(.fireStone)), "Fire Stone has no a")
    }

    // MARK: AC4 bag

    func test_Given_ABagWithOnlyAFireStone_When_SearchingStone_Then_OnlyTheFireStoneAppearsNotTheShopsOtherStones() throws {
        let s = try store(inventory: ["fire-stone": 1])
        XCTAssertEqual(s.bagSearchResults("돌"), [.evolutionItem(.fireStone)])
        XCTAssertEqual(s.bagSearchResults("물의돌"), [], "the water stone is sold but not owned")
        XCTAssertEqual(s.shopSearchResults("물의돌"), [.evolutionItem(.waterStone)])
    }

    func test_Given_ABagWithACharmAndAFireStone_When_SearchingCharmThenStone_Then_EachFindsOnlyItsOwnItem() throws {
        let s = try store(inventory: ["shinyCharm": 1, "fire-stone": 1])
        XCTAssertEqual(s.bagSearchResults("부적"), [.item(.shinyCharm)])
        XCTAssertEqual(s.bagSearchResults("돌"), [.evolutionItem(.fireStone)])
    }

    func test_Given_ARazorClawHeldAndNothingElse_When_SearchingItsName_Then_TheHeldItemIsFound() throws {
        let s = try store(held: [("fire", 4, .razorClaw)])
        XCTAssertEqual(s.bagSearchResults("손톱"), [.evolutionItem(.razorClaw)])
    }

    func test_Given_AMaxSoupInTheBag_When_SearchingTheSoupName_Then_ItIsFoundAndStonesAreNot() throws {
        let s = try store(inventory: [Gigantamax.soupItemName: 2])
        XCTAssertEqual(s.bagSearchResults("다이스프"), [.maxSoup])
        XCTAssertEqual(s.bagSearchResults("돌"), [])
    }

    // MARK: AC4 bag data (mutants: owned vs all general items / mega stones, soup gate)

    func test_Given_ABagWithOnlyAFireStone_When_SearchingAnUnownedGeneralItemsName_Then_NothingAppears() throws {
        let s = try store(inventory: ["fire-stone": 1])
        XCTAssertEqual(s.bagSearchResults("학습"), [], "Exp. Share is sold but not owned")
        XCTAssertEqual(s.bagSearchResults("부적"), [], "a different unowned item and query: the Shiny Charm")
        let owner = try store(inventory: ["expShare": 1])
        XCTAssertEqual(owner.bagSearchResults("학습"), [.item(.expShare)], "fixture: owning it finds it")
        XCTAssertEqual(owner.bagSearchResults("부적"), [])
    }

    func test_Given_ABagWithoutMaxSoup_When_SearchingTheSoupName_Then_NothingAppearsUntilOneIsOwned() throws {
        let none = try store(inventory: ["fire-stone": 1])
        XCTAssertEqual(none.bagSearchResults("다이스프"), [])
        XCTAssertEqual(try store(.en, inventory: ["fire-stone": 1]).bagSearchResults("Max Soup"), [])
        XCTAssertEqual(try store(inventory: [Gigantamax.soupItemName: 1]).bagSearchResults("다이스프"), [.maxSoup])
    }

    func test_Given_ABagHoldingOneMegaStone_When_SearchingTheFragmentTheStonesShare_Then_OnlyTheOwnedOneAppears() throws {
        let x = MegaStone("charizardite-x"), b = MegaStone("blastoisinite")
        XCTAssertEqual(try store(inventory: ["charizardite-x": 1]).bagSearchResults("나이트"), [.megaStone(x)])
        XCTAssertEqual(try store(inventory: ["blastoisinite": 1]).bagSearchResults("나이트"), [.megaStone(b)])
        XCTAssertEqual(try store(inventory: ["blastoisinite": 1]).bagSearchResults("리자몽"), [], "the unowned Charizardite is not listed")
    }

    func test_Given_ABagWithNoMegaStone_When_SearchingTheSharedFragment_Then_NothingAppears() throws {
        XCTAssertEqual(try store(inventory: ["fire-stone": 1]).bagSearchResults("나이트"), [])
        XCTAssertEqual(try store(.en, inventory: ["shinyCharm": 1]).bagSearchResults("ite"), [])
    }

    // MARK: Order = the tab order, inside a tab the order the tab draws (issue default)

    func test_Given_TheEnglishShopWithACharizardReached_When_SearchingA_Then_ResultsFollowTheTabsScreenOrder() throws {
        let s = try store(.en, held: [("zard", 6, .razorFang)])
        let results = s.shopSearchResults("a")
        func matches(_ e: ShopEntry) -> Bool { ShopSearch.matches(name: s.shopEntryName(e), query: "a") }
        let basic = s.shopEntries(for: .basic).filter(matches)
        let screen: [ShopEntry] = s.shopMegaStones.map { .megaStone($0) }
            + s.shopEvolutionSections().flatMap { section in
                section.items.map { ShopEntry.evolutionItem($0) } + (section.group == .other ? [ShopEntry.maxSoup] : [])
            }.filter(matches)
        XCTAssertFalse(s.shopMegaStones.isEmpty, "fixture: Charizard reached, so its stones are on sale")
        XCTAssertEqual(results, basic + screen)
        let cuff = try XCTUnwrap(results.firstIndex(of: .evolutionItem(.galaricaCuff)))
        let fang = try XCTUnwrap(results.firstIndex(of: .evolutionItem(.razorFang)))
        let mega = try XCTUnwrap(results.firstIndex { if case .megaStone = $0 { true } else { false } })
        let stone = try XCTUnwrap(results.firstIndex(of: .evolutionItem(.dawnStone)))
        let soup = try XCTUnwrap(results.firstIndex(of: .maxSoup))
        XCTAssertLessThan(mega, stone, "mega stones first")
        XCTAssertLessThan(stone, cuff, "stones section, then use items")
        XCTAssertLessThan(cuff, fang, "use items before held items, whatever the prices")
        XCTAssertLessThan(fang, soup, "Max Soup closes the list")
    }

    func test_Given_ABagWithACharmAStoneAUseItemAHeldItemAndSoup_When_SearchingA_Then_ResultsFollowTheBagsScreenOrder() throws {
        let s = try store(.en, inventory: ["shinyCharm": 1, "charizardite-x": 1, "galarica-cuff": 1, "dawn-stone": 1, Gigantamax.soupItemName: 1],
                          held: [("zard", 6, .razorFang)])
        XCTAssertEqual(s.bagSearchResults("a"), [
            .item(.shinyCharm),
            .megaStone(MegaStone("charizardite-x")),
            .evolutionItem(.dawnStone),
            .evolutionItem(.galaricaCuff),
            .evolutionItem(.razorFang),
            .maxSoup,
        ])
    }

    // MARK: AC5 clearing

    func test_Given_TheEvolutionTabIsOpen_When_ATermIsTypedAndThenCleared_Then_TheTabRowComesBackOnTheSameTab() {
        var state = ShopSearchState(tab: .evolutionItems)
        XCTAssertFalse(state.isSearching)
        state.query = "돌"
        XCTAssertTrue(state.isSearching)
        XCTAssertEqual(state.tab, .evolutionItems, "searching does not move the tab")
        state.query = ""
        XCTAssertFalse(state.isSearching)
        XCTAssertEqual(state.tab, .evolutionItems)
        var basic = ShopSearchState()
        basic.query = "x"; basic.query = ""
        XCTAssertEqual(basic.tab, .basic, "a different Given: the basic tab comes back as basic")
    }

    // MARK: AC6 failure paths

    func test_Given_TheKoreanShopAndBag_When_NothingMatches_Then_BothListsAreEmpty() throws {
        let s = try store(inventory: ["fire-stone": 1])
        XCTAssertEqual(s.shopSearchResults("zzzq"), [])
        XCTAssertEqual(s.bagSearchResults("zzzq"), [])
    }

    func test_Given_OnlyWhitespace_When_NormalizingOrWrappingInTheState_Then_ItIsNotASearch() {
        XCTAssertNil(ShopSearch.normalized(""))
        XCTAssertNil(ShopSearch.normalized("   \n\t "))
        XCTAssertEqual(ShopSearch.normalized("  돌 "), "돌")
        XCTAssertFalse(ShopSearchState(tab: .basic, query: "   ").isSearching)
        XCTAssertTrue(ShopSearchState(tab: .basic, query: " a ").isSearching)
    }

    func test_Given_TheEnglishShop_When_TheQueryDiffersInCaseOrHasSurroundingSpaces_Then_FireStoneIsStillFound() throws {
        let s = try store(.en)
        XCTAssertEqual(s.shopSearchResults("FIRE STONE"), [.evolutionItem(.fireStone)])
        XCTAssertEqual(s.shopSearchResults("  fire stone \n"), [.evolutionItem(.fireStone)])
        XCTAssertTrue(ShopSearch.matches(name: "Fire Stone", query: " FIRE "))
        XCTAssertFalse(ShopSearch.matches(name: "Fire Stone", query: "water"))
    }

    func test_Given_AnEeveeInTheParty_When_SearchingItsPokemonName_Then_NoStoneAppears() throws {
        let ko = try store(.ko)
        XCTAssertEqual(ko.shopSearchResults("이브이"), [])
        let en = try store(.en, inventory: ["fire-stone": 1])
        XCTAssertEqual(en.shopSearchResults("Eevee"), [])
        XCTAssertEqual(en.bagSearchResults("Eevee"), [])
    }

    func test_Given_ADescriptionWord_When_Searching_Then_OnlyNamesAreSearched() throws {
        let s = try store(.en)
        XCTAssertEqual(s.l.eggDescription(nil).localizedCaseInsensitiveContains("adds"), true, "fixture: the egg description holds the word")
        XCTAssertEqual(s.shopSearchResults("adds"), [])
    }

    func test_Given_TheKoreanScreen_When_SearchingAnEnglishName_Then_NoResult_AndTheJapaneseScreenFindsOnlyJapanese() throws {
        let ko = try store(.ko, inventory: ["fire-stone": 1])
        XCTAssertEqual(ko.shopSearchResults("Fire Stone"), [])
        XCTAssertEqual(ko.bagSearchResults("Fire Stone"), [])
        let ja = try store(.ja)
        XCTAssertEqual(ja.shopSearchResults("ほのお"), [.evolutionItem(.fireStone)])
        XCTAssertEqual(ja.shopSearchResults("불꽃"), [])
        let en = try store(.en)
        XCTAssertEqual(en.shopSearchResults("불꽃의돌"), [])
    }

    func test_Given_AllEightLanguages_When_ReadingTheSearchTexts_Then_TheyExistAndKoreanIsAsAgreed() {
        for language in AppLanguage.allCases {
            let l = L(language)
            XCTAssertFalse(l.shopSearchPlaceholder.isEmpty, "\(language)")
            XCTAssertFalse(l.shopSearchNoResult.isEmpty, "\(language)")
            XCTAssertNotEqual(l.shopSearchPlaceholder, l.shopSearchNoResult, "\(language)")
        }
        XCTAssertEqual(L(.ko).shopSearchPlaceholder, "도구 검색")
        XCTAssertEqual(L(.ko).shopSearchNoResult, "결과 없음")
    }

    // MARK: Rendered wiring

    func test_Given_TheShopWithAQuery_When_Rendered_Then_ResultsReplaceTheTabRow() async throws {
        let s = try store(.en)
        let (host, window) = SearchRender.mount(ShopView(store: s, nav: PopoverNavigation(), initialQuery: "Thunder"))
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: ["Thunder Stone"])
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Basic"), text)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Evolution Items"), text)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Fire Stone"), text)
    }

    func test_Given_TheShopWithAQueryThatMatchesNothing_When_Rendered_Then_NoResultShowsAndNoItemRow() async throws {
        let s = try store(.en)
        let (host, window) = SearchRender.mount(ShopView(store: s, nav: PopoverNavigation(), initialQuery: "zzzq"))
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: [s.l.shopSearchNoResult])
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Stone"), text)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Egg"), text)
    }

    func test_Given_TheShopWithAWhitespaceQuery_When_Rendered_Then_TheTabRowAndTheBasicTabShowAsWithoutASearch() async throws {
        let s = try store(.en)
        let (host, window) = SearchRender.mount(ShopView(store: s, nav: PopoverNavigation(), initialQuery: "   "))
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: ["Basic", "Evolution Items", "Egg"])
        XCTAssertFalse(text.localizedCaseInsensitiveContains(s.l.shopSearchNoResult), text)
    }

    func test_Given_TheShopWithoutAQuery_When_Rendered_Then_TheSearchPlaceholderSitsAboveTheTabRow() async throws {
        let s = try store(.en)
        let (host, window) = SearchRender.mount(ShopView(store: s, nav: PopoverNavigation()))
        defer { window.close() }
        _ = try await SearchRender.text(host, anchors: [s.l.shopSearchPlaceholder, "Basic", "Evolution Items"])
    }

    func test_Given_ABagWithAThunderStoneAndACharm_When_RenderedWithAQuery_Then_OnlyTheMatchShowsWithoutTheTabRow() async throws {
        let s = try store(.en, inventory: ["shinyCharm": 1, "thunder-stone": 1])
        let (host, window) = SearchRender.mount(BagView(store: s, nav: PopoverNavigation(), initialQuery: "Thunder"))
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: ["Thunder Stone"])
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Charm"), text)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Basic"), text)
    }

    func test_Given_ABagWithoutAFireStone_When_RenderedWithItsName_Then_NoResultShowsEvenThoughTheShopSellsIt() async throws {
        let s = try store(.en, inventory: ["shinyCharm": 1])
        let (host, window) = SearchRender.mount(BagView(store: s, nav: PopoverNavigation(), initialQuery: "Fire Stone"))
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: [s.l.shopSearchNoResult])
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Charm"), text)
    }

    func test_Given_TheBagWithoutAQuery_When_Rendered_Then_TheSearchPlaceholderSitsAboveTheTabRow() async throws {
        let s = try store(.en, inventory: ["shinyCharm": 1])
        let (host, window) = SearchRender.mount(BagView(store: s, nav: PopoverNavigation()))
        defer { window.close() }
        _ = try await SearchRender.text(host, anchors: [s.l.shopSearchPlaceholder, "Basic", "Evolution Items"])
    }
}
