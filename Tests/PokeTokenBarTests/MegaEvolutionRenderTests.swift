import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// Opt-in PNG export for the #86 PR images. **Skipped unless `PTB_RENDER86_DIR` names a directory.**
/// Sample data on temporary saves; sprites and names come from the network (a throwaway sprite cache).
@MainActor
final class MegaEvolutionRenderTests: XCTestCase {
    private struct Provider: PokeProviding, PokemonDetailProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine {
            func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
            guard baseSpeciesID == 4 else { throw URLError(.fileDoesNotExist) }
            return EvoLine(baseID: 4, tree: node(4, [node(5, [node(6)])]), rarity: .common,
                           names: [4: ["en": "Charmander"], 5: ["en": "Charmeleon"], 6: ["en": "Charizard"]])
        }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
        private func details(_ id: Int, _ species: Int, _ types: [String]) -> PokemonDetails {
            PokemonDetails(speciesID: species, name: "s\(id)", height: 17, weight: 905, baseExperience: 267, genderRate: 1,
                           types: types, baseStats: ["hp": 78, "attack": 84, "defense": 78, "special-attack": 109, "special-defense": 85, "speed": 100],
                           abilities: [])
        }
        func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { details(speciesID, speciesID, ["fire", "flying"]) }
        func pokemonDetails(megaPokemonID: Int, speciesID: Int) async throws -> PokemonDetails {
            details(megaPokemonID, speciesID, megaPokemonID == 10034 ? ["fire", "dragon"] : ["fire", "flying"])
        }
    }

    private func monObject(_ id: String, path: [Int], mega: String? = nil) -> String {
        let megaField = mega.map { #","mega":"\#($0)","megaStone":"charizardite-\#($0.suffix(1))""# } ?? ""
        return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count)\#(megaField),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":52,"growthTokens":0,"moves":[]}}"#
    }

    private func mon(_ id: String, path: [Int], mega: String? = nil) -> String {
        #"{"id":"\#(id)","mon":\#(monObject(id, path: path, mega: mega))}"#
    }

    private func store(rep: String, party: [String], boxed: [String] = [], inventory: String, megaSeen: String = "[]") async throws -> CompanionStore {
        let boxedMons = boxed.joined(separator: ",")
        let dex = #"{"baseID":4,"finalID":6,"chainOrder":[4,5,6],"rarity":"common","caughtAt":1700000000,"isShiny":false,"nature":"brave","names":{"4":{"en":"Charmander"},"5":{"en":"Charmeleon"},"6":{"en":"Charizard"}}}"#
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":30000000000,"spentTokens":0,"party":[\#(([rep] + party).joined(separator: ","))],"boxes":[{"mons":[\#(boxedMons)],"eggs":[]}],"representativeID":"lead","dex":[\#(dex)],"inventory":\#(inventory),"megaSeen":\#(megaSeen)}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("render86-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "render86-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: Provider(), detailProvider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                               fileURL: file, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let charizard = try XCTUnwrap(MegaEvolutions.entry(pokemonID: 10034))
        await s.loadMegaDetails(charizard)
        await s.loadMegaDetails(try XCTUnwrap(MegaEvolutions.entry(pokemonID: 10035)))
        await s.loadPokemonDetails(speciesID: 6)
        await s.loadFormNames(MegaEvolutions.entries(speciesID: 6).map(MegaEvolutions.nameResource))
        return s
    }

    private func png<V: View>(_ view: V, height: CGFloat, to file: URL) async throws {
        let width = PopoverMetrics.contentWidth
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(5))   // sprites and names load asynchronously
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

    func test_GivenRenderDirIsSet_WhenRenderingMegaEvolution_ThenShopBagPartyHomeBoxAndDexPngsAreWritten() async throws {
        guard let path = ProcessInfo.processInfo.environment["PTB_RENDER86_DIR"], !path.isEmpty else {
            throw XCTSkip("set PTB_RENDER86_DIR to write the #86 PR images")
        }
        let out = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let pikachu = mon("lead", path: [25])

        // Shop: the Evolution tab with the Mega Stones group (Charizard is in the Pokédex, so its two stones are for sale).
        let shop = try await store(rep: pikachu, party: [], inventory: "{}")
        try await png(ScrollView { VStack(alignment: .leading) { ShopEvolutionList(store: shop) }.padding(8) },
                      height: 330, to: out.appendingPathComponent("shop-mega-stones.png"))

        // Bag: an owned stone.
        let bag = try await store(rep: pikachu, party: [], inventory: #"{"charizardite-x":1}"#)
        try await png(ScrollView { VStack(alignment: .leading) { BagEvolutionList(store: bag) }.padding(8) },
                      height: 230, to: out.appendingPathComponent("bag-mega-stone.png"))

        // Party: a selected Charizard with both stones gets [Mega Evolve] x2 beside the usual buttons.
        let party = try await store(rep: pikachu, party: [mon("zard", path: [4, 5, 6])],
                                    inventory: #"{"charizardite-x":1,"charizardite-y":1}"#)
        let c1 = PartyStripController(store: party)
        c1.select("zard")
        try await png(HomePartyMenuView(store: party, controller: c1, eggImminent: false, spriteStore: sprites) { EmptyView() },
                      height: 400, to: out.appendingPathComponent("party-mega-evolve.png"))

        // Home: Mega Charizard X as the lead, with [Revert] in its action row, and a second one in the party.
        let home = try await store(rep: mon("lead", path: [4, 5, 6], mega: "mega-x"), party: [mon("m2", path: [4, 5, 6], mega: "mega-y")],
                                   inventory: #"{"charizardite-x":1,"charizardite-y":1}"#)
        let c2 = PartyStripController(store: home)
        c2.select("lead")
        try await png(HomePartyMenuView(store: home, controller: c2, eggImminent: false, spriteStore: sprites) {
            SpriteView(speciesID: 6, size: 80, animated: true, spriteStore: sprites, form: home.currentSpriteForm).frame(height: 80)
        }, height: 330, to: out.appendingPathComponent("home-mega-charizard-x.png"))

        // Box: a boxed Mega Charizard X selected with [Revert].
        let box = try await store(rep: pikachu, party: [], boxed: [monObject("x", path: [4, 5, 6], mega: "mega-x")],
                                  inventory: #"{"charizardite-x":1}"#)
        let controller = BoxController(store: box)
        controller.select("x")
        try await png(BoxGridView(store: box, controller: controller, spriteStore: sprites), height: 560,
                      to: out.appendingPathComponent("box-mega-charizard-x.png"))

        // Dex: the mega slot picker after the individual has mega-evolved once.
        let dex = try await store(rep: pikachu, party: [], inventory: "{}", megaSeen: "[10034]")
        let species = try XCTUnwrap(dex.dexSpecies.first { $0.id == 6 })
        try await png(PokemonDetailView(store: dex, species: species, onBack: {}, spriteStore: sprites,
                                        initialMega: MegaEvolutions.entry(pokemonID: 10034)),
                      height: 360, to: out.appendingPathComponent("dex-mega-slot.png"))
    }
}
