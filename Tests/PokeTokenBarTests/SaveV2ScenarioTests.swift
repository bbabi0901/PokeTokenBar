import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #2 (save v2: party/box model, legacy save migration, no graduation).
// v1 saves are written as raw JSON literals on purpose: encoding today's CompanionState would let
// the Given drift together with the implementation.
//
// Interface these tests assume (see report):
//   CompanionState.saveVersion: Int            (2 after conversion)
//   CompanionState.party: [PartySlot]          PartySlot { id: String; mon: MonState? }  mon == nil -> egg
//   CompanionState.boxes: [Box]                Box { mons: [MonState] }  (one box, 30 cells)
//   CompanionState.representativeID: String?   party slot id (== profile.instanceID for a mon)
//   MonState.caughtAt: Date?
//   v2 JSON shape: {"saveVersion":2,"party":[{"id":..,"mon":{MonState}}],"boxes":[{"mons":[..]}],"representativeID":..}

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let backupName = "companion-state.pre-party-v2.json"

private func v2Node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func v2Line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
// 1 -> 2 -> 3 (common, 3 forms: stage 2 threshold = 375M)
private let bulbLine = v2Line(1, v2Node(1, [v2Node(2, [v2Node(3)])]))

// MARK: JSON builders

private func profileJSON(_ id: String, level: Int = 20) -> String {
    #"{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":1200000,"moves":[]}"#
}

private func monJSON(id: String, base: Int, path: [Int], planned: [Int], stage: Int, used: Int,
                     shiny: Bool = false, nature: String = "modest", totalForms: Int = 3,
                     caughtAt: Double? = nil, form: String? = nil) -> String {
    let caught = caughtAt.map { #","caughtAt":\#($0)"# } ?? ""
    let formKey = form.map { #","form":"\#($0)""# } ?? ""
    return #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(stage),"usedAtStage":\#(used),"rarity":"common","totalForms":\#(totalForms),"isShiny":\#(shiny),"nature":"\#(nature)","profile":\#(profileJSON(id))\#(caught)\#(formKey)}"#
}

private func ivysaurActive() -> String {
    monJSON(id: "inst-ivysaur", base: 1, path: [1, 2], planned: [1, 2, 3], stage: 1, used: 1_200_000,
            shiny: true, nature: "modest")
}

private func dexJSON(id: String, base: Int, final: Int, chain: [Int], shiny: Bool = false,
                     nature: String = "hardy", caughtAt: Double? = 700_000_000, releasedAt: Double? = nil, form: String? = nil) -> String {
    let formKey = form.map { #","form":"\#($0)""# } ?? ""
    let caught = caughtAt.map { #","caughtAt":\#($0)"# } ?? ""
    let released = releasedAt.map { #","releasedAt":\#($0)"# } ?? ""
    return #"{"id":"\#(id)","baseID":\#(base),"finalID":\#(final),"chainOrder":\#(chain),"rarity":"common","isShiny":\#(shiny),"nature":"\#(nature)"\#(caught)\#(released)\#(formKey)}"#
}

private let charizardGrad = dexJSON(id: "grad-charizard", base: 4, final: 6, chain: [4, 5, 6], nature: "timid", caughtAt: 700_000_000)
private let blastoiseGrad = dexJSON(id: "grad-blastoise", base: 7, final: 9, chain: [7, 8, 9], shiny: true, nature: "adamant", caughtAt: 710_000_000)

private func v1State(active: String? = nil, dex: [String] = [], extra: String = "") -> String {
    var parts = [#""installBaselineSet":true"#, #""dex":[\#(dex.joined(separator: ","))]"#]
    if let active { parts.append(#""active":\#(active)"#) }
    if !extra.isEmpty { parts.append(extra) }
    return "{" + parts.joined(separator: ",") + "}"
}

// MARK: helpers

private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

@MainActor
final class SaveV2ScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("save-v2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private struct Fixture {
        let store: CompanionStore
        let file: URL
        let backup: URL
        let original: Data
    }

    private func makeStore(file: URL) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "save-v2-\(UUID().uuidString)"))
        return CompanionStore(provider: StubProvider(value: bulbLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, in dir: URL? = nil, existingBackup: String? = nil) throws -> Fixture {
        let dir = try dir ?? tempDir()
        let file = dir.appendingPathComponent("companion-state.json")
        let backup = dir.appendingPathComponent(backupName)
        let original = Data(json.utf8)
        try original.write(to: file)
        if let existingBackup { try Data(existingBackup.utf8).write(to: backup) }
        return Fixture(store: try makeStore(file: file), file: file, backup: backup, original: original)
    }

    private func boxMons(_ s: CompanionStore) -> [MonState] { s.state.boxes.flatMap(\.mons) }
    private func instanceIDs(_ s: CompanionStore) -> [String] {
        s.state.party.map(\.id) + boxMons(s).compactMap { $0.profile?.instanceID }
    }

    /// The species-level pin is neither honoured nor written back (conversion writes the file on open).
    private func assertNoPinSaved(_ file: URL, line: UInt = #line) throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        for key in ["representativeSpeciesID", "representativeForm"] {
            XCTAssertTrue(json[key] == nil || json[key] is NSNull, "\(key) must not be persisted", line: line)
        }
    }

    // MARK: AC1

    func test_GivenV1SaveWithRaisingShinyIvysaur_WhenStoreIsCreated_ThenItIsPartySlot1AndRepresentativeWithSameValues() throws {
        // representativeSpeciesID in v1 pointed at species 1; the species-level pin must be discarded.
        let f = try open(v1State(active: ivysaurActive(), extra: #""representativeSpeciesID":1"#))
        let s = f.store
        XCTAssertEqual(s.state.saveVersion, 2)
        XCTAssertEqual(s.state.party.count, 1)
        let mon = try XCTUnwrap(s.state.party[0].mon)
        XCTAssertEqual(mon.profile?.instanceID, "inst-ivysaur")
        XCTAssertEqual(mon.currentID, 2)
        XCTAssertEqual(mon.stageIndex, 1)
        XCTAssertEqual(mon.usedAtStage, 1_200_000)
        XCTAssertTrue(mon.isShiny)
        XCTAssertEqual(mon.nature, .modest)
        XCTAssertEqual(s.state.representativeID, s.state.party[0].id)
        XCTAssertEqual(s.state.party[0].id, "inst-ivysaur")
        XCTAssertTrue(boxMons(s).isEmpty)
        XCTAssertFalse(s.isEgg)
        XCTAssertEqual(s.currentSpeciesID, 2)
        XCTAssertEqual(s.representativeSubject.speciesID, 2, "the species-level pin (1) is ignored; the subject is the party representative")
        XCTAssertTrue(s.representativeSubject.isShiny)
        try assertNoPinSaved(f.file)
    }

    func test_GivenV1SaveWithRaisingUnownQuestionAndSpeciesPinOnOtherUnownForm_WhenStoreIsCreated_ThenFormIsKeptAndPinIsDropped() throws {
        let unown = monJSON(id: "inst-unown", base: 201, path: [201], planned: [201], stage: 0, used: 10,
                            totalForms: 1, form: "question")
        let exclGrad = dexJSON(id: "grad-unown-excl", base: 201, final: 201, chain: [201], form: "exclamation")
        let f = try open(v1State(active: unown, dex: [exclGrad],
                                 extra: #""representativeSpeciesID":201,"representativeForm":"exclamation""#))
        let s = f.store
        XCTAssertEqual(s.state.party[0].mon?.form, PokemonForm("question"))
        XCTAssertEqual(s.representativeSubject.speciesID, 201)
        XCTAssertEqual(s.representativeSubject.form, PokemonForm("question"), "the subject is the raising mon, not the pinned form")
        try assertNoPinSaved(f.file)
        XCTAssertEqual(s.state.representativeID, "inst-unown")
        XCTAssertEqual(s.currentForm, PokemonForm("question"), "representative is the raising mon, not the pinned form")
    }

    // MARK: AC2

    func test_GivenV1SaveWithTwoGraduatedRecords_WhenStoreIsCreated_ThenBoxHoldsTwoMonsWithOriginalValuesAtLevel100() throws {
        let f = try open(v1State(dex: [charizardGrad, blastoiseGrad]))
        let mons = boxMons(f.store)
        XCTAssertEqual(mons.count, 2)
        let zard = try XCTUnwrap(mons.first { $0.profile?.instanceID == "grad-charizard" })
        let toise = try XCTUnwrap(mons.first { $0.profile?.instanceID == "grad-blastoise" })
        XCTAssertEqual(zard.currentID, 6)
        XCTAssertFalse(zard.isShiny)
        XCTAssertEqual(zard.nature, .timid)
        XCTAssertEqual(zard.caughtAt, Date(timeIntervalSinceReferenceDate: 700_000_000))
        XCTAssertEqual(zard.profile?.level, 100)
        XCTAssertEqual(toise.currentID, 9)
        XCTAssertTrue(toise.isShiny)
        XCTAssertEqual(toise.nature, .adamant)
        XCTAssertEqual(toise.caughtAt, Date(timeIntervalSinceReferenceDate: 710_000_000))
        XCTAssertEqual(toise.profile?.level, 100)
    }

    func test_GivenV1SaveWithGraduatedUnownQuestionUnownExclamationAndCharizard_WhenStoreIsCreated_ThenEachBoxMonKeepsItsOwnForm() throws {
        let q = dexJSON(id: "grad-unown-q", base: 201, final: 201, chain: [201], form: "question")
        let e = dexJSON(id: "grad-unown-e", base: 201, final: 201, chain: [201], form: "exclamation")
        let f = try open(v1State(dex: [q, charizardGrad, e]))
        let mons = boxMons(f.store)
        XCTAssertEqual(mons.count, 3)
        func mon(_ id: String) throws -> MonState { try XCTUnwrap(mons.first { $0.profile?.instanceID == id }) }
        XCTAssertEqual(try mon("grad-unown-q").form, PokemonForm("question"))
        XCTAssertEqual(try mon("grad-unown-e").form, PokemonForm("exclamation"))
        XCTAssertNil(try mon("grad-charizard").form)
    }

    // MARK: AC3

    func test_GivenV1SaveWithOneGraduatedAndOneReleasedShinyRattata_WhenStoreIsCreated_ThenBoxHasOnlyCharizardAndDexKeepsBoth() throws {
        let rattata = dexJSON(id: "rel-rattata", base: 19, final: 20, chain: [19, 20], shiny: true,
                              caughtAt: 650_000_000, releasedAt: 705_000_000)
        let f = try open(v1State(dex: [charizardGrad, rattata]))
        let s = f.store
        XCTAssertEqual(boxMons(s).compactMap { $0.profile?.instanceID }, ["grad-charizard"])
        XCTAssertFalse(instanceIDs(s).contains("rel-rattata"))
        for id in [4, 5, 6] { XCTAssertTrue(s.state.ownsSpecies(id), "charizard line #\(id)") }
        XCTAssertTrue(s.state.ownsSpecies(19))
        XCTAssertTrue(s.state.ownsShinySpecies(19))
        XCTAssertTrue(s.state.ownsShinySpecies(20))
        XCTAssertFalse(s.state.ownsShinySpecies(6), "charizard was not shiny")
    }

    // MARK: AC4

    func test_GivenV1EggSaveWith3MProgressSpecies25AndFourPrayers_WhenStoreIsCreated_ThenPartySlot1IsTheRepresentativeEggWithSameValues() throws {
        let f = try open(v1State(extra: #""eggUsage":3000000,"pendingHatchID":25,"eggPrayers":{"count":4}"#))
        let s = f.store
        XCTAssertEqual(s.state.party.count, 1)
        XCTAssertNil(s.state.party[0].mon, "slot 1 is an egg")
        XCTAssertEqual(s.state.representativeID, s.state.party[0].id)
        XCTAssertTrue(s.isEgg)
        XCTAssertEqual(s.state.eggUsage, 3_000_000)
        XCTAssertEqual(s.state.pendingHatchID, 25)
        XCTAssertEqual(s.state.eggPrayers?.count, 4)
    }

    // MARK: AC5

    func test_GivenV1SaveFile_WhenStoreIsCreated_ThenBackupIsByteIdenticalToOriginal() throws {
        let f = try open(v1State(active: ivysaurActive(), dex: [charizardGrad]))
        XCTAssertEqual(try Data(contentsOf: f.backup), f.original)
        XCTAssertNotEqual(try Data(contentsOf: f.file), f.original, "the live file is rewritten as v2")
    }

    func test_GivenBackupFileAlreadyExistsWithOtherContent_WhenStoreIsCreated_ThenBackupContentIsUnchanged() throws {
        let sentinel = #"{"sentinel":"do not overwrite"}"#
        let f = try open(v1State(active: ivysaurActive()), existingBackup: sentinel)
        XCTAssertEqual(try Data(contentsOf: f.backup), Data(sentinel.utf8))
        XCTAssertEqual(f.store.state.party.count, 1, "conversion still happens")
    }

    // MARK: AC6

    func test_GivenConvertedSave_WhenStoreIsRecreatedFromSamePath_ThenIdsAndRepresentativeMatchAndNoBackupAppears() throws {
        let first = try open(v1State(active: ivysaurActive(), dex: [charizardGrad, blastoiseGrad]))
        let ids1 = instanceIDs(first.store)
        let rep1 = first.store.state.representativeID
        XCTAssertEqual(Set(ids1), ["inst-ivysaur", "grad-charizard", "grad-blastoise"])
        // Remove the backup: a second conversion would recreate it.
        try FileManager.default.removeItem(at: first.backup)

        let second = try makeStore(file: first.file)
        XCTAssertEqual(instanceIDs(second), ids1)
        XCTAssertEqual(second.state.representativeID, rep1)
        XCTAssertEqual(second.state.saveVersion, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.backup.path),
                       "a v2 save must not be converted (or backed up) again")
    }

    // MARK: AC7

    func test_GivenV1SaveWith1095MUsedAnd700MSpentAndShinyCharm_WhenStoreIsCreated_ThenLedgerAndInventoryUnchangedAndBalanceIs395M() throws {
        let f = try open(v1State(active: ivysaurActive(), extra:
            #""usedSinceInstall":1095000000,"spentTokens":700000000,"inventory":{"shinyCharm":1}"#))
        let s = f.store
        XCTAssertEqual(s.state.usedSinceInstall, 1_095_000_000)
        XCTAssertEqual(s.state.spentTokens, 700_000_000)
        XCTAssertEqual(s.state.inventory["shinyCharm"], 1)
        XCTAssertEqual(s.availableTokens, 395_000_000)
    }

    // MARK: AC8

    func test_GivenRepresentativeAtFinalFormGrowthLimit_WhenMoreTokensArrive_ThenItStaysInPartyNoGraduationNoEggAndBalanceGrows() async throws {
        // v2 save: Venusaur at Lv.99, 2M tokens short of Lv.100 (mediumSlow, 39M per level), balance 0.
        let toMax = PokemonBalance.cumulativeAtStart(of: 100, group: SpeciesGrowth.group(of: 1), difficulty: 1, growthMultiplier: 1)
        let profile = #"{"instanceID":"inst-venusaur","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":99,"growthTokens":0,"experienceTokens":\#(toMax - 2_000_000),"moves":[]}"#
        let venusaur = #"{"baseID":1,"pathIDs":[1,2,3],"plannedPathIDs":[1,2,3],"stageIndex":2,"usedAtStage":0,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":\#(profile)}"#
        let f = try open(#"{"saveVersion":2,"installBaselineSet":true,"usedSinceInstall":100000000,"spentTokens":100000000,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"party":[{"id":"inst-venusaur","mon":\#(venusaur)}],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"inst-venusaur","dex":[]}"#)
        let s = f.store
        func push(_ total: Int) {
            s.update(todayTokensByProvider: ["test": total], todayDate: "d1", monthTotal: 0,
                     burnTier: .idle, limitWarning: false, hasUsageData: true)
        }
        push(0)   // kicks the evolution line load, which applyUsage needs to judge the limit
        let loaded = await waitUntil { s.currentLine != nil }
        XCTAssertTrue(loaded)
        let repID = s.state.representativeID
        XCTAssertEqual(repID, "inst-venusaur")

        push(2_000_000)   // reaches Lv.100; v1 would have graduated here
        XCTAssertEqual(s.state.active?.profile?.level, 100)
        XCTAssertEqual(s.availableTokens, 2_000_000)
        XCTAssertEqual(s.state.party.count, 1)
        XCTAssertFalse(s.isEgg)
        XCTAssertTrue(s.state.collectedFinals.contains("1:3"), "recorded when Lv.100 is reached on the final form")

        push(7_000_000)   // 5M more arrive at the limit
        XCTAssertEqual(s.state.party.count, 1)
        XCTAssertEqual(s.state.representativeID, repID)
        XCTAssertEqual(s.state.party[0].mon?.profile?.instanceID, "inst-venusaur")
        XCTAssertFalse(s.isEgg, "no new egg starts")
        XCTAssertEqual(s.currentSpeciesID, 3)
        XCTAssertTrue(boxMons(s).isEmpty, "no graduation into the box")
        XCTAssertEqual(s.availableTokens, 7_000_000)
    }

    // MARK: AC9 (failure path)

    func test_GivenV1SaveWhereMiddleGraduatedRecordLacksFinalID_WhenStoreIsCreated_ThenOnlyBrokenRecordIsDroppedAndBackupIsOriginal() throws {
        let broken = #"{"id":"grad-broken","baseID":25,"chainOrder":[25],"rarity":"common","isShiny":false,"caughtAt":705000000}"#
        let f = try open(v1State(dex: [charizardGrad, broken, blastoiseGrad]))
        XCTAssertEqual(Set(boxMons(f.store).compactMap { $0.profile?.instanceID }), ["grad-charizard", "grad-blastoise"])
        XCTAssertEqual(boxMons(f.store).count, 2)
        XCTAssertEqual(try Data(contentsOf: f.backup), f.original, "backup keeps the broken original verbatim")
    }

    // MARK: AC10 (failure path)

    func test_GivenV2SaveWhoseRepresentativeIsNotOwned_WhenStoreIsCreated_ThenRepresentativeFallsBackToPartySlot1() throws {
        let pikachu = monJSON(id: "inst-pikachu", base: 25, path: [25], planned: [25], stage: 0, used: 10, totalForms: 1)
        let squirtle = monJSON(id: "inst-squirtle", base: 7, path: [7], planned: [7, 8, 9], stage: 0, used: 20)
        let v2 = #"{"installBaselineSet":true,"saveVersion":2,"party":[{"id":"inst-pikachu","mon":\#(pikachu)},{"id":"inst-squirtle","mon":\#(squirtle)}],"boxes":[{"mons":[]}],"representativeID":"ghost-id","dex":[]}"#
        let f = try open(v2)
        XCTAssertEqual(f.store.state.party.map(\.id), ["inst-pikachu", "inst-squirtle"])
        XCTAssertEqual(f.store.state.representativeID, "inst-pikachu")
        XCTAssertEqual(f.store.currentSpeciesID, 25)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.backup.path), "already v2: no conversion")
    }

    // MARK: AC11

    private func envelope(schema: Int, state: String) -> Data {
        Data(#"{"format":"poketokenbar.save","schema":\#(schema),"appVersion":"1.0","exportedAt":"2023-11-14T22:13:20Z","sourceDevice":"other-mac","state":\#(state)}"#.utf8)
    }

    func test_GivenSchema2EnvelopeWithRaisingMonAndOneGraduated_WhenImported_ThenPartyHasOneRepresentativeAndBoxHasOne() throws {
        let dir = try tempDir()
        let target = try makeStore(file: dir.appendingPathComponent("companion-state.json"))
        let env = try SaveTransfer.decode(envelope(schema: 2, state: v1State(active: ivysaurActive(), dex: [charizardGrad])))
        try target.applySave(env, todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertEqual(target.state.saveVersion, 2)
        XCTAssertEqual(target.state.party.map(\.id), ["inst-ivysaur"])
        XCTAssertEqual(target.state.representativeID, "inst-ivysaur")
        XCTAssertEqual(boxMons(target).compactMap { $0.profile?.instanceID }, ["grad-charizard"])
    }

    func test_GivenEnvelopeWithSchema99_WhenImported_ThenItIsRejectedAndStateIsUnchanged() throws {
        let f = try open(v1State(active: ivysaurActive(), dex: [charizardGrad], extra: #""usedSinceInstall":555"#))
        let before = instanceIDs(f.store)
        XCTAssertThrowsError(try SaveTransfer.decode(envelope(schema: 99, state: v1State()))) { error in
            guard case .newerSchema(let found, _) = error as? SaveTransferError else {
                return XCTFail("expected newerSchema, got \(error)")
            }
            XCTAssertEqual(found, 99)
        }
        XCTAssertEqual(instanceIDs(f.store), before)
        XCTAssertEqual(f.store.state.usedSinceInstall, 555)
    }
}
