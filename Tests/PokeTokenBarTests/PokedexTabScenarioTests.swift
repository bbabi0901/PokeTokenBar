import Foundation
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #32 (rename the Collection tab to Pokédex, remove the catch log section).
//
// Interface these tests assume (see report):
//   Core/Localization.swift  L.collection: String   // the bottom tab row's name; kept as the accessor, must equal L.dexTitle in all 8 languages
//   (the Collection/Box sections are gone since #39; the Box is the top-level PopoverTab.box, see BoxTabScenarioTests)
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
            XCTAssertNotEqual(l.collection, oldTabNames[lang], "\(lang)")
        }
    }

    // Banned: the old tab name's stem inside ANY string literal of a non-comment line of Localization.swift
    // (case-insensitive substring), so phrases like "View entry in collection" are caught too.
    // Allowed by accessor name (the accessor that owns the literal), only where the word does not point at the tab:
    //   formNotCollected, dexAppearancePreview  -- fr "collectionnée" = "collected" (past participle)
    //   dexUnownLabel, dexBadgeLabel, notifDexUnownCompleteTitle -- the Unown set ("Unown collection"), not the tab
    // Anything else that matches is a failure; the message names accessor, language slot and literal.
    private static let oldTabStems = ["컬렉션", "collection", "コレクション", "colección", "coleção", "sammlung", "коллекци"]
    private static let unrelatedToTheTab: Set<String> = [
        "formNotCollected", "dexAppearancePreview", "dexUnownLabel", "dexBadgeLabel", "notifDexUnownCompleteTitle",
    ]

    func test_GivenLocalizationSource_WhenLookingForTheOldTabNameAnywhereInScreenStrings_ThenOnlyStringsUnrelatedToTheTabKeepIt() throws {
        let decl = try NSRegularExpression(pattern: #"\b(?:var|func)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
        let literal = try NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*""#)
        var owner = "(top level)"
        var hits: [String] = []
        for line in codeLines(try source("Sources/PokeTokenBar/Core/Localization.swift")) {
            let ns = line as NSString
            let whole = NSRange(location: 0, length: ns.length)
            if let m = decl.firstMatch(in: line, range: whole) { owner = ns.substring(with: m.range(at: 1)) }
            for m in literal.matches(in: line, range: whole) {
                let lit = ns.substring(with: m.range).lowercased()
                if Self.oldTabStems.contains(where: { lit.contains($0) }), !Self.unrelatedToTheTab.contains(owner) {
                    hits.append("\(owner): \(ns.substring(with: m.range))")
                }
            }
        }
        XCTAssertTrue(hits.isEmpty, "old tab name left in screen strings:\n" + hits.joined(separator: "\n"))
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

    // The old AC2 (sections) and AC4 (opening an entry lands on the dex section) are replaced by #39:
    // BoxTabScenarioTests covers the five tabs and opening a dex entry from the Box tab.
}
