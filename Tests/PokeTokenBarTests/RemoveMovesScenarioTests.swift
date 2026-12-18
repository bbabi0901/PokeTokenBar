import XCTest
@testable import PokeTokenBar

// Scenario tests for #71 (remove moves data). D16/D25.
//
// Interface assumed: none new. Everything compiles against the current code; the tests fail only because the
// re-saved file / re-exported envelope still carries a "moves" key (and, for AC2, because `PokemonDetails` and
// `PokemonDTO` still require `moves`).
// AC3 (no move-only types left in the source) is a review check and has no test.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let line = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [1: ["en": "P1"]])

private let ivsA = #"{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6}"#
private let ivsB = #"{"hp":31,"attack":0,"defense":17,"specialAttack":9,"specialDefense":22,"speed":13}"#
private let ivsC = #"{"hp":7,"attack":8,"defense":9,"specialAttack":10,"specialDefense":11,"speed":12}"#

/// A populated save (an old one: each profile still carries `"moves":[]`) with distinct values on every individual, so a field copied from the wrong place shows up.
private let baselineJSON = #"""
{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","usedSinceInstall":5000,"spentTokens":1000,"refundedTokens":300,
 "party":[{"id":"p0","mon":{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2,3],"stageIndex":1,"usedAtStage":1200000,"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","friendship":4,"heldItem":"everstone",
   "profile":{"instanceID":"p0","seed":42,"gender":"male","ivs":\#(ivsA),"abilitySlot":1,"abilityName":"overgrow","abilityIsHidden":false,"level":20,"experienceTokens":1200000,"evolutionCheckedLevel":20,"moves":[]}}}],
 "boxes":[{"mons":[{"baseID":4,"pathIDs":[4,5],"plannedPathIDs":[4,5,6],"stageIndex":0,"usedAtStage":10,"rarity":"common","totalForms":3,"isShiny":true,"nature":"adamant","friendship":9,"heldItem":"fire-stone",
   "profile":{"instanceID":"b0","seed":7,"gender":"female","ivs":\#(ivsB),"abilitySlot":2,"abilityName":"blaze","abilityIsHidden":true,"level":55,"experienceTokens":9000000,"evolutionCheckedLevel":50,"moves":[]}}],"eggs":[]}],
 "representativeID":"p0",
 "dex":[{"id":"d0","baseID":7,"finalID":9,"chainOrder":[7,8,9],"rarity":"common","caughtAt":0,"isShiny":false,"nature":"bold",
   "profile":{"instanceID":"d0","seed":99,"gender":"female","ivs":\#(ivsC),"abilitySlot":3,"abilityName":"rain-dish","abilityIsHidden":false,"level":77,"experienceTokens":31000000,"evolutionCheckedLevel":77,"moves":[]},
   "names":{"7":{"en":"A"}},"namesVersion":1,"releasedAt":0}],
 "collectedFinals":["7-9"],"inventory":{},"candyFeatureSeeded":true}
"""#

nonisolated(unsafe) private let knownMoves: [[String: Any]] = [
    ["name": "tackle", "learnedAtLevel": 1], ["name": "growl", "learnedAtLevel": 3],
    ["name": "vine-whip", "learnedAtLevel": 7], ["name": "razor-leaf", "learnedAtLevel": 20],
]

/// What the user must not lose when `moves` leaves the save.
private struct Facts: Equatable {
    var instanceID: String, seed: UInt64, gender: PokemonGender?, ivs: PokemonIVs
    var abilitySlot: Int?, abilityName: String?, abilityIsHidden: Bool
    var level: Int, experienceTokens: Int?, evolutionCheckedLevel: Int?
    var species: Int?, nature: PokemonNature?, friendship: Int?, heldItem: EvolutionItem?
}

private func facts(_ state: CompanionState) -> [Facts] {
    func f(_ p: PokemonProfile, _ species: Int?, _ nature: PokemonNature?, _ friendship: Int?, _ held: EvolutionItem?) -> Facts {
        Facts(instanceID: p.instanceID, seed: p.seed, gender: p.gender, ivs: p.ivs, abilitySlot: p.abilitySlot,
              abilityName: p.abilityName, abilityIsHidden: p.abilityIsHidden, level: p.level,
              experienceTokens: p.experienceTokens, evolutionCheckedLevel: p.evolutionCheckedLevel,
              species: species, nature: nature, friendship: friendship, heldItem: held)
    }
    var out: [Facts] = []
    let mons = state.party.compactMap(\.mon) + state.boxes.flatMap(\.mons)
    for m in mons { if let p = m.profile { out.append(f(p, m.baseID, m.nature, m.friendship, m.heldItem)) } }
    for e in state.dex { if let p = e.profile { out.append(f(p, e.baseID, e.nature, nil, nil)) } }
    return out
}

/// Set `moves` on every profile object (recognized by `instanceID` + `ivs`), the first one getting `first`.
private func inject(_ node: Any, first: Any, rest: Any, used: inout Bool) -> Any {
    if var dict = node as? [String: Any] {
        if dict["instanceID"] != nil, dict["ivs"] != nil {
            dict["moves"] = used ? rest : first
            used = true
            return dict
        }
        for (k, v) in dict { dict[k] = inject(v, first: first, rest: rest, used: &used) }
        return dict
    }
    if let arr = node as? [Any] { return arr.map { inject($0, first: first, rest: rest, used: &used) } }
    return node
}

private func containsKey(_ key: String, in node: Any) -> Bool {
    if let d = node as? [String: Any] { return d[key] != nil || d.values.contains { containsKey(key, in: $0) } }
    if let a = node as? [Any] { return a.contains { containsKey(key, in: $0) } }
    return false
}

private func assertNoMoves(_ data: Data, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let obj = try JSONSerialization.jsonObject(with: data)
    XCTAssertFalse(containsKey("moves", in: obj), "\(label): a \"moves\" key is still written", file: file, line: line)
    XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("\"moves\""), label, file: file, line: line)
}

private struct Variant { let name: String; let first: Any; let rest: Any }
nonisolated(unsafe) private let hugeArray: [[String: Any]] = Array(repeating: ["name": "m", "learnedAtLevel": 1], count: 100_000)
nonisolated(unsafe) private let variants: [Variant] = [
    Variant(name: "four known moves", first: knownMoves, rest: knownMoves),
    Variant(name: "number 42", first: 42, rest: 42),
    Variant(name: "object", first: ["a": 1], rest: ["a": 1]),
    // Only one profile carries 100k entries: the whole file must stay under SaveTransfer.maxFileBytes.
    Variant(name: "100000 entries", first: hugeArray, rest: knownMoves),
]

@MainActor
final class RemoveMovesScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("remove-moves-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeStore(file: URL) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "remove-moves-\(UUID().uuidString)"))
        return CompanionStore(provider: StubProvider(value: line), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func baselineState() throws -> CompanionState {
        try JSONDecoder().decode(CompanionState.self, from: Data(baselineJSON.utf8))
    }

    /// The populated state encoded by the app, with `moves` injected into each profile.
    private func stateJSON(_ v: Variant) throws -> Data {
        let encoded = try JSONEncoder().encode(try baselineState())
        var used = false
        let injected = inject(try JSONSerialization.jsonObject(with: encoded), first: v.first, rest: v.rest, used: &used)
        XCTAssertTrue(used, "fixture must reach a profile")
        return try JSONSerialization.data(withJSONObject: injected)
    }

    private func envelopeJSON(_ v: Variant) throws -> Data {
        let data = try SaveTransfer.encode(state: try baselineState(), appVersion: "t", deviceName: "t", now: epoch)
        var used = false
        let injected = inject(try JSONSerialization.jsonObject(with: data), first: v.first, rest: v.rest, used: &used)
        XCTAssertTrue(used)
        return try JSONSerialization.data(withJSONObject: injected)
    }

    private func baselineFacts() throws -> [Facts] {
        let store = try makeStore(file: try tempDir().appendingPathComponent("companion-state.json"))
        try store.applySave(try SaveTransfer.decode(try SaveTransfer.encode(state: try baselineState(), appVersion: "t", deviceName: "t", now: epoch)),
                            todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        return facts(store.state)
    }

    // MARK: AC1 - an existing save that carries moves

    func test_Given_SaveWithFourMovesHeldItemAndFriendship_When_Opened_ThenEveryOtherValueIsTheSameAndTheNextSaveHasNoMoves() throws {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try stateJSON(variants[0]).write(to: file)
        let store = try makeStore(file: file)

        let opened = facts(store.state)
        XCTAssertEqual(opened.count, 3, "party, box and dex individuals all open")
        let p0 = try XCTUnwrap(store.state.party.first?.mon)
        XCTAssertEqual(p0.profile?.level, 20)
        XCTAssertEqual(p0.profile?.experienceTokens, 1_200_000)
        XCTAssertEqual(p0.profile?.ivs, try JSONDecoder().decode(PokemonIVs.self, from: Data(ivsA.utf8)))
        XCTAssertEqual(p0.profile?.abilityName, "overgrow")
        XCTAssertEqual(p0.profile?.gender, .male)
        XCTAssertEqual(p0.nature, .modest)
        XCTAssertEqual(p0.friendship, 4)
        XCTAssertEqual(p0.heldItem, .everstone)
        let b0 = try XCTUnwrap(store.state.boxes.first?.mons.first)
        XCTAssertEqual(b0.profile?.level, 55)
        XCTAssertEqual(b0.friendship, 9)
        XCTAssertEqual(b0.heldItem, .fireStone)

        store.save()
        try assertNoMoves(try Data(contentsOf: file), "re-saved companion-state.json")
        XCTAssertEqual(facts(try makeStore(file: file).state), opened, "reopening the re-saved file changes nothing")
    }

    func test_Given_SaveWithMoves_When_OpenedAndSaved_ThenTheValuesEqualTheSameSaveWrittenWithoutMoves() throws {
        let expected = try baselineFacts()
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try stateJSON(variants[0]).write(to: file)
        let store = try makeStore(file: file)
        store.save()
        XCTAssertEqual(facts(try makeStore(file: file).state), expected)
    }

    // MARK: AC4 - broken moves values on disk (failure path)

    func test_Given_SaveOnDiskWithBrokenOrHugeMoves_When_Opened_ThenItOpensWithEveryOtherValueIntactAndNoMovesAreSaved() throws {
        let expected = try baselineFacts()
        for v in variants {
            let file = try tempDir().appendingPathComponent("companion-state.json")
            try stateJSON(v).write(to: file)
            let store = try makeStore(file: file)
            XCTAssertEqual(facts(store.state), expected, v.name)
            store.save()
            try assertNoMoves(try Data(contentsOf: file), v.name)
        }
    }

    // MARK: AC4 - the same through SaveTransfer (import)

    func test_Given_ImportedSaveWithMovesOfEveryKind_When_DecodedAndApplied_ThenItOpensWithEveryOtherValueIntactAndTheSavedFilesHaveNoMoves() throws {
        let expected = try baselineFacts()
        for v in variants {
            let envelope = try SaveTransfer.decode(try envelopeJSON(v))
            XCTAssertEqual(facts(envelope.state), expected, "decode: \(v.name)")

            let reExport = try SaveTransfer.encode(state: envelope.state, appVersion: "t", deviceName: "t", now: epoch)
            try assertNoMoves(reExport, "re-exported envelope: \(v.name)")

            let file = try tempDir().appendingPathComponent("companion-state.json")
            let store = try makeStore(file: file)
            try store.applySave(envelope, todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
            XCTAssertEqual(facts(store.state), expected, "applied: \(v.name)")
            store.save()
            try assertNoMoves(try Data(contentsOf: file), "applied save file: \(v.name)")
        }
    }

    // MARK: AC2 - detail request and cache

    private let detailJSON = #"""
    {"speciesID":25,"name":"pikachu","height":4,"weight":60,"baseExperience":112,"genderRate":4,"types":["electric"],
     "baseStats":{"hp":35,"attack":55,"defense":40,"special-attack":50,"special-defense":50,"speed":90},
     "abilities":[{"name":"static","slot":1,"isHidden":false},{"name":"lightning-rod","slot":3,"isHidden":true}],
     "moves":MOVES}
    """#

    func test_Given_OldDetailCacheJSONWithMoves_When_Read_ThenStatsAndAbilitiesAreReadWithoutCrash() throws {
        let knownMovesJSON = #"[{"name":"thunder-shock","learnMethods":[{"method":"level-up","level":1}]}]"#
        for moves in [knownMovesJSON, "42", #"{"a":1}"#, "[]"] {
            let data = Data(detailJSON.replacingOccurrences(of: "MOVES", with: moves).utf8)
            let details = try JSONDecoder().decode(PokemonDetails.self, from: data)
            XCTAssertEqual(details.baseStats["speed"], 90, moves)
            XCTAssertEqual(details.baseStats["hp"], 35, moves)
            XCTAssertEqual(details.abilities.map(\.name), ["static", "lightning-rod"], moves)
            XCTAssertEqual(details.genderRate, 4, moves)
        }
    }

    func test_Given_DetailCacheWrittenByTheNewBuild_When_Encoded_ThenItHasNoMovesKey() throws {
        let data = Data(detailJSON.replacingOccurrences(of: "MOVES", with: "[]").utf8)
        let details = try JSONDecoder().decode(PokemonDetails.self, from: data)
        try assertNoMoves(try JSONEncoder().encode(details), "details cache")
    }

    func test_Given_PokeAPIPokemonResponseFixture_When_Decoded_ThenItSucceedsWithStatsAndAbilitiesWhetherOrNotMovesArePresent() throws {
        let base = #"""
        {"name":"pikachu","height":4,"weight":60,"base_experience":112,
         "types":[{"slot":1,"type":{"name":"electric","url":"u"}}],
         "abilities":[{"is_hidden":false,"slot":1,"ability":{"name":"static","url":"u"}}],
         "stats":[{"base_stat":90,"stat":{"name":"speed","url":"u"}},{"base_stat":35,"stat":{"name":"hp","url":"u"}}]MOVES}
        """#
        let withMoves = #","moves":[{"move":{"name":"thunder-shock","url":"u"},"version_group_details":[{"level_learned_at":1,"move_learn_method":{"name":"level-up","url":"u"},"version_group":{"name":"black-2-white-2","url":"u"}}]}]"#
        for (label, extra) in [("with moves", withMoves), ("without moves", "")] {
            let dto = try JSONDecoder().decode(PokemonDTO.self, from: Data(base.replacingOccurrences(of: "MOVES", with: extra).utf8))
            XCTAssertEqual(dto.name, "pikachu", label)
            XCTAssertEqual(dto.stats.first { $0.stat.name == "speed" }?.base_stat, 90, label)
            XCTAssertEqual(dto.abilities.first?.ability.name, "static", label)
        }
    }
}
