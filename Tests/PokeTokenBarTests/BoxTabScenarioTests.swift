import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #39 (the Box moves out of the Pokédex tab into its own top-level tab, D33).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   UI/PopoverView.swift
//     enum PopoverTab: CaseIterable { case home, shop, bag, collection, box   // collection = the Pokédex tab, name kept
//                                     func title(in l: L) -> String }          // the tab row's label; .box -> l.boxTitle
//     PopoverNavigation.boxController(for store: CompanionStore) -> BoxController
//         // the open box screen's controller (selection / release confirmation). Created on first ask, dropped
//         // (next ask gives a fresh one) when `tab` leaves .box, on reset(), and on Settings/Recap taking over.
//     PopoverNavigation: collectionSection, pickCollectionSection(_:), userPickedCollectionSection are removed
//   UI/CompanionView.swift
//     CollectionView(store:navigation:spriteStore:)  // the Pokédex tab: detail page, or grid / empty screen. No section row
//     BoxTabView(store:navigation:spriteStore:)      // the Box tab: BoxGridView(controller: navigation.boxController(for: store)), always the grid
//   Core/BoxGrid.swift  CollectionSection and CollectionLayout are removed
//   Core/CompanionStore.swift  hasBoxedContent may go too (nothing uses it); hasRegisteredSpecies stays

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private func evoNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let stubLine = EvoLine(baseID: 1, tree: evoNode(1, [evoNode(2, [evoNode(3)])]), rarity: .common,
                               names: [1: ["en": "P1"], 2: ["en": "P2"], 3: ["en": "P3"]])

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // PokeTokenBarTests
    .deletingLastPathComponent()   // Tests
    .deletingLastPathComponent()   // repo root

private struct OfflineProvider: PokeProviding, PokemonDetailProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
}

// MARK: JSON builders

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int]) -> String {
    #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":1000,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func bulbasaur(_ id: String = "bulb") -> String { monJSON(id, base: 1, path: [1], planned: [1, 2, 3]) }
private func rattata(_ id: String) -> String { monJSON(id, base: 19, path: [19], planned: [19, 20]) }
private func slotJSON(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private func eggJSON(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func boxJSON(mons: [String] = [], eggs: [String] = []) -> String {
    #"{"mons":[\#(mons.joined(separator: ","))],"eggs":[\#(eggs.joined(separator: ","))]}"#
}
private func saveJSON(party: [String], boxes: [String], rep: String) -> String {
    #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)","dex":[]}"#
}
private let eggLeadParty = [eggJSON("lead")]
private func sixInParty() -> [String] {
    [slotJSON("bulb", bulbasaur())] + (1..<CompanionState.maxPartySize).map { slotJSON("p\($0)", rattata("p\($0)")) }
}

/// Lines that are code, not `//` comments.
private func codeLines(_ text: String) -> [String] {
    text.split(separator: "\n", omittingEmptySubsequences: false)
        .map(String.init)
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
}

@MainActor
final class BoxTabScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func openStore(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-tab-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "box-tab-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: stubLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    /// Party [egg (representative)], nothing registered, one box holding `boxEggs` eggs.
    private func eggLeadStore(boxEggs: Int) throws -> CompanionStore {
        try openStore(saveJSON(party: eggLeadParty,
                               boxes: [boxJSON(eggs: (0..<boxEggs).map { eggJSON("boxed\($0)") })], rep: "lead"))
    }

    /// Two owned species (#1 Maple, #152 Willow) in the dex, empty box.
    private func registeredStore() throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("box-tab-dex-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = [
            DexEntry(baseID: 1, finalID: 1, chainOrder: [1], rarity: .common, caughtAt: Date(), names: [1: ["en": "Maple"]]),
            DexEntry(baseID: 152, finalID: 152, chainOrder: [152], rarity: .common, caughtAt: Date(), names: [152: ["en": "Willow"]]),
        ]
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: OfflineProvider(), fileURL: file)
    }

    private func isolatedSprites() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-tab-sprites-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        for number in 1...16 {   // page 1 of the dex grid: undecodable files, never the network
            try Data("not a png".utf8).write(to: dir.appendingPathComponent(
                SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png"))
        }
        return SpriteStore(directory: dir)
    }

    private func boxedIDs(_ s: CompanionStore) -> [String] {
        s.state.boxes[0].mons.compactMap { $0.profile?.instanceID } + s.state.boxes[0].eggs.map(\.id)
    }

    // MARK: AC1

    func test_GivenThePopoverTabs_WhenListingThem_ThenHomeShopBagPokedexBoxInThatOrder() {
        XCTAssertEqual(PopoverTab.allCases, [.home, .shop, .bag, .collection, .box])
    }

    func test_GivenEachOfTheEightLanguages_WhenReadingTheTabRowLabels_ThenFiveDistinctNamesAndTheBoxTabIsTheBoxScreensName() {
        XCTAssertEqual(AppLanguage.allCases.count, 8)
        XCTAssertEqual(PopoverTab.box.title(in: L(.ko)), "박스")
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let labels = PopoverTab.allCases.map { $0.title(in: l) }
            XCTAssertEqual(labels, [l.home, l.shop, l.bag, l.collection, l.boxTitle], "\(lang)")
            XCTAssertEqual(PopoverTab.box.title(in: l), l.boxTitle, "\(lang)")
            XCTAssertFalse(labels.contains(""), "\(lang)")
            XCTAssertEqual(Set(labels).count, 5, "\(lang): \(labels)")
        }
    }

    // MARK: AC2

    func test_GivenTheSources_WhenLookingForTheCollectionSectionMachinery_ThenNoneOfItRemainsInCode() throws {
        let banned = ["CollectionSection", "CollectionLayout", "collectionSection",
                      "pickCollectionSection", "userPickedCollectionSection"]
        for dir in ["Sources/PokeTokenBar/UI", "Sources/PokeTokenBar/Core"] {
            let url = repoRoot.appendingPathComponent(dir)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            XCTAssertFalse(files.isEmpty, dir)
            for file in files {
                let code = codeLines(try String(contentsOf: file, encoding: .utf8)).joined(separator: "\n")
                for word in banned {
                    XCTAssertFalse(code.contains(word), "\(file.lastPathComponent) still has \(word)")
                }
            }
        }
    }

    func test_GivenTwoSpeciesRegistered_WhenThePokedexTabIsDrawn_ThenTheDexHeaderShowsAndThereIsNoBoxSegment() async throws {
        let nav = PopoverNavigation()
        nav.tab = .collection
        let host = try mount(CollectionView(store: try registeredStore(), navigation: nav, spriteStore: try isolatedSprites()))
        try await waitUntil("dex header 2 / 1025 and no Box segment", in: host) {
            $0.contains("2/1025") && !$0.showsTop("Box")
        }
    }

    /// The old decision showed the box first for this save (nothing registered, one boxed egg). Now the dex tab
    /// draws the dex's own empty screen, and the box is not drawn there at all.
    func test_GivenNothingRegisteredButABoxedEgg_WhenThePokedexTabIsDrawn_ThenTheEmptyScreenShowsWithNeitherBoxHeaderNorBoxSegment() async throws {
        let nav = PopoverNavigation()
        nav.tab = .collection
        let host = try mount(CollectionView(store: try eggLeadStore(boxEggs: 1), navigation: nav, spriteStore: try isolatedSprites()))
        try await waitUntil("empty text only", in: host) {
            $0.contains("caughtyet") && !$0.contains("1/30") && !$0.showsTop("Box")
        }
    }

    func test_GivenNothingRegisteredAndNothingBoxed_WhenThePokedexTabIsDrawn_ThenTheEmptyScreenShows() async throws {
        let nav = PopoverNavigation()
        nav.tab = .collection
        let host = try mount(CollectionView(store: try eggLeadStore(boxEggs: 0), navigation: nav, spriteStore: try isolatedSprites()))
        try await waitUntil("empty text", in: host) { $0.contains("caughtyet") && !$0.contains("0/30") }
    }

    // MARK: AC3

    func test_GivenBoxHoldingZeroOneOrThreeEggsAndNothingRegistered_WhenTheBoxTabIsDrawn_ThenItsOwnCountOutOfThirtyShowsNotTheEmptyScreen() async throws {
        for eggs in [0, 1, 3] {
            let store = try eggLeadStore(boxEggs: eggs)
            XCTAssertFalse(store.hasRegisteredSpecies)
            let nav = PopoverNavigation()
            nav.tab = .box
            let host = try mount(BoxTabView(store: store, navigation: nav, spriteStore: try isolatedSprites()))
            let others = [0, 1, 3].filter { $0 != eggs }
            try await waitUntil("box head \(eggs) / 30", in: host) { seen in
                seen.contains("\(eggs)/30") && !seen.contains("caughtyet") && others.allSatisfy { !seen.containsTop("\($0)/30") }
            }
        }
    }

    func test_GivenAnEmptyBoxAndOneBoxedEgg_WhenBuildingTheGrid_ThenThirtyEmptyCellsAndTheEggInTheFirstCell() throws {
        let empty = BoxGrid.cells(forBoxAt: 0, in: try eggLeadStore(boxEggs: 0).state)
        XCTAssertEqual(empty.count, 30)
        XCTAssertEqual(empty.map(\.kind), Array(repeating: .empty, count: 30))
        let one = BoxGrid.cells(forBoxAt: 0, in: try eggLeadStore(boxEggs: 1).state)
        XCTAssertEqual(one.count, 30)
        XCTAssertEqual(one[0].kind, .egg)
        XCTAssertEqual(one[0].slotID, "boxed0")
        XCTAssertEqual(one[1...].map(\.kind), Array(repeating: .empty, count: 29))
    }

    // MARK: AC4

    func test_GivenTheBoxTab_WhenOpeningDexEntry25_ThenTheTabIsThePokedexAndDetail25IsOpen() {
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.openDexEntry(collectionID: "25")
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.dexDetailCollectionID, "25", "set after the tab change that clears it")
    }

    func test_GivenTheBoxTabWithSettingsOpenOverIt_WhenOpeningTheRepresentativeDexThenAnotherEntry_ThenEachLandsOnThePokedexTab() {
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.showSettings = true
        nav.openRepresentativeDex()
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertFalse(nav.showSettings)
        nav.tab = .box
        nav.openDexEntry(collectionID: "133")
        XCTAssertEqual(nav.tab, .collection)
        XCTAssertEqual(nav.dexDetailCollectionID, "133")
    }

    func test_GivenADexDetailIsOpen_WhenGoingToTheBoxTab_ThenTheDetailIsDropped() {
        let nav = PopoverNavigation()
        nav.tab = .collection
        nav.dexDetailCollectionID = "25"
        nav.tab = .box
        XCTAssertNil(nav.dexDetailCollectionID)
    }

    // MARK: AC5

    func test_GivenACellSelectedInTheBoxTab_WhenGoingHomeAndBack_ThenNothingIsSelected() throws {
        let s = try eggLeadStore(boxEggs: 2)
        let nav = PopoverNavigation()
        nav.tab = .box
        let c = nav.boxController(for: s)
        c.select("boxed1")
        XCTAssertEqual(c.selectedSlotID, "boxed1")
        XCTAssertTrue(nav.boxController(for: s) === c, "while on the tab the same controller answers")
        nav.tab = .home
        nav.tab = .box
        XCTAssertNil(nav.boxController(for: s).selectedSlotID)
    }

    func test_GivenAReleaseConfirmationOpenInTheBoxTab_WhenGoingToThePokedexAndBack_ThenTheConfirmationIsGoneAndNothingWasReleased() throws {
        let s = try eggLeadStore(boxEggs: 1)
        let nav = PopoverNavigation()
        nav.tab = .box
        let c = nav.boxController(for: s)
        c.select("boxed0")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        nav.tab = .collection
        nav.tab = .box
        let again = nav.boxController(for: s)
        XCTAssertNil(again.selectedSlotID)
        XCTAssertEqual(again.stage, .actions)
        XCTAssertEqual(boxedIDs(s), ["boxed0"])
    }

    func test_GivenACellSelectedInTheBoxTab_WhenSettingsOpensAndCloses_ThenNothingIsSelectedAndTheTabIsStillBox() throws {
        let s = try eggLeadStore(boxEggs: 2)
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.boxController(for: s).select("boxed1")
        nav.showSettings = true
        nav.showSettings = false
        XCTAssertEqual(nav.tab, .box)
        XCTAssertNil(nav.boxController(for: s).selectedSlotID)
    }

    func test_GivenACellSelectedInTheBoxTab_WhenTheRecapOpensAndCloses_ThenNothingIsSelectedAndTheTabIsStillBox() throws {
        let s = try eggLeadStore(boxEggs: 2)
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.boxController(for: s).select("boxed1")
        nav.showingRecap = true
        nav.showingRecap = false
        XCTAssertEqual(nav.tab, .box)
        XCTAssertNil(nav.boxController(for: s).selectedSlotID)
    }

    func test_GivenAReleaseConfirmationOpenInTheBoxTab_WhenSettingsOpensAndCloses_ThenTheConfirmationIsGoneAndNothingWasReleased() throws {
        let s = try eggLeadStore(boxEggs: 1)
        let nav = PopoverNavigation()
        nav.tab = .box
        let c = nav.boxController(for: s)
        c.select("boxed0")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        nav.showSettings = true
        nav.showSettings = false
        let again = nav.boxController(for: s)
        XCTAssertNil(again.selectedSlotID)
        XCTAssertEqual(again.stage, .actions)
        XCTAssertEqual(boxedIDs(s), ["boxed0"])
    }

    func test_GivenAReleaseConfirmationOpenInTheBoxTab_WhenTheRecapOpensAndCloses_ThenTheConfirmationIsGoneAndNothingWasReleased() throws {
        let s = try eggLeadStore(boxEggs: 1)
        let nav = PopoverNavigation()
        nav.tab = .box
        let c = nav.boxController(for: s)
        c.select("boxed0")
        c.requestRelease()
        XCTAssertEqual(c.stage, .confirmingRelease)
        nav.showingRecap = true
        nav.showingRecap = false
        let again = nav.boxController(for: s)
        XCTAssertNil(again.selectedSlotID)
        XCTAssertEqual(again.stage, .actions)
        XCTAssertEqual(boxedIDs(s), ["boxed0"])
    }

    func test_GivenASelectionInTheBoxTab_WhenTheNavigationIsReset_ThenNothingIsSelected() throws {
        let s = try eggLeadStore(boxEggs: 1)
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.boxController(for: s).select("boxed0")
        nav.reset()
        XCTAssertEqual(nav.tab, .home)
        XCTAssertNil(nav.boxController(for: s).selectedSlotID)
    }

    func test_GivenRegionJohtoOwnershipMissingAndTypeFireInThePokedexTab_WhenGoingToTheBoxTab_ThenAllThreeAreCleared() {
        let nav = PopoverNavigation()
        nav.tab = .collection
        nav.dexRegion = .johto
        nav.dexOwnership = .missing
        nav.dexType = .fire
        nav.tab = .box
        XCTAssertNil(nav.dexRegion)
        XCTAssertEqual(nav.dexOwnership, .all)
        XCTAssertNil(nav.dexType)
        nav.tab = .collection
        XCTAssertNil(nav.dexRegion, "coming back does not restore them")
        XCTAssertEqual(nav.dexOwnership, .all)
        XCTAssertNil(nav.dexType)
    }

    func test_GivenFiltersSetInThePokedexTab_WhenOnlyTheDetailOpensAndCloses_ThenTheFiltersStay() {
        let nav = PopoverNavigation()
        nav.tab = .collection
        nav.dexRegion = .hoenn
        nav.dexOwnership = .owned
        nav.dexType = .steel
        nav.dexDetailCollectionID = "4"
        nav.dexDetailCollectionID = nil
        XCTAssertEqual(nav.dexRegion, .hoenn)
        XCTAssertEqual(nav.dexOwnership, .owned)
        XCTAssertEqual(nav.dexType, .steel)
    }

    // MARK: AC6 (failure paths)

    func test_GivenOneBoxedMonAndNothingRegistered_WhenItIsMovedToTheParty_ThenTheBoxTabStillDrawsThirtyEmptyCellsWithZeroOfThirty() async throws {
        let s = try openStore(saveJSON(party: [slotJSON("bulb", bulbasaur())],
                                       boxes: [boxJSON(mons: [rattata("rat")])], rep: "bulb"))
        let nav = PopoverNavigation()
        nav.tab = .box
        let host = try mount(BoxTabView(store: s, navigation: nav, spriteStore: try isolatedSprites()))
        try await waitUntil("box head 1 / 30", in: host) { $0.contains("1/30") }

        let c = nav.boxController(for: s)
        c.select("rat")
        c.perform(.moveToParty)
        XCTAssertEqual(s.state.party.map(\.id), ["bulb", "rat"])
        XCTAssertEqual(BoxGrid.header(forBoxAt: 0, in: s.state), BoxHeader(number: 1, filled: 0, capacity: 30))
        XCTAssertEqual(BoxGrid.cells(forBoxAt: 0, in: s.state).map(\.kind), Array(repeating: .empty, count: 30))
        try await waitUntil("still the box, now 0 / 30, not the empty screen", in: host) {
            $0.contains("0/30") && !$0.containsTop("1/30") && !$0.contains("caughtyet")
        }
    }

    func test_GivenOneBoxedMonAndPartyOfOne_WhenItIsReleasedFromTheBoxTab_ThenZeroOfThirtyAndThirtyEmptyCellsStay() async throws {
        let s = try openStore(saveJSON(party: [slotJSON("bulb", bulbasaur())],
                                       boxes: [boxJSON(mons: [rattata("rat")])], rep: "bulb"))
        let nav = PopoverNavigation()
        nav.tab = .box
        let host = try mount(BoxTabView(store: s, navigation: nav, spriteStore: try isolatedSprites()))
        try await waitUntil("box head 1 / 30", in: host) { $0.contains("1/30") }

        let c = nav.boxController(for: s)
        c.select("rat")
        c.requestRelease()
        c.confirmRelease()
        XCTAssertEqual(s.state.party.map(\.id), ["bulb"])
        XCTAssertTrue(boxedIDs(s).isEmpty)
        XCTAssertEqual(BoxGrid.header(forBoxAt: 0, in: s.state), BoxHeader(number: 1, filled: 0, capacity: 30))
        XCTAssertEqual(BoxGrid.cells(forBoxAt: 0, in: s.state).count, 30)
        try await waitUntil("still the box, now 0 / 30", in: host) {
            $0.contains("0/30") && !$0.containsTop("1/30") && !$0.contains("caughtyet")
        }
    }

    func test_GivenSixInThePartyAndOneBoxedMon_WhenItsCellIsSelectedInTheBoxTab_ThenMoveToPartyIsDisabledAsPartyFullAndMovesNothing() throws {
        let s = try openStore(saveJSON(party: sixInParty(), boxes: [boxJSON(mons: [rattata("rat")])], rep: "bulb"))
        let nav = PopoverNavigation()
        nav.tab = .box
        let c = nav.boxController(for: s)
        c.select("rat")
        XCTAssertEqual(c.selectedSlotID, "rat")
        let actions = BoxGrid.actions(for: "rat", in: s.state)
        XCTAssertEqual(actions.first { $0.kind == .moveToParty }?.disabledReason, .partyFull)
        XCTAssertNil(actions.first { $0.kind == .release }?.disabledReason, "release is still allowed")
        c.perform(.moveToParty)
        XCTAssertEqual(s.state.party.count, CompanionState.maxPartySize)
        XCTAssertEqual(boxedIDs(s), ["rat"])
        XCTAssertEqual(c.selectedSlotID, "rat")
    }

    // MARK: Hosting and OCR (same pattern as DexRegionFilterScenarioTests; state changes never go through synthetic events)

    private func mount<V: View>(_ view: V) throws -> NSView {
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let hosting = NSHostingView(rootView: view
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
        return hosting
    }

    /// Recognized text, as Vision's candidate readings per observation (spaces ignored).
    private struct Seen {
        let readings: [[String]]
        private static func squash(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "") }
        func contains(_ text: String) -> Bool {
            readings.contains { $0.contains { Seen.squash($0).contains(text) } }
        }
        /// First candidate only, for absence checks of short strings (lower candidates are partial misreads).
        func containsTop(_ text: String) -> Bool {
            readings.contains { $0.first.map { Seen.squash($0).contains(text) } == true }
        }
        func showsTop(_ text: String) -> Bool {
            readings.contains { $0.first.map { Seen.squash($0) == text } == true }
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

    /// Polls up to 5s: SwiftUI renders a state change a run-loop turn or two later.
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
