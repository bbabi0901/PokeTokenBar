// Scenario tests for issue #151 (D65): token costs are fixed at the former difficulty 1.0, the setting is gone, and
// progress banked under another difficulty is re-priced once at launch.
import XCTest
@testable import PokeTokenBar

private let ftcEpoch = Date(timeIntervalSince1970: 1_800_000_000)
private let ftcM = 1_000_000
private let ftcKeys = ["growthDifficulty", "shopDifficulty"]

private func ftcLine(_ base: Int, _ ids: [Int]) -> EvoLine {
    var node = EvoNode(speciesID: ids.last!, children: [])
    for id in ids.dropLast().reversed() { node = EvoNode(speciesID: id, children: [node]) }
    return EvoLine(baseID: base, tree: node, rarity: .common,
                   names: Dictionary(uniqueKeysWithValues: ids.map { ($0, ["en": "Mon\($0)"]) }))
}

/// Answers per base id; unknown ids throw.
private struct FTCProvider: PokeProviding {
    private let lines = [1: ftcLine(1, [1, 2, 3]), 4: ftcLine(4, [4, 5, 6]), 129: ftcLine(129, [129, 130])]
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let line = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private struct FTCMember {
    let id: String, path: [Int], planned: [Int], group: ExperienceGroup, level: Int, fraction: Double
    var boost = false
    var multiplier: Int { boost ? PokemonBalance.repeatGrowthMultiplier : 1 }
}

// Distinct group, level, fraction and boost per individual (R14).
private let ftcVenusaur = FTCMember(id: "v", path: [1, 2, 3], planned: [1, 2, 3], group: .mediumSlow, level: 52, fraction: 0.4)
private let ftcIvysaur = FTCMember(id: "i", path: [1, 2], planned: [1, 2, 3], group: .mediumSlow, level: 31, fraction: 0.9)
private let ftcGyarados = FTCMember(id: "g", path: [129, 130], planned: [129, 130], group: .slow, level: 23, fraction: 0.75, boost: true)

/// Experience of `m` as a store running at `difficulty` banked it.
private func ftcExperience(_ m: FTCMember, _ difficulty: Double) -> Int {
    let per = PokemonBalance.tokensPerLevel(group: m.group, difficulty: difficulty, growthMultiplier: m.multiplier)
    return PokemonBalance.cumulativeAtStart(of: m.level, group: m.group, difficulty: difficulty, growthMultiplier: m.multiplier)
        + Int((Double(per) * m.fraction).rounded())
}

/// `experience` nil = a save from before experience was stored.
private func ftcBody(_ m: FTCMember, experience: Int?) -> String {
    let exp = experience.map { #""experienceTokens":\#($0),"# } ?? ""
    return #"{"baseID":\#(m.path[0]),"pathIDs":\#(m.path),"plannedPathIDs":\#(m.planned),"stageIndex":\#(m.path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(m.planned.count),"isShiny":false,"nature":"hardy","hasGrowthBoost":\#(m.boost),"profile":{"instanceID":"\#(m.id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(m.level),"growthTokens":0,\#(exp)"moves":[]}}"#
}
private func ftcSlot(_ m: FTCMember, _ difficulty: Double) -> String {
    #"{"id":"\#(m.id)","mon":\#(ftcBody(m, experience: ftcExperience(m, difficulty)))}"#
}
private func ftcEgg(_ id: String, usage: Int) -> String { #"{"id":"\#(id)","egg":{"usage":\#(usage),"pendingHatchID":4}}"# }

private func ftcSave(party: [String], rep: String, boxMons: [String] = [], boxEggs: [String] = [],
                     used: Int = 0, spent: Int = 0, refunded: Int = 0, inventory: String = "{}") -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":\#(spent),"refundedTokens":\#(refunded),"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[\#(boxEggs.joined(separator: ","))]}],"representativeID":"\#(rep)","dex":[],"inventory":\#(inventory)}"#
}

/// The mixed save of the first scenario, banked at `difficulty` (egg threshold = 5M x difficulty).
private func ftcCast(_ difficulty: Double) -> String {
    let egg = Double(PokemonBalance.eggHatchThreshold) * difficulty
    return ftcSave(party: [ftcSlot(ftcVenusaur, difficulty), ftcSlot(ftcIvysaur, difficulty), ftcEgg("e1", usage: Int((egg * 0.6).rounded()))],
                   rep: "v", boxMons: [ftcBody(ftcGyarados, experience: ftcExperience(ftcGyarados, difficulty))],
                   boxEggs: [ftcEgg("e2", usage: Int((egg * 0.25).rounded()))],
                   used: 900 * ftcM, spent: 300 * ftcM, refunded: 70 * ftcM)
}

@MainActor
final class FixedTokenCostsScenarioTests: XCTestCase {
    // MARK: Builders

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fixed-costs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func settings(growth: Double? = nil, shop: Double? = nil) throws -> UserDefaults {
        let suite = "fixed-costs-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let growth { defaults.set(growth, forKey: "growthDifficulty") }
        if let shop { defaults.set(shop, forKey: "shopDifficulty") }
        return defaults
    }

    private func launch(_ file: URL, _ defaults: UserDefaults) -> CompanionStore {
        CompanionStore(provider: FTCProvider(), clock: { ftcEpoch }, fileURL: file,
                       rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, growth: Double? = nil, shop: Double? = nil)
        throws -> (store: CompanionStore, file: URL, defaults: UserDefaults) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let defaults = try settings(growth: growth, shop: shop)
        return (launch(file, defaults), file, defaults)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["t": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try? await Task.sleep(nanoseconds: 1_000_000) }
        return condition()
    }

    private func mon(_ s: CompanionStore, _ id: String) -> MonState? {
        s.state.party.first { $0.id == id }?.mon ?? s.state.boxes.flatMap(\.mons).first { $0.profile?.instanceID == id }
    }

    private func eggUsage(_ s: CompanionStore, _ id: String) -> Int? {
        (s.state.party + s.state.boxes.flatMap(\.eggs)).first { $0.id == id }?.egg?.usage
    }

    private func assertKeysRemoved(_ defaults: UserDefaults, _ note: String = "", file: StaticString = #filePath, line: UInt = #line) {
        for key in ftcKeys {
            XCTAssertNil(defaults.object(forKey: key), "\(key) must be removed \(note)", file: file, line: line)
        }
    }

    /// Every individual and egg of the cast has its level and fraction, priced at the base costs.
    private func assertCastAtBase(_ s: CompanionStore, _ note: String, file: StaticString = #filePath, line: UInt = #line) throws {
        for m in [ftcVenusaur, ftcIvysaur, ftcGyarados] {
            let found = try XCTUnwrap(mon(s, m.id), "\(m.id) \(note)", file: file, line: line)
            XCTAssertEqual(found.profile?.level, m.level, "\(m.id) level \(note)", file: file, line: line)
            XCTAssertEqual(found.currentID, m.path.last, "\(m.id) species \(note)", file: file, line: line)
            XCTAssertEqual(s.growthProgress(of: found), m.fraction, accuracy: 1e-6, "\(m.id) fraction \(note)", file: file, line: line)
            XCTAssertEqual(Double(found.profile?.experienceTokens ?? -1), Double(ftcExperience(m, 1)), accuracy: 2,
                           "\(m.id) experience \(note)", file: file, line: line)
        }
        XCTAssertEqual(Double(eggUsage(s, "e1") ?? -1), 3_000_000, accuracy: 1, "party egg at 60% of 5M \(note)", file: file, line: line)
        XCTAssertEqual(Double(eggUsage(s, "e2") ?? -1), 1_250_000, accuracy: 1, "boxed egg at 25% of 5M \(note)", file: file, line: line)
    }

    private func json(_ file: URL) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
    }

    private func sourceFile(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
    }

    private func text(_ path: String) throws -> String { try String(contentsOf: sourceFile(path), encoding: .utf8) }

    // MARK: AC1 — the setting is gone

    func test_GivenTheSettingsSources_WhenSearchingForTheDifficultySection_ThenItAndItsStringsAreGone() throws {
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceFile("Sources/PokeTokenBar/UI/DifficultySettingsSection.swift").path))
        for path in ["Sources/PokeTokenBar/UI/SettingsView.swift", "Sources/PokeTokenBar/Core/Localization.swift"] {
            let source = try text(path)
            XCTAssertNil(source.range(of: "difficulty", options: .caseInsensitive), path)
        }
        XCTAssertFalse(try text("Sources/PokeTokenBar/Core/Localization.swift").contains("난이도"))
    }

    // MARK: AC2 — stored settings no longer change any cost

    func test_GivenStoredShopTenth_WhenReadingPrices_ThenEachGoodCostsItsBasePrice() throws {
        let s = try open(ftcCast(1), shop: 0.1).store
        XCTAssertEqual(s.price(of: ShopEntry.egg(nil)), 500 * ftcM, "egg")
        XCTAssertEqual(s.price(of: ItemKind.expShare), 1_500 * ftcM, "Exp. Share")
        XCTAssertEqual(s.extraBoxPrice, 1_000 * ftcM, "first extra box")
        XCTAssertEqual(s.price(of: EvolutionItem.thunderStone), 1_000 * ftcM, "evolution item")
        XCTAssertEqual(s.price(of: MegaStone("charizardite-x")), 1_250 * ftcM, "Mega Stone")
        XCTAssertEqual(s.maxSoupPrice, 1_250 * ftcM, "Max Soup")
    }

    func test_GivenStoredShopTwo_WhenReadingTheCharmAndTheSecondExtraBox_ThenTheyCostTheirBasePrices() throws {
        let box = #"{"mons":[],"eggs":[]}"#
        let twoBoxes = ftcCast(1).replacingOccurrences(of: #""boxes":["#, with: #""boxes":[\#(box),"#)
        let s = try open(twoBoxes, shop: 2).store
        XCTAssertEqual(s.price(of: ItemKind.shinyCharm), 5_000 * ftcM)
        XCTAssertEqual(s.extraBoxPrice, 1_250 * ftcM)
    }

    func test_GivenStoredShopTenthAndMintsAndCandiesInTheBag_WhenOpening_ThenTheRefundIsAtBasePrices() throws {
        let s = try open(ftcSave(party: [ftcSlot(ftcVenusaur, 1)], rep: "v", inventory: #"{"mint":2,"rareCandy":3}"#), shop: 0.1).store
        XCTAssertEqual(s.availableTokens, 2 * 100 * ftcM + 3 * 500 * ftcM)
    }

    func test_GivenStoredGrowthTenth_WhenAFreshEggGets500K_ThenItDoesNotHatchAndAt5MItDoes() async throws {
        let s = try open(ftcSave(party: [ftcEgg("egg", usage: 0)], rep: "egg"), growth: 0.1).store
        XCTAssertEqual(s.eggHatchThreshold, 5 * ftcM)
        push(s, 500_000)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNil(s.state.party[0].mon, "500K is a tenth of the egg")
        XCTAssertEqual(eggUsage(s, "egg"), 500_000)
        push(s, 5 * ftcM)
        let hatched = await waitUntil { s.state.party[0].mon != nil }
        XCTAssertTrue(hatched)
    }

    func test_GivenStoredGrowthTenth_WhenALv5BulbasaurGets78M_ThenItIsLv7() throws {
        let start = FTCMember(id: "b", path: [1], planned: [1, 2, 3], group: .mediumSlow, level: 5, fraction: 0)
        let s = try open(ftcSave(party: [ftcSlot(start, 1)], rep: "b"), growth: 0.1).store
        push(s, 78 * ftcM)
        XCTAssertEqual(mon(s, "b")?.profile?.level, 7, "medium slow costs 39M per level")
    }

    /// The representative after one segment of `tokens` without limit info, under a stored growth of 0.1.
    private func afterSegment(_ tokens: Int) throws -> MonState {
        let s = try open(ftcSave(party: [ftcSlot(ftcVenusaur, 1)], rep: "v"), growth: 0.1).store
        push(s, tokens)
        return try XCTUnwrap(mon(s, "v"))
    }

    func test_GivenStoredGrowthTenthAndNoLimitInfo_WhenASegmentUses10MOr100M_ThenOnly100MIsHeavy() throws {
        XCTAssertEqual(try afterSegment(10 * ftcM).heavySegments, 0)
        XCTAssertEqual(try afterSegment(100 * ftcM).heavySegments, 1)
    }

    func test_GivenStoredGrowthTenthAndNoLimitInfo_WhenASegmentUses30MOr200M_ThenOnly200MIsFull() throws {
        XCTAssertEqual(try afterSegment(30 * ftcM).fullSegments, 0)
        XCTAssertEqual(try afterSegment(200 * ftcM).fullSegments, 1)
    }

    func test_GivenStoredGrowthTenthAndNoLimitInfo_WhenTheWeekUses150MOr1B_ThenOnly1BIsAFullWeek() throws {
        XCTAssertEqual(try afterSegment(150 * ftcM).fullWeeks, 0)
        XCTAssertEqual(try afterSegment(1_000 * ftcM).fullWeeks, 1)
    }

    // MARK: AC3 — one re-pricing at launch

    func test_GivenStoredGrowthAndShopTenth_WhenTheStoreOpensTwice_ThenProgressIsRepricedOnceAndTheKeysAreRemoved() throws {
        let f = try open(ftcCast(0.1), growth: 0.1, shop: 0.1)
        try assertCastAtBase(f.store, "on the first launch")
        XCTAssertNil(f.store.justEvolvedTo)
        XCTAssertNil(f.store.state.party[2].mon, "the egg did not hatch")
        XCTAssertEqual(f.store.state.usedSinceInstall, 900 * ftcM)
        XCTAssertEqual(f.store.state.spentTokens, 300 * ftcM)
        XCTAssertEqual(f.store.state.refundedTokens, 70 * ftcM)
        assertKeysRemoved(f.defaults)

        let first = try json(f.file)
        let again = launch(f.file, f.defaults)
        try assertCastAtBase(again, "on the second launch")
        XCTAssertEqual(try json(f.file), first, "the second launch changes nothing on disk")
        assertKeysRemoved(f.defaults, "after the second launch")
    }

    func test_GivenStoredGrowthTwo_WhenTheStoreOpens_ThenLevelsAndFractionsAreKeptAtBaseCosts() throws {
        let f = try open(ftcCast(2), growth: 2)
        try assertCastAtBase(f.store, "from 2.0")
        assertKeysRemoved(f.defaults)
    }

    func test_GivenStoredGrowth20FromAnOlderRelease_WhenTheStoreOpens_ThenTheFractionIsReadAtTwenty() throws {
        // 20 is outside today's range, so the fixture states the experience by hand: Lv.52 and 40% at 20 x 39M.
        let per = 20 * 39 * ftcM
        let body = ftcBody(ftcVenusaur, experience: 47 * per + per / 5 * 2)
        let f = try open(ftcSave(party: [#"{"id":"v","mon":\#(body)}"#], rep: "v"), growth: 20)
        XCTAssertEqual(mon(f.store, "v")?.profile?.level, 52)
        XCTAssertEqual(mon(f.store, "v")?.profile?.experienceTokens, 47 * 39 * ftcM + 15_600_000)
        assertKeysRemoved(f.defaults)
    }

    func test_GivenOnlyAStoredShopTenth_WhenTheStoreOpens_ThenProgressIsUntouchedAndTheKeyIsRemoved() throws {
        let f = try open(ftcCast(1), shop: 0.1)
        try assertCastAtBase(f.store, "no growth setting")
        assertKeysRemoved(f.defaults)
    }

    func test_GivenASaveWithoutExperienceAndStoredGrowthTenth_WhenTheStoreOpens_ThenTheLevelStartsAtItsBaseCost() throws {
        let body = ftcBody(ftcVenusaur, experience: nil)
        let s = try open(ftcSave(party: [#"{"id":"v","mon":\#(body)}"#], rep: "v"), growth: 0.1).store
        XCTAssertEqual(mon(s, "v")?.profile?.level, 52)
        XCTAssertEqual(mon(s, "v")?.profile?.experienceTokens, 47 * 39 * ftcM)
    }

    func test_GivenTheOfficialSettingsAtTenth_WhenImportedOnFirstLaunchAndTheStoreOpens_ThenProgressIsRepriced() throws {
        let base = try tempDir()
        let official = base.appendingPathComponent("PokeTokenBar", isDirectory: true)
        let folder = base.appendingPathComponent("PokeTokenBarV2", isDirectory: true)
        try FileManager.default.createDirectory(at: official, withIntermediateDirectories: true)
        try Data(ftcCast(0.1).utf8).write(to: official.appendingPathComponent("companion-state.json"))
        let defaults = try settings()
        XCTAssertEqual(FirstLaunchImport.run(officialFolder: official, folder: folder,
                                             officialSettings: ["growthDifficulty": 0.1, "shopDifficulty": 0.1],
                                             settings: defaults), .imported)

        let s = launch(folder.appendingPathComponent("companion-state.json"), defaults)

        try assertCastAtBase(s, "after the first-launch import")
        assertKeysRemoved(defaults)
    }

    // MARK: AC3 — once, even when the key removal is lost

    private func restoreScales(_ defaults: UserDefaults) {
        defaults.set(0.1, forKey: "growthDifficulty")
        defaults.set(0.1, forKey: "shopDifficulty")
    }

    func test_GivenAConvertedSaveAndTheKeysStillStored_WhenOpenedAgainAndAgain_ThenNothingIsRepricedAndTheKeysGoAgain() throws {
        let f = try open(ftcCast(0.1), growth: 0.1, shop: 0.1)
        try assertCastAtBase(f.store, "on the first launch")
        let first = try json(f.file)
        for attempt in 1...3 {
            restoreScales(f.defaults)   // the progress reached the disk, the key removal did not
            let again = launch(f.file, f.defaults)
            try assertCastAtBase(again, "on repeat \(attempt)")
            XCTAssertNil(again.state.party[2].mon, "the egg did not hatch on repeat \(attempt)")
            XCTAssertEqual(try json(f.file), first, "repeat \(attempt) changes nothing on disk")
            assertKeysRemoved(f.defaults, "after repeat \(attempt)")
        }
    }

    func test_GivenNoSaveAndStoredScales_WhenANewStateIsSaved_ThenItIsMarkedAsPricedAtTheFixedCosts() throws {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        let s = launch(file, try settings(growth: 0.1, shop: 0.1))
        s.setLanguage(.ja)
        XCTAssertEqual(try json(file)["costsFixed"] as? Bool, true)
    }

    // MARK: AC3 — the save from before the conversion is kept

    private func keptCopy(_ file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("companion-state.pre-fixed-costs-v1.json")
    }

    func test_GivenStoredGrowthTenth_WhenTheStoreConverts_ThenTheOriginalIsKeptByteForByteAcrossLaunches() throws {
        let original = ftcCast(0.1)
        let f = try open(original, growth: 0.1)
        XCTAssertEqual(try? Data(contentsOf: keptCopy(f.file)), Data(original.utf8), "after the conversion")
        restoreScales(f.defaults)
        _ = launch(f.file, f.defaults)
        XCTAssertEqual(try? Data(contentsOf: keptCopy(f.file)), Data(original.utf8), "after another launch")
    }

    func test_GivenAnEarlierKeptCopy_WhenTheStoreConverts_ThenTheCopyIsNotOverwritten() throws {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(ftcCast(0.1).utf8).write(to: file)
        try Data("earlier copy".utf8).write(to: keptCopy(file))
        let s = launch(file, try settings(growth: 0.1))
        try assertCastAtBase(s, "converted")
        XCTAssertEqual(try Data(contentsOf: keptCopy(file)), Data("earlier copy".utf8))
    }

    func test_GivenNothingToConvert_WhenTheStoreOpens_ThenNoCopyIsMade() throws {
        let marked = ftcCast(1).replacingOccurrences(of: #"{"saveVersion":2,"#, with: #"{"saveVersion":2,"costsFixed":true,"#)
        for (note, json, growth, shop) in [("no keys", ftcCast(1), nil, nil),
                                           ("stored 1.0", ftcCast(1), 1.0, nil),
                                           ("shop only", ftcCast(1), nil, 0.1),
                                           ("unusable", ftcCast(1), 0.0, nil),
                                           ("already marked", marked, 0.1, 0.1)] as [(String, String, Double?, Double?)] {
            let f = try open(json, growth: growth, shop: shop)
            try assertCastAtBase(f.store, note)
            XCTAssertFalse(FileManager.default.fileExists(atPath: keptCopy(f.file).path), note)
        }
    }

    // MARK: AC4 — unusable stored values

    func test_GivenAnUnusableStoredGrowth_WhenTheStoreOpens_ThenItOpensAndNoProgressChanges() throws {
        for value in [Double.nan, .infinity, -.infinity, 0, -1] {
            let f = try open(ftcCast(1), growth: value, shop: value)
            try assertCastAtBase(f.store, "with \(value)")
            XCTAssertNil(f.store.state.party[2].mon, "the egg is still an egg with \(value)")
            XCTAssertEqual(f.store.eggHatchThreshold, 5 * ftcM, "\(value)")
            XCTAssertEqual(f.store.price(of: ShopEntry.egg(nil)), 500 * ftcM, "\(value)")
            assertKeysRemoved(f.defaults, "for \(value)")
        }
    }

    // MARK: AC5 — import, restore, export

    /// An envelope whose experience and eggs are banked at `banked` and which says `stated`. `marked` = the state carries
    /// `costsFixed` (this build); otherwise the key is absent, as an older build wrote it.
    private func envelopeData(banked: Double, stated: Double, marked: Bool) throws -> Data {
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(ftcCast(banked).utf8))
        let data = try SaveTransfer.encode(state: state, appVersion: "1.0", deviceName: "source-mac", now: ftcEpoch,
                                           growthDifficulty: stated)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var body = try XCTUnwrap(object["state"] as? [String: Any])
        body["costsFixed"] = marked ? true : nil
        object["state"] = body
        return try JSONSerialization.data(withJSONObject: object)
    }

    private func envelopeData(at difficulty: Double) throws -> Data {
        try envelopeData(banked: difficulty, stated: difficulty, marked: false)
    }

    private func localSave() -> String {
        let local = FTCMember(id: "local", path: [4], planned: [4, 5, 6], group: .mediumSlow, level: 9, fraction: 0.2)
        return ftcSave(party: [ftcSlot(local, 1)], rep: "local")
    }

    func test_GivenAnEnvelopeExportedAtTenth_WhenImported_ThenLevelsAndFractionsAreKeptAtBaseCosts() throws {
        let s = try open(localSave(), growth: 0.1).store
        try s.applySave(try SaveTransfer.decode(try envelopeData(at: 0.1)), todayTokensByProvider: ["t": 0],
                        todayDate: "d1", hasUsageData: true)
        try assertCastAtBase(s, "after importing a 0.1 save")
    }

    func test_GivenAMarkedEnvelopeSayingTenth_WhenImported_ThenItIsNotRepriced() throws {
        let s = try open(localSave()).store
        try s.applySave(try SaveTransfer.decode(try envelopeData(banked: 1, stated: 0.1, marked: true)),
                        todayTokensByProvider: ["t": 0], todayDate: "d1", hasUsageData: true)
        try assertCastAtBase(s, "marked: the stated scale does not apply")
    }

    /// A store opened on an undecodable save with `snapshot` as the only snapshot.
    private func recovered(from snapshot: Data, growth: Double? = nil, shop: Double? = nil)
        throws -> (store: CompanionStore, file: URL, defaults: UserDefaults) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data("not a save".utf8).write(to: file)
        try snapshot.write(to: SaveSnapshotManager.snapshotsDirectory(for: file)
            .appendingPathComponent(SaveSnapshotManager.snapshotFileName(date: ftcEpoch)))
        let defaults = try settings(growth: growth, shop: shop)
        return (launch(file, defaults), file, defaults)
    }

    func test_GivenAnOlderSnapshotTakenAtTenthAndAnUndecodableSave_WhenOpened_ThenRecoveryKeepsProgressAlsoAfterTheNextOpen() throws {
        let f = try recovered(from: try envelopeData(at: 0.1))
        try assertCastAtBase(f.store, "recovered from a 0.1 snapshot")
        try assertCastAtBase(launch(f.file, f.defaults), "on the next open")
    }

    func test_GivenKeysStillAtTenthAndASnapshotFromThisBuild_WhenRecovered_ThenItIsNotConvertedASecondTime() throws {
        let f = try recovered(from: try envelopeData(banked: 1, stated: 1, marked: true), growth: 0.1, shop: 0.1)
        try assertCastAtBase(f.store, "recovered from a converted snapshot")
        assertKeysRemoved(f.defaults)
        try assertCastAtBase(launch(f.file, f.defaults), "on the next open")
    }

    func test_GivenASnapshotTakenAtHalf_WhenRestored_ThenLevelsAndFractionsAreKeptAtBaseCosts() throws {
        let s = try open(localSave(), growth: 0.5).store
        let snapshot = try s.createManualSnapshot()
        try envelopeData(at: 0.5).write(to: snapshot.fileURL)
        try s.restoreSnapshot(snapshot, todayTokensByProvider: ["t": 0], todayDate: "d1", hasUsageData: true)
        try assertCastAtBase(s, "after restoring a 0.5 snapshot")
    }

    func test_GivenADeviceThatRanAtTenth_WhenExportingAndSnapshotting_ThenBothCarryGrowthDifficultyOne() throws {
        let s = try open(ftcCast(0.1), growth: 0.1).store
        let exported = try SaveTransfer.decode(try s.exportedSaveData(appVersion: "1.0", deviceName: "this-mac"))
        XCTAssertEqual(exported.growthDifficulty, 1.0)
        let snapshot = try s.createManualSnapshot()
        XCTAssertEqual(try SaveSnapshotManager.loadEnvelope(from: snapshot.fileURL).growthDifficulty, 1.0)
    }

    // MARK: AC6 — READMEs

    private func assertNoDifficulty(_ path: String, words: [String], file: StaticString = #filePath, line: UInt = #line) throws {
        let readme = try text(path)
        for word in words + ["screenshot-difficulty"] {
            XCTAssertNil(readme.range(of: word, options: .caseInsensitive), "\(path) still says \(word)", file: file, line: line)
        }
    }

    func test_GivenTheEnglishReadme_WhenReadingIt_ThenTheDifficultySettingIsNotDescribed() throws {
        try assertNoDifficulty("README.md", words: ["difficulty", "10% to 200%"])
    }

    func test_GivenTheKoreanReadme_WhenReadingIt_ThenTheDifficultySettingIsNotDescribed() throws {
        try assertNoDifficulty("README.ko.md", words: ["난이도", "10%~200%"])
    }

    func test_GivenTheJapaneseReadme_WhenReadingIt_ThenTheDifficultySettingIsNotDescribed() throws {
        try assertNoDifficulty("README.ja.md", words: ["難易度", "10%〜200%"])
    }
}
