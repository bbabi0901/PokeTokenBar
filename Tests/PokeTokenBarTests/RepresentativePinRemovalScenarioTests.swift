import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #19 (remove the species-level representative pin).
// Saves are raw JSON literals on purpose: encoding today's CompanionState would let the Given drift
// together with the implementation. The pinned species (25) always differs from the party
// representative's species, and shiny/non-shiny are split, so a wrong source for the value shows.
//
// Interface these tests assume: none new. They read CompanionStore.representativeSubject
// (speciesID/isShiny/form) and call setRepresentative(slotID:) / applySave(...).

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let pinKeys = ["representativeSpeciesID", "representativeForm"]

private let pinLine = EvoLine(baseID: 1,
    tree: EvoNode(speciesID: 1, children: [EvoNode(speciesID: 2, children: [EvoNode(speciesID: 3, children: [])])]),
    rarity: .common, names: [1: ["en": "P1"], 2: ["en": "P2"], 3: ["en": "P3"]])

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int], shiny: Bool = false) -> String {
    let stage = path.count - 1
    return #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(stage),"usedAtStage":1000,"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(shiny),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}
private func ivysaur(_ id: String = "ivy") -> String { monJSON(id, base: 1, path: [1, 2], planned: [1, 2, 3]) }              // species 2, not shiny
private func charmeleon(_ id: String = "meleon") -> String { monJSON(id, base: 4, path: [4, 5], planned: [4, 5, 6], shiny: true) } // species 5, shiny
private func rattata(_ id: String = "rat") -> String { monJSON(id, base: 19, path: [19], planned: [19, 20]) }                   // species 19
private func slot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private let eggSlot = #"{"id":"egg1","egg":{"usage":0}}"#
private let pikachuDex = #"{"id":"grad-pikachu","baseID":25,"finalID":25,"chainOrder":[25],"rarity":"common","isShiny":false,"nature":"hardy","caughtAt":700000000}"#

/// `pin` is a raw JSON fragment such as `"representativeSpeciesID":25`.
private func v2JSON(party: [String], rep: String, pin: String = "", dex: [String] = [], boxMons: [String] = []) -> String {
    let extra = pin.isEmpty ? "" : "," + pin
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[]}],"representativeID":"\#(rep)","dex":[\#(dex.joined(separator: ","))]\#(extra)}"#
}

@MainActor
final class RepresentativePinRemovalScenarioTests: XCTestCase {
    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pin-removal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state.json")
    }

    private func openStore(_ json: String, file: URL? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try file ?? tempFile()
        try Data(json.utf8).write(to: file)
        let suite = "pin-removal-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: StubProvider(value: pinLine), clock: { epoch }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        return (store, file)
    }

    private func savedKeys(_ file: URL) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    }

    private func assertNoPin(_ file: URL, line: UInt = #line) throws {
        let json = try savedKeys(file)
        for key in pinKeys {
            XCTAssertTrue(json[key] == nil || json[key] is NSNull, "\(key) must not be persisted", line: line)
        }
    }

    private func envelope(state: String) throws -> SaveEnvelope {
        try SaveTransfer.decode(Data(#"{"format":"poketokenbar.save","schema":\#(SaveEnvelope.schemaVersion),"appVersion":"1.0","exportedAt":"2023-11-14T22:13:20Z","sourceDevice":"other-mac","state":\#(state)}"#.utf8))
    }

    // MARK: AC1

    func test_GivenPartyWithPlainIvysaurRepresentativeAndShinyCharmeleon_WhenReadingSubjectThenSwitchingRepresentative_ThenSubjectFollowsTheRepresentativeIndividual() throws {
        let (s, _) = try openStore(v2JSON(party: [slot("ivy", ivysaur()), slot("meleon", charmeleon())], rep: "ivy"))
        XCTAssertEqual(s.representativeSubject.speciesID, 2)
        XCTAssertFalse(s.representativeSubject.isShiny)
        XCTAssertTrue(s.setRepresentative(slotID: "meleon"))
        XCTAssertEqual(s.representativeSubject.speciesID, 5)
        XCTAssertTrue(s.representativeSubject.isShiny)
    }

    // MARK: AC2

    func test_GivenPartyWithEggRepresentativeAndCharmeleon_WhenReadingSubject_ThenThereIsNoSpecies() throws {
        let (s, _) = try openStore(v2JSON(party: [eggSlot, slot("meleon", charmeleon())], rep: "egg1"))
        XCTAssertNil(s.representativeSubject.speciesID)
        XCTAssertFalse(s.representativeSubject.isShiny)
    }

    func test_GivenSubjectOfIvysaur_WhenRepresentativeMovesToTheEgg_ThenThereIsNoSpecies() throws {
        let (s, _) = try openStore(v2JSON(party: [slot("ivy", ivysaur()), eggSlot], rep: "ivy"))
        XCTAssertEqual(s.representativeSubject.speciesID, 2)
        XCTAssertTrue(s.setRepresentative(slotID: "egg1"))
        XCTAssertNil(s.representativeSubject.speciesID)
    }

    // MARK: AC3

    func test_GivenSaveWithSpeciesPinOnOwnedPikachu_WhenStoreIsOpenedAndSavedAgain_ThenSubjectIsThePartyRepresentativeAndSavedFileHasNoPin() throws {
        let json = v2JSON(party: [slot("ivy", ivysaur()), slot("rat", rattata())], rep: "ivy",
                          pin: #""representativeSpeciesID":25"#, dex: [pikachuDex])
        let (s, file) = try openStore(json)
        XCTAssertEqual(s.representativeSubject.speciesID, 2, "the pinned species (25) must be ignored")
        // Force a save: move the representative away and back.
        XCTAssertTrue(s.setRepresentative(slotID: "rat"))
        XCTAssertEqual(s.representativeSubject.speciesID, 19)
        XCTAssertTrue(s.setRepresentative(slotID: "ivy"))
        XCTAssertEqual(s.representativeSubject.speciesID, 2)
        try assertNoPin(file)
    }

    func test_GivenSaveWithSpeciesPinAndFormOnShinyRepresentative_WhenStoreIsOpenedAndSavedAgain_ThenSubjectIsShinyIndividualAndNoPinFieldsAreSaved() throws {
        let json = v2JSON(party: [slot("meleon", charmeleon()), slot("rat", rattata())], rep: "meleon",
                          pin: #""representativeSpeciesID":25,"representativeForm":"pikachu-cap""#, dex: [pikachuDex])
        let (s, file) = try openStore(json)
        XCTAssertEqual(s.representativeSubject.speciesID, 5)
        XCTAssertTrue(s.representativeSubject.isShiny)
        XCTAssertTrue(s.setRepresentative(slotID: "rat"))
        XCTAssertTrue(s.setRepresentative(slotID: "meleon"))
        try assertNoPin(file)
    }

    // MARK: AC4 (failure paths)

    func test_GivenSaveWhoseSpeciesPinIsAnUnownedSpecies_WhenStoreIsOpened_ThenItOpensWithUnchangedCollectionAndPartyRepresentativeSubject() throws {
        let json = v2JSON(party: [slot("ivy", ivysaur())], rep: "ivy",
                          pin: #""representativeSpeciesID":150"#, dex: [pikachuDex], boxMons: [rattata("boxed")])
        let (s, _) = try openStore(json)
        XCTAssertEqual(s.state.party.map(\.id), ["ivy"])
        XCTAssertEqual(s.state.boxes.flatMap(\.mons).compactMap { $0.profile?.instanceID }, ["boxed"])
        XCTAssertEqual(s.state.dex.count, 1)
        XCTAssertEqual(s.representativeSubject.speciesID, 2)
        XCTAssertFalse(s.representativeSubject.isShiny)
    }

    func test_GivenSaveWhoseSpeciesPinIsTheString_abc_WhenStoreIsOpened_ThenItOpensWithUnchangedCollectionAndPartyRepresentativeSubject() throws {
        let json = v2JSON(party: [slot("meleon", charmeleon())], rep: "meleon",
                          pin: #""representativeSpeciesID":"abc","representativeForm":42"#, dex: [pikachuDex], boxMons: [rattata("boxed")])
        let (s, _) = try openStore(json)
        XCTAssertEqual(s.state.party.map(\.id), ["meleon"])
        XCTAssertEqual(s.state.boxes.flatMap(\.mons).compactMap { $0.profile?.instanceID }, ["boxed"])
        XCTAssertEqual(s.state.dex.count, 1)
        XCTAssertEqual(s.representativeSubject.speciesID, 5)
        XCTAssertTrue(s.representativeSubject.isShiny)
    }

    func test_GivenHealthyStore_WhenImportingASaveWithSpeciesPinOnPikachu_ThenImportSucceedsAndSubjectIsTheImportedPartyRepresentative() throws {
        let (s, file) = try openStore(v2JSON(party: [slot("rat", rattata())], rep: "rat"))
        XCTAssertEqual(s.representativeSubject.speciesID, 19)
        let imported = v2JSON(party: [slot("meleon", charmeleon()), slot("ivy", ivysaur())], rep: "meleon",
                              pin: #""representativeSpeciesID":25"#, dex: [pikachuDex])
        try s.applySave(try envelope(state: imported), todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertEqual(s.state.party.map(\.id), ["meleon", "ivy"])
        XCTAssertEqual(s.representativeSubject.speciesID, 5)
        XCTAssertTrue(s.representativeSubject.isShiny)
        try assertNoPin(file)
    }

    func test_GivenHealthyStore_WhenImportingASaveWhoseSpeciesPinIsNotANumber_ThenImportSucceedsAndSubjectIsTheImportedPartyRepresentative() throws {
        let (s, _) = try openStore(v2JSON(party: [slot("rat", rattata())], rep: "rat"))
        let imported = v2JSON(party: [slot("ivy", ivysaur())], rep: "ivy", pin: #""representativeSpeciesID":"abc""#)
        try s.applySave(try envelope(state: imported), todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertEqual(s.state.party.map(\.id), ["ivy"])
        XCTAssertEqual(s.representativeSubject.speciesID, 2)
        XCTAssertFalse(s.representativeSubject.isShiny)
    }

    func test_GivenHealthyStoreWithRattataRepresentative_WhenImportingAnAlreadyNormalizedSaveExportedByAnotherStoreWithCharmeleonRepresentative_ThenImportSucceedsAndSubjectIsCharmeleon() throws {
        // Exporter: open the raw save twice so the file on disk is fully normalized (no load-time save left to do).
        let (first, exportFile) = try openStore(v2JSON(party: [slot("meleon", charmeleon()), slot("ivy", ivysaur())], rep: "meleon"))
        XCTAssertTrue(first.setRepresentative(slotID: "ivy"))
        XCTAssertTrue(first.setRepresentative(slotID: "meleon"))
        let (second, _) = try openStore(try String(contentsOf: exportFile, encoding: .utf8))
        XCTAssertTrue(second.setRepresentative(slotID: "ivy"))
        XCTAssertTrue(second.setRepresentative(slotID: "meleon"))
        let normalized = try String(contentsOf: exportFile, encoding: .utf8)

        let (s, _) = try openStore(v2JSON(party: [slot("rat", rattata())], rep: "rat"))
        XCTAssertEqual(s.representativeSubject.speciesID, 19)
        try s.applySave(try envelope(state: normalized), todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertEqual(s.state.party.map(\.id), ["meleon", "ivy"])
        XCTAssertEqual(s.representativeSubject.speciesID, 5)
        XCTAssertTrue(s.representativeSubject.isShiny)
    }

    // MARK: AC5

    func test_GivenUISources_WhenSearchingForSpeciesPinAPIAndItsDedicatedStrings_ThenNoneAreFound() throws {
        let ui = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()    // PokeTokenBarTests
            .deletingLastPathComponent()    // Tests
            .deletingLastPathComponent()    // repo root
            .appendingPathComponent("Sources/PokeTokenBar/UI")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: ui, includingPropertiesForKeys: nil))
        let banned = try NSRegularExpression(pattern:
            #"\b(setRepresentativeSpeciesID|representativeChooseFromDex|representativeFollowCurrent|representativeSet|representativePokemonLabel)\b"#)
        var scanned = 0
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let l = String(line)
                if banned.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)) != nil {
                    offenders.append("\(url.lastPathComponent):\(i + 1): \(l.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 0, "the UI sources must be found")
        XCTAssertEqual(offenders, [])
    }
}
