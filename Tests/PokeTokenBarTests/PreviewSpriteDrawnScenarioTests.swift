import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #75 (D44), rework: measure what the views actually draw.
// Sprites are solid pure-red 96x96 PNGs seeded into a temporary SpriteStore directory, so the red pixels of a
// 2x capture are exactly the drawn (and clipped) sprites. No product interface beyond #75's (see
// PreviewSpriteSizeScenarioTests): `HomePartyMenuView(store:controller:eggImminent:spriteStore:leadSprite:)`.

private let dsEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private func dsNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private let dsLine = EvoLine(baseID: 19, tree: dsNode(19, [dsNode(20)]), rarity: .common,
                             names: [19: ["en": "Rattata"], 20: ["en": "Raticate"]])

private struct DSProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { dsLine }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private func dsMon(_ id: String, path: [Int], nature: String = "modest") -> String {
    #"{"baseID":19,"pathIDs":\#(path),"plannedPathIDs":[19,20],"stageIndex":\#(path.count - 1),"usedAtStage":1000,"rarity":"common","totalForms":2,"isShiny":false,"nature":"\#(nature)","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func dsSlot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private func dsEgg(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func dsSave(party: [String], boxMons: [String] = [], rep: String, language: AppLanguage) -> String {
    #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
}

/// A 2x capture of a mounted view; pixel queries are in points.
private struct Capture {
    let bitmap: NSBitmapImageRep
    var width: Int { bitmap.pixelsWide }
    var height: Int { bitmap.pixelsHigh }

    func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
        let p = bitmap.bitmapData! + y * bitmap.bytesPerRow + x * bitmap.samplesPerPixel
        return (Int(p[0]), Int(p[1]), Int(p[2]))
    }
    func isRed(_ x: Int, _ y: Int) -> Bool { let c = pixel(x, y); return c.r > 180 && c.g < 100 && c.b < 100 }

    /// Contiguous runs (start, length) in points of the rows/columns that hold at least one red pixel.
    func redRuns(vertical: Bool) -> [(start: CGFloat, length: CGFloat)] {
        let n = vertical ? height : width
        let m = vertical ? width : height
        var hit = [Bool](repeating: false, count: n)
        for i in 0..<n { for j in 0..<m where vertical ? isRed(j, i) : isRed(i, j) { hit[i] = true; break } }
        var runs: [(CGFloat, CGFloat)] = []
        var i = 0
        while i < n {
            guard hit[i] else { i += 1; continue }
            var j = i
            while j < n, hit[j] { j += 1 }
            runs.append((CGFloat(i) / 2, CGFloat(j - i) / 2))
            i = j
        }
        return runs
    }

    /// x extent (points) of the red pixels with y in [y0, y1) points.
    func redXRange(y0: CGFloat, y1: CGFloat) -> (min: CGFloat, max: CGFloat)? {
        var lo = Int.max, hi = -1
        for y in Int(y0 * 2)..<min(height, Int(y1 * 2)) { for x in 0..<width where isRed(x, y) { lo = min(lo, x); hi = max(hi, x) } }
        return hi < 0 ? nil : (CGFloat(lo) / 2, CGFloat(hi + 1) / 2)
    }

    /// Bounding box (points) of pixels differing from the region's corner colour, in the given region.
    func inkExtent(x0: CGFloat, x1: CGFloat, y0: CGFloat, y1: CGFloat) -> CGSize {
        let bg = pixel(Int(x0 * 2), Int(y0 * 2))
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for y in Int(y0 * 2)..<Int(y1 * 2) { for x in Int(x0 * 2)..<Int(x1 * 2) {
            let c = pixel(x, y)
            if abs(c.r - bg.r) + abs(c.g - bg.g) + abs(c.b - bg.b) > 24 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        } }
        return maxX < 0 ? .zero : CGSize(width: CGFloat(maxX - minX + 1) / 2, height: CGFloat(maxY - minY + 1) / 2)
    }
}

@MainActor
final class PreviewSpriteDrawnScenarioTests: XCTestCase {
    private func open(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("preview-drawn-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "preview-drawn-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: DSProvider(), clock: { dsEpoch }, fileURL: file,
                               rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        return s
    }

    /// Solid red sprites for species 19 and 20 (plain and shiny names), so cached lookups never touch the network.
    private func redSprites() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("preview-drawn-sp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<96 { for x in 0..<96 { rep.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        for id in [19, 20] { try png.write(to: dir.appendingPathComponent("\(id)-s.png")) }
        return SpriteStore(directory: dir)
    }

    private func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSHostingView<AnyView> {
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

    private func capture(_ host: NSView) throws -> (Capture, CGImage) {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        return (Capture(bitmap: bitmap), try XCTUnwrap(bitmap.cgImage))
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return condition()
    }

    // MARK: AC1

    func test_GivenABoxOf24Mons_WhenTheBoxGridIsDrawn_ThenEachSpriteFillsItsWhole48ptCellAndNeverSpillsOutOfIt() async throws {
        let mons = (0..<24).map { dsMon("m\($0)", path: [19]) }
        let s = try open(dsSave(party: [dsSlot("lead", dsMon("lead", path: [19, 20]))], boxMons: mons, rep: "lead", language: .en))
        let laidOut = LayoutFlag()
        let host = mount(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: try redSprites(),
                                     onLayout: { if $0.cells.count == 30 { laidOut.done = true } }),
                         width: PopoverMetrics.scrollContentWidth, height: 700)
        _ = await waitUntil { laidOut.done }
        let (cap, _) = try capture(host)
        let columns = cap.redRuns(vertical: false), rows = cap.redRuns(vertical: true)
        XCTAssertEqual(columns.count, 6, "six sprite columns, not merged by overflow: \(columns)")
        XCTAssertEqual(rows.count, 4, "24 mons are four full rows: \(rows)")
        for r in columns + rows { XCTAssertEqual(r.length, 48, accuracy: 1, "sprite spans exactly its 48pt cell: \(r)") }
    }

    private final class LayoutFlag { var done = false }

    // MARK: AC2

    func test_GivenAPartyOfTwoMonRowsAndAnEgg_WhenTheHomeListIsDrawn_ThenMonSpritesFillTheirClipFrameWithoutSpillingAndTheEggIsDrawnSmaller() async throws {
        let s = try open(dsSave(party: [dsSlot("lead", dsMon("lead", path: [19, 20])), dsSlot("a", dsMon("a", path: [19])),
                                        dsSlot("b", dsMon("b", path: [19])), dsEgg("egg")], rep: "lead", language: .en))
        let host = mount(HomePartyMenuView(store: s, controller: nil, eggImminent: false, spriteStore: try redSprites()) { EmptyView() },
                         width: PopoverMetrics.contentWidth, height: 400)
        _ = await waitUntil { s.currentLine != nil }
        let (cap, _) = try capture(host)
        let rows = cap.redRuns(vertical: true)
        XCTAssertEqual(rows.count, 2, "two mon rows draw a sprite; the lead sprite slot is empty here: \(rows)")
        let monSide = HomePartyMenuView<EmptyView>.rowSpriteDrawSize
        XCTAssertGreaterThanOrEqual(monSide, 40)
        for r in rows {
            XCTAssertEqual(r.length, 30, accuracy: 1, "mon sprite is clipped to its 30pt frame, neither smaller nor spilling: \(r)")
            let x = try XCTUnwrap(cap.redXRange(y0: r.start, y1: r.start + r.length))
            XCTAssertEqual(x.max - x.min, 30, accuracy: 1, "\(x)")
        }
        // The egg row is the third row below the first mon row (rows are 34pt tall, 4pt apart).
        let pitch = HomePartyMenuView<EmptyView>.rowHeight + 4
        let first = try XCTUnwrap(rows.first)
        let eggTop = first.start - 2 + 2 * pitch
        let x = try XCTUnwrap(cap.redXRange(y0: first.start, y1: first.start + 30))
        let egg = cap.inkExtent(x0: x.min, x1: x.max, y0: eggTop + 2, y1: eggTop + 2 + 30)
        XCTAssertGreaterThan(egg.width, 0, "the egg row draws something")
        XCTAssertLessThanOrEqual(max(egg.width, egg.height), 26, "the egg is drawn smaller than the 30pt mon sprites: \(egg)")
    }

    // MARK: AC3

    func test_GivenAFinalFormLeadWithBraveNature_WhenTheHomeLeadCardIsDrawn_ThenItShowsTheNatureAndNoStageText() async throws {
        for (lang, nature, forbidden, recognition) in [
            (AppLanguage.en, "Brave", ["final", "stage"], ["en-US"]),
            (.ko, "용감", ["최종", "단계", "final", "stage"], ["ko-KR", "en-US"]),
        ] {
            let s = try open(dsSave(party: [dsSlot("rat", dsMon("rat", path: [19, 20], nature: "brave"))], rep: "rat", language: lang))
            let host = mount(HomePartyMenuView(store: s, controller: nil, eggImminent: false, spriteStore: try redSprites()) { EmptyView() },
                             width: PopoverMetrics.contentWidth, height: 400)
            _ = await waitUntil { s.currentLine != nil }
            var lines: [String] = []
            let deadline = ContinuousClock.now + .seconds(8)
            while ContinuousClock.now < deadline {
                let (_, image) = try capture(host)
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = recognition
                lines = try TestOCR.perform(request, on: image).flatMap { $0.topCandidates(5).map(\.string) }
                // Anchors: the level line and the nature both drawn before judging absence.
                if lines.contains(where: { $0.contains("Lv") }) && lines.contains(where: { $0.contains(nature) }) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertTrue(lines.contains { $0.contains("Lv") }, "\(lang): lead card not drawn: \(lines)")
            XCTAssertTrue(lines.contains { $0.contains(nature) }, "\(lang): nature missing: \(lines)")
            for word in forbidden {
                XCTAssertFalse(lines.contains { $0.lowercased().contains(word) }, "\(lang): '\(word)' drawn: \(lines)")
            }
        }
    }
}
