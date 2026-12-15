import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #23 (Collection tab reachable box section when nothing is registered).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
// The tab's decision is a pure value; nothing is rendered here.
//
// Interface these tests assume (see report):
//   Core/BoxGrid.swift
//     enum CollectionLayout: Equatable {
//         case empty                                                  // no section row, the "nothing yet" screen
//         case sections(showing: CollectionSection, isPlaceholder: Bool)  // section row + which section; placeholder = the empty text in that section
//         static func resolve(hasRegisteredSpecies: Bool, hasBoxedContent: Bool,
//                             selected: CollectionSection, userPickedSection: Bool) -> CollectionLayout
//         @MainActor static func resolve(store: CompanionStore, navigation: PopoverNavigation) -> CollectionLayout
//     }
//   Core/CompanionStore.swift  CompanionStore.hasRegisteredSpecies: Bool   // !dexEntries.isEmpty
//                              CompanionStore.hasBoxedContent: Bool        // any box holds a mon or an egg
//   UI/PopoverView.swift       PopoverNavigation.pickCollectionSection(_:)  // sets collectionSection and marks it user-picked
//                              PopoverNavigation.userPickedCollectionSection: Bool  // false on a fresh navigation

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private func evoNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let stubLine = EvoLine(baseID: 1, tree: evoNode(1, [evoNode(2, [evoNode(3)])]), rarity: .common,
                               names: [1: ["en": "P1"], 2: ["en": "P2"], 3: ["en": "P3"]])

private func bulbasaurJSON() -> String {
    #"{"baseID":1,"pathIDs":[1],"plannedPathIDs":[1,2,3],"stageIndex":0,"usedAtStage":1000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":{"instanceID":"bulb","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func bulbSlot() -> String { #"{"id":"bulb","mon":\#(bulbasaurJSON())}"# }
private func eggJSON(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func boxJSON(eggs: [String] = []) -> String { #"{"mons":[],"eggs":[\#(eggs.joined(separator: ","))]}"# }
private func saveJSON(party: [String], boxes: [String], rep: String) -> String {
    #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)","dex":[]}"#
}

@MainActor
final class CollectionEmptyBoxScenarioTests: XCTestCase {
    private func openStore(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("collection-empty-box-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "collection-empty-box-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: stubLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    /// Party [egg (representative)], nothing registered.
    private func eggLeadStore(boxEggs: [String]) throws -> CompanionStore {
        try openStore(saveJSON(party: [eggJSON("lead")], boxes: [boxJSON(eggs: boxEggs.map(eggJSON))], rep: "lead"))
    }

    /// Party [Bulbasaur (representative)], so the dex has an entry.
    private func registeredStore(boxEggs: [String]) throws -> CompanionStore {
        try openStore(saveJSON(party: [bulbSlot()], boxes: [boxJSON(eggs: boxEggs.map(eggJSON))], rep: "bulb"))
    }

    private func layout(_ s: CompanionStore, _ nav: PopoverNavigation) -> CollectionLayout {
        CollectionLayout.resolve(store: s, navigation: nav)
    }

    // MARK: AC1

    func test_GivenEggLeadEmptyBoxesAndNothingRegistered_WhenAskingWhatTheCollectionTabDraws_ThenItIsTheEmptyScreen() throws {
        let s = try eggLeadStore(boxEggs: [])
        XCTAssertFalse(s.hasRegisteredSpecies)
        XCTAssertFalse(s.hasBoxedContent)
        let nav = PopoverNavigation()
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertEqual(layout(s, nav), .empty)
        nav.collectionSection = .box
        XCTAssertEqual(layout(s, nav), .empty, "whatever section was left selected")
    }

    // MARK: AC2

    func test_GivenEggLeadOneBoxedEggNothingRegisteredAndDexSelected_WhenAsking_ThenSectionRowWithBoxShown() throws {
        let s = try eggLeadStore(boxEggs: ["boxed"])
        XCTAssertFalse(s.hasRegisteredSpecies)
        XCTAssertTrue(s.hasBoxedContent)
        let nav = PopoverNavigation()
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertFalse(nav.userPickedCollectionSection)
        XCTAssertEqual(layout(s, nav), .sections(showing: .box, isPlaceholder: false))
    }

    func test_GivenEggLeadOneBoxedEggNothingRegisteredAndLogSelectedWithoutAPick_WhenAsking_ThenBoxIsStillTheFirstSection() throws {
        let s = try eggLeadStore(boxEggs: ["boxed"])
        let nav = PopoverNavigation()
        nav.collectionSection = .log   // restored navigation state, not a user pick
        XCTAssertEqual(layout(s, nav), .sections(showing: .box, isPlaceholder: false))
    }

    // MARK: AC3

    func test_GivenAC2StateAndUserPicksLogThenDexThenBox_WhenAskingEachTime_ThenPlaceholderLogPlaceholderDexThenBox() throws {
        let s = try eggLeadStore(boxEggs: ["boxed"])
        let nav = PopoverNavigation()
        nav.pickCollectionSection(.log)
        XCTAssertTrue(nav.userPickedCollectionSection)
        XCTAssertEqual(layout(s, nav), .sections(showing: .log, isPlaceholder: true))
        nav.pickCollectionSection(.dex)
        XCTAssertEqual(layout(s, nav), .sections(showing: .dex, isPlaceholder: true))
        nav.pickCollectionSection(.box)
        XCTAssertEqual(layout(s, nav), .sections(showing: .box, isPlaceholder: false))
    }

    // MARK: AC4

    func test_GivenRegisteredSpeciesAndEmptyBoxes_WhenAskingWithDexThenLogSelected_ThenSectionRowAndThatSectionNotPlaceholder() throws {
        let s = try registeredStore(boxEggs: [])
        XCTAssertTrue(s.hasRegisteredSpecies)
        XCTAssertFalse(s.hasBoxedContent)
        let nav = PopoverNavigation()
        XCTAssertEqual(layout(s, nav), .sections(showing: .dex, isPlaceholder: false))
        nav.collectionSection = .log
        XCTAssertEqual(layout(s, nav), .sections(showing: .log, isPlaceholder: false))
    }

    func test_GivenRegisteredSpeciesAndABoxedEgg_WhenAskingWithDexThenLogSelected_ThenTheSelectedSectionNotBox() throws {
        let s = try registeredStore(boxEggs: ["boxed"])
        XCTAssertTrue(s.hasRegisteredSpecies)
        XCTAssertTrue(s.hasBoxedContent)
        let nav = PopoverNavigation()
        XCTAssertEqual(layout(s, nav), .sections(showing: .dex, isPlaceholder: false))
        nav.collectionSection = .log
        XCTAssertEqual(layout(s, nav), .sections(showing: .log, isPlaceholder: false))
    }

    func test_GivenEveryInputCombination_WhenResolvingPurely_ThenOnlyUnregisteredWithBoxedContentIsSpecial() {
        for selected in CollectionSection.allCases {
            for picked in [false, true] {
                XCTAssertEqual(CollectionLayout.resolve(hasRegisteredSpecies: true, hasBoxedContent: false, selected: selected, userPickedSection: picked),
                               .sections(showing: selected, isPlaceholder: false))
                XCTAssertEqual(CollectionLayout.resolve(hasRegisteredSpecies: true, hasBoxedContent: true, selected: selected, userPickedSection: picked),
                               .sections(showing: selected, isPlaceholder: false))
                XCTAssertEqual(CollectionLayout.resolve(hasRegisteredSpecies: false, hasBoxedContent: false, selected: selected, userPickedSection: picked),
                               .empty)
            }
            XCTAssertEqual(CollectionLayout.resolve(hasRegisteredSpecies: false, hasBoxedContent: true, selected: selected, userPickedSection: false),
                           .sections(showing: .box, isPlaceholder: false))
            XCTAssertEqual(CollectionLayout.resolve(hasRegisteredSpecies: false, hasBoxedContent: true, selected: selected, userPickedSection: true),
                           .sections(showing: selected, isPlaceholder: selected != .box))
        }
    }

    // MARK: AC5 (failure path)

    func test_GivenAC2StateWithTheBoxedEggSelected_WhenReleaseIsConfirmed_ThenBoxIsEmptySelectionClearedAndTheTabIsEmptyAgain() throws {
        let s = try eggLeadStore(boxEggs: ["boxed"])
        let nav = PopoverNavigation()
        nav.pickCollectionSection(.log)
        let c = BoxController(store: s)
        c.select("boxed")
        c.perform(.release)
        c.confirmRelease()
        XCTAssertFalse(s.hasBoxedContent)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
        XCTAssertEqual(layout(s, nav), .empty, "a stale user pick must not keep the section row alive")
        nav.pickCollectionSection(.box)
        XCTAssertEqual(layout(s, nav), .empty)
    }

    func test_GivenAC2StateWithTheBoxedEggSelected_WhenMovedToParty_ThenBoxIsEmptySelectionClearedAndTheTabIsEmptyAgain() throws {
        let s = try eggLeadStore(boxEggs: ["boxed"])
        let nav = PopoverNavigation()
        let c = BoxController(store: s)
        c.select("boxed")
        c.perform(.moveToParty)
        XCTAssertEqual(s.state.party.map(\.id), ["lead", "boxed"])
        XCTAssertFalse(s.hasBoxedContent)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(layout(s, nav), .empty)
    }

    func test_GivenTwoBoxedEggs_WhenTheFirstIsReleased_ThenTheTabStillShowsTheBox() throws {
        let s = try eggLeadStore(boxEggs: ["a", "b"])
        let c = BoxController(store: s)
        c.select("a")
        c.requestRelease()
        c.confirmRelease()
        XCTAssertTrue(s.hasBoxedContent)
        XCTAssertEqual(layout(s, PopoverNavigation()), .sections(showing: .box, isPlaceholder: false))
    }

    // MARK: Mounted collection tab (AC1-AC3, drawn on screen)

    // Reads the tab drawn in an off-screen window with Vision OCR and polls until the condition holds,
    // like DexRegionFilterScenarioTests. State changes go through `navigation`, never synthetic mouse events.
    // Anchors (English): box head fill "1/30" (spaces ignored), segment label "Catchlog", empty title.

    func test_GivenEggLeadOneBoxedEggNothingRegistered_WhenCollectionTabIsDrawnThenDexPicked_ThenBoxShownThenPlaceholderWithSectionRow() async throws {
        let s = try eggLeadStore(boxEggs: ["boxed"])
        let nav = PopoverNavigation()
        let host = try mount(s, nav)

        try await waitUntil("box section and section row", in: host) { $0.shows("1/30") && $0.shows("Catchlog") }

        nav.pickCollectionSection(.dex)
        try await waitUntil("placeholder, section row, no box", in: host) {
            $0.shows("caughtyet") && $0.shows("Catchlog") && !$0.shows("1/30")
        }
    }

    func test_GivenEggLeadEmptyBoxesNothingRegistered_WhenCollectionTabIsDrawn_ThenOnlyTheEmptyScreenWithNoBoxNorSectionRow() async throws {
        let s = try eggLeadStore(boxEggs: [])
        let host = try mount(s, PopoverNavigation())

        try await waitUntil("empty screen only", in: host) {
            $0.shows("caughtyet") && !$0.shows("Catchlog") && !$0.shows("1/30")
        }
    }

    private func mount(_ store: CompanionStore, _ navigation: PopoverNavigation) throws -> NSView {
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
        return hosting
    }

    private struct Seen {
        let readings: [[String]]
        func shows(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").contains(text) } }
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
