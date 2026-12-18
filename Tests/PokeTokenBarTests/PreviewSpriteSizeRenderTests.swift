import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct SizeRenderProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// PR images for #75 (illustrations of sample data, not assertions). Set PTB_PREVIEW_SPRITE_RENDER_DIR to write PNGs;
// PTB_PREVIEW_SPRITE_RENDER_PREFIX (default "after") prefixes the file names.
@MainActor
final class PreviewSpriteSizeRenderTests: XCTestCase {
    private func store() throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("preview-sprite-render-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        func mon(_ id: String, _ species: Int, shiny: Bool = false) -> MonState {
            var m = MonState(baseID: species, pathIDs: [species], plannedPathIDs: [species], stageIndex: 0, usedAtStage: 0,
                             rarity: .common, totalForms: 1)
            m.isShiny = shiny
            m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
            return m
        }
        var state = CompanionState()
        state.language = .en
        state.party = [PartySlot(id: "p0", mon: mon("p0", 25)), PartySlot(id: "p1", mon: mon("p1", 4)),
                       PartySlot(id: "p2", mon: mon("p2", 7, shiny: true)), PartySlot(id: "p3", mon: mon("p3", 1)),
                       PartySlot(id: "p4", mon: mon("p4", 133)), PartySlot(id: "egg", mon: nil, egg: { var e = EggState(); e.usage = 1_250_000; return e }())]
        state.representativeID = "p0"
        let species = [25, 4, 7, 1, 133, 39, 52, 54, 58, 60, 63, 66]
        state.boxes[0].mons = (0..<24).map { mon("b\($0)", species[$0 % species.count], shiny: $0 % 7 == 3) }
        try JSONEncoder().encode(state).write(to: file)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "preview-sprite-render-\(UUID())"))
        return CompanionStore(provider: SizeRenderProvider(), fileURL: file, rng: SeededRNG(seed: 3),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheBoxAndTheHome_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_PREVIEW_SPRITE_RENDER_DIR"] else {
            throw XCTSkip("set PTB_PREVIEW_SPRITE_RENDER_DIR to write the PR images")
        }
        let prefix = ProcessInfo.processInfo.environment["PTB_PREVIEW_SPRITE_RENDER_PREFIX"] ?? "after"
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let s = try store()

        func write<V: View>(_ view: V, _ fileName: String, width: CGFloat, height: CGFloat) async throws {
            let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
            window.orderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .seconds(4))   // sprites download on first use
            host.layoutSubtreeIfNeeded()
            let bounds = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = bounds.size
            host.cacheDisplay(in: bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent(fileName))
            XCTAssertGreaterThan(png.count, 1000, fileName)
        }

        try await write(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: sprites),
                        "\(prefix)-box-24.png", width: PopoverMetrics.scrollContentWidth, height: 340)
        try await write(CompanionHeader(store: s, spriteStore: sprites, partyStrip: nil),
                        "\(prefix)-home-party.png", width: PopoverMetrics.contentWidth, height: 480)
    }
}
