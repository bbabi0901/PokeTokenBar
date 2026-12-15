import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// PR image export for #17: Settings with and without the update section. Runs only with PTB_SCREENSHOT_DIR.
@MainActor
final class UpdateCheckSettingsScreenshotTests: XCTestCase {
    func testExportSettingsWithAndWithoutUpdateSection() async throws {
        guard let directory = ProcessInfo.processInfo.environment["PTB_SCREENSHOT_DIR"] else {
            throw XCTSkip("PTB_SCREENSHOT_DIR not set")
        }
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        try await export(enabled: true, to: "before-settings.png", directory: directory)
        try await export(enabled: false, to: "after-settings.png", directory: directory)
    }

    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }

    private func export(enabled: Bool, to name: String, directory: String) async throws {
        let suite = "UpdateCheckSettingsScreenshot-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let usage = UsageStore(providers: [], autoRefresh: false, defaults: defaults)
        let companion = CompanionStore(fileURL: file, defaults: defaults)
        companion.setLanguage(.en)
        let checker = UpdateChecker(defaults: defaults, enabled: enabled)
        let size = NSSize(width: PopoverMetrics.width, height: 460)
        let host = NSHostingView(rootView: SettingsView(onClose: {}, onChooseRepresentative: {})
            .environment(companion).environment(usage).environment(checker)
            .environment(\.colorScheme, .light)
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        // Settings scrolls; bring the notifications/update area into view.
        let scrollY = Double(ProcessInfo.processInfo.environment["PTB_SCROLL_Y"] ?? "") ?? 1000
        if let scroll = descendants(host).compactMap({ $0 as? NSScrollView }).first {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: scrollY))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await Task.sleep(for: .milliseconds(200))
            host.layoutSubtreeIfNeeded()
        }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
    }
}
