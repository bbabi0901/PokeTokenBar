import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #75 (D44): bigger sprites in the box and the Home party rows, no stage caption.
//
// Interface these tests assume (see report):
//   UI/StripCellView.swift      static let spriteDrawSize: CGFloat        // sprite drawn this big, clipped to the cell; size stays 48
//   UI/HomePartyMenuView.swift  (on HomePartyMenuView<LeadSprite>)
//                               static var rowHeight: CGFloat             // 34, unchanged
//                               static var rowSpriteDrawSize: CGFloat     // mon rows, >= 40, clipped to the row
//                               static var eggRowSpriteDrawSize: CGFloat  // egg rows, smaller than rowSpriteDrawSize
//   Core/HomePartyMenu.swift    @MainActor static func leadCaption(store: CompanionStore) -> String
//                               // the lead card's small caption line: the nature name only (no stage text); "" if no nature

private let psEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private func psNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let psLine = EvoLine(baseID: 19, tree: psNode(19, [psNode(20)]), rarity: .common,
                             names: [19: ["en": "Rattata"], 20: ["en": "Raticate"]])

private struct PSProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard baseSpeciesID == 19 else { throw URLError(.notConnectedToInternet) }
        return psLine
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private func psMon(_ id: String, path: [Int], nature: String = "modest", shiny: Bool = false) -> String {
    #"{"baseID":19,"pathIDs":\#(path),"plannedPathIDs":[19,20],"stageIndex":\#(path.count - 1),"usedAtStage":1000,"rarity":"common","totalForms":2,"isShiny":\#(shiny),"nature":"\#(nature)","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func psSlot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private func psEgg(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func psSave(party: [String], boxMons: [String] = [], boxEggs: [String] = [], rep: String, language: AppLanguage) -> String {
    #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[\#(boxEggs.joined(separator: ","))]}],"representativeID":"\#(rep)","dex":[]}"#
}

@MainActor
final class PreviewSpriteSizeScenarioTests: XCTestCase {
    private final class LayoutBox { var layout: BoxGridLayout? }

    private func open(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("preview-sprite-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "preview-sprite-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: PSProvider(), clock: { psEpoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return condition()
    }

    private func settle(_ s: CompanionStore) async {
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        _ = await waitUntil { s.currentLine != nil }
    }

    private func spriteStore() -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("preview-sprite-sp-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        return SpriteStore(directory: dir)
    }

    private func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat = 700) -> (NSHostingView<AnyView>, NSWindow) {
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close() }
        return (host, window)
    }

    // MARK: AC1

    func test_GivenABoxOf24Mons_WhenTheBoxGridRenders_ThenCellsStay48ButTheSpriteIsDrawnAtLeast120PercentOfTheCell() async throws {
        let boxMons = (0..<24).map { psMon("m\($0)", path: [19]) }
        let s = try open(psSave(party: [psSlot("lead", psMon("lead", path: [19, 20]))], boxMons: boxMons, rep: "lead", language: .en))
        let frames = LayoutBox()
        let width = PopoverMetrics.scrollContentWidth
        let (host, _) = mount(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: spriteStore(),
                                          onLayout: { frames.layout = $0 }), width: width)
        let appeared = await waitUntil { frames.layout?.cells.count == 30 }
        XCTAssertTrue(appeared)
        host.layoutSubtreeIfNeeded()
        let layout = try XCTUnwrap(frames.layout)
        XCTAssertEqual(layout.cells.count, 30)
        XCTAssertEqual(Set(layout.cells.map { Int($0.minX.rounded()) }).count, 6, "still six columns")
        for (i, c) in layout.cells.enumerated() { XCTAssertEqual(c.width, 48, accuracy: 0.5, "cell \(i)") }
        XCTAssertEqual(StripCellView.size, 48)
        XCTAssertGreaterThanOrEqual(StripCellView.spriteDrawSize, StripCellView.size * 1.2)
    }

    // MARK: AC2

    func test_GivenAPartyOfSixAndAnEgg_WhenTheHomeListIsMeasured_ThenMonRowSpritesAreAtLeast40ptEggsSmallerAndTheRowHeightIsStill34() {
        typealias Menu = HomePartyMenuView<EmptyView>
        XCTAssertGreaterThanOrEqual(Menu.rowSpriteDrawSize, 40)
        XCTAssertGreaterThan(Menu.rowSpriteDrawSize, 28, "bigger than the old 28pt sprite")
        XCTAssertLessThan(Menu.eggRowSpriteDrawSize, Menu.rowSpriteDrawSize)
        XCTAssertEqual(Menu.rowHeight, 34)
    }

    // MARK: AC3

    func test_GivenAFinalFormLeadWithBraveNature_WhenReadingTheLeadCaption_ThenItIsJustTheNatureInKoreanAndEnglish() async throws {
        for (lang, nature) in [(AppLanguage.ko, "용감"), (.en, "Brave")] {
            let s = try open(psSave(party: [psSlot("rat", psMon("rat", path: [19, 20], nature: "brave"))],
                                    rep: "rat", language: lang))
            await settle(s)
            XCTAssertEqual(HomePartyMenu.leadCaption(store: s), nature, "\(lang)")
        }
    }

    func test_GivenAFirstOfTwoStagesLeadWithBraveNature_WhenReadingTheLeadCaption_ThenThereIsNoStageTextAndTheNatureStays() async throws {
        for (lang, nature) in [(AppLanguage.ko, "용감"), (.en, "Brave")] {
            let s = try open(psSave(party: [psSlot("rat", psMon("rat", path: [19], nature: "brave"))], rep: "rat", language: lang))
            await settle(s)
            let caption = HomePartyMenu.leadCaption(store: s)
            XCTAssertEqual(caption, nature, "\(lang)")
            XCTAssertFalse(caption.contains("1/2"), caption)
        }
    }

    // MARK: AC4 (failure path: nothing overlaps or is clipped with shiny stars, eggs and empty cells, in German)

    func test_GivenGermanBoxWithShinyMonsAndEggs_WhenTheGridRenders_ThenThirtyCellsStayDisjointAnd48Square() async throws {
        let boxMons = (0..<7).map { psMon("m\($0)", path: [19], shiny: $0 % 2 == 0) }
        let s = try open(psSave(party: [psSlot("lead", psMon("lead", path: [19, 20], shiny: true))],
                                boxMons: boxMons, boxEggs: [psEgg("e0"), psEgg("e1")], rep: "lead", language: .de))
        let frames = LayoutBox()
        let width = PopoverMetrics.scrollContentWidth
        let (host, _) = mount(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: spriteStore(),
                                          onLayout: { frames.layout = $0 }), width: width)
        _ = await waitUntil { frames.layout?.cells.count == 30 }
        host.layoutSubtreeIfNeeded()
        let cells = try XCTUnwrap(frames.layout).cells
        XCTAssertEqual(cells.count, 30)
        for (i, a) in cells.enumerated() {
            XCTAssertEqual(a.width, 48, accuracy: 0.5); XCTAssertEqual(a.height, 48, accuracy: 0.5)
            for b in cells[(i + 1)...] { XCTAssertFalse(a.insetBy(dx: 0.5, dy: 0.5).intersects(b), "\(a) overlaps \(b)") }
        }
    }

    func test_GivenGermanHomeWithShinyLeadShinyRowAndAnEgg_WhenTheHomeRenders_ThenTheTextIsStillReadableAndNoTwoTextFramesOverlap() async throws {
        let s = try open(psSave(party: [psSlot("lead", psMon("lead", path: [19, 20], nature: "brave", shiny: true)),
                                        psSlot("rat", psMon("rat", path: [19], shiny: true)), psEgg("egg")],
                                rep: "lead", language: .de))
        await settle(s)
        let (host, _) = mount(CompanionHeader(store: s, spriteStore: spriteStore(), partyStrip: nil), width: PopoverMetrics.contentWidth)
        let egg = s.l.partyEgg.lowercased()
        let deadline = ContinuousClock.now + .seconds(8)
        var observations: [VNRecognizedTextObservation] = []
        var texts: [[String]] = []
        while ContinuousClock.now < deadline {
            (observations, texts) = try readHome(host)
            let flat = texts.flatMap { $0 }.map { $0.replacingOccurrences(of: " ", with: "").lowercased() }
            if flat.contains(where: { $0.contains("lv.20") || $0.contains("lv20") }) && flat.contains(where: { $0.contains(egg) }) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let flat = texts.flatMap { $0 }.map { $0.replacingOccurrences(of: " ", with: "").lowercased() }
        XCTAssertTrue(flat.contains { $0.contains("lv.20") || $0.contains("lv20") }, "level text not drawn: \(texts.compactMap(\.first))")
        XCTAssertTrue(flat.contains { $0.contains(egg) }, "egg row not drawn: \(texts.compactMap(\.first))")
        let boxes = observations.map(\.boundingBox)
        for (i, a) in boxes.enumerated() {
            for b in boxes[(i + 1)...] {
                let overlap = a.intersection(b)
                XCTAssertTrue(overlap.isNull || overlap.width * overlap.height < 0.02 * min(a.width * a.height, b.width * b.height),
                              "text frames overlap: \(a) \(b)")
            }
        }
    }

    private func readHome(_ host: NSView) throws -> ([VNRecognizedTextObservation], [[String]]) {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((bounds.width * 2).rounded(.up)), pixelsHigh: Int((bounds.height * 2).rounded(.up)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["de-DE"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
        return (results, results.map { $0.topCandidates(10).map(\.string) })
    }
}
