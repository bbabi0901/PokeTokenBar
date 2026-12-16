import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct TabRenderProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// PR images for #32 (illustrations of sample data, not assertions). Set PTB_POKEDEX_TAB_RENDER_DIR to write PNGs.
@MainActor
final class PokedexTabRenderTests: XCTestCase {
    private func store() throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pokedex-tab-render-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = [
            DexEntry(baseID: 606, finalID: 606, chainOrder: [606], rarity: .common,
                     caughtAt: Date(timeIntervalSince1970: 1_700_000_000), isShiny: false, names: [606: ["en": "Elgyem"]]),
            DexEntry(baseID: 25, finalID: 25, chainOrder: [25], rarity: .common,
                     caughtAt: Date(timeIntervalSince1970: 1_700_000_100), isShiny: true, names: [25: ["en": "Pikachu"]]),
        ]
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: TabRenderProvider(), fileURL: file)
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheTabRowAndSectionRow_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_POKEDEX_TAB_RENDER_DIR"] else {
            throw XCTSkip("set PTB_POKEDEX_TAB_RENDER_DIR to write the PR images")
        }
        let prefix = ProcessInfo.processInfo.environment["PTB_POKEDEX_TAB_RENDER_PREFIX"] ?? "after"
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let width = PopoverMetrics.contentWidth
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }

        func write<V: View>(_ view: V, _ fileName: String, height: CGFloat) async throws {
            let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
            window.orderFront(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(300))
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

        // The popover's bottom tab row, same labels and style as PopoverView.mainContent.
        let l = try store().l
        struct TabRow: View {
            let l: L
            @State var tab = PopoverTab.collection
            var body: some View {
                Picker("", selection: $tab) {
                    Text(l.home).tag(PopoverTab.home)
                    Text(l.shop).tag(PopoverTab.shop)
                    Text(l.bag).tag(PopoverTab.bag)
                    Text(l.collection).tag(PopoverTab.collection)
                }
                .pickerStyle(.segmented).labelsHidden().padding(8)
            }
        }
        try await write(TabRow(l: l), "\(prefix)-tabbar.png", height: 50)

        let nav = PopoverNavigation()
        nav.tab = .collection
        try await write(CollectionView(store: try store(), navigation: nav, spriteStore: sprites), "\(prefix)-sections.png", height: 330)
    }
}
