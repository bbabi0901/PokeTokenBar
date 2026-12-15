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

    func test_GivenKantoAndJohtoSpeciesRendered_WhenRegionSetToJohtoThenCleared_ThenOnlyJohtoShownThenBothShown() async throws {
        let (root, navigation) = try mount()
        try await waitUntil("both species visible", in: root) { $0.shows("Maple") && $0.shows("Willow") }

        navigation.dexRegion = .johto
        try await waitUntil("Willow visible, Maple hidden", in: root) { $0.shows("Willow") && !$0.shows("Maple") }

        navigation.dexRegion = nil
        try await waitUntil("both species visible again", in: root) { $0.shows("Maple") && $0.shows("Willow") }
    }

    func test_GivenSpeciesRendered_WhenRegionWithNoSpeciesSelected_ThenNothingShownAndClearingRestores() async throws {
        let (root, navigation) = try mount()
        try await waitUntil("both species visible", in: root) { $0.shows("Maple") && $0.shows("Willow") }

        navigation.dexRegion = .hoenn   // no registered species in 252...386
        // The empty-result "Reset filters" button (shows() ignores spaces) is drawn only once the grid is empty,
        // so a blank or unread frame cannot satisfy the two absences.
        try await waitUntil("neither species visible", in: root) {
            $0.shows("Resetfilters") && !$0.shows("Maple") && !$0.shows("Willow")
        }

        navigation.dexRegion = nil
        try await waitUntil("both species visible again", in: root) { $0.shows("Maple") && $0.shows("Willow") }
    }

    // MARK: Hosting and OCR

    private func mount() throws -> (NSView, PopoverNavigation) {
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
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: OfflineProvider(), fileURL: file)
        let navigation = PopoverNavigation()
        navigation.tab = .collection

        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let hosting = NSHostingView(rootView: CollectionView(store: store, navigation: navigation)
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
        func shows(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "") == text } }
        }
    }

    private func read(_ host: NSView) throws -> Seen {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: XCTUnwrap(bitmap.cgImage)).perform([request])
        return Seen(readings: request.results?.map { $0.topCandidates(10).map(\.string) } ?? [])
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
