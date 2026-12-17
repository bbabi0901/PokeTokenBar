import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

private struct OfflineProvider: PokeProviding, PokemonDetailProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
}

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // PokeTokenBarTests
    .deletingLastPathComponent()   // Tests
    .deletingLastPathComponent()   // repo root

/// Interface these tests fix (implemented in Core/ and UI/PopoverView.swift):
///   enum DexOwnership: CaseIterable { case all, owned, missing }          // chips: All / Owned / Not owned
///   CompanionStore.dexCells(query:ownership:shinyOnly:region:sort:) -> [DexCell]   // no rarity parameter
///   PopoverNavigation.dexOwnership: DexOwnership                           // default .all, read/write
///   PopoverNavigation.resetDexFilters()                                    // dexRegion = nil, dexOwnership = .all
///   PopoverNavigation: dexOwnership = .all when tab leaves .collection, showSettings / showingRecap becomes true, reset()
///   Chip counts come from the existing `CompanionStore.nationalDexProgress` (owned, total).
@MainActor
final class PokedexOwnedFilterScenarioTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func entry(_ id: Int, _ name: String, shiny: Bool = false, form: PokemonForm? = nil) -> DexEntry {
        DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common, caughtAt: now,
                 isShiny: shiny, names: [id: ["en": name]], form: form)
    }

    private func makeStore(_ dex: [DexEntry]) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dex-owned-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        var state = CompanionState()
        state.dex = dex
        state.language = .en
        try? JSONEncoder().encode(state).write(to: url)
        return CompanionStore(provider: OfflineProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 42))
    }

    /// #1, #25 (shiny), #152.
    private func baseDex() -> [DexEntry] {
        [entry(1, "Bulbasaur"), entry(25, "Pikachu", shiny: true), entry(152, "Chikorita")]
    }

    private func cells(_ store: CompanionStore, query: String = "", ownership: DexOwnership, shinyOnly: Bool = false,
                       region: PokedexRegion? = nil, sort: CompanionStore.DexSortOption = .numberAsc) -> [DexCell] {
        store.dexCells(query: query, ownership: ownership, type: nil, shinyOnly: shinyOnly, region: region, sort: sort)
    }

    private func numbers(_ cells: [DexCell]) -> [Int] { cells.map(\.number) }

    // MARK: AC1

    func test_GivenOwned1And25ShinyAnd152_WhenOwnershipAll_Then1025CellsAsBefore() {
        let result = cells(makeStore(baseDex()), ownership: .all)
        XCTAssertEqual(numbers(result), Array(1...1025))
        XCTAssertEqual(result.filter(\.isOwned).map(\.number), [1, 25, 152])
    }

    func test_GivenSameOwnedPlusOutOfRange1026_WhenOwnershipAll_Then1026CellsWith1026Last() {
        let result = cells(makeStore(baseDex() + [entry(1026, "Obstagoon")]), ownership: .all)
        XCTAssertEqual(result.count, 1026)
        XCTAssertEqual(result.last, .owned(id: 1026, collectionID: "1026", isShiny: false))
    }

    // MARK: AC2

    func test_GivenSameOwnedPlus1026_WhenOwnershipOwned_ThenOnlyOwnedCellsInNumberOrderIncluding1026() {
        let result = cells(makeStore(baseDex() + [entry(1026, "Obstagoon")]), ownership: .owned)
        XCTAssertEqual(result, [.owned(id: 1, collectionID: "1", isShiny: false),
                                .owned(id: 25, collectionID: "25", isShiny: true),
                                .owned(id: 152, collectionID: "152", isShiny: false),
                                .owned(id: 1026, collectionID: "1026", isShiny: false)])
    }

    func test_GivenSameOwnedPlus1026_WhenOwnershipOwnedAndJohto_ThenOnly152() {
        let result = cells(makeStore(baseDex() + [entry(1026, "Obstagoon")]), ownership: .owned, region: .johto)
        XCTAssertEqual(result, [.owned(id: 152, collectionID: "152", isShiny: false)])
    }

    func test_GivenOwned7And9AndTwoUnownForms_WhenOwnershipOwnedNumberDescending_ThenOneCellPerSpeciesDescending() {
        let store = makeStore([entry(7, "Squirtle"), entry(9, "Blastoise"),
                               entry(201, "Unown", form: .b), entry(201, "Unown", form: .q)])
        XCTAssertEqual(numbers(cells(store, ownership: .owned, sort: .numberDesc)), [201, 9, 7])
    }

    // MARK: AC3

    func test_GivenOwned1And25And152_WhenOwnershipMissing_Then1022MissingCellsFrom2Without25And152() {
        let result = cells(makeStore(baseDex()), ownership: .missing)
        XCTAssertEqual(result.count, 1022)
        XCTAssertTrue(result.allSatisfy { !$0.isOwned })
        XCTAssertEqual(result.first, .missing(number: 2))
        XCTAssertEqual(numbers(result), (1...1025).filter { ![1, 25, 152].contains($0) })
    }

    func test_GivenSameOwned_WhenOwnershipMissingAndKanto_Then149CellsWithout1And25() {
        let result = cells(makeStore(baseDex()), ownership: .missing, region: .kanto)
        XCTAssertEqual(result.count, 149)
        XCTAssertEqual(numbers(result), (1...151).filter { ![1, 25].contains($0) })
    }

    func test_GivenOwned10And20_WhenOwnershipMissingAndJohto_ThenAll100JohtoCellsBecauseNoneOwnedThere() {
        let result = cells(makeStore([entry(10, "Caterpie"), entry(20, "Raticate")]), ownership: .missing, region: .johto)
        XCTAssertEqual(numbers(result), Array(152...251))
    }

    // MARK: AC4

    func test_GivenSameOwned_WhenMissingAndShinyOnly_ThenNoCells() {
        XCTAssertTrue(cells(makeStore(baseDex()), ownership: .missing, shinyOnly: true).isEmpty)
    }

    func test_GivenSameOwned_WhenMissingAndNameSearchPika_ThenNoCells() {
        XCTAssertTrue(cells(makeStore(baseDex()), query: "pika", ownership: .missing).isEmpty)
    }

    func test_GivenSameOwned_WhenMissingAndSearchHash1025_ThenOnlyMissing1025() {
        XCTAssertEqual(cells(makeStore(baseDex()), query: "#1025", ownership: .missing), [.missing(number: 1025)])
    }

    /// "#2" is a substring rule (#2, #12, #20...#29, #200...), so the result is every missing number whose "#n" contains it.
    func test_GivenSameOwned_WhenMissingAndSearchHash2_ThenMissing2IsInAndOwned25And152AreOut() {
        let result = cells(makeStore(baseDex()), query: "#2", ownership: .missing)
        XCTAssertEqual(numbers(result), (1...1025).filter { "#\($0)".contains("#2") && ![25].contains($0) })
        XCTAssertTrue(result.contains(.missing(number: 2)))
        XCTAssertTrue(result.allSatisfy { !$0.isOwned })
    }

    // MARK: AC5 (counts come from nationalDexProgress)

    func test_GivenOwned1And201TwoFormsAnd1026_WhenReadingProgress_ThenOwned2AndMissing1023() {
        let p = makeStore([entry(1, "Maple"), entry(201, "Unown", form: .b),
                           entry(201, "Unown", form: .q), entry(1026, "Obstagoon")]).nationalDexProgress
        XCTAssertEqual(p.owned, 2)
        XCTAssertEqual(p.total - p.owned, 1023)
    }

    func test_GivenThreePlainOwned_WhenReadingProgress_ThenOwned3AndMissing1022() {
        let p = makeStore(baseDex()).nationalDexProgress
        XCTAssertEqual(p.owned, 3)
        XCTAssertEqual(p.total - p.owned, 1022)
    }

    // MARK: AC6 (lifetime on PopoverNavigation)

    func test_GivenNewNavigation_WhenReadingOwnership_ThenAll() {
        XCTAssertEqual(PopoverNavigation().dexOwnership, .all)
    }

    func test_GivenOwnershipMissingAndRegionJohto_WhenResetDexFilters_ThenAllAndNoRegion() {
        let navigation = PopoverNavigation()
        navigation.dexOwnership = .missing
        navigation.dexRegion = .johto
        navigation.resetDexFilters()
        XCTAssertEqual(navigation.dexOwnership, .all)
        XCTAssertNil(navigation.dexRegion)
    }

    func test_GivenOwnershipMissing_WhenTabChangesToHome_ThenAll() {
        let navigation = PopoverNavigation()
        navigation.tab = .collection
        navigation.dexOwnership = .missing
        navigation.tab = .home
        XCTAssertEqual(navigation.dexOwnership, .all)
    }

    func test_GivenOwnershipMissing_WhenSettingsOpened_ThenAll() {
        let navigation = PopoverNavigation()
        navigation.dexOwnership = .missing
        navigation.showSettings = true
        XCTAssertEqual(navigation.dexOwnership, .all)
    }

    func test_GivenOwnershipOwned_WhenRecapOpened_ThenAll() {
        let navigation = PopoverNavigation()
        navigation.dexOwnership = .owned
        navigation.showingRecap = true
        XCTAssertEqual(navigation.dexOwnership, .all)
    }

    func test_GivenOwnershipMissing_WhenNavigationReset_ThenAll() {
        let navigation = PopoverNavigation()
        navigation.dexOwnership = .missing
        navigation.reset()
        XCTAssertEqual(navigation.dexOwnership, .all)
    }

    func test_GivenOwnershipMissing_WhenGoingToTheBoxTabAndBack_ThenAll() {
        let navigation = PopoverNavigation()
        navigation.tab = .collection
        navigation.dexOwnership = .missing
        navigation.tab = .box
        XCTAssertEqual(navigation.dexOwnership, .all)
        navigation.tab = .collection
        XCTAssertEqual(navigation.dexOwnership, .all)
    }

    func test_GivenOwnershipOwned_WhenDetailOpenedAndClosed_ThenStillOwned() {
        let navigation = PopoverNavigation()
        navigation.tab = .collection
        navigation.dexOwnership = .owned
        navigation.dexDetailCollectionID = "1"
        navigation.dexDetailCollectionID = nil
        XCTAssertEqual(navigation.dexOwnership, .owned)
    }

    // MARK: AC7 (no rarity filter; the dexCells call above compiling without `rarity:` is the other half)

    func test_GivenUISources_WhenSearchingForSelectedRarity_ThenNoneContainIt() throws {
        let ui = repoRoot.appendingPathComponent("Sources/PokeTokenBar/UI")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: ui, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty, "the scan must find the UI sources")
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(text.contains("selectedRarity"), "\(file.lastPathComponent) still has the rarity filter state")
        }
    }

    // MARK: AC8 (failure path)

    func test_GivenAll1025Owned_WhenOwnershipMissing_ThenNoCellsAndChipCountZero() {
        let store = makeStore((1...1025).map { entry($0, "Mon\($0)") })
        XCTAssertTrue(cells(store, ownership: .missing).isEmpty)
        let p = store.nationalDexProgress
        XCTAssertEqual(p.total - p.owned, 0)
        XCTAssertEqual(cells(store, ownership: .owned).count, 1025)
    }

    func test_GivenNothingOwned_WhenOwnershipOwned_ThenNoCells() {
        XCTAssertTrue(cells(makeStore([]), ownership: .owned).isEmpty)
    }

    // MARK: Rendered collection (the view uses the verdicts)

    /// Chip text is an assumption until the view exists: English chips read "Owned 2" / "Not owned 1,023".
    func test_GivenOwned1And201TwoFormsAnd1026_WhenRenderedWithoutFilter_ThenChipsReadOwned2AndNotOwned1023() async throws {
        let (root, _) = try mount(dex: [entry(1, "Maple"), entry(201, "Unown", form: .b),
                                        entry(201, "Unown", form: .q), entry(1026, "Obstagoon")])
        try await waitUntil("Owned 2 and 1023 chips (OCR commas are stripped), no 3/4/646", in: root) {
            $0.contains("Owned2") && $0.contains("1023")
                && !$0.contains("Owned3") && !$0.contains("Owned4") && !$0.contains("646")
        }
    }

    func test_GivenOwned1And152_WhenOwnershipOwnedThenMissingThenAll_ThenViewShowsMatchingCells() async throws {
        let (root, navigation) = try mount(dex: [entry(1, "Maple"), entry(152, "Willow")])
        try await waitUntil("unfiltered: Maple and #2", in: root) { $0.shows("Maple") && $0.shows("#2") }

        navigation.dexOwnership = .owned
        try await waitUntil("owned only: both names, no #2", in: root) {
            $0.shows("Maple") && $0.shows("Willow") && !$0.showsTop("#2") && !$0.shows("#3")
        }

        navigation.dexOwnership = .missing
        try await waitUntil("not owned: #2 and #17 on page 1, no Maple", in: root) {
            $0.shows("#2") && $0.showsTop("#17") && !$0.shows("Maple")
        }

        navigation.dexOwnership = .all
        try await waitUntil("all: Maple and #2 again", in: root) { $0.shows("Maple") && $0.shows("#2") }
    }

    // MARK: Hosting and OCR

    private func mount(dex: [DexEntry]) throws -> (NSView, PopoverNavigation) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dex-owned-view-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = dex
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: OfflineProvider(), fileURL: file)
        let spriteDir = FileManager.default.temporaryDirectory.appendingPathComponent("dex-owned-sprites-\(UUID())")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: spriteDir) }
        for number in Array(1...40) + Array(152...167) {
            try Data("not a png".utf8).write(to: spriteDir.appendingPathComponent(
                SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png"))
        }
        let navigation = PopoverNavigation()
        navigation.tab = .collection

        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let hosting = NSHostingView(rootView: CollectionView(store: store, navigation: navigation, spriteStore: SpriteStore(directory: spriteDir))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .environment(\.colorScheme, .light))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.orderFront(nil)
        addTeardownBlock { @MainActor in
            window.close()
            SpriteLoader.imageCache.removeAllObjects()
        }
        return (hosting, navigation)
    }

    private struct Seen {
        let readings: [[String]]
        func contains(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").contains(text) } }
        }
        func shows(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "") == text } }
        }
        /// Only each observation's first candidate: lower candidates are partial misreads (#152 also reads "#2"),
        /// so absence checks must not look at them.
        func showsTop(_ text: String) -> Bool {
            readings.contains { $0.first?.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "") == text }
        }
    }

    private func read(_ host: NSView) throws -> Seen {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
        return Seen(readings: results.map { $0.topCandidates(10).map(\.string) })
    }

    private func waitUntil(_ what: String, in host: NSView, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: (Seen) -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        var seen = Seen(readings: [])
        repeat {
            seen = try read(host)
            if condition(seen) { return }
            try await Task.sleep(for: .milliseconds(50))
        } while ContinuousClock.now < deadline
        XCTFail("Timed out waiting for: \(what). Seen: \(seen.readings)", file: file, line: line)
    }
}
