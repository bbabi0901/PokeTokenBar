import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #128 (full-storage guidance; D60).
//
// Interface these tests assume (see report):
//   Core/PartyBox.swift
//     extension CompanionState { var freeCells: Int }          // free party slots + free cells of every box; no box yet = a free first box (30)
//     extension CompanionState { var totalCells: Int; var usedCells: Int }      // #134: party + every box (min. one box)
//     enum StorageNotice {
//       enum Surface { case boxHeader, eggCard }
//       static let threshold = 5
//       static func cellsLeft(for state: CompanionState, surface: Surface) -> Int?   // boxHeader: 0...5, eggCard: 1...5, else nil
//     }
//   Core/EggPurchase.swift
//     extension EggPurchaseStatus { var offersTidy: Bool }     // true only for .noRoom
//     extension EggPurchase { @MainActor static func openTidy(nav: PopoverNavigation) }   // nav.tab = .box
//   Core/HiddenEvolutionStore.swift  spawnShedinja: party slot first, else the first box with room (a box is created when none exists), else none
//   Core/Localization.swift  L.storageCellsLeft(_ n: Int) -> String ("남은 칸 N"), L.shopTidyBoxes ("박스 정리"), 8 languages
//   Core/HiddenEvolutionText.swift  condShed mentions the box (ko "박스", en "box")
// The orange capsule and the tidy button drawing are not asserted here (model values only).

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
private func partyEggs(_ n: Int) -> [String] { (0..<n).map { eggSlot("pe\($0)") } }

/// A save with the given party slots (first slot is the representative "r"), boxes as raw JSON.
private func saveJSON(party: [String], boxes: [String], used: Int = 0) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"r","dex":[],"inventory":{},"friendshipDate":"d1"}"#
}
private func decodeState(party: [String], boxes: [String]) throws -> CompanionState {
    try JSONDecoder().decode(CompanionState.self, from: Data(saveJSON(party: party, boxes: boxes).utf8))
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

/// A state that really has no box: init and decoding both normalize `boxes: []` into one empty box.
private func stateWithoutBoxes(party: [String]) throws -> CompanionState {
    var s = try decodeState(party: party, boxes: [])
    s.boxes = []
    return s
}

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

    func test_Given_TheShedinjaRow_When_ReadingTheConditionText_Then_KoAndEnMentionTheBoxAndEveryLanguageIsFilled() throws {
        let row = try XCTUnwrap(HiddenEvolutions.edges(from: 290).first { $0.shed })
        XCTAssertTrue(row.conditionText(.ko).contains("박스"), row.conditionText(.ko))
        XCTAssertTrue(row.conditionText(.en).lowercased().contains("box"), row.conditionText(.en))
        let all = AppLanguage.allCases.map { row.conditionText($0) }
        XCTAssertFalse(all.contains(""))
        XCTAssertEqual(Set(all).count, all.count, "each language reads differently")
        let boxWord: [AppLanguage: String] = [.ko: "박스", .en: "box", .ja: "ボックス", .es: "caja", .fr: "boîte", .pt: "caixa", .de: "Box", .ru: "бокс"]
        XCTAssertEqual(Set(boxWord.keys), Set(AppLanguage.allCases))
        for (lang, word) in boxWord { XCTAssertTrue(row.conditionText(lang).contains(word), "\(lang): \(row.conditionText(lang))") }
    }

    // MARK: AC2 - free cells

    func test_Given_Party6AndOneBoxAt27Of30_When_ReadingFreeCells_Then_3() throws {
        let s = try decodeState(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") }, boxes: [boxJSON(mons: 27)])
        XCTAssertEqual(s.freeCells, 3)
    }

    func test_Given_Party4AndBoxesAt30And28WithOneEggAmongThem_When_ReadingFreeCells_Then_4() throws {
        let party = [monSlot("r"), monSlot("p1"), monSlot("p2"), monSlot("p3")]
        let s = try decodeState(party: party, boxes: [boxJSON(mons: 30, tag: "a"), boxJSON(mons: 27, eggs: 1, tag: "c")])
        XCTAssertEqual(s.freeCells, 4, "2 party + 0 + 2; the egg occupies a cell")
    }

    func test_Given_Party6AndNoBoxes_When_ReadingFreeCells_Then_30() throws {
        let s = try stateWithoutBoxes(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") })
        XCTAssertTrue(s.boxes.isEmpty)
        XCTAssertEqual(s.freeCells, 30, "the free first box counts as 30, like hasRoomForEgg")
        XCTAssertTrue(s.hasRoomForEgg)
    }

    func test_Given_PartyOfEggsWith3SlotsFreeAndAFullBox_When_ReadingFreeCells_Then_3() throws {
        let s = try decodeState(party: [monSlot("r")] + partyEggs(2), boxes: [boxJSON(mons: 20, eggs: 10)])
        XCTAssertEqual(s.freeCells, 3)
    }

    // MARK: #134 AC5 - used / total over party plus all boxes

    func test_Given_Party6AndBoxesAt30And27_When_ReadingTotalAndUsedCells_Then_66And63() throws {
        let s = try decodeState(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") },
                                boxes: [boxJSON(mons: 30, tag: "a"), boxJSON(mons: 27, tag: "c")])
        XCTAssertEqual(s.totalCells, 66)
        XCTAssertEqual(s.usedCells, 63)
    }

    func test_Given_Party4AndOneBoxOf29MonsAndEggs_When_ReadingTotalAndUsedCells_Then_36And33() throws {
        let s = try decodeState(party: [monSlot("r"), monSlot("p1")] + partyEggs(2), boxes: [boxJSON(mons: 24, eggs: 5)])
        XCTAssertEqual(s.totalCells, 36)
        XCTAssertEqual(s.usedCells, 33, "eggs occupy cells in the party and in the box")
    }

    func test_Given_NoBoxAndParty2_When_ReadingTotalAndUsedCells_Then_36And2() throws {
        let s = try stateWithoutBoxes(party: [monSlot("r"), monSlot("p1")])
        XCTAssertEqual(s.totalCells, 36, "the free first box counts, like freeCells")
        XCTAssertEqual(s.usedCells, 2)
    }

    // MARK: AC3 - the notice

    func test_Given_6FreeCells_When_AskingBothSurfaces_Then_NilOnBoth() throws {
        let s = try decodeState(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") }, boxes: [boxJSON(mons: 24)])
        XCTAssertEqual(s.freeCells, 6)
        XCTAssertNil(StorageNotice.cellsLeft(for: s, surface: .boxHeader))
        XCTAssertNil(StorageNotice.cellsLeft(for: s, surface: .eggCard))
    }

    func test_Given_5FreeCells_When_AskingBothSurfaces_Then_5OnBoth() throws {
        let s = try decodeState(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") }, boxes: [boxJSON(mons: 25)])
        XCTAssertEqual(StorageNotice.threshold, 5)
        XCTAssertEqual(StorageNotice.cellsLeft(for: s, surface: .boxHeader), 5)
        XCTAssertEqual(StorageNotice.cellsLeft(for: s, surface: .eggCard), 5)
    }

    func test_Given_2FreeCells_When_AskingBothSurfaces_Then_2OnBoth() throws {
        let s = try decodeState(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") }, boxes: [boxJSON(mons: 28)])
        XCTAssertEqual(StorageNotice.cellsLeft(for: s, surface: .boxHeader), 2)
        XCTAssertEqual(StorageNotice.cellsLeft(for: s, surface: .eggCard), 2)
    }

    func test_Given_0FreeCells_When_AskingBothSurfaces_Then_0OnTheBoxHeaderAndNilOnTheEggCard() throws {
        let s = try decodeState(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") }, boxes: [boxJSON(mons: 30)])
        XCTAssertEqual(s.freeCells, 0)
        XCTAssertEqual(StorageNotice.cellsLeft(for: s, surface: .boxHeader), 0)
        XCTAssertNil(StorageNotice.cellsLeft(for: s, surface: .eggCard), "the egg card shows the existing full hint instead")
    }

    func test_Given_PlentyOfRoomOrNoBoxes_When_AskingTheBoxHeader_Then_Nil() throws {
        let roomy = try decodeState(party: [monSlot("r")], boxes: [boxJSON(mons: 3)])
        XCTAssertNil(StorageNotice.cellsLeft(for: roomy, surface: .boxHeader))
        let none = try stateWithoutBoxes(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") })
        XCTAssertTrue(none.boxes.isEmpty)
        XCTAssertNil(StorageNotice.cellsLeft(for: none, surface: .boxHeader), "30 free, never above 5")
    }

    func test_Given_TheTextsOf3And5Cells_When_ReadingEveryLanguage_Then_KoSaysNamgeunKanAndEveryLanguageCarriesTheNumber() {
        XCTAssertEqual(L(.ko).storageCellsLeft(3), "남은 칸 3")
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertTrue(l.storageCellsLeft(3).contains("3"), "\(lang)")
            XCTAssertTrue(l.storageCellsLeft(5).contains("5"), "\(lang)")
            XCTAssertNotEqual(l.storageCellsLeft(3), l.storageCellsLeft(5), "\(lang)")
        }
        XCTAssertEqual(Set(AppLanguage.allCases.map { L($0).storageCellsLeft(3) }).count, AppLanguage.allCases.count)
    }

    func test_Given_OneOrThreeCellsLeft_When_ReadingEsFrPt_Then_SingularAndPluralFormsAgree() {
        XCTAssertEqual(L(.es).storageCellsLeft(1), "Queda 1")
        XCTAssertEqual(L(.fr).storageCellsLeft(1), "1 restante")
        XCTAssertEqual(L(.pt).storageCellsLeft(1), "Resta 1")
        XCTAssertEqual(L(.es).storageCellsLeft(3), "Quedan 3")
        XCTAssertEqual(L(.fr).storageCellsLeft(3), "3 restantes")
        XCTAssertEqual(L(.pt).storageCellsLeft(3), "Restam 3")
    }

    // MARK: AC4 - tidy button

    private func fullStore() throws -> CompanionStore {
        try store(saveJSON(party: (0..<6).map { monSlot($0 == 0 ? "r" : "p\($0)") }, boxes: [boxJSON(mons: 30)]))
    }

    func test_Given_PartyAndBoxFull_When_ReadingTheEggStatus_Then_NoRoomOffersTidyAndOpeningItSelectsTheBoxTab() throws {
        let s = try fullStore()
        let status = EggPurchase.status(tier: nil, store: s)
        XCTAssertEqual(status, .noRoom)
        XCTAssertTrue(status.offersTidy)
        let nav = PopoverNavigation()
        nav.tab = .shop
        EggPurchase.openTidy(nav: nav)
        XCTAssertEqual(nav.tab, .box)
    }

    func test_Given_RoomButNoTokens_When_ReadingTheEggStatus_Then_NotEnoughTokensDoesNotOfferTidy() throws {
        let s = try store(saveJSON(party: [monSlot("r")], boxes: [boxJSON(mons: 1)]))
        let status = EggPurchase.status(tier: nil, store: s)
        XCTAssertEqual(status, .notEnoughTokens)
        XCTAssertFalse(status.offersTidy)
    }

    func test_Given_RoomAndPlentyOfTokens_When_ReadingTheEggStatus_Then_BuyableDoesNotOfferTidy() throws {
        let s = try store(saveJSON(party: [monSlot("r")], boxes: [boxJSON(mons: 1)], used: 1_000_000_000))
        let status = EggPurchase.status(tier: nil, store: s)
        XCTAssertEqual(status, .buyable)
        XCTAssertFalse(status.offersTidy)
    }

    func test_Given_TheTidyLabel_When_ReadingEveryLanguage_Then_KoSaysBakseuJeongriAndAllAreFilledAndDistinct() {
        XCTAssertEqual(L(.ko).shopTidyBoxes, "박스 정리")
        let all = AppLanguage.allCases.map { L($0).shopTidyBoxes }
        XCTAssertFalse(all.contains(""))
        XCTAssertEqual(Set(all).count, all.count)
    }
}
