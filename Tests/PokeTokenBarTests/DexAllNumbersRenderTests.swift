import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct AllNumbersRenderProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// PR images for #34 (illustrations: synthetic sprites and sample species, not assertions).
// Set PTB_DEX_ALL_RENDER_DIR to write PNGs; PTB_DEX_ALL_RENDER_PREFIX names them (default "after").
@MainActor
final class DexAllNumbersRenderTests: XCTestCase {
    private func store(owned: [Int: String]) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dex-all-render-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = owned.sorted { $0.key < $1.key }.map { id, name in
            DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common,
                     caughtAt: Date(timeIntervalSince1970: 1_700_000_000), isShiny: false, names: [id: ["en": name]])
        }
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: AllNumbersRenderProvider(), fileURL: file)
    }

    /// A colored blob with eyes on a transparent background — stands in for a downloaded sprite.
    private func sprite(_ number: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: 96, height: 96))
        image.lockFocus()
        NSColor(hue: CGFloat(number % 12) / 12, saturation: 0.7, brightness: 0.9, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 16, y: 8, width: 64, height: 60)).fill()
        NSBezierPath(ovalIn: NSRect(x: 26, y: 52, width: 14, height: 30)).fill()
        NSBezierPath(ovalIn: NSRect(x: 56, y: 52, width: 14, height: 30)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 32, y: 36, width: 10, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 54, y: 36, width: 10, height: 10)).fill()
        image.unlockFocus()
        return image
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheDexGrid_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_DEX_ALL_RENDER_DIR"] else {
            throw XCTSkip("set PTB_DEX_ALL_RENDER_DIR to write the PR images")
        }
        let prefix = ProcessInfo.processInfo.environment["PTB_DEX_ALL_RENDER_PREFIX"] ?? "after"
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let spriteDir = out.appendingPathComponent("sprites", isDirectory: true)
        try? FileManager.default.removeItem(at: spriteDir)
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        let sprites = SpriteStore(directory: spriteDir)
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }

        // Every sprite is a file in the injected directory; "unavailable" numbers are undecodable files, so
        // nothing touches the network and those cells show the question-mark placeholder.
        let unavailable: Set<Int> = [10, 14, 154, 160]
        for number in (1...16).map({ $0 }) + Array(152...167) + Array(252...267) {
            let file = spriteDir.appendingPathComponent(SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png")
            if unavailable.contains(number) {
                try Data("not a png".utf8).write(to: file)
            } else {
                let tiff = try XCTUnwrap(sprite(number).tiffRepresentation)
                let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
                try png.write(to: file)
            }
        }
        // The pre-change grid has no injectable sprite directory: seed the shared cache path instead.
        for number in [1, 4, 7, 152, 155, 158] {
            let key = SpriteLoader.cacheDir.appendingPathComponent(
                SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png").path as NSString
            SpriteLoader.imageCache.setObject(sprite(number), forKey: key)
        }

        func write<V: View>(_ view: V, _ fileName: String, height: CGFloat, dark: Bool = false) async throws {
            let width = PopoverMetrics.contentWidth
            let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(dark ? Color(white: 0.12) : Color.white).environment(\.colorScheme, dark ? .dark : .light)))
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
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
            try png.write(to: out.appendingPathComponent(fileName))
            XCTAssertGreaterThan(png.count, 1000, fileName)
        }

        let kanto = [1: "Bulbasaur", 4: "Charmander", 7: "Squirtle"]
        let johto = [152: "Chikorita", 155: "Cyndaquil", 158: "Totodile"]
        func view(_ owned: [Int: String], region: PokedexRegion?) throws -> some View {
            let nav = PopoverNavigation()
            nav.tab = .collection
            nav.dexRegion = region
            return CollectionView(store: try store(owned: owned), navigation: nav, spriteStore: sprites)
        }
        try await write(try view(kanto, region: nil), "\(prefix)-dex-page1.png", height: 520)
        try await write(try view(kanto, region: nil), "\(prefix)-dex-page1-dark.png", height: 520, dark: true)
        guard prefix == "after" else { return }
        // Hoenn chosen while only Johto species are owned: page 1 is nothing but missing cells.
        try await write(try view(johto, region: .hoenn), "\(prefix)-dex-missing-page.png", height: 520)
        try await write(try view(kanto.merging(johto) { a, _ in a }, region: .johto), "\(prefix)-dex-johto.png", height: 520)
    }
}
