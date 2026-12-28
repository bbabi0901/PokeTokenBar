import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #137 AC3 / AC4 (D61): the box action row's [Pokédex] button.
//
// Interface these tests assume (see report):
//   extension BoxGrid { @MainActor static func dexTarget(for id: String, in store: CompanionStore) -> String? }
//       // a collectionID for PopoverNavigation.openDexEntry(collectionID:)
//   BoxGridView(store:controller:spriteStore:onLayout:) gains  var onOpenDexEntry: ((String) -> Void)? = nil
//   BoxTabView passes navigation.openDexEntry
//   The button is labeled L.dexTitle and sits left of the existing actions.
// Saves live in temp files; nothing touches the real save.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private struct NoProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class BoxDexButtonScenarioTests: XCTestCase {
    private func mon(_ id: String, path: [Int], planned: [Int]? = nil, disguise: Int? = nil, revealed: Bool = false) -> MonState {
        var m = MonState(baseID: path[0], pathIDs: path, plannedPathIDs: planned ?? path, stageIndex: path.count - 1,
                         usedAtStage: 0, rarity: .common, totalForms: (planned ?? path).count,
                         dittoDisguise: disguise, dittoRevealed: revealed)
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        return m
    }

    /// Party [lead #1] and one box: a second-stage #5 (base #4), a Ditto disguised as #25, a revealed Ditto, and an egg.
    private func store() throws -> CompanionStore {
        var state = CompanionState()
        state.language = .en
        state.party = [PartySlot(id: "lead", mon: mon("lead", path: [1]))]
        state.representativeID = "lead"
        state.boxes = [Box(mons: [mon("stage2", path: [4, 5], planned: [4, 5, 6]),
                                  mon("disguised", path: [25], disguise: 25),
                                  mon("revealed", path: [132], disguise: 25, revealed: true)],
                           eggs: [PartySlot(id: "boxegg", mon: nil, egg: EggState())])]
        let dir = try scratch()
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "box-dex-button-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: NoProvider(), clock: { epoch }, fileURL: file, rng: SeededRNG(seed: 7),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-dex-button-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    // MARK: AC3 / AC4 - the target

    func test_Given_ABoxedPokemonAtItsSecondStage_When_ItsDexTargetIsOpened_Then_ThePokedexTabShowsThatStageNotTheBase() throws {
        let nav = PopoverNavigation()
        nav.tab = .box
        let target = try XCTUnwrap(BoxGrid.dexTarget(for: "stage2", in: try store()))
        nav.openDexEntry(collectionID: target)
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.dexDetailCollectionID, "5")
    }

    func test_Given_ADisguisedDitto_When_ItsDexTargetIsRead_Then_ItIsTheDisguisesSpeciesAndARevealedOneIsDitto() throws {
        let s = try store()
        XCTAssertEqual(BoxGrid.dexTarget(for: "disguised", in: s), "25")
        XCTAssertEqual(BoxGrid.dexTarget(for: "revealed", in: s), "132")
    }

    func test_Given_AnEggOrAnUnknownID_When_TheDexTargetIsRead_Then_ItIsNil() throws {
        let s = try store()
        XCTAssertNil(BoxGrid.dexTarget(for: "boxegg", in: s))
        XCTAssertNil(BoxGrid.dexTarget(for: "nobody", in: s))
        XCTAssertNil(BoxGrid.dexTarget(for: "", in: s))
    }

    // MARK: AC3 / AC4 - the button on the Box tab

    func test_Given_ASelectedBoxPokemon_When_PressingThePokedexButtonLeftOfTheActions_Then_ThatSpeciesDetailOpens() async throws {
        let s = try store()
        let nav = PopoverNavigation()
        nav.tab = .box
        let host = mount(BoxTabView(store: s, navigation: nav, spriteStore: SpriteStore(directory: try scratch())))
        nav.boxController(for: s).select("stage2")
        let release = try await waitForWord("release", in: host)
        XCTAssertEqual(nav.tab, .box, "selecting alone does not leave the box")
        XCTAssertNil(nav.dexDetailCollectionID)
        let button = try await waitForWord("pokedex", in: host)
        XCTAssertLessThan(button.midX, release.midX, "left of the existing actions")
        try press(button, in: host)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.dexDetailCollectionID, "5")
    }

    func test_Given_ABoxedEggSelected_When_TheActionRowIsDrawn_Then_ThereIsNoPokedexButton() async throws {
        let s = try store()
        let nav = PopoverNavigation()
        nav.tab = .box
        let host = mount(BoxTabView(store: s, navigation: nav, spriteStore: SpriteStore(directory: try scratch())))
        nav.boxController(for: s).select("boxegg")
        try await waitForWord("release", in: host)   // positive control: the action row is up
        XCTAssertNil(try words(in: host)["pokedex"])
    }

    func test_Given_AGridWithADexCallback_When_ACellIsClicked_Then_ItOnlySelectsAndNothingOpens() async throws {
        let s = try store()
        let controller = BoxController(store: s)
        var opened: [String] = []
        var layout: BoxGridLayout?
        var view = BoxGridView(store: s, controller: controller, spriteStore: SpriteStore(directory: try scratch()),
                               onLayout: { layout = $0 })
        view.onOpenDexEntry = { opened.append($0) }
        let host = mount(view)
        let deadline = ContinuousClock.now + .seconds(5)
        while layout?.cells.count != Box.capacity, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        let cell = try XCTUnwrap(layout?.cells.first)
        try click(NSPoint(x: cell.midX, y: host.isFlipped ? cell.midY : host.bounds.height - cell.midY), in: host)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(controller.selectedSlotID, "stage2", "positive control: the click landed")
        XCTAssertEqual(opened, [])
    }

    // MARK: Hosting, OCR and clicks

    private func mount<V: View>(_ view: V) -> NSView {
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close(); SpriteLoader.imageCache.removeAllObjects() }
        return host
    }

    /// Recognized words -> Vision box (normalized, y-up). Keys are lowercased without spaces or accents.
    private func words(in host: NSView) throws -> [String: CGRect] {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        var found: [String: CGRect] = [:]
        for observation in try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage)) {
            guard let top = observation.topCandidates(1).first?.string else { continue }
            let key = top.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: " ", with: "")
            found[key] = observation.boundingBox
        }
        return found
    }

    @discardableResult
    private func waitForWord(_ word: String, in host: NSView, file: StaticString = #filePath, line: UInt = #line) async throws -> CGRect {
        let deadline = ContinuousClock.now + .seconds(5)
        var seen: [String: CGRect] = [:]
        repeat {
            seen = try words(in: host)
            if let box = seen[word] { return box }
            try await Task.sleep(for: .milliseconds(50))
        } while ContinuousClock.now < deadline
        XCTFail("\(word) not rendered. Seen: \(seen.keys.sorted())", file: file, line: line)
        throw CancellationError()
    }

    private func press(_ box: CGRect, in host: NSView) throws {
        let y = host.isFlipped ? 1 - box.midY : box.midY
        try click(NSPoint(x: box.midX * host.bounds.width, y: y * host.bounds.height), in: host)
    }

    /// `point` is in the host's coordinates. A SwiftUI button backed by `NSButton` is pressed directly (a synthetic
    /// mouse-down would block in its tracking loop); plain ones take the events (same as DexBackNavigationTests).
    private func click(_ point: NSPoint, in host: NSView) throws {
        var view = host.hitTest(host.convert(point, to: host.superview))
        while let current = view, !(current is NSButton) { view = current.superview }
        if let button = view as? NSButton { return button.performClick(nil) }
        let window = try XCTUnwrap(host.window)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: host.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }
}
