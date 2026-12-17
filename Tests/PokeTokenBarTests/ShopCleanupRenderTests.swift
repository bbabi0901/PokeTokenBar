import SwiftUI
import XCTest
@testable import PokeTokenBar

private struct RenderProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// PR images for #61 (illustrations of sample data, not assertions). Set PTB_SHOP_CLEANUP_RENDER_DIR to write PNGs;
// PTB_SHOP_CLEANUP_RENDER_PREFIX (default "after") prefixes the file names.
@MainActor
final class ShopCleanupRenderTests: XCTestCase {
    private func store(boxes: Int, used: Int, charm: Bool = false, boxedMons: Int = 0) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shop-cleanup-render-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.usedSinceInstall = used
        state.boxes = Array(repeating: Box(), count: boxes)
        if charm { state.inventory = ["shinyCharm": 1] }
        state.party = [PartySlot(id: "rep", mon: Self.mon("rep"))]
        state.representativeID = "rep"
        state.boxes[0].mons = (0..<boxedMons).map { Self.mon("b\($0)") }
        try JSONEncoder().encode(state).write(to: file)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "shop-cleanup-render-\(UUID())"))
        return CompanionStore(provider: RenderProvider(), fileURL: file, rng: SeededRNG(seed: 3),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private static func mon(_ id: String) -> MonState {
        var mon = MonState(baseID: 25, pathIDs: [25], plannedPathIDs: [25], stageIndex: 0, usedAtStage: 0,
                           rarity: .common, totalForms: 1)
        mon.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        return mon
    }

    func test_GivenRenderDirIsSet_WhenRenderingTheShopBagAndFreeEggNotice_ThenPngsAreWritten() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_SHOP_CLEANUP_RENDER_DIR"] else {
            throw XCTSkip("set PTB_SHOP_CLEANUP_RENDER_DIR to write the PR images")
        }
        let prefix = ProcessInfo.processInfo.environment["PTB_SHOP_CLEANUP_RENDER_PREFIX"] ?? "after"
        let out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let width = PopoverMetrics.contentWidth
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }

        func write<V: View>(_ view: V, _ fileName: String, height: CGFloat, width: CGFloat = width) async throws {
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

        // The shop: everything buyable / short of tokens for the first box / price risen after four boxes / at the cap.
        let nav = PopoverNavigation()
        try await write(ShopView(store: try store(boxes: 1, used: 30_000_000_000), nav: nav), "\(prefix)-shop-buyable.png", height: 520)
        try await write(ShopView(store: try store(boxes: 1, used: 1_500_000_000), nav: nav), "\(prefix)-shop-box-short.png", height: 520)
        try await write(ShopView(store: try store(boxes: 5, used: 30_000_000_000), nav: nav), "\(prefix)-shop-box-5th-price.png", height: 520)
        try await write(ShopView(store: try store(boxes: 10, used: 30_000_000_000, charm: true), nav: nav),
                        "\(prefix)-shop-box-max.png", height: 520)
        try await write(BagView(store: try store(boxes: 1, used: 0, charm: true), nav: nav), "\(prefix)-bag.png", height: 220)

        // The free egg: five releases, then the line the floating pet pops (the pet's callout is an AppKit view,
        // so this redraws it with the same colors and font over the real text).
        let s = try store(boxes: 1, used: 0, boxedMons: 5)
        for i in 0..<5 { XCTAssertTrue(s.release(slotID: "b\(i)")) }
        let text = try XCTUnwrap(s.latestEvent?.text)
        let colors = FloatingPetController.hoverCalloutColors(for: NSAppearance(named: .aqua)!)
        let callout = Text(text).font(.system(size: 11)).foregroundColor(Color(nsColor: colors.text))
            .fixedSize().padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: colors.background)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: colors.border), lineWidth: 0.5))
        let pet = VStack(spacing: 6) {
            callout
            SpriteView(speciesID: 25, size: 64, animated: false, spriteStore: sprites)
        }.padding(16)
        try await write(pet, "\(prefix)-free-egg-notice.png", height: 150, width: 300)
        XCTAssertEqual(s.state.allEggSlots.count, 1)
    }
}
