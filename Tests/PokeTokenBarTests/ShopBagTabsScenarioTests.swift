import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #76 (shop and bag tabs: [Basic | Evolution items], compact item rows; D44).
// Saves are built from today's CompanionState in a temp dir; purchase / use logic is not changed by #76.
//
// Interface these tests assume (see report):
//   Core/ShopBagTabs.swift
//     enum ShopTab: CaseIterable { case basic, evolutionItems }          // declaration order = tab order; shop and bag share it
//       func title(_ language: AppLanguage) -> String                     // en: "Basic" / "Evolution Items"; all 8 languages non-empty, the two differ
//       static func bagEvolutionEmptyText(_ language: AppLanguage) -> String   // empty state of the bag's evolution tab
//     enum EvolutionItemGroup: CaseIterable { case useItems, heldLevelUp, other }   // in this order
//       var items: [EvolutionItem]                                        // useItems = role .use, heldLevelUp = role .heldLevelUp,
//                                                                         // other = role .preventsEvolution (everstone, peat block); allCases order
//       func title(_ language: AppLanguage) -> String                     // non-empty in all 8 languages, distinct per language
//     struct EvolutionItemSection: Equatable { let group: EvolutionItemGroup; let items: [EvolutionItem] }
//     struct ExpandedItemRow: Equatable { var expanded: EvolutionItem?   // starts nil; at most one row is open
//                                         mutating func tap(_ item: EvolutionItem) }   // opens `item`, closing any other row
//   Core/CompanionStore.swift (an extension is fine)
//     func shopEntries(for tab: ShopTab) -> [ShopEntry]                   // .basic: egg(s), shinyCharm / expShare (not owned), extraBox (< 10 boxes);
//                                                                         // .evolutionItems: .evolutionItem(x) for all 26, nothing else.
//                                                                         // (`shopEntries` itself may stay as the union)
//     func shopEvolutionSections() -> [EvolutionItemSection]              // all three groups, every item, never empty
//     func bagEvolutionSections() -> [EvolutionItemSection]              // owned (count > 0) or held-by-someone items only, grouped; empty groups omitted
//     (bag [Basic] = existing `ownedItems`; holders via existing `holders(of:)`)
//   UI/ShopView.swift  ShopView(store:nav:initialTab: ShopTab = .basic)   // the tab control sits under the balance card
//   UI/BagView.swift   BagView(store:nav:initialTab: ShopTab = .basic)    // same; the evolution tab shows `bagEvolutionEmptyText` when nothing is owned or held

private let billion = 1_000_000_000

private struct NoNetwork: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class ShopBagTabsScenarioTests: XCTestCase {
    private func mon(_ id: String, base: Int, held: EvolutionItem? = nil) -> MonState {
        var m = MonState(baseID: base, pathIDs: [base], plannedPathIDs: [base], stageIndex: 0, usedAtStage: 0,
                         rarity: .common, totalForms: 1)
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.heldItem = held
        return m
    }

    private func store(used: Int = 0, boxes: Int = 1, inventory: [String: Int] = [:],
                       held: [(String, Int, EvolutionItem)] = []) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shop-bag-tabs-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.usedSinceInstall = used
        state.boxes = Array(repeating: Box(), count: boxes)
        state.inventory = inventory
        state.party = [PartySlot(id: "rep", mon: mon("rep", base: 25))]
        state.representativeID = "rep"
        for (id, base, item) in held { state.party.append(PartySlot(id: id, mon: mon(id, base: base, held: item))) }
        try JSONEncoder().encode(state).write(to: file)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "shop-bag-tabs-\(UUID())"))
        return CompanionStore(provider: NoNetwork(), fileURL: file, rng: SeededRNG(seed: 3),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private enum Kind: Hashable { case egg, shinyCharm, expShare, extraBox, evolution }
    private func kinds(_ entries: [ShopEntry]) -> [Kind] {
        entries.map {
            switch $0 {
            case .egg: .egg
            case .item(.shinyCharm): .shinyCharm
            case .item(.expShare): .expShare
            case .extraBox: .extraBox
            case .evolutionItem: .evolution
            }
        }
    }

    // MARK: AC1 shop

    func test_GivenANewSave_WhenTheShopBasicTabIsListed_ThenItHasEggsExtraBoxExpShareAndShinyCharmOnly() throws {
        let k = kinds(try store().shopEntries(for: .basic))
        XCTAssertTrue(k.contains(.egg))
        XCTAssertEqual(Set(k), [.egg, .extraBox, .expShare, .shinyCharm])
        XCTAssertEqual(k.filter { $0 != .egg }.count, 3, "one entry each for box, exp share, charm")
    }

    func test_GivenANewSave_WhenTheShopEvolutionTabIsListed_ThenItHasAllTwentySixItemsAndNothingElse() throws {
        let entries = try store().shopEntries(for: .evolutionItems)
        XCTAssertEqual(EvolutionItem.allCases.count, 26)
        XCTAssertEqual(Set(entries), Set(EvolutionItem.allCases.map { ShopEntry.evolutionItem($0) }))
        XCTAssertEqual(entries.count, 26)
    }

    func test_GivenExpShareOwnedAndTenBoxes_WhenTheShopBasicTabIsListed_ThenOnlyEggsAndShinyCharmRemain() throws {
        let s = try store(boxes: 10, inventory: ["expShare": 1])
        XCTAssertEqual(Set(kinds(s.shopEntries(for: .basic))), [.egg, .shinyCharm])
    }

    func test_GivenCharmOwned_WhenTheShopTabsAreListed_ThenTheCharmIsGoneFromBasicButTheEvolutionTabIsUnchanged() throws {
        let s = try store(inventory: ["shinyCharm": 1])
        XCTAssertFalse(kinds(s.shopEntries(for: .basic)).contains(.shinyCharm))
        XCTAssertEqual(s.shopEntries(for: .evolutionItems).count, 26)
    }

    func test_GivenTheShop_WhenGroupingEvolutionItems_ThenThreeGroupsSplitTheItemsByRole() throws {
        let sections = try store().shopEvolutionSections()
        XCTAssertEqual(sections.map(\.group), [.useItems, .heldLevelUp, .other])
        XCTAssertEqual(sections[0].items.count, 21)
        XCTAssertEqual(Set(sections[0].items.map(\.role)), [.use])
        XCTAssertEqual(sections[1].items, [.razorFang, .razorClaw, .ovalStone])
        XCTAssertEqual(sections[2].items, [.everstone, .peatBlock])
        XCTAssertTrue(sections[0].items.contains(.thunderStone))
        XCTAssertTrue(sections[0].items.contains(.blackAugurite))
        XCTAssertEqual(Set(sections.flatMap(\.items)), Set(EvolutionItem.allCases))
        XCTAssertEqual(sections.flatMap(\.items).count, 26)
    }

    // MARK: AC2 bag

    func test_GivenCharmThunderStonesAndAHeldRazorClaw_WhenTheBagTabsAreListed_ThenBasicHasTheCharmAndEvolutionHasStonesAndTheHolder() throws {
        let s = try store(inventory: ["shinyCharm": 1, "thunder-stone": 2], held: [("fire", 4, .razorClaw)])
        XCTAssertEqual(s.ownedItems.map(\.kind), [.shinyCharm])
        XCTAssertEqual(s.bagEvolutionSections(), [EvolutionItemSection(group: .useItems, items: [.thunderStone]),
                                                  EvolutionItemSection(group: .heldLevelUp, items: [.razorClaw])])
        XCTAssertEqual(s.itemCount(.thunderStone), 2)
        XCTAssertEqual(s.holders(of: .razorClaw), ["fire"])
        XCTAssertEqual(s.holders(of: .thunderStone), [])
    }

    func test_GivenExpShareAndEverstoneOwned_WhenTheBagTabsAreListed_ThenBasicHasTheExpShareAndEvolutionHasOtherEverstone() throws {
        let s = try store(inventory: ["expShare": 1, "everstone": 1])
        XCTAssertEqual(s.ownedItems.map(\.kind), [.expShare])
        XCTAssertEqual(s.bagEvolutionSections(), [EvolutionItemSection(group: .other, items: [.everstone])])
    }

    // MARK: AC3 single expanded row

    func test_GivenTheEvolutionTab_WhenThunderStoneIsTappedThenFireStone_ThenOnlyFireStoneIsExpanded() {
        var rows = ExpandedItemRow()
        XCTAssertNil(rows.expanded)
        rows.tap(.thunderStone)
        XCTAssertEqual(rows.expanded, .thunderStone)
        rows.tap(.fireStone)
        XCTAssertEqual(rows.expanded, .fireStone)
    }

    // MARK: AC4 failure paths

    func test_GivenNoEvolutionItems_WhenTheBagEvolutionTabIsListed_ThenItIsEmptyAndTheTabTextExistsInAllLanguages() throws {
        let s = try store(inventory: ["shinyCharm": 1])
        XCTAssertEqual(s.bagEvolutionSections(), [])
        for language in AppLanguage.allCases {
            XCTAssertFalse(ShopTab.bagEvolutionEmptyText(language).isEmpty, "\(language)")
            XCTAssertFalse(ShopTab.basic.title(language).isEmpty, "\(language)")
            XCTAssertNotEqual(ShopTab.basic.title(language), ShopTab.evolutionItems.title(language), "\(language)")
            XCTAssertEqual(Set(EvolutionItemGroup.allCases.map { $0.title(language) }).count, 3, "\(language)")
        }
        XCTAssertEqual(ShopTab.basic.title(.en), "Basic")
        XCTAssertEqual(ShopTab.evolutionItems.title(.en), "Evolution Items")
    }

    func test_GivenOneBillionTokens_WhenCheckingThunderStone_ThenBuyIsDisabledUntilTheBalanceCoversIt() throws {
        let short = try store(used: billion)
        XCTAssertEqual(short.price(of: .thunderStone), 1_500_000_000)
        XCTAssertFalse(short.canBuy(.thunderStone))
        XCTAssertFalse(short.buy(.thunderStone))
        XCTAssertEqual(short.itemCount(.thunderStone), 0)
        XCTAssertTrue(try store(used: 1_500_000_000).canBuy(.thunderStone))
    }

    // MARK: Rendered wiring

    private func mount<V: View>(_ view: V, height: CGFloat = 520) -> (NSHostingView<AnyView>, NSWindow) {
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

    /// Fixed 2x capture, OCR'd; polls up to 8 s until every anchor is read (one anchor can pass on a half-drawn frame).
    private func screenText(_ host: NSHostingView<AnyView>, anchors: [String]) async throws -> String {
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
        return text
    }

    func test_GivenTheShop_WhenRenderedOnBasicAndEvolutionTabs_ThenTabLabelsShowAndThunderStoneAppearsOnlyOnTheEvolutionTab() async throws {
        let s = try store(used: 30 * billion)
        let nav = PopoverNavigation()
        let (basic, w1) = mount(ShopView(store: s, nav: nav))
        defer { w1.close() }
        let basicText = try await screenText(basic, anchors: ["Basic", "Evolution", "Egg"])
        XCTAssertTrue(basicText.localizedCaseInsensitiveContains("Basic"), basicText)
        XCTAssertTrue(basicText.localizedCaseInsensitiveContains("Evolution"), basicText)
        XCTAssertTrue(basicText.localizedCaseInsensitiveContains("Egg"), basicText)
        XCTAssertFalse(basicText.localizedCaseInsensitiveContains("Thunder"), basicText)

        let (evo, w2) = mount(ShopView(store: s, nav: nav, initialTab: .evolutionItems))
        defer { w2.close() }
        let evoText = try await screenText(evo, anchors: ["Basic", "Evolution", "Thunder"])
        XCTAssertTrue(evoText.localizedCaseInsensitiveContains("Thunder"), evoText)
        XCTAssertTrue(evoText.localizedCaseInsensitiveContains("Fire Stone"), evoText)
        XCTAssertFalse(evoText.localizedCaseInsensitiveContains("Shiny Charm"), evoText)
    }

    func test_GivenABagWithACharmAndThunderStones_WhenRenderedOnBothTabs_ThenEachTabShowsOnlyItsItems() async throws {
        let s = try store(inventory: ["shinyCharm": 1, "thunder-stone": 2])
        let nav = PopoverNavigation()
        let (basic, w1) = mount(BagView(store: s, nav: nav))
        defer { w1.close() }
        let basicText = try await screenText(basic, anchors: ["Basic", "Evolution", "Charm"])
        XCTAssertTrue(basicText.localizedCaseInsensitiveContains("Charm"), basicText)
        XCTAssertFalse(basicText.localizedCaseInsensitiveContains("Thunder"), basicText)

        let (evo, w2) = mount(BagView(store: s, nav: nav, initialTab: .evolutionItems))
        defer { w2.close() }
        let evoText = try await screenText(evo, anchors: ["Basic", "Evolution", "Thunder"])
        XCTAssertTrue(evoText.localizedCaseInsensitiveContains("Thunder"), evoText)
        XCTAssertFalse(evoText.localizedCaseInsensitiveContains("Charm"), evoText)
    }

    func test_GivenABagWithNoEvolutionItems_WhenTheEvolutionTabIsRendered_ThenTheEmptyTextShows() async throws {
        let s = try store(inventory: ["shinyCharm": 1])
        let (host, window) = mount(BagView(store: s, nav: PopoverNavigation(), initialTab: .evolutionItems))
        defer { window.close() }
        let empty = ShopTab.bagEvolutionEmptyText(.en)
        let words = empty.split(separator: " ").prefix(2).joined(separator: " ")
        let text = try await screenText(host, anchors: ["Basic", "Evolution", words])
        XCTAssertTrue(text.localizedCaseInsensitiveContains(words), "\(empty) / \(text)")
    }
}
