import Foundation
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #32 (rename the Collection tab to Pokédex, remove the catch log section).
//
// Interface these tests assume (see report):
//   Core/Localization.swift  L.collection: String   // the bottom tab row's name; kept as the accessor, must equal L.dexTitle in all 8 languages
//   Core/BoxGrid.swift       CollectionSection.allCases == [.dex, .box]   (.log removed)
//   UI/PopoverView.swift     PopoverNavigation.showingCollectionLog removed; everything else keeps its shape

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // PokeTokenBarTests
    .deletingLastPathComponent()   // Tests
    .deletingLastPathComponent()   // repo root

private func source(_ relative: String) throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent(relative), encoding: .utf8)
}

/// Lines that are code, not `//` comments (doc comments included).
private func codeLines(_ text: String) -> [String] {
    text.split(separator: "\n", omittingEmptySubsequences: false)
        .map(String.init)
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
}

/// The previous tab name per language.
private let oldTabNames: [AppLanguage: String] = [
    .ko: "컬렉션", .en: "Collection", .ja: "コレクション", .es: "Colección",
    .fr: "Collection", .pt: "Coleção", .de: "Sammlung", .ru: "Коллекция",
]

/// `catchLogTitle` values as they were (es and pt share one).
private let catchLogNames = ["포획 로그", "Catch log", "捕獲ログ", "Registro de capturas",
                             "Journal de captures", "Fangprotokoll", "Журнал поимок"]
/// `dexReleased` values (the "released" badge of the catch log), one per language.
private let releasedBadgeNames = ["놓아줌", "Released", "逃がした", "Liberado", "Relâché",
                                  "Solto", "Freigelassen", "Отпущен"]

final class PokedexTabScenarioTests: XCTestCase {
    // MARK: AC1

    func test_GivenEachOfTheEightLanguages_WhenReadingTheTabNameAndTheDexSectionName_ThenTheyAreEqualAndNotTheOldTabName() {
        XCTAssertEqual(AppLanguage.allCases.count, 8)
        XCTAssertEqual(L(.ko).collection, "도감")
        XCTAssertEqual(L(.en).collection, "Pokédex")
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertEqual(l.collection, l.dexTitle, "\(lang)")
            XCTAssertEqual(l.collection, CollectionSection.dex.title(in: l), "\(lang)")
            XCTAssertNotEqual(l.collection, oldTabNames[lang], "\(lang)")
        }
    }

    // Banned: each old tab name as a WHOLE quoted literal in a non-comment line of Localization.swift.
    // Whole-literal only, because longer phrases legitimately contain the word and are not tab names
    // (dexOpenEntryHint "View entry in collection", the Unown "Colección Unown" titles, ...).
    func test_GivenLocalizationSource_WhenLookingForTheOldTabNamesAsWholeLiterals_ThenNoneRemains() throws {
        let lines = codeLines(try source("Sources/PokeTokenBar/Core/Localization.swift"))
        for (lang, name) in oldTabNames {
            let literal = "\"\(name)\""
            let hits = lines.filter { $0.contains(literal) }
            XCTAssertTrue(hits.isEmpty, "\(lang) \(literal) still a screen string: \(hits.map { $0.prefix(80) })")
        }
    }

    // MARK: AC2

    func test_GivenTheCollectionSections_WhenReadingThem_ThenDexThenBoxAndNothingElse() {
        XCTAssertEqual(CollectionSection.allCases, [.dex, .box])
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertEqual(CollectionSection.allCases.map { $0.title(in: l) }, [l.dexTitle, l.boxTitle], "\(lang)")
        }
    }

    @MainActor
    func test_GivenANewNavigationState_WhenReadingTheSection_ThenDexEvenAfterAnotherStateUsedTheBoxSection() {
        let used = PopoverNavigation()
        used.pickCollectionSection(.box)
        XCTAssertEqual(used.collectionSection, .box)
        XCTAssertEqual(PopoverNavigation().collectionSection, .dex)
    }

    // MARK: AC3

    func test_GivenTheUISourcesAndLocalization_WhenLookingForTheCatchLog_ThenNoTraceRemains() throws {
        let uiDir = repoRoot.appendingPathComponent("Sources/PokeTokenBar/UI")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: uiDir, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        // UI sources, comments included: the identifier and the helpers only the catch log used.
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(text.lowercased().contains("catchlog"), "\(file.lastPathComponent) mentions catchLog")
            XCTAssertFalse(text.contains("showingCollectionLog"), "\(file.lastPathComponent)")
            XCTAssertFalse(text.contains("dexReleased"), "\(file.lastPathComponent): the Released badge is gone")
        }
        // Screen strings: the catch log's name and the Released badge, in all languages, as whole literals.
        let lines = codeLines(try source("Sources/PokeTokenBar/Core/Localization.swift"))
        XCTAssertFalse(lines.contains { $0.contains("catchLogTitle") }, "catchLogTitle")
        XCTAssertFalse(lines.contains { $0.contains("dexReleased") }, "dexReleased")
        for name in catchLogNames + releasedBadgeNames {
            XCTAssertFalse(lines.contains { $0.contains("\"\(name)\"") }, "\"\(name)\" is still a screen string")
        }
    }

    // MARK: AC4

    @MainActor
    func test_GivenTheBoxSectionIsShowing_WhenOpeningDexEntry25_ThenDexSectionWithDetail25AndClosingGivesTheDexGrid() {
        let nav = PopoverNavigation()
        nav.collectionSection = .box
        nav.openDexEntry(collectionID: "25")
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertEqual(nav.dexDetailCollectionID, "25")
        nav.dexDetailCollectionID = nil
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertNil(nav.dexDetailCollectionID)
    }

    @MainActor
    func test_GivenTheBoxSectionIsShowing_WhenOpeningTheRepresentativeDexThenAnotherEntry_ThenEachLandsOnTheDexSection() {
        let nav = PopoverNavigation()
        nav.collectionSection = .box
        nav.openRepresentativeDex()
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertEqual(nav.tab, .collection)
        nav.collectionSection = .box
        nav.openDexEntry(collectionID: "133")
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertEqual(nav.dexDetailCollectionID, "133")
    }

    // AC5 (failure path: unregistered save with a boxed egg, then an empty box) lives in
    // CollectionEmptyBoxScenarioTests, rewritten for the two sections.
}
