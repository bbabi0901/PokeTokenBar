import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #79 / D45: no sulking (back-turned) state, no "show back view" setting,
// and a front/back toggle in the Pokédex detail.
//
// Interface these tests build to (none of it exists yet):
//   Core/CompanionStore.swift
//     func statusText(l: L) -> String      // the home status line for `displayState` (CompanionView.statusLine today)
//     func representativeSpriteCacheKey(animated: Bool) -> String?
//         // SpriteStore.cacheKey of `representativeSubject` (species, shiny, form) with back: false; nil for an egg.
//         // Every always-on surface (home, menu bar, floating pet) draws the representative with this facing.
//   Core/DexSpriteFacing.swift
//     enum DexSpriteFacing: Equatable { case front, back
//         static let initial: DexSpriteFacing                  // .front: a freshly opened detail starts at the front
//         var toggled: DexSpriteFacing
//         var isBack: Bool
//         func cacheKey(speciesID: Int, animated: Bool, shiny: Bool, form: PokemonForm?) -> String
//             // SpriteStore.cacheKey with back: isBack
//         static func resolved(requested: DexSpriteFacing, backAvailable: Bool) -> DexSpriteFacing
//             // .back only when requested and available, otherwise .front
//     }
//   UI/SpriteLoader.swift (actor SpriteStore)
//     func isBackAvailable(speciesID: Int, shiny: Bool, form: PokemonForm?) -> Bool
//         // false once the static back sprite (animated: false, back: true) was confirmed missing (404)
//   Localization: l.dexFacingFront ("Front view"), l.dexFacingBack ("Back view"), 8 languages, no Hangul in UI sources.
//     PokemonDetailView draws a [front | back] control with those two labels in the large sprite's header;
//     the back control is disabled when `isBackAvailable` is false.
//   Removed (the scans below fail while any remains): CompanionStateKind.sulk, PokemonBalance.sulkAfterIdle,
//     sulkIdle, facesBack / alwaysFacesBack, StatusItemMenu .toggleBackView, backViewLabel, statusSulk,
//     floatingPetHoverSulkHours/Days, hoverTooltip's `sulkIdle` parameter.

private let now0 = Date(timeIntervalSince1970: 1_700_000_000)

private final class Clock0: @unchecked Sendable { nonisolated(unsafe) var now = now0 }

/// The retired texts, kept here as literals: the production functions are deleted.
private let oldSulkStatus = [
    "삐져서 등을 돌리고 있어요.", "Sulking with its back turned.", "拗ねて背を向けています。",
    "Está de espaldas, enfurruñado.", "Boude, le dos tourné.", "Está de costas, emburrado.",
    "Schmollt mit dem Rücken zu dir.", "Обиделся и отвернулся.",
]
private let oldBackViewTitles = [
    "뒷모습 보기", "Show back view", "後ろ姿を見る", "Ver de espaldas", "Voir de dos", "Ver de costas",
    "Rückansicht zeigen", "Показывать спину",
]

@MainActor
final class NoSulkScenarioTests: XCTestCase {
    /// Opens the live-content gate (closed under `swift test`) only behind `stub`; a request the stub does not claim
    /// is caught by `UnstubbedRequestGuard` and fails the test in teardown. Everything is reset afterwards.
    private func openGateBehind(_ stub: URLProtocol.Type) {
        UnstubbedRequestGuard.reset()
        URLProtocol.registerClass(UnstubbedRequestGuard.self)
        URLProtocol.registerClass(stub)
        AppEnv.allowLiveFetchForTesting = true
        addTeardownBlock {
            AppEnv.allowLiveFetchForTesting = false
            URLProtocol.unregisterClass(stub)
            URLProtocol.unregisterClass(UnstubbedRequestGuard.self)
            XCTAssertEqual(UnstubbedRequestGuard.requests, [], "a request escaped the stub")
        }
    }
    private let clock = Clock0()

    private func makeStore(defaults: UserDefaults? = nil) async throws -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("poke-nosulk-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [:])
        let store = CompanionStore(provider: StubProvider(value: line), clock: { self.clock.now }, fileURL: url,
                                   rng: SeededRNG(seed: 5),
                                   defaults: defaults ?? UserDefaults(suiteName: "nosulk-\(UUID())")!)
        await store.hatch(baseID: 1)
        clock.now = now0.addingTimeInterval(60)
        return store
    }

    private func update(_ store: CompanionStore, today: Int, burn: BurnTier, idle: TimeInterval) {
        store.update(todayTokensByProvider: ["test": today], todayDate: "d", monthTotal: 0, burnTier: burn,
                     limitWarning: false, hasUsageData: true, timeSinceLastUsage: idle)
    }

    private func assertFrontRepresentative(_ store: CompanionStore, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(store.representativeSubject.speciesID, 1, file: file, line: line)
        for animated in [true, false] {
            XCTAssertEqual(store.representativeSpriteCacheKey(animated: animated),
                           SpriteStore.cacheKey(speciesID: 1, animated: animated, shiny: false, form: nil, back: false),
                           file: file, line: line)
            XCTAssertFalse(store.representativeSpriteCacheKey(animated: animated)?.contains("back") ?? true,
                           file: file, line: line)
        }
    }

    // MARK: AC1

    func test_GivenFourHoursIdleWithTodayZero_WhenStateIsComputed_ThenSleepNotSulkAndFrontSpriteAndNoTurnedBackText() async throws {
        let store = try await makeStore()
        update(store, today: 0, burn: .idle, idle: 4 * 3600)
        XCTAssertEqual(store.displayState, .sleep)
        assertFrontRepresentative(store)
        for lang in AppLanguage.allCases {
            XCTAssertEqual(store.statusText(l: L(lang)), L(lang).statusSleep, "\(lang)")
            XCTAssertFalse(oldSulkStatus.contains(store.statusText(l: L(lang))), "\(lang)")
        }
    }

    func test_GivenThreeDaysIdleWithTodayUsageAndNormalBurn_WhenStateIsComputed_ThenWorkingNotSulkAndFrontSprite() async throws {
        let store = try await makeStore()
        update(store, today: 40_000, burn: .normal, idle: 3 * 86_400)
        XCTAssertEqual(store.displayState, .working)
        assertFrontRepresentative(store)
        for lang in AppLanguage.allCases {
            XCTAssertEqual(store.statusText(l: L(lang)), L(lang).statusWorking, "\(lang)")
            XCTAssertFalse(oldSulkStatus.contains(store.statusText(l: L(lang))), "\(lang)")
        }
    }

    func test_GivenTwoDaysIdleAndFastBurn_WhenStateIsComputed_ThenFocusFollowsTheNormalRules() async throws {
        let store = try await makeStore()
        update(store, today: 9_000, burn: .fast, idle: 2 * 86_400)
        XCTAssertEqual(store.displayState, .focus)
        XCTAssertEqual(store.statusText(l: L(.en)), L(.en).statusFocus)
    }

    func test_GivenLongIdle_WhenBuildingTheHoverTooltip_ThenNoSulkSuffixInKoOrEn() {
        for lang in [AppLanguage.ko, .en] {
            let l = L(lang)
            let tip = FloatingPetView.hoverTooltip(todayTokens: 1234, limitUtilization: 0.4,
                                                         mode: .used, l: l)
            XCTAssertEqual(tip, l.floatingPetHoverWithLimit(TokenFormatter.grouped(1234), TokenFormatter.percent(
                UsageStore.displayPercent(0.4, mode: .used))), "\(lang)")
            XCTAssertFalse(tip.contains("삐"), "\(lang)")
            XCTAssertFalse(tip.contains("Sulk"), "\(lang)")
        }
    }

    // MARK: AC2

    func test_GivenTheStatusItemMenu_WhenListingEntriesInEveryLanguage_ThenNoShowBackViewEntry() {
        for lang in AppLanguage.allCases {
            let titles = StatusItemMenu.entries(l: L(lang), todayTokens: 5, todayCost: nil,
                                                floatingPetEnabled: true).compactMap { $0?.title }
            XCTAssertEqual(titles.count, 6, "summary, refresh, dex, settings, floating pet, quit (\(lang))")
            XCTAssertTrue(Set(titles).isDisjoint(with: Set(oldBackViewTitles)), "\(lang): \(titles)")
        }
    }

    func test_GivenTheUISources_WhenScanningCode_ThenSulkAndBackViewSettingAreGone() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let banned = try NSRegularExpression(
            pattern: #"(?i)sulk|\bfacesBack\b|\balwaysFacesBack\b|backViewLabel|toggleBackView|isBackViewOn"#)
        var scanned = 0
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            for (i, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let line = String(raw)
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                if line.contains("\"alwaysFacesBack\"") { continue }   // clearing the stale defaults key is allowed
                if banned.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    offenders.append("\(url.lastPathComponent):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 0)
        XCTAssertEqual(offenders, [])
    }

    // MARK: AC4 stale defaults

    func test_GivenOldDefaultsWithAlwaysFacesBackTrue_WhenTheAppStateOpens_ThenTheRepresentativeIsStillFront() async throws {
        let suite = "nosulk-defaults-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "alwaysFacesBack")
        let usage = UsageStore(autoRefresh: false, defaults: defaults)   // must not crash or read the stale key
        _ = usage
        let store = try await makeStore(defaults: defaults)
        update(store, today: 500, burn: .normal, idle: 10)
        assertFrontRepresentative(store)
    }

    // MARK: AC3 / AC4 dex facing model

    func test_GivenADetailOpened_WhenToggledTwice_ThenFrontBackFrontAndAFreshOpenStartsFront() {
        XCTAssertEqual(DexSpriteFacing.initial, .front)
        XCTAssertEqual(DexSpriteFacing.initial.toggled, .back)
        XCTAssertEqual(DexSpriteFacing.initial.toggled.toggled, .front)
        XCTAssertTrue(DexSpriteFacing.back.isBack)
        XCTAssertFalse(DexSpriteFacing.front.isBack)
    }

    func test_GivenPikachuAndAShinyPikachu_WhenBackIsChosen_ThenTheKeysAreTheBackSpritesOfThatAppearance() {
        let front = DexSpriteFacing.front.cacheKey(speciesID: 25, animated: true, shiny: false, form: nil)
        let back = DexSpriteFacing.back.cacheKey(speciesID: 25, animated: true, shiny: false, form: nil)
        let shinyBack = DexSpriteFacing.back.cacheKey(speciesID: 25, animated: true, shiny: true, form: nil)
        let shinyFront = DexSpriteFacing.front.cacheKey(speciesID: 25, animated: true, shiny: true, form: nil)
        XCTAssertEqual(front, SpriteStore.cacheKey(speciesID: 25, animated: true, shiny: false, form: nil, back: false))
        XCTAssertEqual(back, SpriteStore.cacheKey(speciesID: 25, animated: true, shiny: false, form: nil, back: true))
        XCTAssertEqual(shinyBack, SpriteStore.cacheKey(speciesID: 25, animated: true, shiny: true, form: nil, back: true))
        XCTAssertTrue(back.contains("-back"))
        XCTAssertTrue(shinyBack.contains("-back") && shinyBack.contains("sh"))
        XCTAssertEqual(Set([front, back, shinyBack, shinyFront]).count, 4, "all four sprites are different keys")
        // another species and another form key differ too (a key blind to its arguments would not)
        XCTAssertNotEqual(back, DexSpriteFacing.back.cacheKey(speciesID: 26, animated: true, shiny: false, form: nil))
        XCTAssertNotEqual(back, DexSpriteFacing.back.cacheKey(speciesID: 25, animated: false, shiny: false, form: nil))
    }

    func test_GivenBackRequested_WhenTheBackSpriteIsUnavailable_ThenFrontIsDrawn() {
        XCTAssertEqual(DexSpriteFacing.resolved(requested: .back, backAvailable: true), .back)
        XCTAssertEqual(DexSpriteFacing.resolved(requested: .back, backAvailable: false), .front)
        XCTAssertEqual(DexSpriteFacing.resolved(requested: .front, backAvailable: true), .front)
        XCTAssertEqual(DexSpriteFacing.resolved(requested: .front, backAvailable: false), .front)
    }

    func test_GivenTheServerAnswers404ForSpecies10BackOnly_WhenAskingBackAvailability_ThenOnly10IsUnavailable() async throws {
        openGateBehind(BackSpriteStubProtocol.self)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nosulk-sprites-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = SpriteStore(directory: dir)
        for id in [25, 10] { _ = await store.data(speciesID: id, animated: false, shiny: false, back: true) }
        let available25 = await store.isBackAvailable(speciesID: 25, shiny: false, form: nil)
        let available10 = await store.isBackAvailable(speciesID: 10, shiny: false, form: nil)
        let unknown = await store.isBackAvailable(speciesID: 150, shiny: false, form: nil)
        XCTAssertTrue(available25)
        XCTAssertFalse(available10)
        XCTAssertTrue(unknown, "never asked means not known to be missing")
        XCTAssertFalse(DexSpriteFacing.resolved(requested: .back, backAvailable: available10).isBack)
        XCTAssertTrue(DexSpriteFacing.resolved(requested: .back, backAvailable: available25).isBack)
    }

    func test_GivenTheNewLabels_WhenReadInEveryLanguage_ThenTheyAreFilledAndDistinctFromBackNavigation() {
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertFalse(l.dexFacingFront.isEmpty, "\(lang)")
            XCTAssertFalse(l.dexFacingBack.isEmpty, "\(lang)")
            XCTAssertNotEqual(l.dexFacingFront, l.dexFacingBack, "\(lang)")
            XCTAssertNotEqual(l.dexFacingBack, l.back, "the Back navigation button must not double as the toggle (\(lang))")
        }
        XCTAssertEqual(L(.en).dexFacingFront, "Front view")
        XCTAssertEqual(L(.en).dexFacingBack, "Back view")
    }

    // MARK: AC3 mounted detail

    func test_GivenAnOwnedPikachu_WhenTheDetailRenders_ThenTheFrontAndBackLabelsAreDrawn() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nosulk-detail-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        var state = CompanionState()
        state.language = .en
        state.dex = [DexEntry(baseID: 25, finalID: 25, chainOrder: [25], rarity: .common,
                              caughtAt: Date(timeIntervalSince1970: 1_700_000_000), names: [25: ["en": "Pikachu"]])]
        let file = dir.appendingPathComponent("save.json")
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: StubProvider(value: EvoLine(
            baseID: 25, tree: EvoNode(speciesID: 25, children: []), rarity: .common, names: [:])),
            fileURL: file, defaults: UserDefaults(suiteName: "nosulk-\(UUID())")!)
        let species = try XCTUnwrap(store.dexSpecies.first)

        let size = NSSize(width: PopoverMetrics.contentWidth, height: 1600)
        let view = PokemonDetailView(store: store, species: species, onBack: {}, selectedShiny: false,
                                     spriteStore: SpriteStore(directory: dir.appendingPathComponent("sprites")))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close(); SpriteLoader.imageCache.removeAllObjects() }

        // Wait for the page itself (any one of several words it really draws), then require both toggle labels.
        let contextAnchors = ["pikachu", "individual", "speciesdata", "height", "weight"]
        let deadline = ContinuousClock.now + .seconds(10)
        var last: [[String]] = []
        var ready = false
        while ContinuousClock.now < deadline {
            last = try ocr(hosting)
            if contextAnchors.contains(where: { has(last, $0) }) && has(last, "frontview") && has(last, "backview") {
                ready = true
                break
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        XCTAssertTrue(ready, "front/back toggle labels not read; last OCR: \(last.compactMap(\.first))")
    }

    // MARK: AC3 / AC4 drawn pixels (red front, blue back; species 25 has a back sprite, species 10 does not)

    private struct DrawnDetail {
        let host: NSHostingView<AnyView>
        let sprites: SpriteStore
    }

    private func solidPNG(red: Bool) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let color = NSColor(deviceRed: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1)
        for y in 0..<96 { for x in 0..<96 { rep.setColor(color, atX: x, y: y) } }
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    /// Detail of `id` (25 or 10). Both have a red front PNG on disk; only 25 has a blue back PNG on disk,
    /// and the stub answers 404 for every network sprite (10's back, every GIF), so 10's back is confirmed missing.
    private func drawnDetail(id: Int, facing: DexSpriteFacing) async throws -> DrawnDetail {
        openGateBehind(BackSpriteStubProtocol.self)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nosulk-drawn-\(UUID())")
        let spriteDir = dir.appendingPathComponent("sprites")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        for sid in [25, 10] { try solidPNG(red: true).write(to: spriteDir.appendingPathComponent("\(sid)-s.png")) }
        try solidPNG(red: false).write(to: spriteDir.appendingPathComponent("25-back-s.png"))
        var state = CompanionState()
        state.language = .en
        state.dex = [25, 10].map { sid in
            DexEntry(baseID: sid, finalID: sid, chainOrder: [sid], rarity: .common,
                     caughtAt: Date(timeIntervalSince1970: 1_700_000_000), names: [sid: ["en": "Mon\(sid)"]])
        }
        let file = dir.appendingPathComponent("save.json")
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: StubProvider(value: EvoLine(
            baseID: id, tree: EvoNode(speciesID: id, children: []), rarity: .common, names: [:])),
            fileURL: file, defaults: UserDefaults(suiteName: "nosulk-\(UUID())")!)
        let species = try XCTUnwrap(store.dexSpecies.first { $0.id == id })
        let sprites = SpriteStore(directory: spriteDir)
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 900)
        let view = PokemonDetailView(store: store, species: species, onBack: {}, selectedShiny: false,
                                     spriteStore: sprites, facing: facing)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let hosting = NSHostingView(rootView: AnyView(view))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close(); SpriteLoader.imageCache.removeAllObjects() }
        // Let the view's own back-availability task finish (it fetches the static back sprite once).
        let deadline = ContinuousClock.now + .seconds(5)
        let backExpected = id == 25
        while ContinuousClock.now < deadline {
            let known = await sprites.isBackAvailable(speciesID: id, shiny: false, form: nil)
            if known == backExpected { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(800))
        return DrawnDetail(host: hosting, sprites: sprites)
    }

    private func bitmap(_ host: NSView) throws -> NSBitmapImageRep {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        return bitmap
    }

    /// (pure red pixels, pure blue pixels) of the whole 2x capture; the 104pt sprite is ~43k pixels.
    private func redBlueCounts(_ b: NSBitmapImageRep) -> (red: Int, blue: Int) {
        var red = 0, blue = 0
        let data = b.bitmapData!
        for y in 0..<b.pixelsHigh {
            for x in 0..<b.pixelsWide {
                let p = data + y * b.bytesPerRow + x * b.samplesPerPixel
                let (r, g, bl) = (Int(p[0]), Int(p[1]), Int(p[2]))
                if r > 180, g < 100, bl < 100 { red += 1 }
                if bl > 180, r < 100, g < 100 { blue += 1 }
            }
        }
        return (red, blue)
    }

    /// Darkest ink (0 black ... 1 white) inside the OCR box of the label containing `anchor`.
    private func labelInk(_ b: NSBitmapImageRep, anchor: String) throws -> Double {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(b.cgImage))
        let hit = try XCTUnwrap(results.first { r in
            r.topCandidates(10).contains { $0.string.replacingOccurrences(of: " ", with: "").lowercased().contains(anchor) }
        }, "label \(anchor) not read")
        let box = hit.boundingBox
        let x0 = Int(box.minX * CGFloat(b.pixelsWide)), x1 = Int(box.maxX * CGFloat(b.pixelsWide))
        let y0 = Int((1 - box.maxY) * CGFloat(b.pixelsHigh)), y1 = Int((1 - box.minY) * CGFloat(b.pixelsHigh))
        var darkest = 1.0
        for y in y0..<y1 { for x in x0..<x1 {
            let c = b.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)
            darkest = min(darkest, Double(c?.brightnessComponent ?? 1))
        } }
        return darkest
    }

    func test_GivenASpeciesWithAFrontAndABackSprite_WhenTheDetailRendersFrontAndBack_ThenTheBigSpriteIsRedThenBlue() async throws {
        let front = try await drawnDetail(id: 25, facing: .initial)
        let frontCounts = redBlueCounts(try bitmap(front.host))
        XCTAssertGreaterThan(frontCounts.red, 20_000, "front facing draws the red front sprite: \(frontCounts)")
        XCTAssertLessThan(frontCounts.blue, 100, "no blue back sprite when facing front: \(frontCounts)")

        let back = try await drawnDetail(id: 25, facing: .back)
        let backCounts = redBlueCounts(try bitmap(back.host))
        XCTAssertGreaterThan(backCounts.blue, 20_000, "back facing draws the blue back sprite: \(backCounts)")
        XCTAssertLessThan(backCounts.red, 100, "no red front sprite when facing back: \(backCounts)")
    }

    func test_GivenASpeciesWhoseBackSpriteIs404_WhenTheDetailRenders_ThenBackViewIsGreyedAndTheFrontSpriteIsDrawnEvenWhenBackIsRequested() async throws {
        let withBack = try await drawnDetail(id: 25, facing: .initial)
        let without = try await drawnDetail(id: 10, facing: .initial)
        let missingRequested = try await drawnDetail(id: 10, facing: .back)
        let availableCheck = await without.sprites.isBackAvailable(speciesID: 10, shiny: false, form: nil)
        XCTAssertFalse(availableCheck, "precondition: species 10's back sprite is confirmed missing")

        let inkWithBack = try labelInk(try bitmap(withBack.host), anchor: "backview")
        let inkWithout = try labelInk(try bitmap(without.host), anchor: "backview")
        XCTAssertGreaterThan(inkWithout, inkWithBack + 0.2,
                             "Back view greyed when missing (ink \(inkWithout)), dark when available (ink \(inkWithBack))")
        // the Front view control stays enabled in both: its ink matches
        let frontInk = try labelInk(try bitmap(without.host), anchor: "frontview")
        XCTAssertLessThan(frontInk, inkWithout - 0.2, "Front view stays dark next to the greyed Back view")

        let counts = redBlueCounts(try bitmap(missingRequested.host))
        XCTAssertGreaterThan(counts.red, 20_000, "back requested but missing: the red front sprite is drawn: \(counts)")
        XCTAssertLessThan(counts.blue, 100, "\(counts)")
    }

    // MARK: AC3 shiny and form sprites in the detail (four distinct colours, nothing 404s except where stated)

    private typealias RGB = (r: UInt8, g: UInt8, b: UInt8)
    private let cRed: RGB = (255, 0, 0), cBlue: RGB = (0, 0, 255), cMagenta: RGB = (255, 0, 255), cCyan: RGB = (0, 255, 255)

    private func solidPNG(_ c: RGB) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let color = NSColor(deviceRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
        for y in 0..<96 { for x in 0..<96 { rep.setColor(color, atX: x, y: y) } }
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func count(_ b: NSBitmapImageRep, _ c: RGB) -> Int {
        var n = 0
        let data = b.bitmapData!
        for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide {
            let p = data + y * b.bytesPerRow + x * b.samplesPerPixel
            if abs(Int(p[0]) - Int(c.r)) < 55, abs(Int(p[1]) - Int(c.g)) < 55, abs(Int(p[2]) - Int(c.b)) < 55 { n += 1 }
        } }
        return n
    }

    /// Every network sprite is 404, so only the seeded files exist.
    private final class AllMissingProtocol: URLProtocol, @unchecked Sendable {
        // pokeapi.co: the detail asks for form names, which are not under test; the stub answers 404 so nothing leaves.
    override class func canInit(with request: URLRequest) -> Bool { ["raw.githubusercontent.com", "pokeapi.co"].contains(request.url?.host) }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data())
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// Detail of `speciesID` owning `entries`; `files` maps a cache file name (`25-shs`) to its colour.
    private func drawnCustom(speciesID: Int, entries: [DexEntry], files: [String: RGB], selectedShiny: Bool,
                             facing: DexSpriteFacing, shinyBackMissing: Bool) async throws -> NSHostingView<AnyView> {
        openGateBehind(AllMissingProtocol.self)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nosulk-custom-\(UUID())")
        let spriteDir = dir.appendingPathComponent("sprites")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        for (name, c) in files { try solidPNG(c).write(to: spriteDir.appendingPathComponent("\(name).png")) }
        var state = CompanionState()
        state.language = .en
        state.dex = entries
        let file = dir.appendingPathComponent("save.json")
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: StubProvider(value: EvoLine(
            baseID: speciesID, tree: EvoNode(speciesID: speciesID, children: []), rarity: .common, names: [:])),
            fileURL: file, defaults: UserDefaults(suiteName: "nosulk-\(UUID())")!)
        let species = try XCTUnwrap(store.formSpecies(speciesID: speciesID).first ?? store.dexSpecies.first { $0.id == speciesID })
        let sprites = SpriteStore(directory: spriteDir)
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 900)
        let view = PokemonDetailView(store: store, species: species, onBack: {}, selectedShiny: selectedShiny,
                                     spriteStore: sprites, facing: facing)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let hosting = NSHostingView(rootView: AnyView(view))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close(); SpriteLoader.imageCache.removeAllObjects() }
        if shinyBackMissing {
            let deadline = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < deadline {
                if await !sprites.isBackAvailable(speciesID: speciesID, shiny: true, form: nil) { break }
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        try await Task.sleep(for: .milliseconds(800))
        return hosting
    }

    private func pikachuEntries() -> [DexEntry] {
        [false, true].map { shiny in
            DexEntry(baseID: 25, finalID: 25, chainOrder: [25], rarity: .common,
                     caughtAt: Date(timeIntervalSince1970: 1_700_000_000), isShiny: shiny, names: [25: ["en": "Pikachu"]])
        }
    }

    func test_GivenAShinyIndividualWithAllFourSprites_WhenTheDetailRendersFrontAndBack_ThenTheShinySpritesAreDrawn() async throws {
        let files = ["25-s": cRed, "25-back-s": cBlue, "25-shs": cMagenta, "25-back-shs": cCyan]
        let front = try bitmap(try await drawnCustom(speciesID: 25, entries: pikachuEntries(), files: files,
                                                     selectedShiny: true, facing: .initial, shinyBackMissing: false))
        XCTAssertGreaterThan(count(front, cMagenta), 20_000, "shiny front is magenta")
        XCTAssertLessThan(count(front, cRed) + count(front, cBlue) + count(front, cCyan), 100)

        let back = try bitmap(try await drawnCustom(speciesID: 25, entries: pikachuEntries(), files: files,
                                                    selectedShiny: true, facing: .back, shinyBackMissing: false))
        XCTAssertGreaterThan(count(back, cCyan), 20_000, "shiny back is cyan")
        XCTAssertLessThan(count(back, cRed) + count(back, cBlue) + count(back, cMagenta), 100)

        let normalBack = try bitmap(try await drawnCustom(speciesID: 25, entries: pikachuEntries(), files: files,
                                                          selectedShiny: false, facing: .back, shinyBackMissing: false))
        XCTAssertGreaterThan(count(normalBack, cBlue), 20_000, "normal back is blue")
        XCTAssertLessThan(count(normalBack, cCyan) + count(normalBack, cMagenta), 100)
    }

    func test_GivenAFormIndividual_WhenTheDetailRendersFrontAndBack_ThenTheFormSpritesAreDrawnNotTheDefaultFormOnes() async throws {
        // Shaymin Sky: files `492-sky-*`; the default Land form (`492-*`) gets other colours.
        let entry = DexEntry(baseID: 492, finalID: 492, chainOrder: [492], rarity: .common,
                             caughtAt: Date(timeIntervalSince1970: 1_700_000_000), form: PokemonForm("sky"))
        let files = ["492-sky-s": cMagenta, "492-sky-back-s": cCyan, "492-s": cRed, "492-back-s": cBlue]
        let front = try bitmap(try await drawnCustom(speciesID: 492, entries: [entry], files: files,
                                                     selectedShiny: false, facing: .initial, shinyBackMissing: false))
        XCTAssertGreaterThan(count(front, cMagenta), 20_000, "Sky front is magenta")
        XCTAssertLessThan(count(front, cRed) + count(front, cBlue), 100)
        let back = try bitmap(try await drawnCustom(speciesID: 492, entries: [entry], files: files,
                                                    selectedShiny: false, facing: .back, shinyBackMissing: false))
        XCTAssertGreaterThan(count(back, cCyan), 20_000, "Sky back is cyan")
        XCTAssertLessThan(count(back, cRed) + count(back, cBlue), 100)
    }

    func test_GivenASpeciesWithANormalBackButNoShinyBack_WhenTheDetailRendersShinyAndNormal_ThenBackViewIsGreyedOnlyForShiny() async throws {
        // 25-back-shs is absent (the stub 404s it): the shiny back is confirmed missing, the normal back is on disk.
        let files = ["25-s": cRed, "25-back-s": cBlue, "25-shs": cMagenta]
        let shinyHost = try await drawnCustom(speciesID: 25, entries: pikachuEntries(), files: files,
                                              selectedShiny: true, facing: .back, shinyBackMissing: true)
        let shiny = try bitmap(shinyHost)
        XCTAssertGreaterThan(count(shiny, cMagenta), 20_000, "shiny back requested but missing: shiny front is drawn")
        XCTAssertLessThan(count(shiny, cBlue) + count(shiny, cRed), 100)
        let normal = try bitmap(try await drawnCustom(speciesID: 25, entries: pikachuEntries(), files: files,
                                                      selectedShiny: false, facing: .initial, shinyBackMissing: false))
        let inkShiny = try labelInk(shiny, anchor: "backview")
        let inkNormal = try labelInk(normal, anchor: "backview")
        XCTAssertGreaterThan(inkShiny, inkNormal + 0.2,
                             "Back view greyed for the shiny (ink \(inkShiny)), enabled for the normal (ink \(inkNormal))")
    }

    private func has(_ readings: [[String]], _ anchor: String) -> Bool {
        readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").lowercased().contains(anchor) } }
    }

    /// Fixed 2x capture (defect-log: OCR reads pixels, so the density is pinned, not the screen's).
    private func ocr(_ host: NSView) throws -> [[String]] {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
        return results.map { $0.topCandidates(10).map(\.string) }
    }
}

/// Catch-all registered BEFORE the stub (URLProtocol consults the latest registration first): anything the
/// stub does not claim lands here, fails, and is recorded, so an open gate can never reach the real network.
private final class UnstubbedRequestGuard: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [URL] = []
    static var requests: [URL] { lock.withLock { seen } }
    static func reset() { lock.withLock { seen = [] } }
    override class func canInit(with request: URLRequest) -> Bool { ["http", "https"].contains(request.url?.scheme) }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if let url = request.url { Self.lock.withLock { Self.seen.append(url) } }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}

/// Answers sprite URLs per argument: species 25's back sprite exists, species 10's does not (404).
private final class BackSpriteStubProtocol: URLProtocol, @unchecked Sendable {
    // pokeapi.co: the detail asks for form names, which are not under test; the stub answers 404 so nothing leaves.
    override class func canInit(with request: URLRequest) -> Bool { ["raw.githubusercontent.com", "pokeapi.co"].contains(request.url?.host) }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let found = url.path.hasSuffix("/25.png") && url.path.contains("/back/")
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])
        let response = HTTPURLResponse(url: url, statusCode: found ? 200 : 404, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: found ? png : Data())
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
