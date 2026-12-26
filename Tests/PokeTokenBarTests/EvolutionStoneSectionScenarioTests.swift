import SwiftUI
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #122, AC1-AC2: the evolution tab's "Stones & Use Items" group splits into two sections (D59).
//
// Interface these tests assume (see report):
//   Core/ShopBagTabs.swift
//     enum EvolutionItemGroup: CaseIterable { case stones, useItems, heldLevelUp, trade, other }   // in this order
//       .stones.items   = fire, water, thunder, leaf, moon, sun, shiny, dusk, dawn, ice stone (EvolutionItem order)
//       .useItems.items = the old group (role .use except peatBlock) minus the ten stones, EvolutionItem order
//   Core/Localization.swift  L.evolutionGroupStones (ko "진화의 돌"); L.evolutionGroupUse becomes ko "사용 도구"; 8 languages, five titles distinct per language

private let tenStones: [EvolutionItem] = [.fireStone, .waterStone, .thunderStone, .leafStone, .moonStone,
                                          .sunStone, .shinyStone, .duskStone, .dawnStone, .iceStone]

@MainActor
final class EvolutionStoneSectionScenarioTests: XCTestCase {
    private func store(_ language: AppLanguage = .en, inventory: [String: Int] = [:]) throws -> CompanionStore {
        try SearchRender.store(self, language: language, used: 30 * 1_000_000_000, inventory: inventory)
    }

    // MARK: AC1

    func test_Given_TheShop_When_ListingTheEvolutionSections_Then_StonesAreExactlyTheTenAndUseItemsAreTheRestWithoutOverlap() throws {
        let sections = try store().shopEvolutionSections()
        XCTAssertEqual(sections.map(\.group), [.stones, .useItems, .heldLevelUp, .trade, .other])
        XCTAssertEqual(sections[0].items, tenStones)
        // The old "Stones & Use Items" group: role .use except peatBlock, which has always been grouped under "other".
        let oldGroup = EvolutionItem.allCases.filter { $0.role == .use && $0 != .peatBlock }
        let use = oldGroup.filter { !tenStones.contains($0) }
        XCTAssertEqual(sections[1].items, use)
        XCTAssertEqual(use.count, 13)
        XCTAssertTrue(Set(sections[0].items).isDisjoint(with: sections[1].items))
        XCTAssertEqual(Set(sections[0].items + sections[1].items), Set(oldGroup),
                       "together they are the old single group")
        XCTAssertEqual(sections[2].items, [.razorFang, .razorClaw, .ovalStone], "other groups unchanged")
        XCTAssertEqual(sections[4].items, [.everstone, .peatBlock])
    }

    func test_Given_EveryLanguage_When_ReadingTheGroupTitles_Then_StonesAndUseAreOwnTitlesAndKoreanIsAsAgreed() {
        XCTAssertEqual(EvolutionItemGroup.stones.title(.ko), "진화의 돌")
        XCTAssertEqual(EvolutionItemGroup.useItems.title(.ko), "사용 도구")
        for language in AppLanguage.allCases {
            let titles = EvolutionItemGroup.allCases.map { $0.title(language) }
            XCTAssertFalse(titles.contains(""), "\(language)")
            XCTAssertEqual(Set(titles).count, 5, "\(language)")
            XCTAssertEqual(EvolutionItemGroup.stones.title(language), L(language).evolutionGroupStones)
        }
    }

    func test_Given_TheShopEvolutionList_When_Rendered_Then_BothHeadersShow() async throws {
        let s = try store()
        let (host, window) = SearchRender.mount(VStack(spacing: 0) { ShopEvolutionList(store: s) }, height: 1800)
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: [EvolutionItemGroup.stones.title(.en), EvolutionItemGroup.useItems.title(.en), "Fire Stone", "Tart Apple"])
        XCTAssertFalse(text.contains("Stones & Use Items"), text)
    }

    // MARK: AC2

    func test_Given_OnlyAWaterStoneInTheBag_When_ListingSections_Then_OnlyTheStonesSection() throws {
        XCTAssertEqual(try store(inventory: ["water-stone": 1]).bagEvolutionSections(),
                       [EvolutionItemSection(group: .stones, items: [.waterStone])])
    }

    func test_Given_OnlyATartAppleInTheBag_When_ListingSections_Then_OnlyTheUseItemsSection() throws {
        XCTAssertEqual(try store(inventory: ["tart-apple": 1]).bagEvolutionSections(),
                       [EvolutionItemSection(group: .useItems, items: [.tartApple])])
    }

    func test_Given_AnEverstoneOnly_When_ListingSections_Then_NeitherStonesNorUseItemsAppear() throws {
        XCTAssertEqual(try store(inventory: ["everstone": 1]).bagEvolutionSections(),
                       [EvolutionItemSection(group: .other, items: [.everstone])])
    }

    func test_Given_AStoneAndAnAppleInTheBag_When_Rendered_Then_BothHeadersShowAndAnEmptyGroupHasNone() async throws {
        let s = try store(inventory: ["water-stone": 1, "tart-apple": 1])
        let (host, window) = SearchRender.mount(BagView(store: s, nav: PopoverNavigation(), initialTab: .evolutionItems))
        defer { window.close() }
        let text = try await SearchRender.text(host, anchors: [EvolutionItemGroup.stones.title(.en), EvolutionItemGroup.useItems.title(.en), "Water Stone", "Tart Apple"])
        XCTAssertFalse(text.localizedCaseInsensitiveContains(EvolutionItemGroup.trade.title(.en)), text)
    }
}
