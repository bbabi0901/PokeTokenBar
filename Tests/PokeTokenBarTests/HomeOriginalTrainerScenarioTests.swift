import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #105, part 2: the original trainer line on the Home lead card (D54; builds on #100 `OriginalTrainerText`).
//
// Interface these tests assume (new; see report).
//   Core/HomePartyMenu.swift
//     HomePartyMenu.originalTrainerLine(store: CompanionStore, myName: String) -> String?
//       // The representative's line: `OriginalTrainerText.line(for: mon.originalTrainer, myName: myName, l: store.l)`; nil when the lead is an egg
//       // (or there is no lead). Pure: no UserDefaults, no view.
//   UI/HomePartyMenuView.swift   init(..., spriteStore:, trainerName: String? = nil, onLayout:, leadSprite:)
//   UI/CompanionView.swift       CompanionHeader(store:, onOpenDexEntry:, spriteStore:, partyStrip:, trainerName: String? = nil)
//     // trainerName = my own trainer name for my own individuals; nil = the app setting (`TrainerName.current`). Tests always pass it.
//   Drawing: in the lead card of a mon, directly below the nature line, same text style as it (caption2, secondary), one line, tail-truncated.
//   An egg lead draws no such line. The card stays 112 x 236.
// Saves live in temp files; sprites are an empty temp directory; nothing touches the real save, UserDefaults.standard or the network.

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
final class HomeOriginalTrainerScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-ot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func mon(_ id: String, species: Int, trainer: OriginalTrainer? = nil, nature: PokemonNature? = nil, boost: Bool = false) -> MonState {
        var m = MonState(baseID: species, pathIDs: [species], plannedPathIDs: [species], stageIndex: 0, usedAtStage: 0,
                         rarity: .common, totalForms: 1, isShiny: false)
        m.nature = nature
        m.hasGrowthBoost = boost
        m.originalTrainer = trainer
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.experienceTokens = 0
        return m
    }

    /// `lead` is the representative (first in the party); `others` fill the party after it.
    private func store(lead: PartySlot, others: [PartySlot] = [], language: AppLanguage = .ko, details: (any PokemonDetailProviding)? = nil) throws -> CompanionStore {
        var state = CompanionState()
        state.language = language
        state.party = [lead] + others
        state.representativeID = lead.id
        state.boxes = [Box()]
        let file = try scratch().appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "home-ot-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: EmptyProvider(), detailProvider: details, clock: { epoch }, fileURL: file, rng: SeededRNG(seed: 7),
                              dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func slot(_ m: MonState) -> PartySlot { PartySlot(id: m.profile!.instanceID, mon: m) }
    private func eggSlot(_ id: String) -> PartySlot { PartySlot(id: id, mon: nil, egg: EggState()) }

    // MARK: AC5 — the line text (pure)

    func test_Given_ALeadReceivedFromDeviceAYunsu_When_TheLineIsBuilt_Then_ItReadsOriginalTrainerYunsuEvenThoughMyNameIsJiwoo() throws {
        let received = mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: "윤수"), nature: .calm)
        let s = try store(lead: slot(received), others: [slot(mon("mine", species: 25))])
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: s, myName: "지우"), "어버이 윤수")
    }

    func test_Given_MyOwnLeadAndTrainerNameJiwoo_When_TheLineIsBuilt_Then_ItReadsOriginalTrainerJiwoo() throws {
        let mine = mon("mine", species: 25, nature: .timid)
        let s = try store(lead: slot(mine), others: [slot(mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: "윤수")))])
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: s, myName: "지우"), "어버이 지우", "the line follows the lead, not the others")
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: s, myName: "Red"), "어버이 Red", "my own: the name that is passed in")
    }

    func test_Given_ALeadWithABlankRecordedNameAndTheSameLeadInEnglish_When_TheLineIsBuilt_Then_ItReadsUnknownAndTheLanguageFollowsTheStore() throws {
        let blank = mon("rec", species: 64, trainer: OriginalTrainer(id: "device-A", name: ""))
        let ko = try store(lead: slot(blank), language: .ko)
        let en = try store(lead: slot(blank), language: .en)
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: ko, myName: "지우"), "어버이 알 수 없음")
        XCTAssertEqual(HomePartyMenu.originalTrainerLine(store: en, myName: "Jiwoo"), "Original Trainer Unknown")
    }

    func test_Given_AnEggAsTheLead_When_TheLineIsBuilt_Then_ThereIsNone() throws {
        let s = try store(lead: eggSlot("egg"), others: [slot(mon("mine", species: 25))])
        XCTAssertNil(HomePartyMenu.originalTrainerLine(store: s, myName: "지우"))
    }

    // MARK: AC5 — drawing (rendered; needs the screen unlocked)

    private func mount<V: View>(_ view: V, width: CGFloat = PopoverMetrics.contentWidth, height: CGFloat = 420) -> NSHostingView<AnyView> {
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

    private struct OCRLine { let text: String; let rect: CGRect   /* points, top-left origin */
        var norm: String { text.lowercased().filter { !$0.isWhitespace } } }

    /// OCR of the whole header at 3x, polled until every anchor (normalised) is read or the time is up.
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
                return OCRLine(text: string, rect: CGRect(x: box.minX * b.width, y: (1 - box.maxY) * b.height, width: box.width * b.width, height: box.height * b.height))
            }
            if anchors.allSatisfy({ a in lines.contains { $0.norm.contains(a) } }) { return lines }
        }
        return lines
    }

    private func orangeBounds(_ host: NSHostingView<AnyView>, in rect: CGRect) throws -> CGRect? {
        host.layoutSubtreeIfNeeded()
        let b = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2), bitsPerSample: 8,
                                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = b.size
        host.cacheDisplay(in: b, to: bitmap)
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

    private final class LayoutBox { var layout: HomePartyLayout? }

    func test_Given_ALeadWithA24CharacterTrainerNameAndEveryOtherLine_When_TheHomeIsRendered_Then_TheCardStaysTheSameSizeTheLabelIsRightBelowTheNatureTheNameIsOneTruncatedRowUnderItAndNothingIsClipped() async throws {
        let name = "ABCDEFGHIJKLMNOPQRSTUVWX"   // 24 characters
        XCTAssertEqual(name.count, TrainerName.maxLength)
        let lead = mon("rec", species: 386, trainer: OriginalTrainer(id: "device-A", name: name), nature: .brave, boost: true)
        let s = try store(lead: slot(lead), others: [slot(mon("m1", species: 101)), slot(mon("m2", species: 102))], language: .en, details: TwoTypeDetails())
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let sprites = SpriteStore(directory: try scratch())

        // The card's frame, from the menu itself.
        let collected = LayoutBox()
        let menu = mount(HomePartyMenuView(store: s, controller: nil, eggImminent: false, spriteStore: sprites, trainerName: "Jiwoo",
                                           onLayout: { collected.layout = $0 }) { EmptyView() })
        for _ in 0..<20 where collected.layout == nil { try await Task.sleep(for: .milliseconds(250)) }
        let layout = try XCTUnwrap(collected.layout, "the Home party never laid out")
        XCTAssertEqual(layout.lead.width, 112, accuracy: 0.5)
        XCTAssertEqual(layout.lead.height, 236, accuracy: 0.5, "the long name does not grow the card")
        XCTAssertEqual(layout.rows[4].maxY - layout.rows[0].minY, 236, accuracy: 1)
        _ = menu

        // The text, from the header.
        let host = mount(CompanionHeader(store: s, spriteStore: sprites, partyStrip: nil, trainerName: "Jiwoo"))
        let nature = try XCTUnwrap(s.currentNature).name(.en).lowercased()
        let lines = try await ocrLines(host, anchors: ["original", nature, "growth", "abc"])
        let natureLine = try XCTUnwrap(lines.first { $0.norm == nature || $0.norm.contains(nature) }, "nature not read: \(lines.map(\.text))")
        // D57: the label and the name are two lines; the label sits right below the nature, the name under it, one line, tail-cut.
        let trainerLine = try XCTUnwrap(lines.first { $0.norm.contains("original") }, "the original trainer label not read: \(lines.map(\.text))")
        let nameLine = try XCTUnwrap(lines.first { $0.norm.hasPrefix("abc") }, "the original trainer name line not read: \(lines.map(\.text))")
        XCTAssertLessThan(trainerLine.rect.height, 14, "one line high: \(trainerLine)")
        XCTAssertLessThan(nameLine.rect.height, 14, "one line high: \(nameLine)")
        XCTAssertGreaterThanOrEqual(trainerLine.rect.minY, natureLine.rect.maxY - 2, "below the nature line: \(trainerLine.rect) vs \(natureLine.rect)")
        XCTAssertLessThanOrEqual(trainerLine.rect.minY - natureLine.rect.maxY, 12, "directly below it, nothing in between: \(trainerLine.rect) vs \(natureLine.rect)")
        XCTAssertFalse(lines.contains { $0.rect.minX < 112 && $0.rect.midY > natureLine.rect.maxY && $0.rect.midY < trainerLine.rect.minY }, "no other line between them")
        XCTAssertGreaterThanOrEqual(nameLine.rect.minY, trainerLine.rect.maxY - 2, "the name is under the label: \(nameLine.rect) vs \(trainerLine.rect)")
        XCTAssertEqual(trainerLine.rect.minX, natureLine.rect.minX, accuracy: 2, "left-aligned with the nature line")
        XCTAssertEqual(nameLine.rect.minX, natureLine.rect.minX, accuracy: 2, "the name is left-aligned too")
        XCTAssertFalse(nameLine.norm.contains(name.lowercased()), "the 24 characters do not fit in 112pt: the tail is cut: \(nameLine.text)")
        XCTAssertFalse(lines.contains { $0.norm.contains("jiwoo") }, "a received individual shows the recorded name, not mine")
        for l in lines where l.rect.minX < 112 && l.rect.minY < 236 {
            XCTAssertLessThanOrEqual(l.rect.maxX, 112, "text stays inside the 112pt card: \(l.text) \(l.rect)")
            XCTAssertLessThanOrEqual(l.rect.maxY, 236, "text stays inside the 236pt card: \(l.text) \(l.rect)")
        }
        // The growth badge under the line is still whole inside the card.
        let growth = try XCTUnwrap(lines.first { $0.norm.contains("growth") }, "the growth badge never read: \(lines.map(\.text))")
        XCTAssertGreaterThanOrEqual(growth.rect.minY, nameLine.rect.maxY - 1, "the badge sits below the trainer name line: \(growth.rect) vs \(nameLine.rect)")
        XCTAssertLessThanOrEqual(growth.rect.maxY, 236 - 4, "badge bottom inside the card: \(growth.rect)")
    }

    func test_Given_MyOwnLeadAndAnInjectedTrainerNameJoey_When_TheHomeIsRendered_Then_TheLabelUnderTheNatureAndTheNameLineBelowItReadOriginalTrainerJoeyNotTheAppSetting() async throws {
        let injected = "Joey"
        let appName = TrainerName.current(defaults: .standard, hostName: Host.current().localizedName ?? "Mac")   // read only
        XCTAssertNotEqual(appName.lowercased(), injected.lowercased(), "pick another injected name: it must differ from what the app setting gives")
        let mine = mon("mine", species: 386, nature: .brave)   // no recorded original trainer: my own
        let s = try store(lead: slot(mine), others: [slot(mon("m1", species: 101))], language: .en, details: TwoTypeDetails())
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let host = mount(CompanionHeader(store: s, spriteStore: SpriteStore(directory: try scratch()), partyStrip: nil, trainerName: injected))
        let nature = try XCTUnwrap(s.currentNature).name(.en).lowercased()
        let lines = try await ocrLines(host, anchors: ["original", nature, "joey"])
        let natureLine = try XCTUnwrap(lines.first { $0.norm.contains(nature) }, "nature not read: \(lines.map(\.text))")
        let trainerLine = try XCTUnwrap(lines.first { $0.norm.contains("original") }, "the label was not read: \(lines.map(\.text))")
        let nameLine = try XCTUnwrap(lines.first { $0.norm.contains("joey") }, "the injected name was not read: \(lines.map(\.text))")
        XCTAssertFalse(nameLine.norm.contains("original"), "the name has its own line under the label: \(nameLine.text)")
        XCTAssertGreaterThanOrEqual(nameLine.rect.minY, trainerLine.rect.maxY - 2, "the name is under the label: \(nameLine.rect) vs \(trainerLine.rect)")
        XCTAssertFalse(lines.contains { $0.norm.contains(appName.lowercased().filter { !$0.isWhitespace }) }, "not the app setting: \(lines.map(\.text))")
        XCTAssertGreaterThanOrEqual(trainerLine.rect.minY, natureLine.rect.maxY - 2, "under the nature line: \(trainerLine.rect) vs \(natureLine.rect)")
    }

    func test_Given_AnEggAsTheLead_When_TheHomeIsRendered_Then_NoOriginalTrainerTextIsDrawn() async throws {
        let s = try store(lead: eggSlot("egg"), others: [slot(mon("mine", species: 25))], language: .en)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        let host = mount(CompanionHeader(store: s, spriteStore: SpriteStore(directory: try scratch()), partyStrip: nil, trainerName: "Jiwoo"))
        let lines = try await ocrLines(host, anchors: ["incubat"])
        XCTAssertTrue(lines.contains { $0.norm.contains("incubat") }, "the egg card drew its own text: \(lines.map(\.text))")
        XCTAssertFalse(lines.contains { $0.norm.contains("original") || $0.norm.contains("jiwoo") }, "no trainer line for an egg: \(lines.map(\.text))")
    }
}
