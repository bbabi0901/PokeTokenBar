import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Internal tests for #9: bulk name/profile enrichment visits every stored individual.
private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int]) -> String {
    #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":1000,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func mon(_ id: String, _ base: Int) -> String {
    switch base {
    case 1: return monJSON(id, base: 1, path: [1], planned: [1, 2, 3])
    case 4: return monJSON(id, base: 4, path: [4, 5], planned: [4, 5, 6])
    default: return monJSON(id, base: 19, path: [19], planned: [19, 20])
    }
}
private func slot(_ id: String, _ base: Int) -> String { #"{"id":"\#(id)","mon":\#(mon(id, base))}"# }
private func save(party: [String], box: [String] = []) -> String {
    let mons = box.map { mon($0, 19) }.joined(separator: ",")
    return #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(mons)],"eggs":[]}],"representativeID":"bulb","dex":[]}"#
}
private func line(_ base: Int, _ names: [Int: String]) -> EvoLine {
    let ids = names.keys.sorted()
    return EvoLine(baseID: base, tree: EvoNode(speciesID: ids[0], children: ids.dropFirst().map { EvoNode(speciesID: $0, children: []) }),
                   rarity: .common, names: names.mapValues { ["en": $0, "ko": "k\($0)"] })
}

private actor Lines: PokeProviding {
    var lines: [Int: EvoLine]
    private(set) var requested: [Int] = []
    init(_ lines: [EvoLine]) { self.lines = Dictionary(uniqueKeysWithValues: lines.map { ($0.baseID, $0) }) }
    func set(_ l: EvoLine) { lines[l.baseID] = l }
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        requested.append(baseSpeciesID)
        try await Task.sleep(for: .milliseconds(20))
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
}

private struct Details: PokemonDetailProviding {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        PokemonDetails(speciesID: speciesID, name: "p", height: 3, weight: 35, baseExperience: 51, genderRate: 4,
                       types: ["normal"], baseStats: ["hp": 30],
                       abilities: [PokemonAbilityOption(name: "run-away", slot: 1, isHidden: false)], moves: [])
    }
}

@MainActor
final class PartyEnrichmentTests: XCTestCase {
    private func open(_ json: String, _ provider: any PokeProviding) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("party-enrich-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "party-enrich-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: provider, detailProvider: Details(), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func find(_ s: CompanionStore, _ id: String) throws -> MonState {
        try XCTUnwrap(s.state.ownedMons.first { $0.profile?.instanceID == id }, id)
    }

    func test_updateEveryMon_visitsRepresentativeOtherPartyAndBoxedMonsOnceAndSkipsEggs() throws {
        let s = try open(save(party: [slot("bulb", 1), slot("rat", 19), #"{"id":"egg1","egg":{"usage":0}}"#], box: ["boxed"]),
                         Lines([]))
        var state = s.state
        var seen: [String] = []
        state.updateEveryMon { seen.append($0.profile?.instanceID ?? "?") }
        XCTAssertEqual(seen, ["bulb", "rat", "boxed"])
    }

    func test_backfill_fillsRepresentativeAndNonRepresentativeOfTheSameLineWithoutBreakingEither() async throws {
        let l = line(1, [1: "Bulbasaur", 2: "Ivysaur", 3: "Venusaur"])
        let provider = Lines([l])
        let s = try open(save(party: [slot("bulb", 1), slot("bulb2", 1)]), provider)
        await s.backfillMissingDexNames()
        for id in ["bulb", "bulb2"] {
            let m = try find(s, id)
            XCTAssertEqual(m.names?[1]?["en"], "Bulbasaur", id)
            XCTAssertEqual(m.names?[1]?["ko"], "kBulbasaur", id)
            XCTAssertEqual(m.namesVersion, DexEntry.currentNamesVersion, id)
        }
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(s.state.representativeID, "bulb")
    }

    func test_backfill_doesNotOverwriteCurrentNamesAndDoesNotRequestAgain() async throws {
        let provider = Lines([line(19, [19: "Rattata", 20: "Raticate"])])
        let s = try open(save(party: [slot("bulb", 1), slot("rat", 19)]), provider)
        await s.backfillMissingDexNames()
        await provider.set(line(19, [19: "CHANGED", 20: "CHANGED2"]))
        await s.backfillMissingDexNames()
        XCTAssertEqual(try find(s, "rat").names?[19]?["en"], "Rattata")
        let asked = await provider.requested
        XCTAssertEqual(asked.filter { $0 == 19 }.count, 1)
    }

    func test_twoBackfillsStartedTogether_requestTheSameLineOnce() async throws {
        let provider = Lines([line(19, [19: "Rattata", 20: "Raticate"])])
        let s = try open(save(party: [slot("bulb", 1), slot("rat", 19)]), provider)
        async let a: Void = s.backfillMissingDexNames()
        async let b: Void = s.backfillMissingDexNames()
        _ = await (a, b)
        let asked = await provider.requested
        XCTAssertEqual(asked.filter { $0 == 19 }.count, 1)
        XCTAssertEqual(try find(s, "rat").names?[19]?["en"], "Rattata")
    }

    func test_profileEnrichment_fillsSameSpeciesInPartyAndBoxButNotOtherSpecies() async throws {
        let s = try open(save(party: [slot("bulb", 1), slot("rat", 19)], box: ["boxed"]), Lines([]))
        await s.loadPokemonDetails(speciesID: 19)
        XCTAssertEqual(try find(s, "rat").profile?.abilityName, "run-away")
        XCTAssertEqual(try find(s, "boxed").profile?.abilityName, "run-away")
        XCTAssertNil(try find(s, "bulb").profile?.abilityName)
    }

    // PR image (illustration of sample data, not an assertion). Set PTB_PARTY_NAMES_RENDER_DIR to write the PNG.
    func test_GivenRenderDirIsSet_WhenRenderingHomeHeaderWithNamedNonRepSelected_ThenPngIsWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_PARTY_NAMES_RENDER_DIR"] else {
            throw XCTSkip("set PTB_PARTY_NAMES_RENDER_DIR to write the PR image")
        }
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let provider = Lines([line(1, [1: "Bulbasaur", 2: "Ivysaur", 3: "Venusaur"]),
                              line(4, [4: "Charmander", 5: "Charmeleon", 6: "Charizard"]),
                              line(19, [19: "Rattata", 20: "Raticate"])])
        let store = try open(save(party: [slot("bulb", 1), slot("rat", 19), slot("char", 4)]), provider)
        await store.backfillMissingDexNames()
        let sprites = SpriteStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("party-names-sprites-\(UUID().uuidString)", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let controller = PartyStripController(store: store)
        controller.select("char")
        let width = PopoverMetrics.contentWidth
        let host = NSHostingView(rootView: AnyView(CompanionHeader(store: store, spriteStore: sprites, partyStrip: controller)
            .frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 1200)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        host.frame.size = NSSize(width: width, height: max(60, host.fittingSize.height))
        window.setContentSize(host.frame.size)
        try await Task.sleep(for: .milliseconds(100))
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: out.appendingPathComponent("party-names-after.png"))
        XCTAssertGreaterThan(png.count, 1000)
    }
}
