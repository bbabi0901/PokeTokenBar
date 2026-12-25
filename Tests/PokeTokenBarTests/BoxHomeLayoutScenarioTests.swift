import AppKit
import SwiftUI
import Vision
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
    enum Anchor { case center, bottomLeft, topRight }
    /// Where the opaque block sits inside the canvas (off-centre content must still be fitted and placed by its bounds).
    var anchor: Anchor = .center
    var form: PokemonForm? = nil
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
            let (x0, y0): (Int, Int) = switch seed.anchor {
            case .center: ((seed.canvas.w - cw) / 2, (seed.canvas.h - ch) / 2)   // padding all round
            case .bottomLeft: (0, seed.canvas.h - ch)
            case .topRight: (seed.canvas.w - cw, 0)
            }
            for y in 0..<seed.canvas.h {
                for x in 0..<seed.canvas.w {
                    let inside = x >= x0 && x < x0 + cw && y >= y0 && y < y0 + ch
                    rep.setColor(inside ? seed.ink.color : NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0), atX: x, y: y)
                }
            }
            let key = SpriteStore.cacheKey(speciesID: seed.species, animated: false, shiny: false, form: seed.form, back: false)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent("\(key).png"))
            if seed.gif {
                let gifKey = SpriteStore.cacheKey(speciesID: seed.species, animated: true, shiny: false, form: seed.form, back: false)
                try XCTUnwrap(rep.representation(using: .gif, properties: [:])).write(to: dir.appendingPathComponent("\(gifKey).gif"))
            }
        }
        for species in garbage {
            let key = SpriteStore.cacheKey(speciesID: species, animated: false, shiny: false, form: nil, back: false)
            try Data("not a png".utf8).write(to: dir.appendingPathComponent("\(key).png"))
        }
        return SpriteStore(directory: dir)
    }

    private func mon(_ id: String, species: Int, names: [String: String]? = nil, form: String? = nil,
                     nature: PokemonNature? = nil, boost: Bool = false) -> MonState {
        var m = MonState(baseID: species, pathIDs: [species], plannedPathIDs: [species], stageIndex: 0, usedAtStage: 0,
                         rarity: .common, totalForms: 1, isShiny: false, form: form.map { PokemonForm($0) })
        m.nature = nature
        m.hasGrowthBoost = boost
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.experienceTokens = 0
        if let names { m.names = [species: names] }
        return m
    }

    private struct TwoTypeDetails: PokemonDetailProviding {
        func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
            PokemonDetails(speciesID: speciesID, name: "p\(speciesID)", height: 3, weight: 35, baseExperience: 51, genderRate: 4,
                           types: ["psychic", "fighting"], baseStats: ["hp": 30], abilities: [])
        }
    }

    private func store(party: [MonState], box: [MonState] = [], eggsInBox: Int = 0, language: AppLanguage = .en,
                       details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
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
        return CompanionStore(provider: EmptyProvider(), detailProvider: details, clock: { layoutEpoch }, fileURL: file, rng: SeededRNG(seed: 7),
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

    /// The lead sprite bobs 3pt every 0.9 s, so one capture lands on a phase that depends on timing and load (#108).
    /// Sample for longer than one period and return the resting position (the lowest one, bob offset 0).
    private func restingInkBounds(_ host: NSHostingView<AnyView>, _ ink: Ink, in rect: CGRect, what: String) async throws -> CGRect {
        var resting: CGRect?
        let clock = ContinuousClock()
        let end = clock.now + .milliseconds(1900)
        repeat {
            if let r = inkBounds(try capture(host), ink, in: rect), r.maxY > (resting?.maxY ?? -.infinity) { resting = r }
            try await Task.sleep(for: .milliseconds(50))
        } while clock.now < end
        return try XCTUnwrap(resting, "\(what) never drew")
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

    // MARK: Rework 1: off-centre content

    private func assertSize(_ r: CGRect, _ w: Double, _ h: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.width, w, accuracy: 1, "\(r)", file: file, line: line)
        XCTAssertEqual(r.height, h, accuracy: 1, "\(r)", file: file, line: line)
    }

    func test_Given_blocks_in_the_centre_the_bottom_left_and_the_top_right_of_their_canvases_When_the_box_is_rendered_Then_all_sit_on_one_baseline_centred_in_their_cells() async throws {
        let s = try store(party: [mon("rep", species: 25)], box: [mon("c", species: 4), mon("bl", species: 7), mon("tr", species: 10)])
        let sprites = try spriteStore([
            Seed(species: 4, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .green),
            Seed(species: 7, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .blue, anchor: .bottomLeft),
            Seed(species: 10, canvas: (96, 96), content: .block(w: 30, h: 20), ink: .red, anchor: .topRight),
        ])
        let (host, layout) = try await boxLayout(s, sprites)
        let bitmap = try capture(host)
        let seen = try [Ink.green, .blue, .red].enumerated().map { i, ink in
            try XCTUnwrap(inkBounds(bitmap, ink, in: layout.cells[i], slack: 12), "cell \(i) never drew")
        }
        assertSize(seen[0], 20, 30)
        assertSize(seen[1], 20, 30)
        assertSize(seen[2], 30, 20)
        for (i, r) in seen.enumerated() {
            XCTAssertEqual(r.midX, layout.cells[i].midX, accuracy: 1, "cell \(i) is centred horizontally whatever the canvas corner: \(r)")
            XCTAssertEqual(r.maxY - layout.cells[i].minY, seen[0].maxY - layout.cells[0].minY, accuracy: 1,
                           "cell \(i) touches the same bottom baseline as the centred one: \(seen)")
        }
    }

    func test_Given_blocks_in_the_centre_the_bottom_left_and_the_top_right_of_their_canvases_When_the_Home_rows_are_rendered_Then_each_sits_whole_and_centred_in_its_40pt_box() async throws {
        let party = [mon("rep", species: 25), mon("c", species: 4), mon("bl", species: 7), mon("tr", species: 10)]
        let sprites = try spriteStore([
            Seed(species: 4, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .green),
            Seed(species: 7, canvas: (96, 96), content: .block(w: 20, h: 30), ink: .blue, anchor: .bottomLeft),
            Seed(species: 10, canvas: (96, 96), content: .block(w: 30, h: 20), ink: .red, anchor: .topRight),
        ])
        let (host, layout) = try await homeLayout(try store(party: party), sprites)
        let bitmap = try capture(host)
        let seen = try [Ink.green, .blue, .red].enumerated().map { i, ink in
            try XCTUnwrap(inkBounds(bitmap, ink, in: layout.rows[i], slack: 10), "row \(i) never drew")
        }
        assertSize(seen[0], 20, 30)
        assertSize(seen[1], 20, 30)
        assertSize(seen[2], 30, 20)
        for (i, r) in seen.enumerated() {
            let row = layout.rows[i]
            XCTAssertGreaterThanOrEqual(r.minX, row.minX - 0.5, "row \(i): \(r) in \(row)")
            XCTAssertLessThanOrEqual(r.maxX, row.maxX + 0.5, "row \(i)")
            XCTAssertGreaterThanOrEqual(r.minY, row.minY - 0.5, "row \(i)")
            XCTAssertLessThanOrEqual(r.maxY, row.maxY + 0.5, "row \(i)")
            XCTAssertEqual(r.midX - row.minX, seen[0].midX - layout.rows[0].minX, accuracy: 1, "row \(i) is centred in its box like the centred one")
            XCTAssertEqual(r.midY - row.minY, seen[0].midY - layout.rows[0].minY, accuracy: 1, "row \(i) vertically too")
        }
    }

    func test_Given_blocks_in_the_centre_the_bottom_left_and_the_top_right_of_a_static_lead_sprite_When_the_Home_header_is_rendered_Then_each_shows_whole_at_todays_scale_in_the_same_place() async throws {
        // Species 1100 has no animated sprite, so the lead draws the static placeholder (no GIF, no network).
        var places: [CGRect] = []
        for (anchor, ink, w, h) in [(Seed.Anchor.center, Ink.green, 20, 30), (.bottomLeft, .blue, 20, 30), (.topRight, .red, 30, 20)] {
            let s = try store(party: [mon("rep", species: 1100)])
            let sprites = try spriteStore([Seed(species: 1100, canvas: (96, 96), content: .block(w: w, h: h), ink: ink, anchor: anchor)])
            s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
            let host = mount(CompanionHeader(store: s, spriteStore: sprites, partyStrip: nil), height: 420)
            try await Task.sleep(for: .milliseconds(2500))
            let seen = try await restingInkBounds(host, ink, in: CGRect(x: 0, y: 0, width: 112, height: 250), what: "\(anchor)")
            XCTAssertEqual(seen.width, Double(w) * 80 / 96, accuracy: 1, "\(anchor) whole, not clipped: \(seen)")
            XCTAssertEqual(seen.height, Double(h) * 80 / 96, accuracy: 1, "\(anchor): \(seen)")
            XCTAssertLessThanOrEqual(seen.maxX, 112, "\(anchor) inside the card")
            places.append(seen)
        }
        for p in places.dropFirst() {
            XCTAssertEqual(p.midX, places[0].midX, accuracy: 1, "an off-centre canvas corner does not move the drawn block: \(places)")
            XCTAssertEqual(p.midY, places[0].midY, accuracy: 1, "\(places)")
        }
    }

    // MARK: Rework 1: animation frames are measured as a union

    private func frame(canvas: Int, block: (w: Int, h: Int), anchor: Seed.Anchor) throws -> NSImage {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: canvas, pixelsHigh: canvas, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: canvas, height: canvas)
        let (x0, y0) = anchor == .bottomLeft ? (0, canvas - block.h) : (canvas - block.w, 0)
        for y in 0..<canvas { for x in 0..<canvas {
            let on = x >= x0 && x < x0 + block.w && y >= y0 && y < y0 + block.h
            rep.setColor(on ? Ink.red.color : NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0), atX: x, y: y)
        } }
        return try XCTUnwrap(NSImage(data: try XCTUnwrap(rep.representation(using: .png, properties: [:]))))
    }

    func test_Given_animation_frames_whose_block_moves_When_measuring_Then_the_content_is_the_union_of_all_frames_in_any_order_and_one_frame_alone_differs() throws {
        let a = try frame(canvas: 96, block: (20, 30), anchor: .bottomLeft)   // x 0..20, y 66..96
        let b = try frame(canvas: 96, block: (20, 30), anchor: .topRight)     // x 76..96, y 0..30
        let both = try XCTUnwrap(SpriteContentBounds.measure([a, b]))
        XCTAssertEqual(both.canvas, CGSize(width: 96, height: 96))
        XCTAssertEqual(both.content, CGRect(x: 0, y: 0, width: 96, height: 96), "union of frame 1 and frame 2")
        let reversed = try XCTUnwrap(SpriteContentBounds.measure([try frame(canvas: 96, block: (20, 30), anchor: .topRight),
                                                                  try frame(canvas: 96, block: (20, 30), anchor: .bottomLeft)]))
        XCTAssertEqual(reversed.content, both.content, "frame order does not matter")
        let onlyA = try XCTUnwrap(SpriteContentBounds.measure([try frame(canvas: 96, block: (20, 30), anchor: .bottomLeft)]))
        XCTAssertEqual(onlyA.content, CGRect(x: 0, y: 66, width: 20, height: 30), "a single frame measures just itself")
        let three = try XCTUnwrap(SpriteContentBounds.measure([try frame(canvas: 96, block: (20, 30), anchor: .bottomLeft),
                                                               try frame(canvas: 96, block: (20, 30), anchor: .bottomLeft),
                                                               try frame(canvas: 96, block: (20, 30), anchor: .topRight)]))
        XCTAssertEqual(three.content, both.content, "the last frame counts too, not just the first two")
        XCTAssertNil(SpriteContentBounds.measure([]), "no frames, nothing measured")
    }

    // MARK: Rework 1: the lead card never clips its content

    private func orangeBounds(_ bitmap: NSBitmapImageRep, in rect: CGRect) -> CGRect? {
        var found: (Int, Int, Int, Int)?
        for y in Int(rect.minY * 2)..<min(bitmap.pixelsHigh, Int(rect.maxY * 2)) {
            for x in Int(rect.minX * 2)..<min(bitmap.pixelsWide, Int(rect.maxX * 2)) {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      c.redComponent > 0.85, c.greenComponent > 0.35, c.greenComponent < 0.75, c.blueComponent < 0.35 else { continue }
                found = found.map { (min($0.0, x), max($0.1, x), min($0.2, y), max($0.3, y)) } ?? (x, x, y, y)
            }
        }
        return found.map { CGRect(x: Double($0.0) / 2, y: Double($0.2) / 2, width: Double($0.1 - $0.0 + 1) / 2, height: Double($0.3 - $0.2 + 1) / 2) }
    }

    private func leadRender(_ s: CompanionStore, _ sprites: SpriteStore) async throws -> (card: CGRect, sprite: CGRect, badge: CGRect) {
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let host = mount(CompanionHeader(store: s, spriteStore: sprites, partyStrip: nil), height: 420)
        try await Task.sleep(for: .milliseconds(3000))   // sprites and the details fetch settle
        let bitmap = try capture(host)
        let card = CGRect(x: 0, y: 0, width: 112, height: 236)
        let sprite = try XCTUnwrap(inkBounds(bitmap, .magenta, in: CGRect(x: 0, y: 0, width: 112, height: 250)), "the lead sprite never drew")
        let badge = try XCTUnwrap(orangeBounds(bitmap, in: CGRect(x: 0, y: 60, width: 112, height: 190)), "the growth badge never drew")
        return (card, sprite, badge)
    }

    func test_Given_the_longest_German_lead_with_a_form_note_nature_growth_boost_and_two_types_When_rendered_Then_the_growth_badge_is_whole_inside_the_card_and_the_fixed_80pt_sprite_is_whole_above_it() async throws {
        let long = mon("rep", species: 386, form: "attack", nature: .brave, boost: true)
        let big = Seed(species: 386, canvas: (96, 96), content: .full, ink: .magenta, gif: true, form: PokemonForm("attack"))
        let crowded = try await leadRender(try store(party: [long], language: .de, details: TwoTypeDetails()), try spriteStore([big]))
        // Baseline: the same German badge with nothing else crowding it (plain species, default form, no nature).
        let plain = mon("rep", species: 25, boost: true)
        let calm = try await leadRender(try store(party: [plain], language: .de, details: TwoTypeDetails()),
                                        try spriteStore([Seed(species: 25, canvas: (96, 96), content: .full, ink: .magenta, gif: true)]))
        XCTAssertEqual(calm.sprite.width, 80, accuracy: 1.5, "the ordinary lead keeps today's 80pt sprite: \(calm.sprite)")
        XCTAssertLessThanOrEqual(crowded.badge.maxY, crowded.card.maxY - 4, "badge bottom is inside the card: \(crowded.badge)")
        XCTAssertEqual(crowded.badge.height, calm.badge.height, accuracy: 1, "the badge is not cut off: \(crowded.badge) vs \(calm.badge)")
        XCTAssertEqual(crowded.sprite.width, 80, accuracy: 1.5, "the lead sprite slot is a fixed 80pt, crowded or not: \(crowded.sprite)")
        XCTAssertGreaterThanOrEqual(crowded.sprite.minY, crowded.card.minY, "sprite top is inside the card: \(crowded.sprite)")
        XCTAssertEqual(calm.sprite.width, calm.sprite.height, accuracy: 1, "the calm lead's whole 96x96 sprite is visible, not cut by the bob offset: \(calm.sprite)")
        XCTAssertEqual(crowded.sprite.width, crowded.sprite.height, accuracy: 1, "the whole 96x96 sprite is visible, aspect kept: \(crowded.sprite)")
        XCTAssertLessThanOrEqual(crowded.sprite.maxY, crowded.badge.minY, "the sprite does not run over the badge")
        XCTAssertLessThanOrEqual(calm.badge.maxY, calm.card.maxY - 4)
    }

    // MARK: Rework 2: type badges and single-line text in the 112pt lead card

    private struct OCRLine { let text: String; let rect: CGRect   /* points, top-left origin */
        var norm: String { text.lowercased().filter { !$0.isWhitespace } } }

    /// OCR of the whole header at 3x, polled until `anchors` (normalised) are all read or the time is up.
    private func ocrLines(_ host: NSHostingView<AnyView>, anchors: [String]) async throws -> [OCRLine] {
        var lines: [OCRLine] = []
        for _ in 0..<16 {
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
            let b = host.bounds
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 3), pixelsHigh: Int(b.height * 3),
                                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = b.size
            host.cacheDisplay(in: b, to: bitmap)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            let results = try TestOCR.perform(request, on: try XCTUnwrap(bitmap.cgImage))
            lines = results.compactMap { (o: VNRecognizedTextObservation) -> OCRLine? in
                guard let string = o.topCandidates(1).first?.string else { return nil }
                let box = o.boundingBox
                let rect = CGRect(x: box.minX * b.width, y: (1 - box.maxY) * b.height, width: box.width * b.width, height: box.height * b.height)
                return OCRLine(text: string, rect: rect)
            }
            if anchors.allSatisfy({ a in lines.contains { $0.norm.contains(a) } }) { return lines }
        }
        return lines
    }

    func test_Given_a_Psychic_Fighting_lead_in_English_and_Russian_When_the_Home_header_is_rendered_Then_both_type_names_read_whole_on_one_line_inside_the_card() async throws {
        for language in [AppLanguage.en, .ru] {
            let s = try store(party: [mon("rep", species: 386, form: "attack")], language: language, details: TwoTypeDetails())
            s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
            let host = mount(CompanionHeader(store: s, spriteStore: try spriteStore([]), partyStrip: nil), height: 420)
            let lines = try await ocrLines(host, anchors: ["psychic", "fighting"])
            let both = lines.first { $0.norm.contains("psychic") && $0.norm.contains("fighting") }
            let psychic = try XCTUnwrap(both ?? lines.first { $0.norm.contains("psychic") }, "\(language): PSYCHIC not read whole: \(lines.map(\.text))")
            let fighting = try XCTUnwrap(both ?? lines.first { $0.norm.contains("fighting") }, "\(language): FIGHTING not read whole: \(lines.map(\.text))")
            XCTAssertEqual(psychic.rect.midY, fighting.rect.midY, accuracy: 2, "\(language): both badges on one line: \(psychic.rect) \(fighting.rect)")
            XCTAssertLessThan(max(psychic.rect.height, fighting.rect.height), 14, "\(language): single-line height")
            XCTAssertLessThanOrEqual(max(psychic.rect.maxX, fighting.rect.maxX), 112, "\(language): inside the 112pt card")
        }
    }

    private func tokens(_ text: String) -> [String] {
        text.split { $0.isWhitespace }.map { String($0).lowercased() }.filter { $0.count >= 4 }
    }

    /// Every text row of the card is one line: the observation holding the row's first word is single-line high, and the row's
    /// last word is never on a different line (it is either on the same line or dropped by truncation).
    private func assertSingleLine(_ text: String, in lines: [OCRLine], _ tag: String) {
        let words = tokens(text)
        guard let first = words.first, let last = words.last else { return XCTFail("\(tag): no words in \(text)") }
        guard let head = lines.first(where: { $0.norm.contains(first.filter { !$0.isWhitespace }) }) else {
            return XCTFail("\(tag): \"\(text)\" not read: \(lines.map(\.text))")
        }
        XCTAssertLessThan(head.rect.height, 14, "\(tag): one line high: \(head)")
        if last != first, let tail = lines.first(where: { $0.norm.contains(last) }) {
            XCTAssertEqual(tail.rect.midY, head.rect.midY, accuracy: 2, "\(tag): \"\(text)\" wrapped onto a second line: \(head.text) / \(tail.text)")
        }
    }

    func test_Given_the_longest_German_lead_text_When_the_Home_header_is_rendered_Then_every_text_row_is_one_line_and_everything_stays_inside_the_card() async throws {
        let long = mon("rep", species: 386, form: "attack", nature: .brave, boost: true)
        var named = long
        named.names = [386: ["de": "Überlanger Pokémonname Gigadynamax Glurak"]]
        let s = try store(party: [named], language: .de, details: TwoTypeDetails())
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let host = mount(CompanionHeader(store: s, spriteStore: try spriteStore([]), partyStrip: nil), height: 420)
        let note = s.l.defaultFormDataNote
        let caption = try XCTUnwrap(HomeProgressCaption.make(store: s).text(s.l))
        let name = HomePartyMenu.lead(store: s).name
        let lines = try await ocrLines(host, anchors: [tokens(note).first ?? "", tokens(caption).first ?? ""])
        assertSingleLine(note, in: lines, "form note")
        assertSingleLine(caption, in: lines, "progress caption")
        assertSingleLine(name, in: lines, "name")
        for l in lines where l.rect.minX < 112 && l.rect.minY < 236 {
            XCTAssertLessThanOrEqual(l.rect.maxX, 112, "text stays inside the 112pt card: \(l.text) \(l.rect)")
            XCTAssertLessThanOrEqual(l.rect.maxY, 236, "text stays inside the 236pt card: \(l.text) \(l.rect)")
        }
    }
}
