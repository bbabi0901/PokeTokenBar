import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Rendered wiring for issue #153 (OCR: needs an unlocked screen).
// New: UI/HeldItemWindowView.swift `HeldItemWindowView(store:instanceID:onClose:)`.

@MainActor
final class HeldItemRenderScenarioTests: XCTestCase {
    private func screenText<V: View>(_ view: V, anchors: [String], file: StaticString = #filePath, line: UInt = #line) async throws -> String {
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let host = NSHostingView(rootView: AnyView(view.frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        var text = ""
        for _ in 0..<16 {
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = host.bounds.size
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US"]
            text = try TestOCR.perform(request, on: try XCTUnwrap(bitmap.cgImage))
                .compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            if anchors.allSatisfy({ text.localizedCaseInsensitiveContains($0) }) { return text }
        }
        XCTFail("anchors never read: \(anchors)\n\(text)", file: file, line: line)
        return text
    }

    func test_Given_a_fed_holder_When_the_window_is_drawn_Then_item_switches_and_both_buttons_show() async throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("x", [4, 5, 6], stone: "charizardite-x", fed: true)]))
        _ = try await screenText(HeldItemWindowView(store: s, instanceID: "x", onClose: {}),
                                 anchors: ["Charizardite X", "Mega Evolve", "Gigantamax", "Give another item", "Take back"])
    }

    func test_Given_nothing_held_and_a_soup_When_the_window_is_drawn_Then_it_offers_Give_an_item_and_Feed_without_Take_back() async throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("n", [4, 5, 6])], inventory: [heldSoup: 1]))
        let text = try await screenText(HeldItemWindowView(store: s, instanceID: "n", onClose: {}), anchors: ["Give an item", "Feed"])
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Take back"), text)
        XCTAssertFalse(text.localizedCaseInsensitiveContains("Mega Evolve"), text)
    }

    func test_Given_a_held_stone_When_the_bag_is_drawn_Then_the_card_names_the_holder_and_has_Take_back() async throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("x", [4, 5, 6], stone: "charizardite-x")]))
        _ = try await screenText(BagView(store: s, nav: PopoverNavigation(), initialTab: .evolutionItems),
                                 anchors: ["Charizardite X", s.individualLabel("x"), "Take back"])
    }
}
