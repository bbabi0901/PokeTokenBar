import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct TypeFilterRenderProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// PR images for #37 (illustrations: synthetic sprites and sample species, not assertions).
// Set PTB_DEX_TYPE_RENDER_DIR to write after-dex-{toolbar,type-fire,type-long}.png.
@MainActor
final class DexTypeFilterRenderTests: XCTestCase {
    private func store(owned: [Int: String], language: AppLanguage = .en) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dex-type-render-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = language
        state.dex = owned.sorted { $0.key < $1.key }.map { id, name in
            DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common,
                     caughtAt: Date(timeIntervalSince1970: 1_700_000_000), isShiny: false, names: [id: ["en": name]])
        }
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: TypeFilterRenderProvider(), fileURL: file)
    }

    private func sprite(_ number: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: 96, height: 96))
        image.lockFocus()
        NSColor(hue: CGFloat(number % 12) / 12, saturation: 0.7, brightness: 0.9, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 16, y: 8, width: 64, height: 60)).fill()
        NSBezierPath(ovalIn: NSRect(x: 26, y: 52, width: 14, height: 30)).fill()
        NSBezierPath(ovalIn: NSRect(x: 56, y: 52, width: 14, height: 30)).fill()
        image.unlockFocus()
        return image
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheTypeFilter_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_DEX_TYPE_RENDER_DIR"] else {
            throw XCTSkip("set PTB_DEX_TYPE_RENDER_DIR to write the PR images")
        }
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let spriteDir = out.appendingPathComponent("sprites", isDirectory: true)
        try? FileManager.default.removeItem(at: spriteDir)
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        let sprites = SpriteStore(directory: spriteDir)
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        for number in 1...260 {
            let file = spriteDir.appendingPathComponent(SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png")
            let tiff = try XCTUnwrap(sprite(number).tiffRepresentation)
            try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])).write(to: file)
        }

        let owned = [1: "Bulbasaur", 4: "Charmander", 7: "Squirtle", 152: "Chikorita", 155: "Cyndaquil", 158: "Totodile"]
        for (type, name, language) in [(PokemonType?.none, "toolbar", AppLanguage.en), (.fire, "type-fire", .en), (.electric, "type-long", .ru)] {
            let nav = PopoverNavigation()
            nav.tab = .collection
            nav.dexType = type
            let view = CollectionView(store: try store(owned: owned, language: language), navigation: nav, spriteStore: sprites)
            let width = PopoverMetrics.contentWidth
            let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
            host.frame = NSRect(x: 0, y: 0, width: width, height: 520)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
            window.orderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            let bounds = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = bounds.size
            host.cacheDisplay(in: bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent("after-dex-\(name).png"))
            XCTAssertGreaterThan(png.count, 1000, name)
        }
    }
}
