import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Real-view wiring for issue #153: the views hosted offscreen, driven by real clicks and the Esc key.

/// An offscreen window around one view. Points are in the host's top-left space.
@MainActor
final class HeldProbe {
    private let host: NSHostingView<AnyView>
    private let window: NSWindow

    init<V: View>(_ test: XCTestCase, _ view: V, width: CGFloat, height: CGFloat) {
        host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        test.addTeardownBlock { @MainActor [window] in window.close() }
    }

    func settle() async {
        for _ in 0..<4 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// An `NSButton` / `NSSwitch` backed control is pressed directly (a synthetic mouse-down would block in its
    /// tracking loop); everything else takes the events.
    func click(_ point: CGPoint) throws {
        let local = NSPoint(x: point.x, y: host.isFlipped ? point.y : host.bounds.height - point.y)
        var view = host.hitTest(host.convert(local, to: host.superview))
        while let current = view, !(current is NSButton || current is NSSwitch) { view = current.superview }
        if let button = view as? NSButton { return button.performClick(nil) }
        if let toggle = view as? NSSwitch { return toggle.performClick(nil) }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: host.convert(local, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
        }
    }

    /// The darkest brightness drawn inside `rect` (top-left space): a disabled label is drawn lighter than an enabled one.
    func darkest(in rect: CGRect) throws -> CGFloat {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
        var darkest: CGFloat = 1
        for x in Int(rect.minX * scale)..<Int(rect.maxX * scale) {
            for y in Int(rect.minY * scale)..<Int(rect.maxY * scale) {
                if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                    darkest = min(darkest, (c.redComponent + c.greenComponent + c.blueComponent) / 3)
                }
            }
        }
        return darkest
    }

    func escape() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    }

    /// The first scroll view's frame, top-left space.
    func scrollViewFrame() -> CGRect? {
        func find(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap(find).first }
        guard let scroll = find(host) else { return nil }
        let frame = scroll.convert(scroll.bounds, to: host)
        return host.isFlipped ? frame : CGRect(x: frame.minX, y: host.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Recognized lines with their boxes, top-left space.
    private func lines() throws -> [(String, CGRect)] {
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        return try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage)).compactMap { o in
            o.topCandidates(1).first.map { top in
                let b = o.boundingBox
                return (top.string, CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height,
                                           width: b.width * size.width, height: b.height * size.height))
            }
        }
    }

    func text() throws -> String { try lines().map(\.0).joined(separator: "\n") }

    /// Where `word` is, once it shows (5 s).
    func find(_ word: String, file: StaticString = #filePath, line: UInt = #line) async throws -> CGRect {
        var seen: [(String, CGRect)] = []
        for _ in 0..<50 {
            seen = try lines()
            if let hit = seen.first(where: { $0.0.localizedCaseInsensitiveContains(word) }) { return hit.1 }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("\(word) not rendered. Seen: \(seen.map(\.0))", file: file, line: line)
        throw CancellationError()
    }

    func waits(_ word: String) async throws -> Bool {
        for _ in 0..<50 {
            if try text().localizedCaseInsensitiveContains(word) { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    func gone(_ word: String) async throws -> Bool {
        for _ in 0..<30 {
            if try !text().localizedCaseInsensitiveContains(word) { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    func press(_ word: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        let box = try await find(word, file: file, line: line)
        try click(CGPoint(x: box.midX, y: box.midY))
        await settle()
    }
}

@MainActor
private final class Frames {
    var home: HomePartyLayout?
    var box: BoxGridLayout?
    var lead: CGRect = .zero
}

@MainActor
final class HeldItemFlowScenarioTests: XCTestCase {
    private func named(_ mon: MonState, _ name: String) -> MonState {
        var m = mon
        m.names = [m.currentID: ["en": name]]
        return m
    }

    private func popover(_ s: CompanionStore, _ nav: PopoverNavigation) throws -> HeldProbe {
        let suite = "held-popover-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let view = PopoverView()
            .environment(UsageStore(providers: [], autoRefresh: false, defaults: defaults)).environment(s)
            .environment(UpdateChecker(defaults: defaults)).environment(nav)
        return HeldProbe(self, view, width: PopoverMetrics.width, height: 640)
    }

    func test_Given_holders_in_home_rows_and_the_lead_card_When_each_sprite_icon_is_clicked_Then_that_individuals_window_is_requested() async throws {
        let s = try Held.store(self, Held.state(rep: Held.mon("rep", [25], item: .everstone),
                                                party: [Held.mon("zard", [4, 5, 6], stone: "charizardite-x")]))
        let controller = PartyStripController(store: s)
        let frames = Frames()
        let view = HomePartyMenuView(store: s, controller: controller, eggImminent: false, onLayout: { frames.home = $0 }) {
            Color.clear.frame(width: 80, height: 80).background(GeometryReader { proxy in
                let _ = frames.lead = proxy.frame(in: .global)
                Color.clear
            })
        }
        let probe = HeldProbe(self, view, width: PopoverMetrics.contentWidth, height: 520)
        await probe.settle()
        let row = try XCTUnwrap(frames.home).rows[0]
        try probe.click(CGPoint(x: row.minX + 41.5, y: row.maxY - 9.5))
        await probe.settle()
        XCTAssertEqual(controller.itemWindowSlotID, "zard", "row icon")
        controller.closeItemWindow()
        await probe.settle()
        try probe.click(CGPoint(x: frames.lead.maxX - 8.5, y: frames.lead.maxY - 8.5))
        await probe.settle()
        XCTAssertEqual(controller.itemWindowSlotID, "rep", "lead card icon")
    }

    private func boxFrames(_ s: CompanionStore, _ controller: BoxController) async throws -> (HeldProbe, CGRect) {
        let frames = Frames()
        let probe = HeldProbe(self, BoxGridView(store: s, controller: controller, onLayout: { frames.box = $0 }),
                              width: PopoverMetrics.contentWidth, height: 520)
        await probe.settle()
        return (probe, try XCTUnwrap(frames.box).cells[0])
    }

    func test_Given_a_boxed_holder_When_its_cell_icon_is_clicked_Then_its_window_is_requested() async throws {
        let s = try Held.store(self, Held.state(boxes: [[Held.mon("x", [4, 5, 6], stone: "charizardite-x")]]))
        let controller = BoxController(store: s)
        let (probe, cell) = try await boxFrames(s, controller)
        try probe.click(CGPoint(x: cell.maxX - 10.5, y: cell.maxY - 10.5))
        await probe.settle()
        XCTAssertEqual(controller.itemWindowSlotID, "x")
    }

    func test_Given_multi_select_on_a_boxed_holder_When_the_icon_corner_is_clicked_Then_the_cell_is_picked() async throws {
        let s = try Held.store(self, Held.state(boxes: [[Held.mon("x", [4, 5, 6], stone: "charizardite-x")]]))
        let controller = BoxController(store: s)
        controller.toggleSelecting()
        let (probe, cell) = try await boxFrames(s, controller)
        try probe.click(CGPoint(x: cell.midX, y: cell.midY))
        await probe.settle()
        XCTAssertEqual(controller.picked, ["x"], "control: the cell's middle picks")
        controller.togglePick("x")
        await probe.settle()
        try probe.click(CGPoint(x: cell.maxX - 10.5, y: cell.maxY - 10.5))
        await probe.settle()
        XCTAssertEqual(controller.picked, ["x"])
        XCTAssertNil(controller.itemWindowSlotID)
    }

    func test_Given_the_popover_Home_When_the_row_icon_then_Take_back_give_Mega_Feed_Esc_and_an_outside_click_are_used_Then_each_acts() async throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("zard", [4, 5, 6], stone: "charizardite-x")],
                                                inventory: [heldSoup: 1]))
        let probe = try popover(s, PopoverNavigation())
        await probe.settle()
        func openFromIcon() async throws {
            let name = try await probe.find("Charizard")   // the row's name; the window is closed
            try probe.click(CGPoint(x: name.minX - 10.5, y: name.midY + 16))
            await probe.settle()
        }
        func zard() -> MonState? { s.state.individual(id: "zard") }
        /// The switch at the right end of the 280pt card, on the title's line.
        func flip(_ title: String) async throws {
            let box = try await probe.find(title)
            try probe.click(CGPoint(x: (PopoverMetrics.width + 280) / 2 - 12 - 15, y: box.midY))
            await probe.settle()
        }

        try await openFromIcon()
        try await probe.press("Take back")
        XCTAssertNil(zard()?.megaStone, "Take back")
        XCTAssertEqual(Held.bag("charizardite-x", s), 1)

        try await probe.press("Give an item")
        try await probe.press("Charizardite X")
        XCTAssertEqual(zard()?.megaStone, "charizardite-x", "give from the list")

        try await flip(MegaEvolutions.buttonTitle(pokemonID: 10034, language: .en))
        XCTAssertEqual(zard()?.mega, "mega-x", "Mega switch")

        try await probe.press("Feed")
        XCTAssertEqual(zard()?.gmaxFed, true, "Feed")
        XCTAssertEqual(Held.bag(heldSoup, s), 0)

        try probe.escape()
        await probe.settle()
        let closedByEsc = try await probe.gone("Take back")
        XCTAssertTrue(closedByEsc, "Esc closes the window")

        try await openFromIcon()
        let reopened = try await probe.waits("Take back")
        XCTAssertTrue(reopened, "reopened from the icon")
        try probe.click(CGPoint(x: 6, y: 200))
        await probe.settle()
        let closedOutside = try await probe.gone("Take back")
        XCTAssertTrue(closedOutside, "an outside click closes the window")
    }

    func test_Given_the_popover_Box_When_a_cell_icon_is_clicked_Then_the_window_is_drawn() async throws {
        let s = try Held.store(self, Held.state(boxes: [[Held.mon("x", [4, 5, 6], stone: "charizardite-x")]]))
        let nav = PopoverNavigation()
        nav.tab = .box
        let probe = try popover(s, nav)
        await probe.settle()
        let header = try await probe.find("Box 1")
        // Header 28pt, 6pt gap, then 60pt cells; the icon's centre is 10.5pt in from a cell's bottom right.
        try probe.click(CGPoint(x: header.minX + 49.5, y: header.midY + 14 + 6 + 49.5))
        await probe.settle()
        XCTAssertEqual(nav.boxController(for: s).itemWindowSlotID, "x", "the icon was hit")
        let drawn = try await probe.waits("Take back")
        XCTAssertTrue(drawn, "the popover draws the box's window")
    }

    func test_Given_a_stone_in_the_bag_When_its_card_target_is_picked_Then_the_individual_holds_it() async throws {
        let s = try Held.store(self, Held.state(party: [named(Held.mon("zard", [4, 5, 6]), "Zardy")],
                                                inventory: ["charizardite-x": 1]))
        let probe = HeldProbe(self, BagView(store: s, nav: PopoverNavigation(), initialTab: .evolutionItems),
                              width: PopoverMetrics.contentWidth, height: 520)
        await probe.settle()
        try await probe.press(s.l.bagGiveItem)
        try await probe.press("Zardy")
        XCTAssertEqual(s.state.individual(id: "zard")?.megaStone, "charizardite-x")
        XCTAssertEqual(Held.bag("charizardite-x", s), 0)
    }

    func test_Given_a_holder_whose_stone_stops_fitting_as_by_an_evolution_When_saved_Then_the_stone_is_back_in_the_bag() throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("x", [4, 5, 6], stone: "charizardite-x")]))
        s.mutateState { $0.updateEveryMon { if $0.profile?.instanceID == "x" { $0.stageIndex = 1 } } }   // no longer a Charizard
        s.save()
        XCTAssertNil(s.state.individual(id: "x")?.megaStone)
        XCTAssertEqual(Held.bag("charizardite-x", s), 1)
    }

    func test_Given_an_old_style_snapshot_with_a_Mega_and_its_stone_in_the_bag_When_applied_Then_the_Mega_holds_it() throws {
        let s = try Held.store(self, Held.state())
        let old = Held.state(party: [Held.mon("x", [4, 5, 6], mega: "mega-x")], inventory: ["charizardite-x": 1])
        try s.applySave(SaveEnvelope(format: SaveEnvelope.formatID, schema: SaveEnvelope.schemaVersion, appVersion: "1",
                                     exportedAt: heldEpoch, sourceDevice: "Mac", state: old),
                        todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertEqual(s.state.individual(id: "x")?.megaStone, "charizardite-x")
        XCTAssertEqual(s.state.individual(id: "x")?.mega, "mega-x")
        XCTAssertEqual(Held.bag("charizardite-x", s), 0)
    }
}
