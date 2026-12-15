import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// PR image export for #19: Settings general section and the Pokédex species detail.
/// Runs only with PTB_SCREENSHOT_DIR (and PTB_SHOT_PREFIX = before | after).
@MainActor
final class RepresentativePinScreenshotTests: XCTestCase {
    func testExportSettingsAndDexDetail() async throws {
        guard let directory = ProcessInfo.processInfo.environment["PTB_SCREENSHOT_DIR"] else {
            throw XCTSkip("PTB_SCREENSHOT_DIR not set")
        }
        let prefix = ProcessInfo.processInfo.environment["PTB_SHOT_PREFIX"] ?? "after"
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }

        let suite = "RepresentativePinScreenshot-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = [DexEntry(baseID: 25, finalID: 25, chainOrder: [25], rarity: .common,
                              caughtAt: Date(timeIntervalSince1970: 1_700_000_000),
                              names: [25: ["en": "Pikachu"]])]
        try JSONEncoder().encode(state).write(to: file)
        let usage = UsageStore(providers: [], autoRefresh: false, defaults: defaults)
        let companion = CompanionStore(fileURL: file, defaults: defaults)
        let checker = UpdateChecker(defaults: defaults)

        let settings = SettingsView(onClose: {})
            .environment(companion).environment(usage).environment(checker)
        try await render(settings, size: NSSize(width: PopoverMetrics.width, height: 360),
                         to: directory + "/\(prefix)-settings.png")
        let species = try XCTUnwrap(companion.dexSpecies.first { $0.id == 25 })
        let detail = PokemonDetailView(store: companion, species: species, onBack: {})
        try await render(detail, size: NSSize(width: PopoverMetrics.contentWidth, height: 520),
                         to: directory + "/\(prefix)-dex-detail.png")
    }

    private func render<V: View>(_ view: V, size: NSSize, to path: String) async throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .background(Color.white).environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(600))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
    }
}
