import SwiftUI
import XCTest
@testable import PokeTokenBar

// PR images for #23 (illustrations of sample data, not assertions). Set PTB_COLLECTION_EMPTY_RENDER_DIR to write PNGs.
@MainActor
final class CollectionEmptyBoxRenderTests: XCTestCase {
    private func store() throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("collection-empty-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[{"id":"lead","egg":{"usage":0}}],"boxes":[{"mons":[],"eggs":[{"id":"boxed","egg":{"usage":0}}]}],"representativeID":"lead","dex":[]}"#
        try Data(json.utf8).write(to: file)
        let suite = "collection-empty-render-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [1: ["en": "P1"]])
        return CompanionStore(provider: StubProvider(value: line), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheUnregisteredBoxedEggCollection_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_COLLECTION_EMPTY_RENDER_DIR"] else {
            throw XCTSkip("set PTB_COLLECTION_EMPTY_RENDER_DIR to write the PR images")
        }
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let width = PopoverMetrics.contentWidth
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }

        func write(_ nav: PopoverNavigation, _ fileName: String) async throws {
            let view = CollectionView(store: try store(), navigation: nav, spriteStore: sprites)
            let host = NSHostingView(rootView: AnyView(view.frame(width: width).background(Color.white).environment(\.colorScheme, .light)))
            host.frame = NSRect(x: 0, y: 0, width: width, height: 700)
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
            try png.write(to: out.appendingPathComponent(fileName))
            XCTAssertGreaterThan(png.count, 1000, fileName)
        }

        let box = PopoverNavigation()
        box.tab = .collection
        try await write(box, "collection-box.png")

        let dex = PopoverNavigation()
        dex.tab = .collection
        dex.pickCollectionSection(.dex)
        try await write(dex, "collection-dex-placeholder.png")
    }
}
