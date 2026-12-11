import XCTest
@testable import PokeTokenBar

/// Internal unit tests for the party/box model (the issue #2 scenarios live in SaveV2ScenarioTests).
final class PartyBoxTests: XCTestCase {
    private func mon(_ id: String, base: Int = 1) -> MonState {
        MonState(baseID: base, pathIDs: [base], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 1,
                 profile: PokemonProfile.generate(seed: 1, instanceID: id))
    }

    func testFreshStateHasOneEggSlotThatIsTheRepresentative() {
        let s = CompanionState()
        XCTAssertEqual(s.saveVersion, 2)
        XCTAssertEqual(s.party.count, 1)
        XCTAssertNil(s.party[0].mon)
        XCTAssertEqual(s.representativeID, s.party[0].id)
        XCTAssertNil(s.active)
        XCTAssertEqual(s.boxes.count, 1)
    }

    func testSettingActiveKeepsSlotIDAndRepresentativeInSyncWithInstanceID() {
        var s = CompanionState()
        let eggID = s.party[0].id
        s.active = mon("inst-a")
        XCTAssertEqual(s.party.map(\.id), ["inst-a"])
        XCTAssertEqual(s.representativeID, "inst-a")
        s.active?.usedAtStage = 5   // read-modify-write must not disturb the identity
        XCTAssertEqual(s.party.map(\.id), ["inst-a"])
        s.active = nil
        XCTAssertNil(s.party[0].mon)
        XCTAssertNotEqual(s.party[0].id, "inst-a", "a released slot must not keep the individual's id")
        XCTAssertNotEqual(s.party[0].id, eggID)
        XCTAssertEqual(s.representativeID, s.party[0].id)
    }

    func testOnlyTheRepresentativeSlotIsActiveAndOtherPartyMonsStayRegistered() {
        var s = CompanionState()
        s.party = [PartySlot(id: "a", mon: mon("a", base: 1)), PartySlot(id: "b", mon: mon("b", base: 4))]
        s.representativeID = "b"
        XCTAssertEqual(s.active?.baseID, 4)
        s.active?.usedAtStage = 9
        XCTAssertEqual(s.party[0].mon?.usedAtStage, 0, "tokens only reach the representative")
        XCTAssertEqual(s.party[1].mon?.usedAtStage, 9)
        XCTAssertEqual(s.registeredEntries.map(\.baseID), [1], "the representative is synthesized by the store")
        XCTAssertTrue(s.ownsSpecies(1) && s.ownsSpecies(4))
    }

    func testMoreThan30GraduationRecordsSpillIntoFurtherBoxesWithoutLoss() throws {
        let records = (0..<31).map {
            #"{"id":"g\#($0)","baseID":1,"finalID":1,"chainOrder":[1],"rarity":"common","caughtAt":\#($0)}"#
        }.joined(separator: ",")
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(#"{"dex":[\#(records)]}"#.utf8))
        XCTAssertEqual(s.boxes.map(\.mons.count), [30, 1])
        XCTAssertEqual(s.boxMons.compactMap { $0.profile?.instanceID }, (0..<31).map { "g\($0)" })
        XCTAssertTrue(s.dex.isEmpty)
    }

    func testReleasedRecordsStayRegistrationsAndNeverBecomeIndividuals() throws {
        let json = #"{"dex":[{"id":"r","baseID":19,"finalID":20,"chainOrder":[19,20],"rarity":"common","isShiny":true,"releasedAt":5}]}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertTrue(s.boxMons.isEmpty)
        XCTAssertEqual(s.dex.map(\.id), ["r"])
        XCTAssertTrue(s.ownsShinySpecies(20))
        XCTAssertEqual(s.dexCount, 1)
    }

    func testCorruptPartySlotIsDroppedNotTurnedIntoAnEgg() throws {
        let json = #"{"saveVersion":2,"party":[{"id":"bad","mon":{"baseID":1}},"#
            + #"{"id":"ok"}],"boxes":[{"mons":[]}]}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.party.map(\.id), ["ok"])
        XCTAssertEqual(s.representativeID, "ok")
    }

    func testV2RoundTripKeepsPartyBoxAndRepresentative() throws {
        var s = CompanionState()
        s.party = [PartySlot(id: "a", mon: mon("a")), PartySlot(id: "egg", mon: nil)]
        s.boxes = [Box(mons: [mon("boxed", base: 4)])]
        s.representativeID = "egg"
        let back = try JSONDecoder().decode(CompanionState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.party.map(\.id), ["a", "egg"])
        XCTAssertNil(back.party[1].mon)
        XCTAssertEqual(back.boxMons.compactMap { $0.profile?.instanceID }, ["boxed"])
        XCTAssertEqual(back.representativeID, "egg")
        XCTAssertNil(back.active)
    }

    func testGraduationRecordWithEmptyChainBecomesASingleFormBoxedMon() {
        let e = DexEntry(id: "g", baseID: 4, finalID: 6, chainOrder: [], rarity: .common, caughtAt: nil,
                         isShiny: false, nature: .hardy, profile: nil, names: nil, form: nil, prayers: nil)
        let mon = MonState(graduated: e)
        XCTAssertEqual(mon.pathIDs, [6])
        XCTAssertEqual(mon.stageIndex, 0)
    }

    func testSanitizedClampsBoxedAndNonRepresentativeMonsToo() {
        var s = CompanionState()
        var huge = mon("boxed")
        huge.totalForms = 10_000
        huge.usedAtStage = Int.max
        s.boxes = [Box(mons: [huge])]
        var other = mon("p2")
        other.totalForms = 10_000
        s.party.append(PartySlot(id: "p2", mon: other))
        let clean = SaveTransfer.sanitized(s)
        XCTAssertEqual(clean.boxMons[0].totalForms, 12)
        XCTAssertEqual(clean.boxMons[0].usedAtStage, SaveTransfer.maxTokenValue)
        XCTAssertEqual(clean.party[1].mon?.totalForms, 12)
    }
}

/// Load-time hardening of the v2 save (issue #2 review follow-ups).
@MainActor
final class PartyBoxLoadTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() {
        for d in dirs { try? FileManager.default.removeItem(at: d) }
        dirs = []
        super.tearDown()
    }

    private func open(_ json: String, blockBackup: Bool = false) throws -> (store: CompanionStore, file: URL, dir: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("party-load-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        if blockBackup {
            // A dangling symlink: `fileExists` says no, but copying onto it fails.
            try FileManager.default.createSymbolicLink(
                at: dir.appendingPathComponent("companion-state.pre-party-v2.json"),
                withDestinationURL: dir.appendingPathComponent("missing/target"))
        }
        return (try makeStore(file: file), file, dir)
    }

    private func makeStore(file: URL) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "party-load-\(UUID().uuidString)"))
        return CompanionStore(provider: StubProvider(value: EvoLine(
            baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [1: ["en": "P1"]])),
            clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
            rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func monJSON(profile: String?) -> String {
        let p = profile.map { #","profile":\#($0)"# } ?? ""
        return #"{"baseID":4,"pathIDs":[4],"plannedPathIDs":[4],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":1\#(p)}"#
    }

    private let profile = #"{"instanceID":"keep","seed":1,"ivs":{"hp":1,"attack":1,"defense":1,"specialAttack":1,"specialDefense":1,"speed":1},"abilityIsHidden":false,"level":5,"growthTokens":0,"moves":[]}"#

    // MARK: v2 detection

    func testV2FileWithCorruptSaveVersionStillKeepsPartyAndBoxes() throws {
        let json = #"{"saveVersion":"two","party":[{"id":"keep","mon":\#(monJSON(profile: profile))}],"#
            + #""boxes":[{"mons":[\#(monJSON(profile: profile))]}],"representativeID":"keep"}"#
        let s = try open(json).store.state
        XCTAssertEqual(s.party.map(\.id), ["keep"])
        XCTAssertEqual(s.boxMons.count, 1)
    }

    func testV2FileWithoutSaveVersionIsNotTreatedAsLegacyByTheStore() throws {
        let json = #"{"party":[{"id":"egg-x"}],"boxes":[{"mons":[\#(monJSON(profile: profile))]}]}"#
        let f = try open(json)
        XCTAssertEqual(f.store.state.boxMons.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: f.dir.appendingPathComponent("companion-state.pre-party-v2.json").path))
    }

    func testBoxesKeyAloneMakesTheFileV2() throws {
        let json = #"{"boxes":[{"mons":[\#(monJSON(profile: profile))]}]}"#
        let s = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        XCTAssertEqual(s.boxMons.count, 1)
    }

    func testLegacyJSONDetectionOnlyForFilesWithoutPartyOrBoxes() {
        XCTAssertTrue(CompanionState.isLegacyJSON(Data(#"{"dex":[]}"#.utf8)))
        XCTAssertTrue(CompanionState.isLegacyJSON(Data(#"{"saveVersion":1,"dex":[]}"#.utf8)))
        XCTAssertFalse(CompanionState.isLegacyJSON(Data(#"{"saveVersion":"x","party":[]}"#.utf8)))
        XCTAssertFalse(CompanionState.isLegacyJSON(Data(#"{"boxes":[]}"#.utf8)))
        XCTAssertFalse(CompanionState.isLegacyJSON(Data(#"{"saveVersion":2}"#.utf8)))
        XCTAssertFalse(CompanionState.isLegacyJSON(Data("[]".utf8)), "not an object: nothing to convert")
    }

    // MARK: profile-less individuals

    func testBoxedAndNonRepresentativePartyMonsWithoutProfileGetStableInstanceIDs() throws {
        let json = #"{"saveVersion":2,"party":[{"id":"egg-a"},{"id":"p2","mon":\#(monJSON(profile: nil))}],"#
            + #""boxes":[{"mons":[\#(monJSON(profile: nil)),\#(monJSON(profile: nil))]}],"representativeID":"egg-a"}"#
        let first = try open(json)
        let s = first.store.state
        let boxIDs = s.boxMons.compactMap { $0.profile?.instanceID }
        XCTAssertEqual(boxIDs.count, 2)
        XCTAssertEqual(Set(boxIDs).count, 2, "each boxed individual gets its own id")
        XCTAssertEqual(s.party[1].mon?.profile?.instanceID, "p2", "slot id stays in sync with the profile")
        XCTAssertEqual(s.representativeID, "egg-a")

        // Deterministic: the same broken file yields the same ids again.
        let again = try open(json).store.state
        XCTAssertEqual(again.boxMons.compactMap { $0.profile?.instanceID }, boxIDs)
        // And the repaired save persists them.
        XCTAssertEqual(try makeStore(file: first.file).state.boxMons.compactMap { $0.profile?.instanceID }, boxIDs)
    }

    // MARK: backup failure

    func testLegacyFileIsNotOverwrittenWhileTheBackupCannotBeMade() throws {
        let json = #"{"installBaselineSet":true,"dex":[]}"#
        let f = try open(json, blockBackup: true)
        XCTAssertEqual(try Data(contentsOf: f.file), Data(json.utf8), "original kept when the backup failed")
        XCTAssertEqual(f.store.state.saveVersion, 2, "the converted state is still usable in memory")
        f.store.setLanguage(.ja)   // any later save must not overwrite either
        XCTAssertEqual(try Data(contentsOf: f.file), Data(json.utf8))
    }

    func testPendingConversionIsWrittenOnceTheBackupSucceeds() throws {
        let json = #"{"installBaselineSet":true,"dex":[]}"#
        let f = try open(json, blockBackup: true)
        let link = f.dir.appendingPathComponent("companion-state.pre-party-v2.json")
        try FileManager.default.removeItem(at: link)
        f.store.setLanguage(.ja)
        XCTAssertEqual(try Data(contentsOf: link), Data(json.utf8))
        XCTAssertNotEqual(try Data(contentsOf: f.file), Data(json.utf8))
    }
}
