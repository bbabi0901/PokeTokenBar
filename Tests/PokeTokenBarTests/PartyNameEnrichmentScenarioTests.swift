import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #9 (name and profile enrichment must reach non-representative party individuals).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/PartyStrip.swift
//     enum PartyStrip { static func displayName(for slot: PartySlot, language: AppLanguage) -> String }
//       the saved name of the slot's current species in `language` (same fallback as AppLanguage.resolveName,
//       form label as PokemonForm.displayName), `#<current species id>` when no saved name resolves.
//       Only meaningful for individual slots (an egg slot is not asserted).
//   Existing API relied on: CompanionStore.backfillMissingDexNames() async, CompanionStore.loadPokemonDetails(speciesID:) async.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int]) -> String {
    let stage = path.count - 1
    return #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(stage),"usedAtStage":1000,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func bulbasaur() -> String { monJSON("bulb", base: 1, path: [1], planned: [1, 2, 3]) }
private func rattata(_ id: String) -> String { monJSON(id, base: 19, path: [19], planned: [19, 20]) }
private func pidgey(_ id: String) -> String { monJSON(id, base: 16, path: [16], planned: [16, 17, 18]) }
private func slot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private func box(_ mons: [String]) -> String { #"{"mons":[\#(mons.joined(separator: ","))],"eggs":[]}"# }
private func v2State(party: [String], boxes: [String] = [#"{"mons":[],"eggs":[]}"#], rep: String = "bulb") -> String {
    #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)","dex":[]}"#
}

private let rattataNames: [Int: [String: String]] = [
    19: ["en": "Rattata", "ko": "꼬렛"],
    20: ["en": "Raticate", "ko": "레트라"],
]
private func rattataLine() -> EvoLine {
    EvoLine(baseID: 19, tree: EvoNode(speciesID: 19, children: [EvoNode(speciesID: 20, children: [])]),
            rarity: .common, names: rattataNames)
}

/// Answers per requested base; records every request. Unknown bases and offline mode throw.
private actor LineProvider: PokeProviding {
    private var lines: [Int: EvoLine]
    private var online = true
    private(set) var requestedBases: [Int] = []
    init(_ lines: [EvoLine]) { self.lines = Dictionary(uniqueKeysWithValues: lines.map { ($0.baseID, $0) }) }
    func setOnline(_ value: Bool) { online = value }
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        requestedBases.append(baseSpeciesID)
        guard online, let line = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
}

/// Answers per species; records every request. Unknown species throw.
private actor DetailsProvider: PokemonDetailProviding {
    private let abilityBySpecies: [Int: String]
    private(set) var requestedSpecies: [Int] = []
    init(_ abilityBySpecies: [Int: String]) { self.abilityBySpecies = abilityBySpecies }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        requestedSpecies.append(speciesID)
        guard let ability = abilityBySpecies[speciesID] else { throw URLError(.badServerResponse) }
        return PokemonDetails(speciesID: speciesID, name: "p\(speciesID)", height: 3, weight: 35, baseExperience: 51,
                              genderRate: 4, types: ["normal"], baseStats: ["hp": 30],
                              abilities: [PokemonAbilityOption(name: ability, slot: 1, isHidden: false)], moves: [])
    }
}

/// Never reached by these scenarios (no usage update is pushed, so no line is needed); keeps the store's detail path off.
private struct NoDetails: PokemonDetailProviding {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.badServerResponse) }
}

@MainActor
final class PartyNameEnrichmentScenarioTests: XCTestCase {
    private func writeSave(_ json: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("party-name-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return file
    }

    private func open(_ file: URL, provider: any PokeProviding, details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        let suite = "party-name-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: provider, detailProvider: details ?? NoDetails(), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func mon(_ s: CompanionStore, _ id: String) throws -> MonState {
        try XCTUnwrap(s.state.ownedMons.first { $0.profile?.instanceID == id }, "no individual \(id)")
    }

    // MARK: AC1

    func test_GivenPartyRepAndNamelessRattata_WhenNameBackfillFinishes_ThenRattataHasEnglishAndKoreanNamesAndTheyPersist() async throws {
        let file = try writeSave(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata("rat"))]))
        let provider = LineProvider([rattataLine()])
        let s = try open(file, provider: provider)
        XCTAssertNil(try mon(s, "rat").names)
        await s.backfillMissingDexNames()
        let rat = try mon(s, "rat")
        XCTAssertEqual(rat.names?[19]?["en"], "Rattata")
        XCTAssertEqual(rat.names?[19]?["ko"], "꼬렛")
        // Reopened over the same file with a provider that can answer nothing: the names came from disk.
        let reopened = try open(file, provider: LineProvider([]))
        XCTAssertEqual(try mon(reopened, "rat").names?[19]?["ko"], "꼬렛")
        XCTAssertEqual(try mon(reopened, "rat").names?[19]?["en"], "Rattata")
    }

    // MARK: AC2

    func test_GivenPartyRepAndRattataWithoutAbilityName_WhenRattataDetailsAreLoaded_ThenRattataAbilityIsRunAwayAndTheRepIsUntouched() async throws {
        let file = try writeSave(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata("rat"))]))
        let details = DetailsProvider([19: "run-away", 1: "overgrow"])
        let s = try open(file, provider: LineProvider([]), details: details)
        XCTAssertNil(try mon(s, "rat").profile?.abilityName)
        await s.loadPokemonDetails(speciesID: 19)
        XCTAssertEqual(try mon(s, "rat").profile?.abilityName, "run-away")
        XCTAssertNil(try mon(s, "bulb").profile?.abilityName, "details of species 19 must not enrich a species-1 individual")
        let asked = await details.requestedSpecies
        XCTAssertEqual(asked, [19])
        // Persisted.
        let reopened = try open(file, provider: LineProvider([]))
        XCTAssertEqual(try mon(reopened, "rat").profile?.abilityName, "run-away")
    }

    // MARK: AC3

    private func namedRattataSlot() throws -> PartySlot {
        var m = try JSONDecoder().decode(MonState.self, from: Data(rattata("rat").utf8))
        m.names = rattataNames
        return PartySlot(id: "rat", mon: m)
    }

    func test_GivenNamedNonRepRattata_WhenAskingTheStripDisplayName_ThenItIsTheCurrentLanguageNameOfTheCurrentSpecies() throws {
        let named = try namedRattataSlot()
        XCTAssertEqual(PartyStrip.displayName(for: named, language: .en), "Rattata")
        XCTAssertEqual(PartyStrip.displayName(for: named, language: .ko), "꼬렛")
    }

    func test_GivenNamelessRattata_WhenAskingTheStripDisplayName_ThenItIsTheSpeciesNumber() throws {
        let nameless = PartySlot(id: "rat", mon: try JSONDecoder().decode(MonState.self, from: Data(rattata("rat").utf8)))
        XCTAssertEqual(PartyStrip.displayName(for: nameless, language: .en), "#19")
        XCTAssertEqual(PartyStrip.displayName(for: nameless, language: .ko), "#19")
    }

    private func evolvedRaticate(named: Bool) throws -> PartySlot {
        var m = try JSONDecoder().decode(MonState.self, from: Data(monJSON("rat", base: 19, path: [19, 20], planned: [19, 20]).utf8))
        if named { m.names = rattataNames }
        return PartySlot(id: "rat", mon: m)
    }

    func test_GivenNamedEvolvedNonRepRaticate_WhenAskingTheStripDisplayName_ThenItIsTheCurrentSpeciesNameNotTheBaseSpeciesName() throws {
        let slot = try evolvedRaticate(named: true)
        XCTAssertEqual(PartyStrip.displayName(for: slot, language: .en), "Raticate")
        XCTAssertEqual(PartyStrip.displayName(for: slot, language: .ko), "레트라")
    }

    func test_GivenNamelessEvolvedRaticate_WhenAskingTheStripDisplayName_ThenItIsTheCurrentSpeciesNumberNotTheBaseNumber() throws {
        let slot = try evolvedRaticate(named: false)
        XCTAssertEqual(PartyStrip.displayName(for: slot, language: .en), "#20")
        XCTAssertEqual(PartyStrip.displayName(for: slot, language: .ko), "#20")
    }

    // MARK: AC4

    func test_GivenPartyRepAndNamelessRattata_WhenTheStoreOpensAndTheNameBackfillRuns_ThenTheRattataLineIsRequested() async throws {
        let file = try writeSave(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata("rat"))]))
        let provider = LineProvider([rattataLine()])
        let s = try open(file, provider: provider)
        await s.backfillMissingDexNames()
        let requested = await provider.requestedBases
        XCTAssertTrue(requested.contains(19), "no request for the non-representative party mon's line: \(requested)")
    }

    // MARK: AC5 (failure path)

    func test_GivenLineRequestFails_WhenBackfillRuns_ThenNoNameChangesAndTheSaveIsUnchanged_AndAfterRecoveryTheNameIsFilled() async throws {
        let file = try writeSave(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata("rat"))]))
        let provider = LineProvider([rattataLine()])
        await provider.setOnline(false)
        let s = try open(file, provider: provider)
        let before = try Data(contentsOf: file)
        await s.backfillMissingDexNames()
        let failedRequests = await provider.requestedBases
        XCTAssertTrue(failedRequests.contains(19), "the failure must come from a real request, not from skipping the mon")
        XCTAssertNil(try mon(s, "rat").names)
        XCTAssertNil(try mon(s, "bulb").names)
        XCTAssertEqual(try Data(contentsOf: file), before)

        await provider.setOnline(true)
        await s.backfillMissingDexNames()
        XCTAssertEqual(try mon(s, "rat").names?[19]?["ko"], "꼬렛")
        XCTAssertEqual(try mon(s, "rat").names?[19]?["en"], "Rattata")
    }

    // MARK: AC6

    func test_GivenRattataInPartyAndBoxWithAPidgeyBoxed_WhenOnlyTheRattataLineIsAvailable_ThenBothRattataGetNamesAndPidgeyDoesNot() async throws {
        let file = try writeSave(v2State(
            party: [slot("bulb", bulbasaur()), slot("ratA", rattata("ratA"))],
            boxes: [box([rattata("ratB"), pidgey("pid")])]))
        let provider = LineProvider([rattataLine()])
        let s = try open(file, provider: provider)
        await s.backfillMissingDexNames()
        XCTAssertEqual(try mon(s, "ratA").names?[19]?["ko"], "꼬렛")
        XCTAssertEqual(try mon(s, "ratB").names?[19]?["ko"], "꼬렛")
        XCTAssertEqual(try mon(s, "ratA").names?[19]?["en"], "Rattata")
        XCTAssertEqual(try mon(s, "ratB").names?[19]?["en"], "Rattata")
        XCTAssertNil(try mon(s, "pid").names)
        XCTAssertNil(try mon(s, "bulb").names)
        XCTAssertNil(try mon(s, "ratA").names?[16], "another line's species id must not leak into the rattata")
    }

    func test_GivenPartyRepAndNamelessRattata_WhenThePartyStripAppearsInAWindow_ThenTheRattataLineIsRequestedAndTheNameIsFilled() async throws {
        let file = try writeSave(v2State(party: [slot("bulb", bulbasaur()), slot("rat", rattata("rat"))]))
        let provider = LineProvider([rattataLine()])
        let s = try open(file, provider: provider)
        let spriteDir = FileManager.default.temporaryDirectory.appendingPathComponent("party-name-sprites-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: spriteDir) }
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let view = PartyStripView(store: s, controller: PartyStripController(store: s), spriteStore: SpriteStore(directory: spriteDir),
                                  onLayout: nil)
            .frame(width: PopoverMetrics.scrollContentWidth)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: PopoverMetrics.scrollContentWidth, height: 200)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)

        var requested: [Int] = []
        var filled = false
        for _ in 0..<60 {   // up to ~3s
            requested = await provider.requestedBases
            filled = (try? mon(s, "rat").names?[19]?["en"]) == "Rattata"
            if requested.contains(19) && filled { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(requested.contains(19), "the strip appearing did not request the rattata line: \(requested)")
        XCTAssertTrue(filled, "the rattata's name was not filled after the strip appeared")
    }
}
