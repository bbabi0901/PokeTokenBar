import XCTest
@testable import PokeTokenBar

// 팝오버 내비게이션 리셋 계약 — 닫혔다 열릴 때 AppDelegate.togglePopover 가 reset()을 불러
// 항상 Home 으로 돌아가게 한다(설정 화면 잔류 방지).
@MainActor
final class PopoverNavigationTests: XCTestCase {
    func testDefaultsToHome() {
        let nav = PopoverNavigation()
        XCTAssertFalse(nav.showSettings)
        XCTAssertEqual(nav.tab, .home)
        XCTAssertEqual(nav.collectionSection, .dex)
    }

    func testResetReturnsToHomeFromSettings() {
        let nav = PopoverNavigation()
        nav.showSettings = true
        nav.tab = .collection
        nav.collectionSection = .box
        nav.reset()
        XCTAssertFalse(nav.showSettings)   // 설정 화면 닫힘
        XCTAssertEqual(nav.tab, .home)     // 탭도 Home 으로
        XCTAssertEqual(nav.collectionSection, .box, "일반 재진입은 사용자가 보던 컬렉션 세그먼트를 유지")
    }

    func testOpenRepresentativeDexLeavesSettingsForCollection() {
        let nav = PopoverNavigation()
        nav.showSettings = true
        nav.collectionSection = .box

        nav.openRepresentativeDex()

        XCTAssertFalse(nav.showSettings)
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.collectionSection, .dex, "박스에서 설정을 열었어도 대표 선택은 도감으로 이동")
    }

    /// Clicking a sprite on Home opens that species' Pokédex page, even from Settings and from the
    /// box section. Back then lands on the dex grid.
    func testOpenDexEntryShowsDetailInCollection() {
        let nav = PopoverNavigation()
        nav.showSettings = true
        nav.collectionSection = .box

        nav.openDexEntry(collectionID: "25")

        XCTAssertFalse(nav.showSettings)
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.dexDetailCollectionID, "25", "set after the tab/settings changes that clear it")
        XCTAssertEqual(nav.collectionSection, .dex, "opening an entry from the box section lands on the dex section")
    }

    /// The detail page used to be `CollectionView` `@State`, dropped whenever the collection
    /// content left the screen. Each trigger must still drop it.
    func testDexDetailDroppedWhenCollectionContentLeavesScreen() {
        let triggers: [(String, (PopoverNavigation) -> Void)] = [
            ("other tab", { $0.tab = .home }),
            ("settings", { $0.showSettings = true }),
            ("recap", { $0.showingRecap = true }),
            ("segment switch", { $0.collectionSection = .box }),
            ("popover reopen", { $0.reset() }),
        ]
        for (name, trigger) in triggers {
            let nav = PopoverNavigation()
            nav.openDexEntry(collectionID: "25")
            trigger(nav)
            XCTAssertNil(nav.dexDetailCollectionID, name)
        }
    }

    /// Writes that leave the collection content on screen must keep the page — otherwise the
    /// didSets would clear it on no-op assignments (a re-tapped tab or segment).
    func testDexDetailKeptWhileCollectionContentStaysOnScreen() {
        let keepers: [(String, (PopoverNavigation) -> Void)] = [
            ("same tab", { $0.tab = .collection }),
            ("same segment", { $0.collectionSection = $0.collectionSection }),
            ("settings closed", { $0.showSettings = false }),
            ("recap closed", { $0.showingRecap = false }),
        ]
        for (name, keep) in keepers {
            let nav = PopoverNavigation()
            nav.openDexEntry(collectionID: "25")
            keep(nav)
            XCTAssertEqual(nav.dexDetailCollectionID, "25", name)
        }
    }

    /// #301: Hide is a right-click. Show has to live on the popover footer, bound to the same
    /// `floatingPetEnabled` the Settings checkbox already uses. Removing the button must fail this.
    func testPopoverFooterTogglesFloatingPetWithoutOpeningSettings() throws {
        let source = try String(contentsOf: Self.popoverSource, encoding: .utf8)
        let footer = try XCTUnwrap(source.range(of: "private var footer"))
        let body = String(source[footer.lowerBound...])
        XCTAssertTrue(
            body.contains("store.floatingPetEnabled.toggle()"),
            "footer must flip floatingPetEnabled — Hide already does; Show had only Settings")
        XCTAssertTrue(body.contains("l.floatingPetHideLabel"))
        XCTAssertTrue(body.contains("l.floatingPetEnableLabel"))
        XCTAssertFalse(
            body.contains("nav.showSettings = true\n            }\n            .buttonStyle(.borderless)\n            .help(l.floatingPet"),
            "the pet control must not be a second door into Settings")
    }

    private static let popoverSource: URL = {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar/UI/PopoverView.swift")
    }()
}

final class RepresentativeLocalizationTests: XCTestCase {
    func testGermanSettingsLabelsIncludeLatestMainStrings() {
        let l = L(.de)

        XCTAssertEqual(l.todayTokensShort, "Heutige Tokens")
        XCTAssertEqual(l.todayCost, "Heutige Kosten ($)")
        XCTAssertEqual(l.limitPercent, "Limit %")
        XCTAssertEqual(l.animationQualityLabel, "Animation")
        XCTAssertEqual(l.animationQualityHint, "Flüssigere Animationen verbrauchen mehr Batterie")
        XCTAssertEqual(l.animationPowerSaver, "Energiesparmodus")
        XCTAssertEqual(l.animationBalanced, "Ausgewogen")
        XCTAssertEqual(l.animationSmooth, "Flüssig")
    }

    /// 파티 줄이 쓰는 「대표」 배지는 모든 언어에 있어야 한다(종 단위 고정 문구는 #19 에서 제거됨).
    func testRepresentativeBadgeIsLocalizedInEverySupportedLanguage() {
        for language in AppLanguage.allCases {
            XCTAssertFalse(L(language).representativeBadge.isEmpty, "\(language)")
        }
    }
}
