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

/// The Pokédex region filter lives on `PopoverNavigation` (`dexRegion`, `toggleDexRegion(_:)`), so tests
/// change it directly instead of injecting synthetic mouse events into an off-screen window.
@MainActor
final class DexRegionFilterScenarioTests: XCTestCase {
    // MARK: State (AC1, AC3)

    func test_GivenNoRegionFilter_WhenJohtoChosenTwice_ThenSelectedThenCleared() {
        let navigation = PopoverNavigation()
        XCTAssertNil(navigation.dexRegion)
        navigation.toggleDexRegion(.johto)
        XCTAssertEqual(navigation.dexRegion, .johto)
        navigation.toggleDexRegion(.johto)
        XCTAssertNil(navigation.dexRegion)
    }

    func test_GivenKantoSelected_WhenJohtoChosen_ThenSelectionReplacedByJohto() {
        let navigation = PopoverNavigation()
        navigation.toggleDexRegion(.kanto)
        navigation.toggleDexRegion(.johto)
        XCTAssertEqual(navigation.dexRegion, .johto)
    }

    func test_GivenJohtoSelected_WhenNavigationReset_ThenNoRegionSelected() {
        let navigation = PopoverNavigation()
        navigation.dexRegion = .johto
        navigation.reset()
        XCTAssertNil(navigation.dexRegion)
    }

    // MARK: Rendered collection (AC2, AC4)

    func test_GivenKantoAndJohtoSpeciesOwned_WhenRegionSetToJohtoThenCleared_ThenFirstPageOfEachRangeThenBackToNumberOne() async throws {
        let (root, navigation) = try mount()
        // Unfiltered page 1 is #1...#16: Maple (#1) is on it, Willow (#152) is ten pages away.
        try await waitUntil("Maple visible, Willow not on page 1", in: root) { $0.shows("Maple") && !$0.showsTop("Willow") }

        navigation.dexRegion = .johto   // first Johto page is #152...#167
        try await waitUntil("Willow visible, Maple hidden", in: root) { $0.shows("Willow") && !$0.showsTop("Maple") }

        navigation.dexRegion = nil
        try await waitUntil("Maple visible again, Willow gone", in: root) { $0.shows("Maple") && !$0.showsTop("Willow") }
    }

    func test_GivenNoSpeciesOwnedInHoenn_WhenHoennSelectedThenCleared_ThenHoennGridWithoutNamesThenBackToNumberOne() async throws {
        let (root, navigation) = try mount()
        try await waitUntil("unfiltered grid with Maple", in: root) { $0.shows("Maple") && !$0.shows("#252") }

        navigation.dexRegion = .hoenn   // #252...#386 = 135 cells = 9 pages, none owned
        // The missing cell's number "#252" is drawn only for the Hoenn grid (OCR reads it exactly; the pager
        // is clipped out of the frame), so a blank or unread frame cannot satisfy the two absences.
        try await waitUntil("Hoenn grid shown, no owned name", in: root) {
            $0.shows("#252") && !$0.showsTop("Maple") && !$0.showsTop("Willow")
        }

        navigation.dexRegion = nil
        try await waitUntil("Maple visible again", in: root) { $0.shows("Maple") && !$0.shows("#252") }
    }

    func test_GivenTwoSpeciesOwned_WhenUnfilteredGridRenders_ThenHeaderReadsTwoOf1025() async throws {
        let (root, _) = try mount()
        try await waitUntil("header count 2 / 1025", in: root) { $0.contains("2/1025") }
    }

    /// Owned: #1 (one form), #201 as two Unown forms, #1026 (outside 1...1025). Counting split forms gives 3 or 4,
    /// counting cells with #1026 gives 3; only "one per species within 1...1025" gives 2.
    func test_GivenOwned1And201TwoFormsAnd1026_WhenUnfilteredGridRenders_ThenHeaderReadsTwoOf1025NotThreeOrFour() async throws {
        func owned(_ id: Int, _ name: String, form: PokemonForm? = nil) -> DexEntry {
            DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common, caughtAt: Date(),
                     names: [id: ["en": name]], form: form)
        }
        let (root, _) = try mount(dex: [owned(1, "Maple"), owned(201, "Unown", form: .b),
                                     owned(201, "Unown", form: .q), owned(1026, "Obstagoon")])
        try await waitUntil("header 2 / 1025 and not 3 or 4", in: root) {
            $0.contains("2/1025") && !$0.containsTop("3/1025") && !$0.containsTop("4/1025")
        }
    }

    // MARK: Hosting and OCR

    private func mount(dex: [DexEntry]? = nil) throws -> (NSView, PopoverNavigation) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dex-region-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = [
            DexEntry(baseID: 1, finalID: 1, chainOrder: [1], rarity: .common,
                     caughtAt: Date(), names: [1: ["en": "Maple"]]),
            DexEntry(baseID: 152, finalID: 152, chainOrder: [152], rarity: .common,
                     caughtAt: Date(), names: [152: ["en": "Willow"]]),
        ]
        if let dex { state.dex = dex }
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: OfflineProvider(), fileURL: file)
        // Sprites come from an isolated directory (undecodable files for the pages shown), never the network.
        let spriteDir = FileManager.default.temporaryDirectory.appendingPathComponent("dex-region-sprites-\(UUID())")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: spriteDir) }
        for number in Array(1...16) + Array(152...167) + Array(252...267) {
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

    /// Recognized text, as Vision's top readings per observation.
    private struct Seen {
        let readings: [[String]]
        func contains(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").contains(text) } }
        }
        /// First candidate only, for absence checks (lower candidates are partial misreads).
        func showsTop(_ text: String) -> Bool {
            readings.contains { $0.first?.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "") == text }
        }
        func containsTop(_ text: String) -> Bool {
            readings.contains { $0.first?.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").contains(text) == true }
        }
        func shows(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "") == text } }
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

    /// Polls up to 5s: SwiftUI renders a state change a run-loop turn or two later, so a single read
    /// right after the change would pass or fail on a stale frame.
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
