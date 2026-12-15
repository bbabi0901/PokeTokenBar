import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// PR image export for #24: the recap and the Settings notifications section. Runs only with
/// PTB_SCREENSHOT_DIR; PTB_SCREENSHOT_PREFIX names the files ("before" / "after").
@MainActor
final class GraduationLeftoversScreenshotTests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    private func stores() throws -> (UsageStore, CompanionStore) {
        let suite = "GraduationLeftoversScreenshot-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let formatter = LocalUsageReader.localDayFormatter(timeZone: calendar.timeZone)
        var ledger = UsageLedger()
        let tokens = [0, 3_200_000, 5_100_000, 8_400_000, 1_900_000, 6_300_000, 2_700_000]
        let today = Date()
        ledger.merge((0..<30).map { back in
            let day = formatter.string(from: calendar.date(byAdding: .day, value: -back, to: today)!)
            let used = tokens[back % tokens.count]
            return DailyUsage(date: day, inputTokens: 0, outputTokens: 0, cacheCreationTokens: 0,
                              cacheReadTokens: 0, totalTokens: used, totalCost: 0, costCoverage: .source)
        })
        ledger.save(to: defaults)
        let usage = UsageStore(providers: [], autoRefresh: false, defaults: defaults)
        let companion = CompanionStore(fileURL: file, defaults: defaults)
        companion.setLanguage(.en)
        return (usage, companion)
    }

    func testExportRecapAndSettingsNotifications() async throws {
        guard let directory = environment["PTB_SCREENSHOT_DIR"], let prefix = environment["PTB_SCREENSHOT_PREFIX"] else {
            throw XCTSkip("PTB_SCREENSHOT_DIR / PTB_SCREENSHOT_PREFIX not set")
        }
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let (usage, companion) = try stores()

        let content = RecapContent(store: usage, companion: companion, scope: .week, offset: 0)
        let renderer = ImageRenderer(content: RecapCard(content: content))
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage)
        let recapPNG = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try recapPNG.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(prefix)-recap.png"))

        let size = NSSize(width: PopoverMetrics.width, height: 460)
        let host = NSHostingView(rootView: SettingsView(onClose: {}, onChooseRepresentative: {})
            .environment(companion).environment(usage).environment(UpdateChecker(defaults: .standard, enabled: false))
            .environment(\.colorScheme, .light)
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        addTeardownBlock { @MainActor in window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let scrollY = Double(environment["PTB_SCROLL_Y"] ?? "") ?? 1000
        if let scroll = descendants(host).compactMap({ $0 as? NSScrollView }).first {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: scrollY))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await Task.sleep(for: .milliseconds(200))
            host.layoutSubtreeIfNeeded()
        }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(prefix)-settings-notifications.png"))
    }

    private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
}
