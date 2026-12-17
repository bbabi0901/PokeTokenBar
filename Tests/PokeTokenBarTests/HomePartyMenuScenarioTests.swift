import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #52 (Home: party-menu layout, design A, no evolution line).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/HomePartyMenu.swift
//     struct HomePartyRow: Equatable {
//         enum Kind: Equatable { case mon, egg, empty }
//         let slotID: String?        // nil = an empty row
//         let kind: Kind
//         let name: String           // mon: its own saved name (store.displayName for the lead); egg: L.partyEgg; empty: ""
//         let level: Int?            // mon: profile.level ?? 5 (what the dex detail shows); egg/empty: nil
//         let progress: Double       // mon: growth bar 0...1; egg: hatch bar 0...1; empty: 0
//         let types: [String]        // PokemonDetails.types as loaded; [] = not loaded / egg / empty
//         let stripeType: PokemonType?   // first type that PokemonType(apiName:) knows; nil = neutral stripe
//         let isShiny: Bool
//     }
//     @MainActor enum HomePartyMenu {
//         static func lead(store: CompanionStore) -> HomePartyRow        // the representative's card
//         static func rows(store: CompanionStore) -> [HomePartyRow]     // always 5: non-representatives in party order, then .empty
//     }
//   UI: CompanionHeader(store:onOpenDexEntry:spriteStore:partyStrip:) keeps its signature and draws the menu
//   (lead card + list). Selection and actions stay PartyStripController / PartyStrip.actions.

private let hpmEpoch = Date(timeIntervalSince1970: 1_700_000_000)

private let hpmNames: [Int: [String: String]] = [
    1: ["en": "Bulbasaur"], 2: ["en": "Ivysaur"], 3: ["en": "Venusaur"],
    19: ["en": "Rattata"], 20: ["en": "Raticate"],
    16: ["en": "Pidgey"],
]

private func hpmNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let hpmLines: [Int: EvoLine] = [
    1: EvoLine(baseID: 1, tree: hpmNode(1, [hpmNode(2, [hpmNode(3)])]), rarity: .common, names: hpmNames),
    19: EvoLine(baseID: 19, tree: hpmNode(19, [hpmNode(20)]), rarity: .common, names: hpmNames),
    16: EvoLine(baseID: 16, tree: hpmNode(16), rarity: .uncommon, names: hpmNames),
]

/// Answers per base / per species (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct HPMProvider: PokeProviding, PokemonDetailProviding {
    var types: [Int: [String]] = [:]
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let line = hpmLines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        guard let t = types[speciesID] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: "p\(speciesID)", height: 3, weight: 35, baseExperience: 51,
                              genderRate: 4, types: t, baseStats: ["hp": 30], abilities: [], moves: [])
    }
}

// Distinct level / usage / rarity / stage shape per individual, so a shared or swapped value is caught (R14).
private func hpmMon(_ id: String, base: Int, path: [Int], planned: [Int], rarity: String, used: Int, level: Int,
                    shiny: Bool = false, exp: Int? = nil) -> String {
    let expField = exp.map { #""experienceTokens":\#($0),"# } ?? ""   // #59: raw tokens received (nil = a pre-levels save)
    let slot = #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":\#(used),"rarity":"\#(rarity)","totalForms":\#(planned.count),"isShiny":\#(shiny),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,\#(expField)"moves":[]}}"#
    return #"{"id":"\#(id)","mon":\#(slot)}"#
}
// #59: experience is in raw tokens, so each fixture's partial level progress is stated at the difficulty its tests use.
// Defaults are for difficulty 0.5 (medium slow 19.5M, medium fast 18.5M per level): Ivysaur 5M and Pidgey 9M into a level.
private func hpmIvy(exp: Int = 55 * 19_500_000 + 5_000_000) -> String {
    hpmMon("ivy", base: 1, path: [1, 2], planned: [1, 2, 3], rarity: "common", used: 1_200_000, level: 60, exp: exp)
}
private func hpmRat(_ id: String = "rat") -> String { hpmMon(id, base: 19, path: [19, 20], planned: [19, 20], rarity: "common", used: 9_000_000, level: 100,
                                                          exp: 95 * 18_500_000 + 2_000_000) }
private func hpmPid(_ id: String = "pid") -> String { hpmMon(id, base: 16, path: [16], planned: [16, 17, 18], rarity: "uncommon", used: 3_000_000, level: 35,
                                                          exp: 30 * 19_500_000 + 9_000_000) }
private func hpmEgg(_ id: String, usage: Int) -> String { #"{"id":"\#(id)","egg":{"usage":\#(usage)}}"# }

@MainActor
final class HomePartyMenuScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func open(party: [String], rep: String, difficulty: Double = 1, types: [Int: [String]] = [:],
                      language: AppLanguage = .en) throws -> CompanionStore {
        let json = #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        for i in state.party.indices { state.party[i].mon?.names = hpmNames }   // each mon's own saved names (as after backfill)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-party-menu-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "home-party-menu-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(difficulty, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let provider = HPMProvider(types: types)
        return CompanionStore(provider: provider, detailProvider: provider, clock: { hpmEpoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return condition()
    }

    /// Loads the representative's line and the types of the given species, so the pure builders see a settled store.
    private func settle(_ s: CompanionStore, speciesIDs: [Int] = []) async {
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        if s.hasActive { _ = await waitUntil { s.currentLine != nil } }
        for id in speciesIDs { await s.loadPokemonDetails(speciesID: id) }
    }

    private func slotIDs(_ rows: [HomePartyRow]) -> [String?] { rows.map(\.slotID) }
    private let threeKinds: [PartyStripAction.Kind] = [.makeRepresentative, .sendToBox, .release]

    // MARK: AC1, AC2 — the spec party

    func test_GivenPartyIvysaurLv60RepRattataLv100AndAnEgg_WhenBuildingTheMenu_ThenLeadIsIvysaurAndListIsRattataThenEggThenThreeEmptyRows() async throws {
        let s = try open(party: [hpmIvy(), hpmRat(), hpmEgg("egg", usage: 1_250_000)], rep: "ivy")
        await settle(s)
        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.slotID, "ivy")
        XCTAssertEqual(lead.kind, .mon)
        XCTAssertEqual(lead.name, "Ivysaur")
        XCTAssertEqual(lead.level, 60)

        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(slotIDs(rows), ["rat", "egg", nil, nil, nil])
        XCTAssertEqual(rows[0].kind, .mon)
        XCTAssertEqual(rows[0].name, "Raticate")
        XCTAssertEqual(rows[0].level, 100)
        XCTAssertEqual(rows[1].kind, .egg)
        XCTAssertEqual(rows[1].name, s.l.partyEgg)
        XCTAssertNil(rows[1].level)
        XCTAssertEqual(rows[2...].map(\.kind), [.empty, .empty, .empty])
        XCTAssertEqual(rows[2...].map(\.name), ["", "", ""])
    }

    func test_GivenTwoMembersWithDifferentLevelsNamesAndGrowth_WhenBuildingTheMenu_ThenEachRowKeepsItsOwnValuesInPartyOrder() async throws {
        let s = try open(party: [hpmIvy(), hpmPid(), hpmRat(), hpmEgg("egg", usage: 100_000)], rep: "ivy", difficulty: 0.5)
        await settle(s)
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(slotIDs(rows), ["pid", "rat", "egg", nil, nil])
        XCTAssertEqual(rows.prefix(2).map(\.name), ["Pidgey", "Raticate"])
        XCTAssertEqual(rows.prefix(2).map(\.level), [35, 100])
        let lead = HomePartyMenu.lead(store: s)
        // #59: Raticate is Lv.100 (receives no more experience), so only the two growing members are compared.
        let bars = [rows[0].progress, lead.progress]
        XCTAssertEqual(Set(bars).count, 2, "different growth states must give different bars: \(bars)")
        XCTAssertEqual(rows[0].progress, 9.0 / 19.5, accuracy: 1e-9)
        XCTAssertEqual(lead.progress, 5.0 / 19.5, accuracy: 1e-9)
    }

    func test_GivenTypesLoadedPerSpecies_WhenBuildingTheMenu_ThenLeadShowsItsTypesAndEachRowStripeFollowsItsOwnFirstType() async throws {
        let s = try open(party: [hpmIvy(), hpmRat(), hpmPid(), hpmEgg("egg", usage: 0)], rep: "ivy",
                         types: [2: ["grass", "poison"], 20: ["normal"], 16: ["flying", "normal"]])
        await settle(s, speciesIDs: [2, 20, 16])
        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.types, ["grass", "poison"])
        XCTAssertEqual(lead.stripeType, .grass)
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows[0].stripeType, .normal, "Raticate")
        XCTAssertEqual(rows[1].stripeType, .flying, "Pidgey")
        XCTAssertNil(rows[2].stripeType, "an egg has no type")
        XCTAssertNil(rows[3].stripeType, "an empty row has no type")
    }

    // MARK: AC2

    func test_GivenTwoEggsWithDifferentUsage_WhenBuildingTheMenu_ThenEachEggRowCarriesItsOwnHatchProgress() async throws {
        let s = try open(party: [hpmIvy(), hpmEgg("e1", usage: 1_250_000), hpmEgg("e2", usage: 3_750_000)], rep: "ivy", difficulty: 2)
        await settle(s)
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows[0].kind, .egg)
        XCTAssertEqual(rows[1].kind, .egg)
        XCTAssertEqual(rows[0].progress, 1_250_000 / Double(s.eggHatchThreshold), accuracy: 1e-9)
        XCTAssertEqual(rows[1].progress, 3_750_000 / Double(s.eggHatchThreshold), accuracy: 1e-9)
        XCTAssertNotEqual(rows[0].progress, rows[1].progress)
    }

    func test_GivenPartiesOfOneTwoAndSixWithTheLeadInTheMiddle_WhenBuildingTheMenu_ThenTheListIsAlwaysFiveRowsWithoutTheLead() async throws {
        let one = try open(party: [hpmIvy()], rep: "ivy")
        XCTAssertEqual(slotIDs(HomePartyMenu.rows(store: one)), [nil, nil, nil, nil, nil])

        let two = try open(party: [hpmIvy(), hpmPid()], rep: "ivy")
        XCTAssertEqual(slotIDs(HomePartyMenu.rows(store: two)), ["pid", nil, nil, nil, nil])

        let six = try open(party: [hpmRat("a"), hpmPid("b"), hpmIvy(), hpmRat("d"), hpmPid("e"), hpmRat("f")], rep: "ivy")
        let rows = HomePartyMenu.rows(store: six)
        XCTAssertEqual(slotIDs(rows), ["a", "b", "d", "e", "f"], "party order, lead left out of the list")
        XCTAssertFalse(rows.contains { $0.kind == .empty })
    }

    // MARK: AC3

    // The evolution line exists only as `EvoLineView(...)` inside CompanionHeader (nothing else on the Home or in the
    // dex builds it), and its sprites carry no text, so an OCR absence check would pass vacuously. The seam is the
    // construction itself: no production source may build one. (The type may stay; the unit tests still lay it out.)
    func test_GivenTheSourceTree_WhenSearchingForEvolutionLineConstruction_ThenNoViewBuildsOne() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var scanned = 0
        var hits: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let t = line.trimmingCharacters(in: .whitespaces)
                if !t.hasPrefix("//") && t.contains("EvoLineView(") { hits.append("\(url.lastPathComponent):\(i + 1)") }
            }
        }
        XCTAssertGreaterThan(scanned, 20, "the sources must be found")
        XCTAssertEqual(hits, [], "the Home must not draw the evolution line")
    }

    // MARK: AC4

    func test_GivenRattataRowSelected_WhenMakingItRepresentative_ThenTheLeadBecomesRattataAndIvysaurMovesIntoTheList() async throws {
        let s = try open(party: [hpmIvy(), hpmRat(), hpmPid(), hpmEgg("egg", usage: 1_250_000)], rep: "ivy")
        await settle(s)
        let c = PartyStripController(store: s)

        // the three actions of today's strip, for a list row; none for the lead
        let rowID = try XCTUnwrap(HomePartyMenu.rows(store: s).first?.slotID)
        XCTAssertEqual(PartyStrip.actions(for: rowID, in: s.state).map(\.kind), threeKinds)
        XCTAssertEqual(PartyStrip.actions(for: try XCTUnwrap(HomePartyMenu.lead(store: s).slotID), in: s.state), [])

        c.select("rat")
        XCTAssertEqual(c.selectedSlotID, "rat")
        c.perform(.makeRepresentative)
        _ = await waitUntil { s.currentLine != nil }

        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.slotID, "rat")
        XCTAssertEqual(lead.name, "Raticate")
        XCTAssertEqual(lead.level, 100)
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(slotIDs(rows), ["ivy", "pid", "egg", nil, nil], "the old lead takes the old slot order in the list")
        XCTAssertEqual(rows[0].name, "Ivysaur")
        XCTAssertEqual(rows[0].level, 60)
        XCTAssertNil(c.selectedSlotID)
    }

    func test_GivenRowsSelected_WhenSendingToBoxAndReleasing_ThenTheListReflectsItAtOnce() async throws {
        let s = try open(party: [hpmIvy(), hpmRat(), hpmPid(), hpmEgg("egg", usage: 0)], rep: "ivy")
        await settle(s)
        let c = PartyStripController(store: s)
        c.select("pid")
        c.perform(.sendToBox)
        XCTAssertEqual(slotIDs(HomePartyMenu.rows(store: s)), ["rat", "egg", nil, nil, nil])
        c.select("rat")
        c.perform(.release)
        XCTAssertEqual(c.stage, .confirmingRelease)
        XCTAssertEqual(slotIDs(HomePartyMenu.rows(store: s)), ["rat", "egg", nil, nil, nil], "not gone before the confirmation")
        c.confirmRelease()
        XCTAssertEqual(slotIDs(HomePartyMenu.rows(store: s)), ["egg", nil, nil, nil, nil])
    }

    func test_GivenTheLeadSlotSelected_WhenPerformingAnAction_ThenNothingChanges() async throws {
        let s = try open(party: [hpmIvy(), hpmRat()], rep: "ivy", difficulty: 0.5)
        await settle(s)
        let c = PartyStripController(store: s)
        c.select("ivy")
        c.perform(.sendToBox)
        c.perform(.release)
        XCTAssertEqual(s.state.party.map(\.id), ["ivy", "rat"])
        XCTAssertEqual(HomePartyMenu.lead(store: s).slotID, "ivy")
    }

    // MARK: AC5 — same numbers as the Home's own computation

    func test_GivenMembersWithDifferentGrowthAtHalfDifficulty_WhenTheyBecomeTheLead_ThenTheirListValuesEqualWhatTheLeadComputesFromTheStore() async throws {
        for id in ["rat", "pid"] {
            let s = try open(party: [hpmIvy(), hpmRat(), hpmPid()], rep: "ivy", difficulty: 0.5)
            await settle(s)
            let before = try XCTUnwrap(HomePartyMenu.rows(store: s).first { $0.slotID == id }, id)
            let c = PartyStripController(store: s)
            c.select(id)
            c.perform(.makeRepresentative)
            let after = HomePartyMenu.lead(store: s)
            XCTAssertEqual(after.slotID, id)
            XCTAssertEqual(before.progress, s.progress, accuracy: 1e-9, "\(id): list bar = the Home bar once it leads")
            XCTAssertEqual(after.progress, s.progress, accuracy: 1e-9, "\(id): lead bar")
            XCTAssertEqual(before.level, s.state.active?.profile?.level, "\(id)")
            XCTAssertEqual(after.level, s.state.active?.profile?.level, "\(id)")
        }
    }

    func test_GivenTheLeadIvysaur_WhenBuildingTheLeadCard_ThenItsBarAndLevelAreTheStoresOwnHomeValues() async throws {
        let s = try open(party: [hpmIvy(exp: 55 * 78_000_000 + 30_000_000), hpmRat()], rep: "ivy", difficulty: 2)
        await settle(s)
        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.progress, s.progress, accuracy: 1e-9)
        XCTAssertEqual(lead.level, s.state.active?.profile?.level)
        XCTAssertTrue(lead.progress > 0 && lead.progress < 1)
    }

    // MARK: AC6 — failure paths

    func test_GivenOnlyTheRepresentativeInTheParty_WhenBuildingTheMenu_ThenFiveEmptyRowsAndTheLeadStillShows() async throws {
        let s = try open(party: [hpmIvy()], rep: "ivy")
        await settle(s)
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows.map(\.kind), Array(repeating: .empty, count: 5))
        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.name, "Ivysaur")
        XCTAssertEqual(lead.level, 60)
    }

    func test_GivenTheRepresentativeIsAnEggWithHatchProgress_WhenBuildingTheMenu_ThenTheLeadIsAnEggWithItsProgressAndTheMemberStaysInTheList() async throws {
        let s = try open(party: [hpmEgg("egg", usage: 2_500_000), hpmRat()], rep: "egg", difficulty: 2)
        await settle(s)
        XCTAssertTrue(s.isEgg)
        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.slotID, "egg")
        XCTAssertEqual(lead.kind, .egg)
        XCTAssertNil(lead.level)
        XCTAssertEqual(lead.progress, s.eggProgress, accuracy: 1e-9)
        XCTAssertEqual(lead.progress, 2_500_000 / Double(s.eggHatchThreshold), accuracy: 1e-9)
        XCTAssertNil(lead.stripeType)
        XCTAssertEqual(lead.types, [])
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(slotIDs(rows), ["rat", nil, nil, nil, nil])
        XCTAssertEqual(rows[0].level, 100)
    }

    func test_GivenTypesNotLoadedOrOfAnUnknownName_WhenBuildingTheMenu_ThenStripesAreNeutralAndNothingCrashes() async throws {
        // 2 answers an unknown type name, 20 (Raticate) has no details at all (the fetch fails), 16 answers nothing known first.
        let s = try open(party: [hpmIvy(), hpmRat(), hpmPid()], rep: "ivy", types: [2: ["shadow"], 16: ["shadow", "flying"]])
        await settle(s, speciesIDs: [2, 20, 16])
        let lead = HomePartyMenu.lead(store: s)
        XCTAssertEqual(lead.name, "Ivysaur", "a lead card with unknown types is still a full card")
        XCTAssertEqual(lead.level, 60)
        XCTAssertNil(lead.stripeType, "unknown type name = neutral")
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows[0].types, [], "no details = no types")
        XCTAssertNil(rows[0].stripeType)
        XCTAssertEqual(rows[1].stripeType, .flying, "the first KNOWN type colours the stripe")
        XCTAssertEqual(rows.map(\.name), ["Raticate", "Pidgey", "", "", ""])
    }

    // MARK: Mounted Home (OCR)

    private struct Seen {
        let readings: [[String]]
        func containsAny(_ needles: [String]) -> Bool {
            readings.contains { $0.contains { c in
                let s = c.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").lowercased()
                return needles.contains { s.contains($0) }
            } }
        }
        var top: [String] { readings.compactMap(\.first) }
    }

    private func spriteStore() -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-party-menu-sp-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return SpriteStore(directory: dir)
    }

    private func mountHome(_ s: CompanionStore, controller: PartyStripController? = nil) -> NSView {
        let width = PopoverMetrics.contentWidth
        let view = CompanionHeader(store: s, spriteStore: spriteStore(), partyStrip: controller)
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: 700)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 700)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: width, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        addTeardownBlock { @MainActor in
            window.close()
            SpriteLoader.imageCache.removeAllObjects()
        }
        return host
    }

    /// Captures at a fixed 2x, whatever the runner's backing scale. CI drew this Home at its 1x backing scale and Vision
    /// then read every line upside down ("Lv.60" as "09'17", "Ivysaur" as "JnesAAl"): at low pixel density its text
    /// orientation guess flips (a local 1x downsample already reads "evolution" as "шопп ола"; 2x reads it upright).
    /// Same explicit density as ZeroUsageHomeRenderingTests (defect log, "OCR output is an interpretation of rendered pixels").
    private func capture(_ host: NSView) throws -> NSBitmapImageRep {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((bounds.width * 2).rounded(.up)), pixelsHigh: Int((bounds.height * 2).rounded(.up)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        return bitmap
    }

    private func read(_ host: NSView) throws -> (Seen, NSBitmapImageRep) {
        let bitmap = try capture(host)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
        return (Seen(readings: results.map { $0.topCandidates(10).map(\.string) }), bitmap)
    }

    /// On a timeout the last capture goes into CI's native-render artifact (`PTB_SNAPSHOT_SCREENSHOT_DIR`), so a failure
    /// can be checked against the pixels. Returns where it was written.
    private func saveForDiagnosis(_ bitmap: NSBitmapImageRep) -> String {
        guard let root = ProcessInfo.processInfo.environment["PTB_SNAPSHOT_SCREENSHOT_DIR"] else { return "not saved" }
        let dir = URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent("diagnostics/HomePartyMenu", isDirectory: true)
        let file = dir.appendingPathComponent(name.filter { $0.isLetter || $0.isNumber } + ".png")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
            return file.path
        } catch { return "not saved: \(error)" }
    }

    /// Polls up to 8s until every group of needles has a hit somewhere in the drawn text; returns the last reading.
    private func waitForAll(_ groups: [[String]], in host: NSView, file: StaticString = #filePath, line: UInt = #line) async throws -> Seen {
        let deadline = ContinuousClock.now + .seconds(8)
        var last = Seen(readings: [])
        var bitmap: NSBitmapImageRep?
        while ContinuousClock.now < deadline {
            (last, bitmap) = try read(host)
            if groups.allSatisfy({ last.containsAny($0) }) { return last }
            try await Task.sleep(for: .milliseconds(100))
        }
        let missing = groups.filter { !last.containsAny($0) }
        let capture = bitmap.map { "\($0.pixelsWide)x\($0.pixelsHigh) px, \(saveForDiagnosis($0))" } ?? "none"
        XCTFail("timed out waiting for \(missing); last OCR: \(last.top); capture: \(capture)", file: file, line: line)
        return last
    }

    func test_GivenPartyIvysaurLv60RepRattataLv100AndAnEgg_WhenTheHomeRenders_ThenNamesAndLevelsOfTheLeadAndTheListAreDrawn() async throws {
        // The fixture's experience is stated at difficulty 0.5 (see hpmIvy), so the Home is opened at 0.5: Ivysaur is 5M
        // into Lv.60 and its caption is the 14.5M left to Lv.61 (migrated-past-32 rule), not the 1.11B a 1.0 store computed.
        let s = try open(party: [hpmIvy(), hpmRat(), hpmEgg("egg", usage: 1_250_000)], rep: "ivy", difficulty: 0.5,
                         types: [2: ["grass", "poison"], 20: ["normal"]])
        await settle(s, speciesIDs: [2, 20])
        XCTAssertEqual(HomeProgressCaption.make(store: s), .toNextEvolution(level: 61, tokens: 14_500_000))
        let host = mountHome(s)
        // OCR does not always read every word (CI read Ivysaur, LV.60, Lv.100 and Egg but not "Raticate", #48 class), so
        // the list is anchored on any of what its rows really draw: the name, the level or the egg row.
        _ = try await waitForAll([["ivysaur", "ivysaui"], ["lv.60", "lv60", "lv.6o"],
                                  ["raticate", "raticaté", "raticata", "lv.100", "lv100", "lv.1oo", "egg"]], in: host)
    }

    func test_GivenARowSelected_WhenTheHomeRenders_ThenTheSameThreeActionsAreShown() async throws {
        let s = try open(party: [hpmIvy(), hpmRat()], rep: "ivy", difficulty: 0.5)
        await settle(s)
        let c = PartyStripController(store: s)
        c.select("rat")
        let l = s.l
        let host = mountHome(s, controller: c)
        let needles = [l.partyMakeRepresentative, l.partySendToBox, l.partyRelease].map {
            [$0.replacingOccurrences(of: " ", with: "").lowercased()]
        }
        _ = try await waitForAll(needles, in: host)
    }

    func test_GivenOnlyAnEggRepresentative_WhenTheHomeRenders_ThenTheLeadCardIsAnEggNotAnEmptyPanel() async throws {
        let s = try open(party: [hpmEgg("egg", usage: 2_500_000)], rep: "egg")
        await settle(s)
        let host = mountHome(s)
        _ = try await waitForAll([["egg", "tohatch", "incubat"]], in: host)
    }

    func test_GivenALeadWithUnknownTypes_WhenTheHomeRenders_ThenItsNameAndLevelAreStillDrawn() async throws {
        let s = try open(party: [hpmIvy()], rep: "ivy", difficulty: 0.5, types: [2: ["shadow"]])
        await settle(s, speciesIDs: [2])
        let host = mountHome(s)
        _ = try await waitForAll([["ivysaur", "ivysaui"], ["lv.60", "lv60", "lv.6o"]], in: host)
    }
}
