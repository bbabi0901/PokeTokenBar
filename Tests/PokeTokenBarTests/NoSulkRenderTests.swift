import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// After-renders for #79. **Skipped unless `PTB_RENDER79_DIR` names a directory:**
///
///     PTB_RENDER79_DIR=/some/dir swift test --filter NoSulkRenderTests
///
/// Writes the Pokédex detail (front and back, Pikachu) and the Home card after three idle days.
/// Sprites come from a throwaway `SpriteStore` directory; a failed download is replaced by a labelled placeholder.
@MainActor
final class NoSulkRenderTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { $0.close() }
        windows = []
    }

    private func outputDirectory() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["PTB_RENDER79_DIR"], !path.isEmpty else {
            throw XCTSkip("PTB_RENDER79_DIR not set — render only when asked")
        }
        return URL(fileURLWithPath: path)
    }

    private func placeholderPNG(label: String, color: NSColor) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 16, y: 16, width: 64, height: 64), xRadius: 12, yRadius: 12).fill()
        (label as NSString).draw(at: NSPoint(x: 26, y: 40), withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 14), .foregroundColor: NSColor.white])
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func spriteStore() async throws -> SpriteStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("render79-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = SpriteStore(directory: directory)
        for back in [false, true] {
            let gif = await store.data(speciesID: 25, animated: true, back: back)
            let png = await store.data(speciesID: 25, animated: false, back: back)
            print("render79 sprite \(back ? "back" : "front"): gif=\(gif != nil) png=\(png != nil)")
            if png == nil {
                let key = SpriteStore.cacheKey(speciesID: 25, animated: false, shiny: false, back: back)
                try placeholderPNG(label: back ? "BACK" : "FRONT", color: back ? .systemOrange : .systemBlue)
                    .write(to: directory.appendingPathComponent(key + ".png"))
                print("render79 sprite \(back ? "back" : "front"): PLACEHOLDER (download failed)")
            }
        }
        return store
    }

    private func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(
            view.frame(width: width, height: height).background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        windows.append(window)
        return host
    }

    private func snapshot(_ host: NSView, to url: URL) async throws {
        for _ in 0..<40 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        let bounds = host.bounds
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = bounds.size
        host.cacheDisplay(in: bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        print("wrote \(url.lastPathComponent)")
    }

    func testRenderHomeAfterLongIdle() async throws {
        let directory = try outputDirectory()
        let sprites = try await spriteStore()
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("render79-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let suite = "Render79-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let line = EvoLine(baseID: 25, tree: EvoNode(speciesID: 25, children: []), rarity: .common,
                           names: [25: ["en": "Pikachu"]])
        let clockNow = { now }
        let store = CompanionStore(provider: StubProvider(value: line), clock: clockNow, fileURL: file,
                                   rng: SeededRNG(seed: 5), defaults: defaults)
        store.setLanguage(.en)
        await store.hatch(baseID: 25)
        now = now.addingTimeInterval(60)
        store.update(todayTokensByProvider: ["test": 0], todayDate: "d", monthTotal: 0, burnTier: .idle,
                     limitWarning: false, hasUsageData: true, timeSinceLastUsage: 3 * 86_400)
        let host = mount(CompanionHeader(store: store, spriteStore: sprites), width: PopoverMetrics.contentWidth, height: 420)
        try await snapshot(host, to: directory.appendingPathComponent("popover-home-after-3-days-idle.png"))
    }

    func testRenderDexDetailFrontAndBack() async throws {
        let directory = try outputDirectory()
        let sprites = try await spriteStore()
        var state = CompanionState()
        state.language = .en
        state.dex = [DexEntry(baseID: 25, finalID: 25, chainOrder: [25], rarity: .common,
                              caughtAt: Date(timeIntervalSince1970: 1_700_000_000), names: [25: ["en": "Pikachu"]])]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("render79-dex-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        try JSONEncoder().encode(state).write(to: file)
        let suite = "Render79Dex-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: StubProvider(value: EvoLine(
            baseID: 25, tree: EvoNode(speciesID: 25, children: []), rarity: .common, names: [:])),
            fileURL: file, defaults: defaults)
        let species = try XCTUnwrap(store.dexSpecies.first)
        for (name, facing) in [("front", DexSpriteFacing.front), ("back", .back)] {
            let host = mount(PokemonDetailView(store: store, species: species, onBack: {}, spriteStore: sprites,
                                               facing: facing), width: PopoverMetrics.contentWidth, height: 420)
            try await snapshot(host, to: directory.appendingPathComponent("dex-detail-\(name).png"))
        }
    }
}
