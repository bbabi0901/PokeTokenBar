import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct RenderEntryProvider: PokeProviding, PokedexEntryProviding {
    let fail: Bool
    func pokedexEntries(speciesID: Int) async throws -> [FlavorText] {
        if fail { throw URLError(.notConnectedToInternet) }
        return [FlavorText(language: "en", text: "When several of these Pokémon gather, their electricity could build and cause lightning storms.")]
    }
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private struct RenderDetailProvider: PokemonDetailProviding {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        PokemonDetails(speciesID: speciesID, name: "pikachu", height: 4, weight: 60, baseExperience: 112,
                       genderRate: 4, types: ["electric"],
                       baseStats: ["hp": 35, "attack": 55, "defense": 40, "special-attack": 50, "special-defense": 50, "speed": 90],
                       abilities: [PokemonAbilityOption(name: "static", slot: 1, isHidden: false)], moves: [])
    }
}

// PR images for #40 (illustrations: sample species and entry text, not assertions).
// Set PTB_DEX_ENTRY_RENDER_DIR to write after-entry.png and after-entry-failed.png.
@MainActor
final class DexEntryTextRenderTests: XCTestCase {
    func test_GivenRenderDirIsSet_WhenRenderingTheDetail_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_DEX_ENTRY_RENDER_DIR"] else {
            throw XCTSkip("set PTB_DEX_ENTRY_RENDER_DIR to write the PR images")
        }
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let spriteDir = out.appendingPathComponent("sprites", isDirectory: true)
        try? FileManager.default.removeItem(at: spriteDir)
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }

        for (name, fail) in [("after-entry", false), ("after-entry-failed", true)] {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("dex-entry-render-\(UUID())")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            var state = CompanionState()
            state.language = .en
            state.dex = [DexEntry(baseID: 25, finalID: 25, chainOrder: [25], rarity: .common,
                                  caughtAt: Date(timeIntervalSince1970: 1_700_000_000), names: [25: ["en": "Pikachu"]])]
            let file = tmp.appendingPathComponent("save.json")
            try JSONEncoder().encode(state).write(to: file)
            let store = CompanionStore(provider: RenderEntryProvider(fail: fail), detailProvider: RenderDetailProvider(),
                                       fileURL: file, pokedexEntryDirectory: tmp.appendingPathComponent("entries"))
            let species = try XCTUnwrap(store.dexSpecies.first)
            let width = PopoverMetrics.contentWidth
            let view = PokemonDetailView(store: store, species: species, onBack: {}, selectedShiny: false,
                                         spriteStore: SpriteStore(directory: spriteDir))
                .frame(width: width).background(Color.white).environment(\.colorScheme, .light)
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: width, height: 640)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
            window.orderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(800))
            host.layoutSubtreeIfNeeded()
            let bounds = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = bounds.size
            host.cacheDisplay(in: bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent("\(name).png"))
        }
    }
}
