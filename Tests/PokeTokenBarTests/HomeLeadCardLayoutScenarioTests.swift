import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #113: the Home lead card layout (D57, mockup C).
//
// Interface these tests assume (new; see report).
//   Core/OriginalTrainerText.swift
//     OriginalTrainerText.parts(for: OriginalTrainer?, myName: String, l: L) -> (label: String, name: String)
//       // Same rules as `line` (nil original = my own = `myName`; an empty recorded name reads `l.trainerUnknown`), the label and the name
//       // apart, never cut out of the joined string. `line` is unchanged. (The tests wrap the call in `XCTUnwrap`, so `-> (label:name:)?` also compiles.)
//   Core/HomePartyMenu.swift
//     HomePartyMenu.originalTrainerParts(store: CompanionStore, myName: @autoclosure () -> String) -> (label: String, name: String)?
//       // The representative's parts; nil for an egg or no lead (as `originalTrainerLine`).
//   Drawing (UI/HomePartyMenuView.swift lead card of a mon, 112 x 236, sprite 80 x 80 and the name/level/sprite block stay at the top):
//     the info block (progress bar and below) sits on the card's bottom edge; the original trainer is two lines (label, then name) when it fits;
//     the name line is one line, tail-truncated. Egg card: not changed.
// Saves live in temp files; sprites are an empty temp directory; nothing touches the real save, UserDefaults.standard or the network.
// The renders are read back with OCR in English (Vision's Korean model is not used), so the Given names are Latin: "Yunsu" for 「윤수」.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private struct EmptyProvider: PokeProviding {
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
final class HomeLeadCardLayoutScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lead-card-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func mon(_ id: String, species: Int, trainer: OriginalTrainer? = nil, nature: PokemonNature? = nil, boost: Bool = false,
                     shiny: Bool = false, form: String? = nil, name: String? = nil) -> MonState {
        var m = MonState(baseID: species, pathIDs: [species], plannedPathIDs: [species], stageIndex: 0, usedAtStage: 0,
                         rarity: .common, totalForms: 1, isShiny: shiny)
        m.nature = nature
        m.hasGrowthBoost = boost
        m.originalTrainer = trainer
        m.form = form.map { PokemonForm($0) }
        if let name { m.names = [species: ["en": name]] }
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.experienceTokens = 0
        return m
    }

    private func slot(_ m: MonState) -> PartySlot { PartySlot(id: m.profile!.instanceID, mon: m) }
    private func eggSlot(_ id: String) -> PartySlot { PartySlot(id: id, mon: nil, egg: EggState()) }

    private func store(lead: PartySlot, others: [PartySlot] = [], language: AppLanguage = .en, details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        var state = CompanionState()
        state.language = language
        state.party = [lead] + others
        state.representativeID = lead.id
        state.boxes = [Box()]
        let file = try scratch().appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "lead-card-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: EmptyProvider(), detailProvider: details, clock: { epoch }, fileURL: file, rng: SeededRNG(seed: 7),
                               dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        return s
    }

    // MARK: Render + OCR

    private struct OCRLine { let text: String; let rect: CGRect   /* points, top-left origin */
        var norm: String { text.lowercased().filter { !$0.isWhitespace } } }

    private final class Probe { var layout: HomePartyLayout?; var sprite: CGRect? }

    private struct Rendered {
        let lead: CGRect
        let sprite: CGRect?
        let all: [OCRLine]
        /// The lines that belong to the card's column (the side rows start right of it).
        var card: [OCRLine] { all.filter { $0.rect.midX < lead.maxX } }
    }

    /// The Home party menu with an 80 x 80 sprite stand-in (what `CompanionHeader` passes), read back until every anchor (normalised) is seen.
    private func render(_ s: CompanionStore, trainerName: String = "Jiwoo", anchors: [String]) async throws -> Rendered {
        let probe = Probe()
        let sprite = Color.clear.frame(width: 80, height: 80).background(GeometryReader { g in
            let _ = { probe.sprite = g.frame(in: .global) }()
            Color.clear
        })
        let view = HomePartyMenuView(store: s, controller: nil, eggImminent: false, spriteStore: SpriteStore(directory: try scratch()),
                                     trainerName: trainerName, onLayout: { probe.layout = $0 }) { sprite }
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
        let layout = try XCTUnwrap(probe.layout, "the Home party never laid out")
        return Rendered(lead: layout.lead, sprite: probe.sprite, all: lines)
    }

    private func line(_ r: Rendered, _ pred: (OCRLine) -> Bool, _ what: String) throws -> OCRLine {
        try XCTUnwrap(r.card.first(where: pred), "\(what) not read in the card: \(r.card.map { "\($0.text) \($0.rect)" })")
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

    // MARK: AC2 — label and name apart (pure)

    func test_Given_AReceivedIndividualFromYunsuAndMyOwnWithTrainerNameJiwoo_When_ThePartsAreBuilt_Then_TheLabelAndTheNameComeApartAndTheNameIsTheRightOne() throws {
        let l = L(.ko)
        let received = try XCTUnwrap(OriginalTrainerText.parts(for: OriginalTrainer(id: "device-A", name: "윤수"), myName: "지우", l: l))
        XCTAssertEqual(received.label, "어버이")
        XCTAssertEqual(received.name, "윤수", "a received individual: the recorded name, not mine")
        let mine = try XCTUnwrap(OriginalTrainerText.parts(for: nil, myName: "지우", l: l))
        XCTAssertEqual(mine.label, "어버이")
        XCTAssertEqual(mine.name, "지우", "my own: my trainer name")
        let blank = try XCTUnwrap(OriginalTrainerText.parts(for: OriginalTrainer(id: "device-A", name: ""), myName: "지우", l: l))
        XCTAssertEqual(blank.name, "알 수 없음", "an empty recorded name reads as unknown")
        XCTAssertEqual(OriginalTrainerText.line(for: OriginalTrainer(id: "device-A", name: "윤수"), myName: "지우", l: l), "어버이 윤수", "the joined line is unchanged")
    }

    func test_Given_EachOfTheEightLanguages_When_ThePartsAreBuilt_Then_TheLabelIsNotEmptyIsThatLanguagesLabelAndTheNameIsNotFoldedIntoIt() throws {
        XCTAssertEqual(AppLanguage.allCases.count, 8)
        var labels = Set<String>()
        for language in AppLanguage.allCases {
            let l = L(language)
            let p = try XCTUnwrap(OriginalTrainerText.parts(for: nil, myName: "Zed", l: l), "\(language)")
            XCTAssertFalse(p.label.isEmpty, "\(language): label")
            XCTAssertEqual(p.label, l.originalTrainerLabel, "\(language): the language's own label")
            XCTAssertEqual(p.name, "Zed", "\(language): the name only")
            XCTAssertFalse(p.label.contains("Zed"), "\(language): the label carries no name")
            XCTAssertEqual(OriginalTrainerText.line(for: nil, myName: "Zed", l: l), "\(p.label) \(p.name)", "\(language): joined line = label + space + name")
            labels.insert(p.label)
        }
        XCTAssertGreaterThan(labels.count, 1, "the labels are per language, not one string for all")
    }

    func test_Given_ALeadReceivedFromYunsuAndThenMyOwnLeadWithTwoDifferentTrainerNames_When_TheHomePartsAreBuilt_Then_EachFollowsItsLeadAndAnEggHasNone() throws {
        let received = try store(lead: slot(mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: "윤수"))),
                                 others: [slot(mon("mine", species: 25))], language: .ko)
        let r = try XCTUnwrap(HomePartyMenu.originalTrainerParts(store: received, myName: "지우"))
        XCTAssertEqual(r.label, "어버이")
        XCTAssertEqual(r.name, "윤수")
        let mine = try store(lead: slot(mon("mine", species: 25)), others: [slot(mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: "윤수")))], language: .en)
        let m = try XCTUnwrap(HomePartyMenu.originalTrainerParts(store: mine, myName: "Red"))
        XCTAssertEqual(m.label, "Original Trainer")
        XCTAssertEqual(m.name, "Red", "my own lead: the name passed in, not the other party member's")
        let egg = try store(lead: eggSlot("egg"), others: [slot(mon("mine", species: 25))])
        XCTAssertNil(HomePartyMenu.originalTrainerParts(store: egg, myName: "Red"), "an egg lead has no original trainer")
    }

    // MARK: AC1 — the usual lead (rendered; needs the screen unlocked)

    func test_Given_AReceivedLeadFromYunsuWithNoBadgeAndNoFormNote_When_TheCardIsRendered_Then_TheLabelAndTheNameAreOnSeparateLinesAndTheNameLineIsWithin12ptOfTheCardsBottom() async throws {
        let lead = mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: "Yunsu"), nature: .calm)
        let s = try store(lead: slot(lead), others: [slot(mon("m1", species: 25))], details: TwoTypeDetails())
        let r = try await render(s, anchors: ["originaltrainer", "yunsu"])
        assertCard112x236(r, "the usual card keeps its size")
        let label = try line(r, { $0.norm.contains("original") }, "the label")
        let name = try line(r, { $0.norm.contains("yunsu") }, "the name")
        XCTAssertFalse(label.norm.contains("yunsu"), "the label line carries no name: \(label.text)")
        XCTAssertFalse(name.norm.contains("original"), "the name line carries no label: \(name.text)")
        XCTAssertGreaterThanOrEqual(name.rect.minY, label.rect.maxY - 2, "the name is under the label: \(name.rect) vs \(label.rect)")
        XCTAssertEqual(name.rect.minX, label.rect.minX, accuracy: 2, "left-aligned")
        let below = r.lead.maxY - name.rect.maxY
        XCTAssertGreaterThanOrEqual(below, 0, "the name line is inside the card")
        XCTAssertLessThanOrEqual(below, 12, "the info block sits on the card's bottom edge, was 35.5pt: \(below)pt below the name line")
        assertEveryLineInside(r)
    }

    func test_Given_AReceivedLeadFromAnotherTrainerWithANatureAndTheSameLeadWithoutOne_When_TheCardIsRendered_Then_TheBottomGapStaysUnder12ptForBoth() async throws {
        // A different Given for the same AC: other name, other nature, other species, and a one-line-shorter card (no nature caption).
        let withNature = try store(lead: slot(mon("a", species: 101, trainer: OriginalTrainer(id: "device-B", name: "Mina"), nature: .brave)), details: TwoTypeDetails())
        let a = try await render(withNature, anchors: ["originaltrainer", "mina"])
        let without = try store(lead: slot(mon("b", species: 101, trainer: OriginalTrainer(id: "device-B", name: "Pip"))), details: TwoTypeDetails())
        let b = try await render(without, anchors: ["originaltrainer", "pip"])
        for (r, who) in [(a, "Mina"), (b, "Pip")] {
            let name = try line(r, { $0.norm.contains(who.lowercased()) }, "the name \(who)")
            XCTAssertLessThanOrEqual(r.lead.maxY - name.rect.maxY, 12, "\(who): bottom gap \(r.lead.maxY - name.rect.maxY)")
            XCTAssertFalse(name.norm.contains("original"), "\(who): the name has its own line")
        }
    }

    // MARK: AC3 — the busiest lead

    func test_Given_TheBusiestLeadAndAUsualOne_When_BothAreRendered_Then_TheBusyCardIs112x236EveryLineIsInsideAndTheSpriteBoxIsTheSameSizeAndNothingOverlapsIt() async throws {
        let ot24 = "ABCDEFGHIJKLMNOPQRSTUVWX"
        let busy = mon("busy", species: 386, trainer: OriginalTrainer(id: "device-A", name: ot24), nature: .brave, boost: true, shiny: true,
                       form: "attack", name: "Extraordinarily Long Name")
        let usual = mon("usual", species: 25, trainer: OriginalTrainer(id: "device-B", name: "Yunsu"), nature: .calm)
        let busyStore = try store(lead: slot(busy), others: [slot(mon("m1", species: 101))], details: TwoTypeDetails())
        let usualStore = try store(lead: slot(usual), others: [slot(mon("m1", species: 101))], details: TwoTypeDetails())
        let u = try await render(usualStore, anchors: ["originaltrainer", "yunsu"])
        let b = try await render(busyStore, anchors: ["original", "growth", "default"])

        XCTAssertNotNil(b.card.first { $0.norm.contains("growth") }, "the growth badge is drawn: \(b.card.map(\.text))")
        XCTAssertNotNil(b.card.first { $0.norm.contains("defaultform") || $0.norm.contains("datausesthe") }, "the form note is drawn: \(b.card.map(\.text))")
        assertCard112x236(b, "the busiest lead does not grow or shrink the card")
        assertEveryLineInside(b)
        // The sprite box: the same size, the same place from the top, and no text drawn into it.
        let usualSprite = try XCTUnwrap(u.sprite, "no sprite frame (usual)")
        let busySprite = try XCTUnwrap(b.sprite, "no sprite frame (busy)")
        XCTAssertEqual(busySprite.width, usualSprite.width, accuracy: 0.5)
        XCTAssertEqual(busySprite.height, 80, accuracy: 0.5, "the sprite box is not squeezed")
        XCTAssertEqual(busySprite.height, usualSprite.height, accuracy: 0.5, "same size as on the usual card")
        XCTAssertEqual(busySprite.minY, usualSprite.minY, accuracy: 2, "the top block does not move (the emoji row may differ by a point)")
        XCTAssertTrue(b.lead.insetBy(dx: -1, dy: -1).contains(busySprite), "the sprite box is inside the card: \(busySprite) in \(b.lead)")
        for l in b.card where l.rect.minY > busySprite.minY + 1 && l.rect.midY < busySprite.maxY {
            XCTFail("a line is drawn over the sprite box: \(l.text) \(l.rect) vs \(busySprite)")
        }
        // No two lines sit on top of each other (lines side by side on one row, like the two type badges, are fine).
        for (i, upper) in b.card.enumerated() {
            for lower in b.card[(i + 1)...] {
                let shareColumns = min(upper.rect.maxX, lower.rect.maxX) - max(upper.rect.minX, lower.rect.minX) > 1
                let overlapRows = min(upper.rect.maxY, lower.rect.maxY) - max(upper.rect.minY, lower.rect.minY)
                if shareColumns { XCTAssertLessThanOrEqual(overlapRows, 3, "lines overlap: \(upper.text) \(upper.rect) / \(lower.text) \(lower.rect)") }
            }
        }
        // Every info line is drawn and readable, inside the card: nothing is pushed out or clipped when the card steps down.
        for (what, pred): (String, (OCRLine) -> Bool) in [
            ("progress caption", { $0.norm.contains("lv.") || $0.norm.contains("tolv") || $0.norm.contains("togrow") || $0.norm.contains("fullygrown") || $0.norm.contains("tolevel") || $0.norm.contains("tokens") || $0.norm.contains("evolution") || $0.norm.contains("max") }),
            ("type badge psychic", { $0.norm.contains("psychic") }),
            ("type badge fighting", { $0.norm.contains("fighting") }),
            ("form note", { $0.norm.contains("defaultform") || $0.norm.contains("datausesthe") }),
            ("nature", { $0.norm.contains("brave") }),
            ("original trainer", { $0.norm.contains("original") }),
            ("growth badge", { $0.norm.contains("growth") }),
        ] {
            let found = b.card.filter(pred)
            XCTAssertFalse(found.isEmpty, "\(what) is not readable in the busy card: \(b.card.map { "\($0.text) \($0.rect)" })")
            for l in found {
                XCTAssertGreaterThanOrEqual(l.rect.minY, b.lead.minY, "\(what) inside at the top: \(l.rect)")
                XCTAssertLessThanOrEqual(l.rect.maxY, b.lead.maxY - 7, "\(what) is above the card's bottom inset: \(l.rect) in \(b.lead)")
            }
        }
        // The top block sits where it sits on the usual card (the shiny emoji makes the name row about a point taller).
        let busyLevel = try line(b, { $0.norm.hasPrefix("lv") }, "the busy level row")
        let usualLevel = try line(u, { $0.norm.hasPrefix("lv") }, "the usual level row")
        XCTAssertEqual(busyLevel.rect.minY, usualLevel.rect.minY, accuracy: 2, "level row does not move: \(busyLevel.rect) vs \(usualLevel.rect)")
        XCTAssertEqual(busySprite.maxY, usualSprite.maxY, accuracy: 2, "the sprite box's bottom does not move")
        // D57: with this many lines the two-line trainer does not fit, so the card falls back to the one-line form: the label and the start
        // of the name on the same row, and no separate name row under it.
        let ot = try line(b, { $0.norm.contains("original") }, "the original trainer")
        XCTAssertTrue(ot.norm.contains("abc"), "one-line fallback: the label and the name start share a row: \(ot.text) \(ot.rect)")
        XCTAssertFalse(b.card.contains { $0.norm.hasPrefix("abc") }, "no separate name row under the label: \(b.card.map(\.text))")
        XCTAssertFalse(b.card.contains { $0.norm.contains(ot24.lowercased()) }, "24 characters do not fit in 112pt: \(ot.text)")
    }

    // MARK: AC4 — failure paths

    func test_Given_AnEggAsTheLead_When_TheCardIsRendered_Then_NoOriginalTrainerIsDrawnAndTheEggLinesStayWhereTheyWere() async throws {
        let s = try store(lead: eggSlot("egg"), others: [slot(mon("mine", species: 25))])
        let r = try await render(s, anchors: ["incubat", "hatch"])
        assertCard112x236(r, "the egg card keeps its size")
        XCTAssertFalse(r.all.contains { $0.norm.contains("original") || $0.norm.contains("jiwoo") || $0.norm.contains("trainer") }, "no trainer text for an egg: \(r.all.map(\.text))")
        // Where the egg lines were before D57 (measured on the unchanged card, en): the egg card is not part of the new layout.
        let incubating = try line(r, { $0.norm.contains("incubat") }, "the incubation label")
        let toHatch = try line(r, { $0.norm.contains("tohatch") }, "the tokens-to-hatch line")
        let hint = try line(r, { $0.norm.hasPrefix("youregghatches") }, "the first-run hint")
        XCTAssertEqual(incubating.rect.minY, 112.5, accuracy: 1.5, "incubation label: \(incubating.rect)")
        XCTAssertEqual(toHatch.rect.minY, 146.0, accuracy: 1.5, "to-hatch line: \(toHatch.rect)")
        XCTAssertEqual(hint.rect.minY, 161.8, accuracy: 1.5, "hint line: \(hint.rect)")
        XCTAssertEqual(incubating.rect.height, 10.5, accuracy: 1.5, "same text size as before: \(incubating.rect)")
    }

    func test_Given_AReceivedLeadWhoseOriginalTrainerNameIs24Characters_When_TheCardIsRendered_Then_TheNameIsOneCutLineUnderTheLabelAndTheCardSizeDoesNotChange() async throws {
        let ot24 = "ABCDEFGHIJKLMNOPQRSTUVWX"
        XCTAssertEqual(ot24.count, TrainerName.maxLength)
        let s = try store(lead: slot(mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: ot24), nature: .calm)),
                          others: [slot(mon("m1", species: 25))], details: TwoTypeDetails())
        let r = try await render(s, anchors: ["originaltrainer", "abc"])
        assertCard112x236(r, "a long trainer name does not resize the card")
        let label = try line(r, { $0.norm.contains("original") }, "the label")
        let nameLines = r.card.filter { $0.norm.hasPrefix("abc") }
        XCTAssertEqual(nameLines.count, 1, "the name is one line: \(r.card.map(\.text))")
        let name = try XCTUnwrap(nameLines.first)
        XCTAssertFalse(r.card.contains { $0.norm.contains("uvwx") || $0.norm.hasPrefix("klm") }, "the tail is cut, not wrapped onto another line: \(r.card.map(\.text))")
        XCTAssertFalse(name.norm.contains(ot24.lowercased()), "24 characters do not fit: \(name.text)")
        XCTAssertLessThan(name.rect.height, 14, "one line high: \(name.rect)")
        XCTAssertGreaterThanOrEqual(name.rect.minY, label.rect.maxY - 2, "the name is under the label: \(name.rect) vs \(label.rect)")
        XCTAssertLessThanOrEqual(name.rect.maxX, r.lead.maxX + 1, "inside the card: \(name.rect)")
        assertEveryLineInside(r)
    }

    func test_Given_AnOldIndividualWithNoNatureAsTheLead_When_TheCardIsRendered_Then_TheCardSizeDoesNotChangeAndTheOriginalTrainerStillShowsOnTwoLines() async throws {
        let old = mon("old", species: 64, trainer: OriginalTrainer(id: "device-C", name: "Haru"), nature: nil)
        let s = try store(lead: slot(old), others: [slot(mon("m1", species: 25))], details: TwoTypeDetails())
        XCTAssertNil(s.currentNature, "Given: no nature")
        let r = try await render(s, anchors: ["originaltrainer", "haru"])
        assertCard112x236(r, "no nature does not resize the card")
        let label = try line(r, { $0.norm.contains("original") }, "the label")
        let name = try line(r, { $0.norm.contains("haru") }, "the name")
        XCTAssertFalse(name.norm.contains("original"), "two lines, not one: \(name.text)")
        XCTAssertGreaterThanOrEqual(name.rect.minY, label.rect.maxY - 2, "the name is under the label: \(name.rect) vs \(label.rect)")
        XCTAssertLessThanOrEqual(r.lead.maxY - name.rect.maxY, 12, "still on the bottom edge")
        assertEveryLineInside(r)
    }

    func test_Given_TheSameLeadWithAShortAndAWith24CharacterOriginalTrainer_When_BothAreRendered_Then_TheNameRowTheLevelRowAndTheSpriteBoxSitAtTheSameYAndTheBoxIs80Tall() async throws {
        let ot24 = "ABCDEFGHIJKLMNOPQRSTUVWX"
        func lead(_ ot: String) throws -> CompanionStore {
            try store(lead: slot(mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: ot), nature: .calm, name: "Kadabra")),
                      others: [slot(mon("m1", species: 25))], details: TwoTypeDetails())
        }
        let short = try await render(lead("Yunsu"), anchors: ["originaltrainer", "yunsu", "kadabra"])
        let long = try await render(lead(ot24), anchors: ["originaltrainer", "abc", "kadabra"])
        for r in [short, long] { assertCard112x236(r, "same size") }
        for (what, pred): (String, (OCRLine) -> Bool) in [("name row", { $0.norm.contains("kadabra") }), ("level row", { $0.norm.hasPrefix("lv") })] {
            let a = try line(short, pred, "\(what) (short OT)"), b = try line(long, pred, "\(what) (24-char OT)")
            XCTAssertEqual(b.rect.minY, a.rect.minY, accuracy: 1, "\(what) does not move with the trainer name: \(b.rect) vs \(a.rect)")
        }
        let a = try XCTUnwrap(short.sprite), b = try XCTUnwrap(long.sprite)
        XCTAssertEqual(b.minY, a.minY, accuracy: 1, "sprite box top does not move: \(b) vs \(a)")
        XCTAssertEqual(b.maxY, a.maxY, accuracy: 1, "sprite box bottom does not move: \(b) vs \(a)")
        XCTAssertEqual(b.height, 80, accuracy: 0.5, "the sprite box is not squeezed")
    }
}
