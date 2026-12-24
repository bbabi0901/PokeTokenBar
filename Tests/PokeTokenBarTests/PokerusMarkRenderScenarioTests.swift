import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #117 (part 3): the PKRS mark on the rendered Home (lead card and party rows), read back with OCR.
// OCR cannot tell a filled capsule from an outlined one, so infected vs cured is decided by `PokerusMark` (PokerusMarkScenarioTests);
// here only "is the text PKRS drawn, where, and does everything still fit". Needs the screen unlocked.
//
// Interface these tests assume: the one of PokerusMarkScenarioTests (HomePartyRow.pokerusMark and the drawing that follows it).
//   Lead card: the PKRS capsule right after the nature text on the nature's line (8pt bold, 12pt high, spacing 4).
//   Party row: after the name and the shiny sparkle, before the level (7pt bold). The 112 x 236 card and its layout steps (D57) are unchanged.
// Saves live in temp files; sprites are an empty temp directory; the renders are read in English (Latin Given names).

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private struct NoProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}
private struct TwoTypeDetails: PokemonDetailProviding {
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        PokemonDetails(speciesID: speciesID, name: "p\(speciesID)", height: 3, weight: 35, baseExperience: 51, genderRate: 4,
                       types: ["psychic", "fighting"], baseStats: ["hp": 30], abilities: [])
    }
}

@MainActor
final class PokerusMarkRenderScenarioTests: XCTestCase {
    private struct OCRLine { let text: String; let rect: CGRect
        var norm: String { text.lowercased().filter { !$0.isWhitespace } } }
    private final class Probe { var layout: HomePartyLayout? }
    private struct Rendered {
        let layout: HomePartyLayout
        let all: [OCRLine]
        var lead: CGRect { layout.lead }
        var card: [OCRLine] { all.filter { $0.rect.midX < lead.maxX } }
        func row(_ i: Int) -> [OCRLine] { all.filter { $0.rect.midX >= lead.maxX && layout.rows[i].contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) } }
    }

    // MARK: Fixtures

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func mon(_ id: String, species: Int = 92, name: String, status: PokerusStatus? = nil, nature: PokemonNature? = nil,
                     boost: Bool = false, shiny: Bool = false, form: String? = nil, trainer: OriginalTrainer? = nil) -> PartySlot {
        var m = MonState(baseID: species, pathIDs: [species], plannedPathIDs: [species], stageIndex: 0, usedAtStage: 0, rarity: .common,
                         totalForms: 1, isShiny: shiny)
        m.names = [species: ["en": name]]
        m.nature = nature
        m.hasGrowthBoost = boost
        m.form = form.map { PokemonForm($0) }
        m.originalTrainer = trainer
        m.pokerus = status
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.experienceTokens = 0
        return PartySlot(id: id, mon: m)
    }
    private func egg(_ id: String) -> PartySlot { PartySlot(id: id, mon: nil, egg: EggState()) }

    private func store(lead: PartySlot, others: [PartySlot] = []) throws -> CompanionStore {
        var state = CompanionState()
        state.language = .en
        state.party = [lead] + others
        state.representativeID = lead.id
        state.boxes = [Box()]
        let file = try scratch().appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "pokerus-render-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: NoProvider(), detailProvider: TwoTypeDetails(), clock: { epoch }, fileURL: file, rng: SeededRNG(seed: 7),
                               dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        return s
    }

    private func render(_ s: CompanionStore, anchors: [String]) async throws -> Rendered {
        let probe = Probe()
        let view = HomePartyMenuView(store: s, controller: nil, eggImminent: false, spriteStore: SpriteStore(directory: try scratch()),
                                     trainerName: "Jiwoo", onLayout: { probe.layout = $0 }) { Color.clear.frame(width: 80, height: 80) }
        let width = PopoverMetrics.contentWidth, height: CGFloat = 420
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
                return OCRLine(text: string, rect: CGRect(x: box.minX * b.width, y: (1 - box.maxY) * b.height, width: box.width * b.width, height: box.height * b.height))
            }
            if probe.layout != nil, anchors.allSatisfy({ a in lines.contains { $0.norm.contains(a) } }) { break }
        }
        return Rendered(layout: try XCTUnwrap(probe.layout, "the Home party never laid out"), all: lines)
    }

    private func assertCard112x236(_ r: Rendered, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.lead.width, 112, accuracy: 0.5, "width: \(why)", file: file, line: line)
        XCTAssertEqual(r.lead.height, 236, accuracy: 0.5, "height: \(why)", file: file, line: line)
    }
    private func assertEveryLineInside(_ r: Rendered, file: StaticString = #filePath, line: UInt = #line) {
        for l in r.card {
            XCTAssertGreaterThanOrEqual(l.rect.minX, r.lead.minX - 1, "inside on the left: \(l.text) \(l.rect)", file: file, line: line)
            XCTAssertLessThanOrEqual(l.rect.maxX, r.lead.maxX + 1, "inside on the right: \(l.text) \(l.rect)", file: file, line: line)
            XCTAssertGreaterThanOrEqual(l.rect.minY, r.lead.minY, "inside at the top: \(l.text) \(l.rect)", file: file, line: line)
            XCTAssertLessThanOrEqual(l.rect.maxY, r.lead.maxY, "inside at the bottom: \(l.text) \(l.rect)", file: file, line: line)
        }
    }
    /// The mark sits on the nature's row (one OCR line carrying both, or two lines side by side) and the nature text comes first.
    private func assertMarkBesideNature(_ r: Rendered, nature: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let natureLine = try XCTUnwrap(r.card.first { $0.norm.contains(nature.lowercased()) }, "nature \(nature) not read: \(r.card.map(\.text))", file: file, line: line)
        if natureLine.norm.contains("pkrs") { return }
        let mark = try XCTUnwrap(r.card.first { $0.norm.contains("pkrs") }, "PKRS not read in the card: \(r.card.map(\.text))", file: file, line: line)
        XCTAssertEqual(mark.rect.midY, natureLine.rect.midY, accuracy: 5, "PKRS is on the nature's row: \(mark.rect) vs \(natureLine.rect)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(mark.rect.minX, natureLine.rect.maxX - 2, "PKRS follows the nature text: \(mark.rect) vs \(natureLine.rect)", file: file, line: line)
    }

    // MARK: AC1 - the lead card

    func test_Given_LeadsInfectedCuredAndNone_When_TheCardIsRendered_Then_PKRSIsOnTheNatureRowForTheFirstTwoNotForNoneAndTheCardIs112x236() async throws {
        let cases: [(PokerusStatus?, PokemonNature, PokerusMark?)] = [(inf(3, 2), .calm, .infected), (.cured, .brave, .cured), (nil, .hasty, nil)]
        for (status, nature, mark) in cases {
            let s = try store(lead: mon("lead", name: "Kadabra", status: status, nature: nature), others: [mon("m1", name: "Pidgey")])
            XCTAssertEqual(HomePartyMenu.lead(store: s).pokerusMark, mark, "Given: the mark of \(String(describing: status))")
            let r = try await render(s, anchors: [nature.name(.en).lowercased()])
            assertCard112x236(r, "\(nature) \(String(describing: status))")
            assertEveryLineInside(r)
            if mark == nil {
                XCTAssertFalse(r.all.contains { $0.norm.contains("pkrs") }, "no status: no PKRS anywhere: \(r.all.map(\.text))")
            } else {
                try assertMarkBesideNature(r, nature: nature.name(.en))
            }
        }
    }

    // MARK: AC2 - party rows

    func test_Given_APartyWithInfectedCuredAndNoneBesideAnEggAndEmptyRows_When_TheHomeIsRendered_Then_OnlyTheFirstTwoRowsShowPKRSAfterTheirName() async throws {
        let s = try store(lead: mon("lead", name: "Kadabra"),
                          others: [mon("p0", species: 92, name: "Gastly", status: inf(3, 2)), mon("p1", species: 93, name: "Haunter", status: .cured),
                                   mon("p2", species: 94, name: "Gengar"), egg("egg")])
        XCTAssertEqual(HomePartyMenu.rows(store: s).map(\.pokerusMark), [.infected, .cured, nil, nil, nil], "Given")
        let r = try await render(s, anchors: ["gastly", "haunter", "gengar"])
        for (i, name) in ["gastly", "haunter"].enumerated() {
            let row = r.row(i)
            let n = try XCTUnwrap(row.first { $0.norm.contains(name) }, "row \(i) name not read: \(row.map(\.text))")
            if n.norm.contains("pkrs") { continue }
            let mark = try XCTUnwrap(row.first { $0.norm.contains("pkrs") }, "row \(i): PKRS not read: \(row.map(\.text))")
            XCTAssertGreaterThanOrEqual(mark.rect.minX, n.rect.maxX - 2, "row \(i): PKRS is after the name: \(mark.rect) vs \(n.rect)")
        }
        for i in 2..<5 {
            XCTAssertFalse(r.row(i).contains { $0.norm.contains("pkrs") }, "row \(i) (none / egg / empty) has no mark: \(r.row(i).map(\.text))")
        }
    }

    func test_Given_AnInfectedRowWithALongNameAndAShinySparkle_When_TheHomeIsRendered_Then_TheLevelStaysWholeInsideTheRowNextToTheMark() async throws {
        let long = mon("p0", name: "Extraordinarily Long Name", status: inf(4, 4), shiny: true)
        let s = try store(lead: mon("lead", name: "Kadabra"), others: [long])
        let level = try XCTUnwrap(HomePartyMenu.rows(store: s)[0].level)
        let r = try await render(s, anchors: ["lv.\(level)", "pkrs"])
        let row = r.row(0)
        let lv = try XCTUnwrap(row.first { $0.norm.contains("lv.\(level)") }, "the whole level text is read: \(row.map(\.text))")
        XCTAssertLessThanOrEqual(lv.rect.maxX, r.layout.rows[0].maxX + 1, "level inside the row: \(lv.rect) in \(r.layout.rows[0])")
        XCTAssertTrue(row.contains { $0.norm.contains("pkrs") }, "the mark is still drawn: \(row.map(\.text))")
        XCTAssertFalse(row.contains { $0.norm.hasSuffix("lv.") || $0.norm.hasSuffix("lv") }, "the level is not cut after \"Lv\": \(row.map(\.text))")
    }

    // MARK: AC5 - the egg lead, the busiest lead, the longest nature

    func test_Given_AnEggAsTheLeadBesideAnInfectedRow_When_TheHomeIsRendered_Then_TheEggCardShowsNoMarkAndKeepsItsSize() async throws {
        let s = try store(lead: egg("egg"), others: [mon("p0", name: "Gastly", status: inf(3, 2))])
        XCTAssertNil(HomePartyMenu.lead(store: s).pokerusMark, "Given: an egg lead has no mark")
        let r = try await render(s, anchors: ["incubat", "gastly"])
        assertCard112x236(r, "the egg card")
        XCTAssertFalse(r.card.contains { $0.norm.contains("pkrs") }, "no mark on the egg card: \(r.card.map(\.text))")
        XCTAssertTrue(r.row(0).contains { $0.norm.contains("pkrs") }, "the infected row beside it still has its own: \(r.row(0).map(\.text))")
    }

    func test_Given_TheBusiestLeadInfectedWithTheLongestNature_When_TheCardIsRendered_Then_TheCardIs112x236EveryLineIsInsideAndTheNatureAndPKRSShareARow() async throws {
        let longest = try XCTUnwrap(PokemonNature.allCases.max { $0.name(.en).count < $1.name(.en).count })
        let busy = mon("busy", species: 386, name: "Extraordinarily Long Name", status: inf(4, 3), nature: longest, boost: true, shiny: true,
                       form: "attack", trainer: OriginalTrainer(id: "device-A", name: "ABCDEFGHIJKLMNOPQRSTUVWX"))
        let s = try store(lead: busy, others: [mon("m1", name: "Pidgey")])
        XCTAssertEqual(HomePartyMenu.lead(store: s).pokerusMark, .infected, "Given")
        let r = try await render(s, anchors: [longest.name(.en).lowercased(), "growth", "original"])
        assertCard112x236(r, "the busiest lead with a mark")
        assertEveryLineInside(r)
        XCTAssertNotNil(r.card.first { $0.norm.contains("growth") }, "the growth badge is still drawn: \(r.card.map(\.text))")
        XCTAssertNotNil(r.card.first { $0.norm.contains("original") }, "the original trainer is still drawn: \(r.card.map(\.text))")
        try assertMarkBesideNature(r, nature: longest.name(.en))
        for l in r.card where l.norm.contains("pkrs") || l.norm.contains(longest.name(.en).lowercased()) {
            XCTAssertLessThanOrEqual(l.rect.maxY, r.lead.maxY - 7, "above the card's bottom inset: \(l.rect)")
        }
    }

    func test_Given_AnInfectedUsualLeadWithTheLongestNature_When_TheCardIsRendered_Then_TheNatureTextIsWholeAndPKRSIsOnTheSameRowInsideTheCard() async throws {
        let longest = try XCTUnwrap(PokemonNature.allCases.max { $0.name(.en).count < $1.name(.en).count })
        let s = try store(lead: mon("lead", name: "Kadabra", status: inf(1, 1), nature: longest), others: [mon("m1", name: "Pidgey")])
        let r = try await render(s, anchors: [longest.name(.en).lowercased(), "pkrs"])
        assertCard112x236(r, "the longest nature with a mark")
        assertEveryLineInside(r)
        XCTAssertTrue(r.card.contains { $0.norm.contains(longest.name(.en).lowercased()) }, "the whole nature name is read: \(r.card.map(\.text))")
        try assertMarkBesideNature(r, nature: longest.name(.en))
    }
}
