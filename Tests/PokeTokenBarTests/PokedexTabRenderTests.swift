import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct TabRenderProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// PR images for #32 / #39 (illustrations of sample data, not assertions). Set PTB_POKEDEX_TAB_RENDER_DIR to write PNGs.
@MainActor
final class PokedexTabRenderTests: XCTestCase {
    private func store(boxedEgg: Bool = false) throws -> CompanionStore {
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
        if boxedEgg { state.boxes[0].eggs = [PartySlot(id: "boxed", mon: nil, egg: EggState())] }
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: TabRenderProvider(), fileURL: file)
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheTabRowDexTabAndBoxTab_ThenPngsAreWritten() async throws {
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
                    ForEach(PopoverTab.allCases, id: \.self) { Text($0.title(in: l)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
        }
        try await write(TabRow(l: l), "\(prefix)-tabbar.png", height: 50)
        for lang in AppLanguage.allCases {   // five labels must fit 360pt in every language
            try await write(TabRow(l: L(lang)), "\(prefix)-tabbar-\(lang).png", height: 50)
        }

        let nav = PopoverNavigation()
        nav.tab = .collection
        try await write(CollectionView(store: try store(), navigation: nav, spriteStore: sprites), "\(prefix)-dex-tab.png", height: 330)

        let boxStore = try store(boxedEgg: true)
        let boxNav = PopoverNavigation()
        boxNav.tab = .box
        try await write(BoxTabView(store: boxStore, navigation: boxNav, spriteStore: sprites), "\(prefix)-box-tab.png", height: 420)
    }
}
