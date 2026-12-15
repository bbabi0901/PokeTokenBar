import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #24 (remove graduation leftovers from the recap, Settings and unused strings).
//
// Interface these tests assume (see report):
//   UI/UsageRecapView.swift
//     struct RecapCardLayout: Equatable { var card: CGRect; var summaryCells: [CGRect] }
//         frames in the card's own coordinate space; `summaryCells` = one frame per readout
//         (label + value pair) of the LCD screen, in reading order.
//     RecapCard(content:onLayout:)   // onLayout: (@MainActor (RecapCardLayout) -> Void)? = nil
//   Everything else (RecapContent(store:companion:scope:offset:now:calendar:), `.recap.total` ...)
//   already exists and is expected to keep its shape.

// MARK: Source helpers

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // PokeTokenBarTests
    .deletingLastPathComponent()   // Tests
    .deletingLastPathComponent()   // repo root

private func source(_ relative: String) throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent(relative), encoding: .utf8)
}

/// Roots of the word "graduation" in the eight languages. Each one was checked against the
/// current Localization.swift: it only matches graduation copy (recapGraduates, recapNoGraduates,
/// the menu-bar growth description, companionNotificationsLabel, notifGraduate*), so none of
/// them is a false positive on unrelated copy such as releasing a Pokémon.
private let bannedRoots = ["졸업", "graduat", "卒業", "gradu", "diplôm", "formad", "formatura",
                           "abschluss", "abschlüsse", "abschied", "выпуск"]

// MARK: Fixtures

private let utc = TimeZone(identifier: "UTC")!

private func calendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    calendar.firstWeekday = 2   // Monday
    return calendar
}

private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar().date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

/// Friday 18 September 2026: the week runs Monday 14 to Sunday 20.
private let now = date(2026, 9, 18)

private func dayKey(_ year: Int, _ month: Int, _ day: Int) -> String {
    LocalUsageReader.localDayFormatter(timeZone: utc).string(from: date(year, month, day))
}

private func dailyUsage(_ day: String, _ tokens: Int) -> DailyUsage {
    DailyUsage(date: day, inputTokens: 0, outputTokens: 0, cacheCreationTokens: 0,
               cacheReadTokens: 0, totalTokens: tokens, totalCost: 0, costCoverage: .source)
}

/// Recording since 1 Aug. This week: 3 000 on Mon 14, 5 000 on Wed 16 (not consecutive).
/// Same days of last week: 2 000 on Wed 9. Longer ago: 700 on 20 Aug.
private func saveLedger(to defaults: UserDefaults) {
    var ledger = UsageLedger()
    ledger.merge([dailyUsage(dayKey(2026, 8, 1), 0),
                  dailyUsage(dayKey(2026, 9, 14), 3_000), dailyUsage(dayKey(2026, 9, 16), 5_000),
                  dailyUsage(dayKey(2026, 9, 9), 2_000), dailyUsage(dayKey(2026, 8, 20), 700)])
    ledger.save(to: defaults)
}

/// A not-released dex row dated inside the current week: the old "graduate" shape.
private func leftoverDexJSON(_ count: Int) throws -> String {
    let entries = (0..<count).map { index in
        DexEntry(id: "old-\(index)", baseID: 10, finalID: 10, chainOrder: [10], rarity: .common,
                 caughtAt: date(2026, 9, 15 + index), isShiny: index == 1, names: [10: ["en": "S10"]])
    }
    return String(decoding: try JSONEncoder().encode(entries), as: UTF8.self)
}

// MARK: Tests

@MainActor
final class GraduationLeftoversScenarioTests: XCTestCase {
    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("grad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state.json")
    }

    private func defaults() throws -> UserDefaults {
        let suite = "grad-leftovers-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        saveLedger(to: defaults)
        return defaults
    }

    /// A v2 save whose `dex` holds `leftovers` not-released rows from this week.
    private func content(leftovers: Int, language: AppLanguage = .en, scope: RecapScope = .week) throws -> RecapContent {
        let file = try tempFile()
        let json = #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"","dex":\#(try leftoverDexJSON(leftovers))}"#
        try Data(json.utf8).write(to: file)
        let defaults = try defaults()
        let store = UsageStore(providers: [], autoRefresh: false, defaults: defaults)
        let companion = CompanionStore(fileURL: file, defaults: defaults)
        return RecapContent(store: store, companion: companion, scope: scope, offset: 0, now: now, calendar: calendar())
    }

    // AC1
    func test_GivenEveryStringLiteralInLocalizationSwift_WhenSearchingForTheGraduationWordInAnyLanguage_ThenNoneIsLeft() throws {
        let text = try source("Sources/PokeTokenBar/Core/Localization.swift")
        let literal = try NSRegularExpression(pattern: #""(?:[^"\\\n]|\\.)*""#)
        var offenders: [String] = []
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }   // comments and internal names are out of scope
            let line = String(line)
            for match in literal.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                let string = String(line[Range(match.range, in: line)!]).lowercased()
                if let root = bannedRoots.first(where: { string.contains($0) }) {
                    offenders.append("Localization.swift:\(index + 1) [\(root)]")
                }
            }
        }
        XCTAssertTrue(offenders.isEmpty, "graduation copy is still shown: \(offenders.joined(separator: ", "))")
    }

    // AC2
    func test_GivenTheRecapSources_WhenSearchingForGraduatCaseInsensitively_ThenNothingIsFoundNotEvenInComments() throws {
        for file in ["Sources/PokeTokenBar/UI/UsageRecapView.swift", "Sources/PokeTokenBar/Core/UsageRecap.swift"] {
            let hits = try source(file).split(separator: "\n").enumerated()
                .filter { $0.element.lowercased().contains("graduat") }
                .map { "\(file):\($0.offset + 1)" }
            XCTAssertTrue(hits.isEmpty, "graduation code is left in the recap: \(hits.joined(separator: ", "))")
        }
    }

    // AC3 (failure path): leftover not-released dex rows must neither break the recap nor change it.
    func test_GivenTwoSavesWithTheSameUsageButOneHasTwoLeftoverNotReleasedDexRows_WhenBuildingTheWeekRecap_ThenBothBuildAndEveryValueMatches() throws {
        let clean = try content(leftovers: 0).recap
        let leftover = try content(leftovers: 2).recap

        // The shared Given really is a populated week (distinct values per measure).
        XCTAssertEqual(clean.total, 8_000)
        XCTAssertEqual(clean.bestDay?.tokens, 5_000)
        XCTAssertEqual(clean.bestDay?.key, dayKey(2026, 9, 16))
        XCTAssertEqual(clean.previousTotal, 2_000)
        XCTAssertEqual(try XCTUnwrap(clean.delta), 3.0, accuracy: 0.0001)
        XCTAssertEqual(clean.activeDays, 2)
        XCTAssertEqual(clean.countedDays, 5)
        XCTAssertEqual(clean.bestStreak, 1)

        XCTAssertEqual(leftover.total, clean.total)
        XCTAssertEqual(leftover.bestDay, clean.bestDay)
        XCTAssertEqual(leftover.previousTotal, clean.previousTotal)
        XCTAssertEqual(leftover.delta, clean.delta)
        XCTAssertEqual(leftover.activeDays, clean.activeDays)
        XCTAssertEqual(leftover.countedDays, clean.countedDays)
        XCTAssertEqual(leftover.bestStreak, clean.bestStreak)
        XCTAssertEqual(leftover.buckets, clean.buckets)
        XCTAssertEqual(leftover.canGoBack, clean.canGoBack)
    }

    // AC3, month scope: a different period shape with its own numbers.
    func test_GivenTheSameTwoSaves_WhenBuildingTheMonthRecap_ThenTheValuesStillMatch() throws {
        let clean = try content(leftovers: 0, scope: .month).recap
        let leftover = try content(leftovers: 2, scope: .month).recap
        XCTAssertEqual(clean.total, 10_000)   // 3 000 + 5 000 + 2 000 (Sep 9)
        XCTAssertEqual(leftover.total, clean.total)
        XCTAssertEqual(leftover.bestDay, clean.bestDay)
        XCTAssertEqual(leftover.activeDays, clean.activeDays)
        XCTAssertEqual(leftover.buckets, clean.buckets)
    }

    // AC4
    func test_GivenARecapWithUsageInEveryLanguage_WhenDrawnAt320Wide_ThenItFitsAndTheSummaryCellsDoNotOverlap() async throws {
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        for language in AppLanguage.allCases {
            for scope in RecapScope.allCases {
                let tag = "\(language)/\(scope)"
                let box = LayoutBox()
                let view = RecapCard(content: try content(leftovers: 2, language: language, scope: scope),
                                     onLayout: { box.layout = $0 })
                let host = NSHostingView(rootView: AnyView(view.environment(\.colorScheme, .light)))
                host.frame = NSRect(x: 0, y: 0, width: 320, height: 400)
                let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
                window.orderFront(nil)
                addTeardownBlock { @MainActor in window.close() }

                let deadline = Date().addingTimeInterval(2)
                while box.layout == nil, Date() < deadline {
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(nanoseconds: 5_000_000)
                }
                host.layoutSubtreeIfNeeded()
                let layout = try XCTUnwrap(box.layout, tag)

                XCTAssertLessThanOrEqual(layout.card.width, 320, tag)
                XCTAssertEqual(layout.summaryCells.count, 3, "\(tag): best day, best streak, active days remain")
                for (i, cell) in layout.summaryCells.enumerated() {
                    XCTAssertGreaterThan(cell.width, 0, "\(tag) cell \(i)")
                    XCTAssertGreaterThanOrEqual(cell.minX, -0.5, "\(tag) cell \(i)")
                    XCTAssertLessThanOrEqual(cell.maxX, min(320, layout.card.width) + 0.5, "\(tag) cell \(i) overflows")
                    for j in (i + 1)..<max(i + 1, layout.summaryCells.count) {
                        XCTAssertFalse(cell.insetBy(dx: 0.5, dy: 0.5).intersects(layout.summaryCells[j].insetBy(dx: 0.5, dy: 0.5)),
                                       "\(tag): cells \(i) and \(j) overlap")
                    }
                }
            }
        }
    }
}

@MainActor
private final class LayoutBox {
    var layout: RecapCardLayout?
}
