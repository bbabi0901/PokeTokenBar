import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #128 (full storage: buying blocked, Shedinja to a box; D60), reworked by #137:
// the cells-left notice and the [Tidy boxes] button are gone, and a full egg card shows only why it cannot sell.
//
// Interface these tests assume (see report):
//   Core/HiddenEvolutionStore.swift  spawnShedinja: party slot first, else the first box with room (a box is created when none exists), else none
//   Core/HiddenEvolutionText.swift  condShed names no place since #139 (D62)
//   Core/Localization.swift  L.eggShopNoRoomHint (ko "빈 칸이 없어 살 수 없다"), 8 languages
//   StorageNotice, L.storageCellsLeft, L.shopTidyBoxes, EggPurchaseStatus.offersTidy, EggPurchase.openTidy,
//   CompanionState.totalCells / usedCells / freeCells are removed

private func monBody(_ id: String, path: [Int] = [4], level: Int) -> String {
    let exp = PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: path.last!), difficulty: 1, growthMultiplier: 1)
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count),"isShiny":false,"nature":"hardy","profile":{"instanceID":"\#(id)","seed":42,"gender":"male","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func monSlot(_ id: String, path: [Int] = [4], level: Int = 3) -> String { #"{"id":"\#(id)","mon":\#(monBody(id, path: path, level: level))}"# }
private func eggSlot(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }
private func boxJSON(mons: Int, eggs: Int = 0, tag: String = "b") -> String {
    let m = (0..<mons).map { monBody("\(tag)m\($0)", level: 3) }.joined(separator: ",")
    let e = (0..<eggs).map { eggSlot("\(tag)e\($0)") }.joined(separator: ",")
    return #"{"mons":[\#(m)],"eggs":[\#(e)]}"#
}
/// A save with the given party slots (first slot is the representative "r"), boxes as raw JSON.
private func saveJSON(party: [String], boxes: [String], used: Int = 0) -> String {
    #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"r","dex":[],"inventory":{},"friendshipDate":"d1"}"#
}
/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct Provider: PokeProviding {
    private static func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
        func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
        return EvoLine(baseID: base, tree: tree, rarity: .common, names: Dictionary(uniqueKeysWithValues: ids(tree).map { ($0, ["en": "P\($0)"]) }))
    }
    private static let lines: [Int: EvoLine] = [
        4: line(4, EvoNode(speciesID: 4, children: [EvoNode(speciesID: 5, children: [EvoNode(speciesID: 6, children: [])])])),
        290: line(290, EvoNode(speciesID: 290, children: [EvoNode(speciesID: 291, children: []), EvoNode(speciesID: 292, children: [])])),
    ]
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = Self.lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private final class ShedSent: @unchecked Sendable { var titles: [String] = [] }

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@MainActor
final class StorageFullScenarioTests: XCTestCase {
    private func store(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("storage-full-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "storage-full-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let clock = Date(timeIntervalSince1970: 1_800_000_000)
        return CompanionStore(provider: Provider(), clock: { clock }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func push(_ s: CompanionStore, _ total: Int, date: String = "d1") {
        s.update(todayTokensByProvider: ["t": total], todayDate: date, monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    /// Representative Nincada at Lv.19 plus `others`; one level-up takes it to Lv.20 (Ninjask + Shedinja edge).
    private func levelNincada(others: [String], boxes: [String], noBoxes: Bool = false, sent: ShedSent? = nil) async throws -> CompanionStore {
        let nincada = monSlot("r", path: [290], level: 19).replacingOccurrences(of: #""plannedPathIDs":[290]"#, with: #""plannedPathIDs":[290,291]"#)
        let s = try store(saveJSON(party: [nincada] + others, boxes: boxes))
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
        if noBoxes {
            s.mutateState { $0.boxes = [] }   // loading normalizes `[]` into one empty box, so empty it after
            XCTAssertTrue(s.state.boxes.isEmpty, "Given: truly no box")
        }
        if let sent { s.companionNotificationSink = { title, _ in sent.titles.append(title) } }
        let amount = PokemonBalance.cumulativeAtStart(of: 20, group: SpeciesGrowth.group(of: 291), difficulty: 1, growthMultiplier: 1)
            - PokemonBalance.cumulativeAtStart(of: 19, group: SpeciesGrowth.group(of: 291), difficulty: 1, growthMultiplier: 1)
        push(s, amount)
        let leveled = await waitUntil { s.state.party.first?.mon?.profile?.level == 20 }
        XCTAssertTrue(leveled, "the level-up itself happened")
        try? await Task.sleep(nanoseconds: 150_000_000)
        return s
    }

    private func fivePartyMons() -> [String] { (1...5).map { monSlot("o\($0)") } }

    // MARK: AC1 - Shedinja placement

    func test_Given_FullPartyAndBox1At29Of30_When_NincadaReachesLv20_Then_BoxHoldsShedinjaAtLv20AndDexHasIt() async throws {
        let s = try await levelNincada(others: fivePartyMons(), boxes: [boxJSON(mons: 29)])
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertFalse(s.state.party.contains { $0.mon?.currentID == 292 })
        XCTAssertEqual(s.state.boxes[0].mons.count, 30)
        let shed = try XCTUnwrap(s.state.boxes[0].mons.last)
        XCTAssertEqual(shed.currentID, 292)
        XCTAssertEqual(shed.profile?.level, 20)
        XCTAssertTrue(s.state.ownsSpecies(292), "registered in the Pokedex")
    }

    func test_Given_FullPartyAndNoBox_When_NincadaReachesLv20_Then_AFirstBoxIsCreatedHoldingTheShedinja() async throws {
        let s = try await levelNincada(others: fivePartyMons(), boxes: [], noBoxes: true)
        XCTAssertEqual(s.state.boxes.count, 1)
        let first = try XCTUnwrap(s.state.boxes.first)
        XCTAssertEqual(first.mons.map(\.currentID), [292])
        XCTAssertEqual(first.mons.first?.profile?.level, 20)
        XCTAssertTrue(s.state.ownsSpecies(292))
    }

    func test_Given_FullPartyAndTheFirstBoxFullAndTheSecondWithRoom_When_NincadaReachesLv20_Then_TheSecondBoxGetsIt() async throws {
        let s = try await levelNincada(others: fivePartyMons(), boxes: [boxJSON(mons: 30, tag: "a"), boxJSON(mons: 10, tag: "c")])
        XCTAssertEqual(s.state.boxes[0].mons.count, 30)
        XCTAssertEqual(s.state.boxes[1].mons.last?.currentID, 292)
        XCTAssertEqual(s.state.boxes[1].mons.count, 11)
    }

    func test_Given_FullPartyAndTwoBoxesWithRoom_When_NincadaReachesLv20_Then_TheFirstBoxGetsIt() async throws {
        let s = try await levelNincada(others: fivePartyMons(), boxes: [boxJSON(mons: 10, tag: "a"), boxJSON(mons: 12, tag: "c")])
        XCTAssertEqual(s.state.boxes[0].mons.count, 11)
        XCTAssertEqual(s.state.boxes[0].mons.last?.currentID, 292)
        XCTAssertEqual(s.state.boxes[1].mons.count, 12)
        XCTAssertFalse(s.state.boxes[1].mons.contains { $0.currentID == 292 })
    }

    func test_Given_APartySlotOrABoxCell_When_NincadaReachesLv20_Then_ExactlyOneSameTitledShedinjaNotificationEitherWay() async throws {
        let inParty = ShedSent(), inBox = ShedSent()
        let a = try await levelNincada(others: (1...4).map { monSlot("o\($0)") }, boxes: [boxJSON(mons: 12)], sent: inParty)
        XCTAssertEqual(a.state.party.last?.mon?.currentID, 292)
        let b = try await levelNincada(others: fivePartyMons(), boxes: [boxJSON(mons: 12)], sent: inBox)
        XCTAssertEqual(b.state.boxes[0].mons.last?.currentID, 292)
        let title = a.l.shedinjaAppearedTitle
        XCTAssertEqual(inParty.titles.filter { $0 == title }.count, 1, "\(inParty.titles)")
        XCTAssertEqual(inBox.titles.filter { $0 == title }.count, 1, "\(inBox.titles)")
    }

    func test_Given_PartyAndTheOnlyBoxFull_When_NincadaReachesLv20_Then_NoShedinjaAndNothingElseChanges() async throws {
        let sent = ShedSent()
        let s = try await levelNincada(others: fivePartyMons(), boxes: [boxJSON(mons: 30)], sent: sent)
        XCTAssertFalse(sent.titles.contains(s.l.shedinjaAppearedTitle), "no Shedinja, no Shedinja notification: \(sent.titles)")
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(s.state.party[0].mon?.currentID, 291, "Ninjask")
        XCTAssertEqual(s.state.boxes.count, 1)
        XCTAssertEqual(s.state.boxes[0].mons.count, 30)
        XCTAssertFalse(s.state.boxes[0].mons.contains { $0.currentID == 292 })
        XCTAssertFalse(s.state.ownsSpecies(292))
    }

    func test_Given_Party5Of6AndABoxWithRoom_When_NincadaReachesLv20_Then_TheShedinjaIsInThePartyNotTheBox() async throws {
        let s = try await levelNincada(others: (1...4).map { monSlot("o\($0)") }, boxes: [boxJSON(mons: 12)])
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(s.state.party.last?.mon?.currentID, 292)
        XCTAssertEqual(s.state.boxes[0].mons.count, 12)
        XCTAssertTrue(s.state.ownsSpecies(292))
    }

    /// #139 (D62) shortened the condition to "a free slot": no language names the party or the box any more.
    func test_Given_TheShedinjaRow_When_ReadingTheConditionText_Then_NoLanguageNamesTheBoxAndEveryLanguageIsFilled() throws {
        let row = try XCTUnwrap(HiddenEvolutions.edges(from: 290).first { $0.shed })
        XCTAssertTrue(row.conditionText(.ko).contains("빈 칸이 있으면 껍질몬도 생긴다"), row.conditionText(.ko))
        let all = AppLanguage.allCases.map { row.conditionText($0) }
        XCTAssertFalse(all.contains(""))
        XCTAssertEqual(Set(all).count, all.count, "each language reads differently")
        let boxWord: [AppLanguage: String] = [.ko: "박스", .en: "box", .ja: "ボックス", .es: "caja", .fr: "boîte", .pt: "caixa", .de: "Box", .ru: "бокс"]
        XCTAssertEqual(Set(boxWord.keys), Set(AppLanguage.allCases))
        for (lang, word) in boxWord { XCTAssertFalse(row.conditionText(lang).contains(word), "\(lang): \(row.conditionText(lang))") }
    }

    // MARK: #137 AC1 - the egg card with no free cell

    private func sixInParty() -> [String] { (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") } }
    private func fullStore(used: Int) throws -> CompanionStore {
        try store(saveJSON(party: sixInParty(), boxes: [boxJSON(mons: 30, tag: "a"), boxJSON(mons: 30, tag: "c")], used: used))
    }
    /// 63 of 66 cells used: party 6 + box 1 full + box 2 at 27.
    private func nearlyFullStore() throws -> CompanionStore {
        try store(saveJSON(party: sixInParty(), boxes: [boxJSON(mons: 30, tag: "a"), boxJSON(mons: 27, tag: "c")],
                           used: 1_000_000_000))
    }

    private let noRoomKo = "빈 칸이 없어 살 수 없다"

    func test_Given_PartyAndBoxesFullAndEnoughTokens_When_ReadingTheEggStatus_Then_NoRoomWithTheNoFreeCellText() throws {
        let status = EggPurchase.status(tier: nil, store: try fullStore(used: 1_000_000_000))
        XCTAssertEqual(status, .noRoom)
        XCTAssertEqual(status.reasonText(in: L(.ko)), noRoomKo)
    }

    func test_Given_PartyAndBoxesFullAndTooFewTokens_When_ReadingTheEggStatus_Then_StillNoRoomNotNotEnoughTokens() throws {
        let status = EggPurchase.status(tier: nil, store: try fullStore(used: 0))
        XCTAssertEqual(status, .noRoom)
        XCTAssertEqual(status.reasonText(in: L(.ko)), noRoomKo)
        XCTAssertNotEqual(status.reasonText(in: L(.ko)), L(.ko).notEnoughTokens)
    }

    func test_Given_EveryLanguage_When_ReadingTheNoRoomText_Then_FilledDistinctAndNotTheOldFullText() throws {
        let old: [AppLanguage: String] = [
            .ko: "파티와 박스가 가득 찼어요", .en: "Party and boxes are full", .ja: "パーティとボックスが満員です",
            .es: "Equipo y cajas llenos", .fr: "Équipe et boîtes pleines", .pt: "Equipe e caixas cheias",
            .de: "Team und Boxen sind voll", .ru: "Команда и боксы заполнены",
        ]
        XCTAssertEqual(Set(old.keys), Set(AppLanguage.allCases))
        var seen = Set<String>()
        for (lang, was) in old {
            let text = try XCTUnwrap(EggPurchaseStatus.noRoom.reasonText(in: L(lang)))
            XCTAssertFalse(text.isEmpty, "\(lang)")
            XCTAssertNotEqual(text, was, "\(lang) still says the party and boxes are full")
            XCTAssertNotEqual(text, L(lang).notEnoughTokens, "\(lang)")
            seen.insert(text)
        }
        XCTAssertEqual(seen.count, AppLanguage.allCases.count)
    }

    // MARK: #137 AC1 / AC2 - rendered egg card and box header

    private func render<V: View>(_ view: V, height: CGFloat) async throws -> NSBitmapImageRep {
        let host = try await mount(view, height: height)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    private func mount<V: View>(_ view: V, height: CGFloat) async throws -> NSView {
        let width = PopoverMetrics.scrollContentWidth
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height, alignment: .topLeading)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        addTeardownBlock { @MainActor in window.close(); SpriteLoader.imageCache.removeAllObjects() }
        try await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        return host
    }

    private func sprites() throws -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("storage-full-sprites-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return SpriteStore(directory: dir)
    }

    private func recognized(_ bitmap: NSBitmapImageRep) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        return try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
            .compactMap { $0.topCandidates(1).first?.string }.joined(separator: "|").replacingOccurrences(of: " ", with: "")
    }

    /// Orange pixels right of `minX` points (the card's egg icon sits left of 50 and is not text).
    private func orangePixels(_ bitmap: NSBitmapImageRep, fromX minX: CGFloat) -> Int {
        let scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in Int(minX * scale)..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if c.redComponent > 0.85, c.greenComponent > 0.35, c.greenComponent < 0.75, c.blueComponent < 0.35 { count += 1 }
            }
        }
        return count
    }

    func test_Given_63Of66CellsUsed_When_RenderingTheEggCard_Then_NoCellCountNoTidyButtonAndNoOrange() async throws {
        let s = try nearlyFullStore()
        let bitmap = try await render(EggCard(store: s, nav: PopoverNavigation(), tier: nil, spriteStore: try sprites()), height: 160)
        let text = try recognized(bitmap)
        XCTAssertTrue(text.contains("Egg"), "positive control: the card drew: \(text)")
        XCTAssertFalse(text.contains("63/66"), text)
        XCTAssertFalse(text.contains("Tidy"), text)
        XCTAssertEqual(orangePixels(bitmap, fromX: 52), 0)
    }

    func test_Given_NoFreeCell_When_RenderingTheEggCard_Then_NoCellCountNoTidyButtonAndNoBuyButton() async throws {
        let s = try fullStore(used: 1_000_000_000)
        let bitmap = try await render(EggCard(store: s, nav: PopoverNavigation(), tier: nil, spriteStore: try sprites()), height: 160)
        let text = try recognized(bitmap)
        XCTAssertTrue(text.contains("Egg"), "positive control: the card drew: \(text)")
        XCTAssertFalse(text.contains("66/66"), text)
        XCTAssertFalse(text.contains("Tidy"), text)
        XCTAssertFalse(text.split(separator: "|").contains("Buy"), text)
        XCTAssertEqual(orangePixels(bitmap, fromX: 52), 0)
    }

    func test_Given_FiveOrFewerFreeCells_When_RenderingTheBoxHeader_Then_TheCountHasNoOrangePixel() async throws {
        for (name, s) in [("3 free", try nearlyFullStore()), ("0 free", try fullStore(used: 0))] {
            let bitmap = try await render(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: try sprites()), height: 28)
            let text = try recognized(bitmap)
            XCTAssertTrue(text.contains("30/30"), "\(name): positive control, box 1's own count drew: \(text)")
            XCTAssertEqual(orangePixels(bitmap, fromX: 0), 0, name)
        }
    }

    // Box 1 reads "30 / 30" in all three; only the free cells elsewhere differ (box 2): 0, 3 or 30 free.
    private func secondBoxStore(filled: Int) throws -> CompanionStore {
        try store(saveJSON(party: sixInParty(), boxes: [boxJSON(mons: 30, tag: "a"), boxJSON(mons: filled, tag: "c")]))
    }

    private func boxHeader(secondBox filled: Int) async throws -> Data {
        let s = try secondBoxStore(filled: filled)
        let bitmap = try await render(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: try sprites()), height: 28)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    func test_Given_TheSameFullBoxWithFewOrPlentyFreeCellsElsewhere_When_RenderingItsHeader_Then_ThePixelsAreIdentical() async throws {
        let plenty = try await boxHeader(secondBox: 0)
        for filled in [27, 30] {
            let few = try await boxHeader(secondBox: filled)
            XCTAssertEqual(few, plenty, "header differs with \(30 - filled) free cells (weight, color or extra content)")
        }
    }

    /// (label, tooltip) of every accessibility element of the grid. SwiftUI builds the tree only for an assistive
    /// client, which `AXEnhancedUserInterface` stands in for; `.help` shows up as `accessibilityHelp`.
    private func spokenTexts(secondBox filled: Int) async throws -> [[String]] {
        let attribute = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        NSApplication.shared.accessibilitySetValue(true, forAttribute: attribute)
        addTeardownBlock { @MainActor in NSApplication.shared.accessibilitySetValue(false, forAttribute: attribute) }
        let s = try secondBoxStore(filled: filled)
        let host = try await mount(BoxGridView(store: s, controller: BoxController(store: s), spriteStore: try sprites()), height: 520)
        var found: [[String]] = []
        func walk(_ element: Any) {
            guard let object = element as? NSObject else { return }
            func get(_ name: String) -> Any? {
                let selector = NSSelectorFromString(name)
                return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
            }
            found.append([get("accessibilityLabel") as? String ?? "", get("accessibilityHelp") as? String ?? ""])
            (get("accessibilityChildren") as? [Any] ?? []).forEach(walk)
        }
        walk(host)
        return found
    }

    func test_Given_FiveOrFewerFreeCells_When_ReadingTheBoxHeader_Then_LabelIsNameAndCountOnlyWithNoTooltip() async throws {
        let plenty = try await spokenTexts(secondBox: 0)
        for filled in [0, 27, 30] {
            let texts = try await spokenTexts(secondBox: filled)
            let header = try XCTUnwrap(texts.first { $0[0].hasPrefix("Box 1") }, "positive control, the tree was read: \(texts)")
            XCTAssertEqual(header, ["Box 1, 30 / 30", ""], "\(30 - filled) free")
            XCTAssertEqual(texts, plenty, "no label or tooltip anywhere in the grid depends on the free cells")
        }
    }

    // MARK: #137 AC2 - the notice code is gone

    func test_Given_TheSources_When_LookingForTheCellsLeftNotice_Then_NoneOfItRemains() throws {
        let banned = ["StorageNotice", "storageCellsLeft", "shopTidyBoxes", "offersTidy", "openTidy",
                      "totalCells", "usedCells", "freeCells"]
        let url = repoRoot.appendingPathComponent("Sources/PokeTokenBar")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let code = try String(contentsOf: file, encoding: .utf8)
            for word in banned { XCTAssertFalse(code.contains(word), "\(file.lastPathComponent) still has \(word)") }
        }
    }
}
