import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #90 (box 5 columns, Home B layout, sprites fitted without clipping). Decision D49 in docs/fork/v2-design.md.
//
// New interface these tests assume (see report):
//   Core/HomePartyMenu.swift
//     struct HomePartyLayout: Equatable { var lead: CGRect; var rows: [CGRect] }
//       // lead card frame and the five side-row frames (in order, empty rows included), in the view's own top-left coordinate space
//   UI/HomePartyMenuView.swift
//     init(store:controller:eggImminent:spriteStore:onLayout: (@MainActor (HomePartyLayout) -> Void)? = nil, leadSprite:)
//   Everything else is existing API with new geometry:
//     BoxGridView: 5 columns x 6 rows of 60pt cells (BoxGridLayout.cells, row-major), sprite content box fitted whole into 54x54, bottom-aligned,
//       horizontally centred, never above 1px = 1pt, the content box = bounds of the non-transparent pixels.
//     HomePartyMenuView: lead card 112pt wide and exactly as tall as the 5 side rows (44pt rows, 4pt gap = 236pt); row sprites fitted into 40x40.
//     CompanionHeader's lead sprite (80pt box) is never clipped: it keeps today's scale (box/96 per px) and shrinks only content that would not fit the box.
//
// Sprites are solid-colour PNGs seeded under the loader's static key, so nothing touches the network or the real save.

private let layoutEpoch = Date(timeIntervalSince1970: 1_700_000_000)

private struct EmptyProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private enum Ink {
    case magenta, green, blue, red, cyan
    var color: NSColor {
        switch self {
        case .magenta: NSColor(deviceRed: 1, green: 0, blue: 1, alpha: 1)
        case .green: NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1)
        case .blue: NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)
        case .red: NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)
        case .cyan: NSColor(deviceRed: 0, green: 1, blue: 1, alpha: 1)
        }
    }
    func matches(_ c: NSColor) -> Bool {
        switch self {
        case .magenta: c.redComponent > 0.8 && c.greenComponent < 0.3 && c.blueComponent > 0.8
        case .green: c.greenComponent > 0.8 && c.redComponent < 0.3 && c.blueComponent < 0.3
        case .blue: c.blueComponent > 0.8 && c.redComponent < 0.3 && c.greenComponent < 0.3
        case .red: c.redComponent > 0.8 && c.greenComponent < 0.3 && c.blueComponent < 0.3
        case .cyan: c.greenComponent > 0.8 && c.blueComponent > 0.8 && c.redComponent < 0.3
        }
    }
}

/// One sprite file: a `canvas`-sized transparent PNG with a solid `content` block (nil = fully transparent; `.full` = the whole canvas).
private struct Seed {
    enum Content { case full, block(w: Int, h: Int), none }
    var species: Int
    var canvas: (w: Int, h: Int)
    var content: Content
    var ink: Ink
    /// Also write the animated (single-frame GIF) twin, which the lead card's animated sprite reads before any download.
    var gif = false
}

@MainActor
final class BoxHomeLayoutScenarioTests: XCTestCase {
    // MARK: Fixtures

    private final class LayoutBox { var layout: BoxGridLayout? }
    private final class HomeBox { var layout: HomePartyLayout? }

    private func scratch() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects/MyProjects/PokeTokenBar-work/box-home-layout-tests/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func spriteStore(_ seeds: [Seed], garbage: [Int] = []) throws -> SpriteStore {
        let dir = try scratch().appendingPathComponent("sprites", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        for seed in seeds {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: seed.canvas.w, pixelsHigh: seed.canvas.h, bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                     bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = NSSize(width: seed.canvas.w, height: seed.canvas.h)
            let (cw, ch): (Int, Int) = switch seed.content {
            case .full: (seed.canvas.w, seed.canvas.h)
            case .block(let w, let h): (w, h)
            case .none: (0, 0)
            }
            let x0 = (seed.canvas.w - cw) / 2, y0 = (seed.canvas.h - ch) / 2   // padding all round: top and bottom both transparent
            for y in 0..<seed.canvas.h {
                for x in 0..<seed.canvas.w {
                    let inside = x >= x0 && x < x0 + cw && y >= y0 && y < y0 + ch
                    rep.setColor(inside ? seed.ink.color : NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0), atX: x, y: y)
                }
            }
            let key = SpriteStore.cacheKey(speciesID: seed.species, animated: false, shiny: false, form: nil, back: false)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent("\(key).png"))
            if seed.gif {
                let gifKey = SpriteStore.cacheKey(speciesID: seed.species, animated: true, shiny: false, form: nil, back: false)
                try XCTUnwrap(rep.representation(using: .gif, properties: [:])).write(to: dir.appendingPathComponent("\(gifKey).gif"))
            }
        }
        for species in garbage {
            let key = SpriteStore.cacheKey(speciesID: species, animated: false, shiny: false, form: nil, back: false)
            try Data("not a png".utf8).write(to: dir.appendingPathComponent("\(key).png"))
        }
        return SpriteStore(directory: dir)
    }

    private func mon(_ id: String, species: Int, names: [String: String]? = nil) -> MonState {
        var m = MonState(baseID: species, pathIDs: [species], plannedPathIDs: [species], stageIndex: 0, usedAtStage: 0,
                         rarity: .common, totalForms: 1, isShiny: false, form: nil)
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.experienceTokens = 0
        if let names { m.names = [species: names] }
        return m
    }

    private func store(party: [MonState], box: [MonState] = [], eggsInBox: Int = 0, language: AppLanguage = .en) throws -> CompanionStore {
        var state = CompanionState()
        state.language = language
        state.party = party.map { PartySlot(id: $0.profile!.instanceID, mon: $0) }
        state.representativeID = party.first?.profile?.instanceID
        var b = Box()
        b.mons = box
        state.boxes = [b]
        let dir = try scratch()
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "box-home-layout-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: EmptyProvider(), clock: { layoutEpoch }, fileURL: file, rng: SeededRNG(seed: 7),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func mount<V: View>(_ view: V, width: CGFloat = PopoverMetrics.contentWidth, height: CGFloat = 520) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close() }
        return host
    }

    private func capture(_ host: NSHostingView<AnyView>) throws -> NSBitmapImageRep {
        host.layoutSubtreeIfNeeded()
        let b = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = b.size
        host.cacheDisplay(in: b, to: bitmap)
        return bitmap
    }

    /// Bounds in points of the `ink` pixels inside `rect` (nil = none). Searches `rect` grown by `slack` so overflow past a cell is seen.
    private func inkBounds(_ bitmap: NSBitmapImageRep, _ ink: Ink, in rect: CGRect, slack: CGFloat = 0) -> CGRect? {
        let r = rect.insetBy(dx: -slack, dy: -slack)
        var found: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
        for y in max(0, Int(r.minY * 2))..<min(bitmap.pixelsHigh, Int(r.maxY * 2)) {
            for x in max(0, Int(r.minX * 2))..<min(bitmap.pixelsWide, Int(r.maxX * 2)) {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), ink.matches(c) else { continue }
                found = found.map { (min($0.minX, x), max($0.maxX, x), min($0.minY, y), max($0.maxY, y)) } ?? (x, x, y, y)
            }
        }
        return found.map { CGRect(x: Double($0.minX) / 2, y: Double($0.minY) / 2,
                                  width: Double($0.maxX - $0.minX + 1) / 2, height: Double($0.maxY - $0.minY + 1) / 2) }
    }

    private func boxLayout(_ s: CompanionStore, _ sprites: SpriteStore, height: CGFloat = 520) async throws -> (NSHostingView<AnyView>, BoxGridLayout) {
        let collected = LayoutBox()
        let host = mount(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: sprites) { collected.layout = $0 }, height: height)
        for _ in 0..<20 where collected.layout?.cells.count != 30 { try await Task.sleep(for: .milliseconds(250)) }
        let layout = try XCTUnwrap(collected.layout, "the box never laid out")
        XCTAssertEqual(layout.cells.count, 30)
        try await Task.sleep(for: .milliseconds(1500))   // sprites decode and draw
        return (host, layout)
    }

    private func homeLayout(_ s: CompanionStore, _ sprites: SpriteStore, width: CGFloat = PopoverMetrics.contentWidth)
        async throws -> (NSHostingView<AnyView>, HomePartyLayout) {
        let collected = HomeBox()
        let host = mount(HomePartyMenuView(store: s, controller: nil, eggImminent: false, spriteStore: sprites,
                                           onLayout: { collected.layout = $0 }) { EmptyView() }, width: width, height: 420)
        for _ in 0..<20 where collected.layout?.rows.count != 5 { try await Task.sleep(for: .milliseconds(250)) }
        let layout = try XCTUnwrap(collected.layout, "the Home party never laid out")
        try await Task.sleep(for: .milliseconds(1500))
        return (host, layout)
    }

    // MARK: AC1 box grid: 5 columns, 60pt cells

    func test_Given_a_box_with_mons_an_empty_box_When_rendered_Then_5_columns_by_6_rows_of_60pt_cells_inside_the_width() async throws {
        let full = try store(party: [mon("rep", species: 25)], box: (1...20).map { mon("m\($0)", species: 100 + $0) })
        let empty = try store(party: [mon("rep", species: 25)])
        for (tag, s) in [("20 mons", full), ("empty", empty)] {
            let (_, layout) = try await boxLayout(s, try spriteStore([]))
            XCTAssertEqual(layout.cells.count, 30, tag)
            for (i, c) in layout.cells.enumerated() {
                XCTAssertEqual(c.width, 60, accuracy: 0.5, "\(tag) cell \(i) width")
                XCTAssertEqual(c.height, 60, accuracy: 0.5, "\(tag) cell \(i) height")
                XCTAssertEqual(c.minX, layout.cells[i % 5].minX, accuracy: 0.5, "\(tag) cell \(i) column (row-major, 5 per row)")
                XCTAssertEqual(c.minY, layout.cells[(i / 5) * 5].minY, accuracy: 0.5, "\(tag) cell \(i) row")
                XCTAssertLessThanOrEqual(c.maxX, PopoverMetrics.scrollContentWidth + 0.5, "\(tag) cell \(i) overflows the width")
            }
            XCTAssertEqual(Set(layout.cells.map { Int($0.minX.rounded()) }).count, 5, "\(tag): five columns")
            XCTAssertEqual(Set(layout.cells.map { Int($0.minY.rounded()) }).count, 6, "\(tag): six rows")
        }
    }

    // MARK: AC2 box fit

    func test_Given_a_247x144_sprite_When_the_box_is_rendered_Then_it_is_54pt_wide_with_its_aspect_whole_and_inside_the_cell() async throws {
        let s = try store(party: [mon("rep", species: 25)], box: [mon("big", species: 4)])
        let sprites = try spriteStore([Seed(species: 4, canvas: (247, 144), content: .full, ink: .magenta)])
        let (host, layout) = try await boxLayout(s, sprites)
        let cell = layout.cells[0]
        let seen = try XCTUnwrap(inkBounds(try capture(host), .magenta, in: cell, slack: 12), "the sprite never drew")
        XCTAssertEqual(seen.width, 54, accuracy: 1, "fills the 54pt box width: \(seen)")
        XCTAssertEqual(seen.width / seen.height, 247.0 / 144.0, accuracy: 0.06, "aspect kept: \(seen)")
        XCTAssertGreaterThanOrEqual(seen.minX, cell.minX - 0.5, "not clipped or spilled left: \(seen) in \(cell)")
        XCTAssertLessThanOrEqual(seen.maxX, cell.maxX + 0.5, "not spilled right: \(seen) in \(cell)")
        XCTAssertGreaterThanOrEqual(seen.minY, cell.minY - 0.5)
        XCTAssertLessThanOrEqual(seen.maxY, cell.maxY + 0.5)
    }

    func test_Given_a_20x30_block_in_a_96x96_transparent_canvas_When_the_box_is_rendered_Then_it_draws_20x30_pt_centred_on_the_bottom_baseline() async throws {
        let s = try store(party: [mon("rep", species: 25)], box: [mon("small", species: 7)])
        let sprites = try spriteStore([Seed(species: 7, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .green)])
        let (host, layout) = try await boxLayout(s, sprites)
        let cell = layout.cells[0]
        let seen = try XCTUnwrap(inkBounds(try capture(host), .green, in: cell, slack: 12), "the sprite never drew")
        XCTAssertEqual(seen.width, 20, accuracy: 1, "1px = 1pt, no upscaling and the transparent padding is trimmed: \(seen)")
        XCTAssertEqual(seen.height, 30, accuracy: 1, "\(seen)")
        XCTAssertEqual(seen.midX, cell.midX, accuracy: 1, "horizontally centred")
        XCTAssertLessThanOrEqual(seen.maxY, cell.maxY + 0.5)
        XCTAssertGreaterThanOrEqual(seen.maxY, cell.maxY - 7, "sits on the bottom of the 54pt sprite box (6pt inside the 60pt cell): \(seen) in \(cell)")
    }

    func test_Given_a_10x10_sprite_When_the_box_is_rendered_Then_it_stays_10pt_and_is_not_blown_up_to_the_54pt_box() async throws {
        let s = try store(party: [mon("rep", species: 25)], box: [mon("tiny", species: 7)])
        let sprites = try spriteStore([Seed(species: 7, canvas: (10, 10), content: .full, ink: .red)])
        let (host, layout) = try await boxLayout(s, sprites)
        let seen = try XCTUnwrap(inkBounds(try capture(host), .red, in: layout.cells[0], slack: 12), "the sprite never drew")
        XCTAssertEqual(seen.width, 10, accuracy: 1, "\(seen)")
        XCTAssertEqual(seen.height, 10, accuracy: 1, "\(seen)")
    }

    func test_Given_three_differently_shaped_sprites_in_one_row_When_the_box_is_rendered_Then_they_share_one_bottom_line_and_each_fits_its_own_way() async throws {
        let s = try store(party: [mon("rep", species: 25)],
                          box: [mon("wide", species: 4), mon("small", species: 7), mon("tall", species: 10), mon("tiny", species: 13)])
        let sprites = try spriteStore([
            Seed(species: 4, canvas: (247, 144), content: .full, ink: .magenta),
            Seed(species: 7, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .green),
            Seed(species: 10, canvas: (128, 128), content: .block(w: 40, h: 100), ink: .blue),
            Seed(species: 13, canvas: (10, 10), content: .full, ink: .red),
        ])
        let (host, layout) = try await boxLayout(s, sprites)
        let bitmap = try capture(host)
        let inks: [Ink] = [.magenta, .green, .blue, .red]
        let seen = try inks.enumerated().map { i, ink in try XCTUnwrap(inkBounds(bitmap, ink, in: layout.cells[i], slack: 12), "cell \(i) never drew") }
        let baseline = seen[0].maxY
        for (i, r) in seen.enumerated() {
            XCTAssertEqual(r.maxY, baseline, accuracy: 1, "cell \(i) bottom is the shared baseline: \(seen)")
            XCTAssertEqual(r.maxY - layout.cells[i].minY, baseline - layout.cells[0].minY, accuracy: 1, "same offset inside its own cell")
        }
        XCTAssertEqual(seen[2].height, 54, accuracy: 1, "a 40x100 block is fitted to the 54pt box height: \(seen[2])")
        XCTAssertEqual(seen[2].width, 21.6, accuracy: 1.2, "\(seen[2])")
        XCTAssertEqual(Set(seen.map { Int($0.height.rounded()) }).count, 4, "four different drawn heights (not one shared size): \(seen)")
    }

    // MARK: AC6 box failure paths

    func test_Given_a_fully_transparent_sprite_a_garbage_file_and_a_missing_one_When_the_box_is_rendered_Then_nothing_crashes_and_the_other_cells_still_fit() async throws {
        let s = try store(party: [mon("rep", species: 25)],
                          box: [mon("clear", species: 4), mon("junk", species: 7), mon("missing", species: 10), mon("ok", species: 13)])
        let sprites = try spriteStore([
            Seed(species: 4, canvas: (96, 96), content: .none, ink: .magenta),
            Seed(species: 13, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .cyan),
        ], garbage: [7])
        let (host, layout) = try await boxLayout(s, sprites)
        let bitmap = try capture(host)
        XCTAssertNil(inkBounds(bitmap, .magenta, in: layout.cells[0], slack: 12), "a transparent sprite draws nothing")
        let ok = try XCTUnwrap(inkBounds(bitmap, .cyan, in: layout.cells[3], slack: 12), "the healthy neighbour still draws")
        XCTAssertEqual(ok.width, 20, accuracy: 1)
        XCTAssertEqual(ok.height, 30, accuracy: 1)
        XCTAssertEqual(layout.cells[0].width, 60, accuracy: 0.5, "the cell of a transparent sprite keeps its size")
        XCTAssertEqual(layout.cells[1].width, 60, accuracy: 0.5)
        XCTAssertEqual(layout.cells[2].width, 60, accuracy: 0.5)
    }

    // MARK: AC3 Home B layout

    private func assertHomeGeometry(_ layout: HomePartyLayout, _ tag: String) {
        XCTAssertEqual(layout.rows.count, 5, tag)
        guard layout.rows.count == 5 else { return }
        XCTAssertEqual(layout.lead.width, 112, accuracy: 0.5, "\(tag): lead width")
        for (i, r) in layout.rows.enumerated() {
            XCTAssertEqual(r.height, 44, accuracy: 0.5, "\(tag): row \(i) height")
            if i > 0 { XCTAssertEqual(r.minY - layout.rows[i - 1].maxY, 4, accuracy: 0.5, "\(tag): gap above row \(i)") }
        }
        XCTAssertEqual(layout.rows[4].maxY - layout.rows[0].minY, 236, accuracy: 1, "\(tag): five rows are 236pt")
        XCTAssertEqual(layout.lead.minY, layout.rows[0].minY, accuracy: 1, "\(tag): lead top = row 1 top")
        XCTAssertEqual(layout.lead.maxY, layout.rows[4].maxY, accuracy: 1, "\(tag): lead bottom = row 5 bottom")
        XCTAssertLessThanOrEqual(layout.lead.maxX, layout.rows[0].minX + 0.5, "\(tag): lead sits left of the rows")
    }

    func test_Given_a_full_party_of_six_When_the_Home_is_rendered_Then_the_112pt_lead_is_as_tall_as_the_five_44pt_rows() async throws {
        let party = [mon("rep", species: 25)] + (1...5).map { mon("m\($0)", species: 100 + $0) }
        let (_, layout) = try await homeLayout(try store(party: party), try spriteStore([]))
        assertHomeGeometry(layout, "6 mons")
    }

    func test_Given_a_party_of_one_and_a_party_of_three_When_the_Home_is_rendered_Then_the_lead_and_the_rows_have_the_same_geometry() async throws {
        let one = try await homeLayout(try store(party: [mon("rep", species: 25)]), try spriteStore([])).1
        let three = try await homeLayout(try store(party: [mon("rep", species: 25), mon("a", species: 101), mon("b", species: 102)]),
                                         try spriteStore([])).1
        assertHomeGeometry(one, "1 mon")
        assertHomeGeometry(three, "3 mons")
        XCTAssertEqual(one.lead.height, three.lead.height, accuracy: 1, "an empty party slot is as tall as a filled one")
    }

    // MARK: AC4 Home side rows

    func test_Given_three_side_sprites_of_different_shapes_When_the_Home_is_rendered_Then_each_fits_whole_inside_40pt_in_its_row() async throws {
        let party = [mon("rep", species: 25), mon("wide", species: 4), mon("small", species: 7), mon("tall", species: 10)]
        let sprites = try spriteStore([
            Seed(species: 4, canvas: (247, 144), content: .full, ink: .magenta),
            Seed(species: 7, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .green),
            Seed(species: 10, canvas: (128, 128), content: .block(w: 40, h: 100), ink: .blue),
        ])
        let (host, layout) = try await homeLayout(try store(party: party), sprites)
        let bitmap = try capture(host)
        let wide = try XCTUnwrap(inkBounds(bitmap, .magenta, in: layout.rows[0], slack: 10), "wide never drew")
        XCTAssertEqual(wide.width, 40, accuracy: 1, "fills the 40pt box width: \(wide)")
        XCTAssertEqual(wide.width / wide.height, 247.0 / 144.0, accuracy: 0.06, "aspect kept: \(wide)")
        let small = try XCTUnwrap(inkBounds(bitmap, .green, in: layout.rows[1], slack: 10), "small never drew")
        XCTAssertEqual(small.width, 20, accuracy: 1, "1px = 1pt: \(small)")
        XCTAssertEqual(small.height, 30, accuracy: 1, "\(small)")
        let tall = try XCTUnwrap(inkBounds(bitmap, .blue, in: layout.rows[2], slack: 10), "tall never drew")
        XCTAssertEqual(tall.height, 40, accuracy: 1, "a 40x100 block is fitted to 40pt: \(tall)")
        XCTAssertEqual(tall.width, 16, accuracy: 1, "\(tall)")
        for (i, r) in [wide, small, tall].enumerated() {
            let row = layout.rows[i]
            XCTAssertGreaterThanOrEqual(r.minX, row.minX - 0.5, "row \(i) not spilled left: \(r) in \(row)")
            XCTAssertLessThanOrEqual(r.maxX, row.maxX + 0.5, "row \(i)")
            XCTAssertGreaterThanOrEqual(r.minY, row.minY - 0.5, "row \(i) not clipped on top: \(r) in \(row)")
            XCTAssertLessThanOrEqual(r.maxY, row.maxY + 0.5, "row \(i) not clipped at the bottom: \(r) in \(row)")
        }
    }

    func test_Given_a_German_party_with_a_very_long_name_When_the_Home_is_rendered_Then_every_row_stays_inside_the_width_beside_the_lead() async throws {
        let long = "Überlanger-Pokémonname-mit-sehr-vielen-Zeichen-Gigadynamax-Glurak"
        let party = [mon("rep", species: 25, names: ["de": long])] + (1...5).map { mon("m\($0)", species: 100 + $0, names: ["de": long]) }
        let (_, layout) = try await homeLayout(try store(party: party, language: .de), try spriteStore([]))
        assertHomeGeometry(layout, "German")
        for (i, r) in layout.rows.enumerated() {
            XCTAssertLessThanOrEqual(r.maxX, PopoverMetrics.contentWidth + 0.5, "row \(i) overflows the popover: \(r)")
            XCTAssertEqual(r.width, layout.rows[0].width, accuracy: 0.5, "row \(i) is not widened by its name")
        }
    }

    // MARK: AC5 other fixed cells: the lead card sprite

    func test_Given_a_247x144_lead_sprite_When_the_Home_header_is_rendered_Then_the_whole_sprite_shows_with_its_aspect_inside_the_112pt_card() async throws {
        let s = try store(party: [mon("rep", species: 25)])
        let sprites = try spriteStore([Seed(species: 25, canvas: (247, 144), content: .full, ink: .magenta, gif: true)])
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let host = mount(CompanionHeader(store: s, spriteStore: sprites, partyStrip: nil), height: 420)
        for _ in 0..<20 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(2000))
        let seen = try XCTUnwrap(inkBounds(try capture(host), .magenta, in: CGRect(x: 0, y: 0, width: host.bounds.width, height: 420)),
                                 "the lead sprite never drew")
        XCTAssertEqual(seen.width / seen.height, 247.0 / 144.0, accuracy: 0.1, "not clipped, whole shape: \(seen)")
        XCTAssertGreaterThan(seen.width, 60, "still big enough to see: \(seen)")
        XCTAssertLessThanOrEqual(seen.maxX, 112, "inside the 112pt lead card: \(seen)")
    }

    func test_Given_a_20x30_block_in_a_transparent_canvas_as_the_lead_When_the_Home_header_is_rendered_Then_it_keeps_todays_80pt_per_96px_scale_and_is_not_cropped_to_1px_per_pt() async throws {
        let s = try store(party: [mon("rep", species: 25)])
        let sprites = try spriteStore([Seed(species: 25, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .green, gif: true)])
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let host = mount(CompanionHeader(store: s, spriteStore: sprites, partyStrip: nil), height: 420)
        for _ in 0..<20 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(2000))
        let seen = try XCTUnwrap(inkBounds(try capture(host), .green, in: CGRect(x: 0, y: 0, width: host.bounds.width, height: 420)),
                                 "the lead sprite never drew")
        // The lead is not capped at 1px = 1pt: a standard 96px canvas keeps today's scale (80pt box / 96px), and only
        // content that would not fit the box shrinks (the 247x144 test above).
        XCTAssertEqual(seen.width, 20 * 80.0 / 96.0, accuracy: 1, "\(seen)")
        XCTAssertEqual(seen.height, 30 * 80.0 / 96.0, accuracy: 1, "\(seen)")
    }
}
