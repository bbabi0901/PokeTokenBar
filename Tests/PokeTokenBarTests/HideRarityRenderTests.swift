import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// Opt-in PNG exports for the #51 PR images (home header, Pokédex grid, Pokédex detail, shop egg section).
/// Set `PTB_HIDE_RARITY_RENDER_DIR`; uses temporary saves and the existing sprite cache, never the real save.
@MainActor
final class HideRarityRenderTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hide-rarity-render-\(UUID()).json")
    }

    private func png<V: View>(_ view: V, height: CGFloat, to file: URL) async throws {
        let host = NSHostingView(rootView: view.frame(width: PopoverMetrics.contentWidth, height: height)
            .background(Color.white).environment(\.colorScheme, .light))
        host.frame = NSRect(x: 0, y: 0, width: PopoverMetrics.contentWidth, height: height)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: PopoverMetrics.contentWidth, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))   // sprites load asynchronously
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
    }

    func testExportRarityHiddenScreens() async throws {
        guard let output = ProcessInfo.processInfo.environment["PTB_HIDE_RARITY_RENDER_DIR"] else {
            throw XCTSkip("Set PTB_HIDE_RARITY_RENDER_DIR to export the #51 PR images")
        }
        let dir = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Dex: one cell per rarity so the grid shows the single number-badge color.
        var state = CompanionState()
        state.language = .en
        let owned: [(Int, Rarity, String)] = [(1, .common, "Bulbasaur"), (2, .uncommon, "Ivysaur"),
                                              (3, .rare, "Venusaur"), (4, .legendary, "Charmander"), (150, .legendary, "Mewtwo")]
        state.dex = owned.map { id, rarity, name in
            DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: rarity, caughtAt: epoch, names: [id: ["en": name]])
        }
        state.usedSinceInstall = 5_000_000_000
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: HRRenderOffline(), clock: { self.epoch }, fileURL: file, rng: SeededRNG(seed: 1))

        try await png(CollectionView(store: store, navigation: PopoverNavigation()), height: 520,
                      to: dir.appendingPathComponent("dex-grid.png"))
        let mewtwo = try XCTUnwrap(store.dexSpecies.first { $0.id == 150 })
        await store.loadPokemonDetails(speciesID: 150)
        try await png(PokemonDetailView(store: store, species: mewtwo, onBack: {}), height: 700,
                      to: dir.appendingPathComponent("dex-detail.png"))
        try await png(ShopView(store: store, nav: PopoverNavigation()), height: 520,
                      to: dir.appendingPathComponent("shop.png"))

        // Home: a legendary representative.
        let mon = #"{"baseID":150,"pathIDs":[150],"plannedPathIDs":[150],"stageIndex":0,"usedAtStage":1000,"rarity":"legendary","totalForms":1,"isShiny":false,"nature":"modest","profile":{"instanceID":"m","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[{"id":"m","mon":\#(mon)}],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"m","dex":[]}"#
        let homeFile = tempFile()
        defer { try? FileManager.default.removeItem(at: homeFile) }
        try Data(json.utf8).write(to: homeFile)
        let line = EvoLine(baseID: 150, tree: EvoNode(speciesID: 150, children: []), rarity: .legendary, names: [150: ["en": "Mewtwo"]])
        let home = CompanionStore(provider: StubProvider(value: line), clock: { self.epoch }, fileURL: homeFile, rng: SeededRNG(seed: 1))
        home.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                    burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<50 where home.currentLine == nil { try await Task.sleep(for: .milliseconds(100)) }
        try await png(CompanionHeader(store: home, spriteStore: .shared), height: 400, to: dir.appendingPathComponent("home.png"))
    }
}

private struct HRRenderOffline: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}
