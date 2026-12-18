import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// PR image export for #76: shop and bag tabs. Runs only with PTB_SCREENSHOT_DIR (PTB_SCREENSHOT_PREFIX names the files).
@MainActor
final class ShopBagTabsScreenshotTests: XCTestCase {
    private func makeStore(inventory: [String: Int], heldClaw: Bool) throws -> CompanionStore {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shop-bag-shot-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.usedSinceInstall = 30_000_000_000
        state.inventory = inventory
        var rep = MonState(baseID: 25, pathIDs: [25], plannedPathIDs: [25], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
        rep.profile = PokemonProfile.generate(seed: 5, instanceID: "rep")
        state.party = [PartySlot(id: "rep", mon: rep)]
        if heldClaw {
            var m = MonState(baseID: 4, pathIDs: [4], plannedPathIDs: [4], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1)
            m.profile = PokemonProfile.generate(seed: 6, instanceID: "fire")
            m.heldItem = .razorClaw
            state.party.append(PartySlot(id: "fire", mon: m))
        }
        state.representativeID = "rep"
        try JSONEncoder().encode(state).write(to: file)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "shop-bag-shot-\(UUID())"))
        return CompanionStore(fileURL: file, defaults: defaults)
    }

    private func export<V: View>(_ view: V, to name: String, directory: String) async throws {
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 530)
        let host = NSHostingView(rootView: view.padding(.vertical, 5).frame(width: size.width, height: size.height)
            .background(Color.white).environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(800))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let prefix = ProcessInfo.processInfo.environment["PTB_SCREENSHOT_PREFIX"] ?? ""
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(prefix + name))
    }

    func testExportShopAndBagTabs() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PTB_SCREENSHOT_DIR"] else { throw XCTSkip("PTB_SCREENSHOT_DIR not set") }
        let nav = PopoverNavigation()
        let full = try makeStore(inventory: ["shinyCharm": 1, "expShare": 1, "thunder-stone": 2, "razor-claw": 1], heldClaw: true)
        try await export(ShopView(store: full, nav: nav), to: "shop-basic.png", directory: dir)
        try await export(ShopView(store: full, nav: nav, initialTab: .evolutionItems, initialExpanded: .thunderStone),
                         to: "shop-evolution.png", directory: dir)
        try await export(BagView(store: full, nav: nav), to: "bag-basic.png", directory: dir)
        try await export(BagView(store: full, nav: nav, initialTab: .evolutionItems, initialChoosing: .thunderStone),
                         to: "bag-evolution-targets.png", directory: dir)
        try await export(BagView(store: full, nav: nav, initialTab: .evolutionItems, initialExpanded: .razorClaw),
                         to: "bag-evolution-held.png", directory: dir)
        try await export(BagView(store: full, nav: nav, initialTab: .evolutionItems),
                         to: "bag-evolution-collapsed-holder.png", directory: dir)
        let evoOnly = try makeStore(inventory: ["thunder-stone": 1], heldClaw: false)
        try await export(BagView(store: evoOnly, nav: nav), to: "bag-basic-evolution-only.png", directory: dir)
        let empty = try makeStore(inventory: ["shinyCharm": 1], heldClaw: false)
        try await export(BagView(store: empty, nav: nav, initialTab: .evolutionItems), to: "bag-evolution-empty.png", directory: dir)
    }
}
