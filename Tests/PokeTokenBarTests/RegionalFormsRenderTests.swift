import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// Opt-in PNG export for the #82 PR images. **Skipped unless `PTB_RENDER82_DIR` names a directory.**
/// Sample data on temporary saves; sprites and form names come from the network (a throwaway sprite cache).
/// Writes Home, the Box and the Pokédex detail (form picker) of Alolan Vulpix/Ninetales, Galarian Ponyta
/// and Hisuian Growlithe.
@MainActor
final class RegionalFormsRenderTests: XCTestCase {
    private struct Provider: PokeProviding, PokemonDetailProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
        func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { try await pokemonDetails(speciesID: speciesID, form: nil) }
        func pokemonDetails(speciesID: Int, form: PokemonForm?) async throws -> PokemonDetails {
            let types: [String: [String]] = ["37-": ["fire"], "37-alola": ["ice"], "38-alola": ["ice", "fairy"],
                                             "77-galar": ["psychic"], "58-hisui": ["fire", "rock"]]
            let key = "\(speciesID)-\((form?.isRegional ?? false) ? form!.rawValue : "")"
            return PokemonDetails(speciesID: speciesID, name: key, height: 6, weight: 99, baseExperience: 60,
                                  genderRate: 6, types: types[key] ?? ["normal"],
                                  baseStats: ["hp": 38, "attack": 41, "defense": 40, "special-attack": 50, "special-defense": 65, "speed": 65],
                                  abilities: [])
        }
    }

    private func mon(_ id: String, base: Int, path: [Int], form: String?, name: String) -> String {
        let formField = form.map { #","form":"\#($0)""# } ?? ""
        return #"{"baseID":\#(base),"pathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":500000,"rarity":"common","totalForms":\#(path.count)\#(formField),"nature":"modest","names":{"\#(path.last!)":{"en":"\#(name)"}},"profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":28,"growthTokens":0,"moves":[]}}"#
    }

    private let members: [(id: String, base: Int, path: [Int], form: String?, name: String)] = [
        ("vul", 37, [37], "alola", "Vulpix"), ("nin", 37, [37, 38], "alola", "Ninetales"),
        ("pon", 77, [77], "galar", "Ponyta"), ("gro", 58, [58], "hisui", "Growlithe"),
        ("plain", 37, [37], nil, "Vulpix"),
    ]

    private func store(only ids: Set<String>? = nil) async throws -> CompanionStore {
        let members = self.members.filter { ids?.contains($0.id) ?? true }
        let slots = members.map { m in #"{"id":"\#(m.id)","mon":\#(mon(m.id, base: m.base, path: m.path, form: m.form, name: m.name))}"# }
        let boxed = members.map { mon($0.id + "-box", base: $0.base, path: $0.path, form: $0.form, name: $0.name) }
        let owned: [(Int, String?)] = [(37, "alola")]
        let dex = owned.map { id, form -> String in
            let formField = form.map { #","form":"\#($0)""# } ?? ""
            return #"{"baseID":\#(id),"finalID":\#(id),"chainOrder":[\#(id)],"rarity":"common","caughtAt":1700000000,"isShiny":false,"nature":"brave","names":{"\#(id)":{"en":"Vulpix"}}\#(formField)}"#
        }
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(slots.joined(separator: ","))],"boxes":[{"mons":[\#(ids == nil ? boxed.joined(separator: ",") : "")],"eggs":[]}],"representativeID":"vul","dex":[\#(dex.joined(separator: ","))]}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("render82-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "render82-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let provider = Provider()
        let s = CompanionStore(provider: provider, detailProvider: provider, clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                               fileURL: file, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for m in members { await s.loadPokemonDetails(speciesID: m.path.last!, form: m.form.map { PokemonForm($0) }) }
        await s.loadFormNames(PokemonForm.nameResources(speciesID: 37))
        return s
    }

    private func png<V: View>(_ view: V, height: CGFloat, to file: URL) async throws {
        let width = PopoverMetrics.contentWidth
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(4))   // sprites and names load asynchronously
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: file)
        XCTAssertGreaterThan(data.count, 1000, file.lastPathComponent)
    }

    func test_GivenRenderDirIsSet_WhenRenderingRegionalMons_ThenHomeBoxAndDexDetailPngsAreWritten() async throws {
        guard let path = ProcessInfo.processInfo.environment["PTB_RENDER82_DIR"], !path.isEmpty else {
            throw XCTSkip("set PTB_RENDER82_DIR to write the #82 PR images")
        }
        let out = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let s = try await store()
        try await png(CompanionHeader(store: s, spriteStore: sprites), height: 330, to: out.appendingPathComponent("home-regional.png"))
        let nav = PopoverNavigation()
        nav.tab = .box
        try await png(BoxTabView(store: s, navigation: nav, spriteStore: sprites), height: 520, to: out.appendingPathComponent("box-regional.png"))
        // Only the Alolan Vulpix is owned: its page opens on it and the picker still lists the plain form.
        let d = try await store(only: ["vul"])
        let species = try XCTUnwrap(d.formSpecies(speciesID: 37).first { $0.form == PokemonForm("alola") })
        try await png(PokemonDetailView(store: d, species: species, onBack: {}, spriteStore: sprites, facing: .front),
                      height: 560, to: out.appendingPathComponent("dex-detail-alolan-vulpix.png"))
    }
}
