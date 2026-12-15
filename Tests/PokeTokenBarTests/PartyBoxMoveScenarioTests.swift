import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #10 (move individuals/eggs between party and box; release them).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   CompanionStore.moveToParty(slotID: String) -> Bool   box slot -> end of party; false if party has 6 or id unknown
//   CompanionStore.moveToBox(slotID: String) -> Bool     non-representative party slot -> first box with room; false otherwise
//   CompanionStore.release(slotID: String) -> Bool       non-representative party slot or any box slot; false for representative/unknown
//   All three persist on success and leave state untouched on failure.

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func evoLine(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let bulbLine = evoLine(1, node(1, [node(2, [node(3)])]))

// MARK: JSON builders

private func monJSON(_ id: String, base: Int, path: [Int], planned: [Int], used: Int, shiny: Bool = false) -> String {
    let stage = path.count - 1
    return #"{"baseID":\#(base),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(stage),"usedAtStage":\#(used),"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(shiny),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":\#(used),"moves":[]}}"#
}
private func slot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }

// Species lines: 1-2 ivysaur, 4-5 charmeleon, 4-5-6 charizard, 7-8-9 blastoise, 19 rattata
private func ivysaur(_ id: String = "ivy") -> String { monJSON(id, base: 1, path: [1, 2], planned: [1, 2, 3], used: 1_200_000) }
private func charmeleon(_ id: String = "chameleon", used: Int = 400_000, shiny: Bool = false) -> String {
    monJSON(id, base: 4, path: [4, 5], planned: [4, 5, 6], used: used, shiny: shiny)
}
private func charizard(_ id: String = "zard") -> String {
    monJSON(id, base: 4, path: [4, 5, 6], planned: [4, 5, 6], used: 375_000_000)
}
private func blastoise(_ id: String = "toise", used: Int = 900_000, shiny: Bool = false) -> String {
    monJSON(id, base: 7, path: [7, 8, 9], planned: [7, 8, 9], used: used, shiny: shiny)
}
private func rattata(_ id: String = "rat") -> String { monJSON(id, base: 19, path: [19], planned: [19, 20], used: 77_000) }

private func eggJSON(usage: Int, tier: Rarity? = nil, pending: Int? = nil, prayers: Int? = nil) -> String {
    var parts = [#""usage":\#(usage)"#]
    if let tier { parts.append(#""tier":"\#(tier.rawValue)""#) }
    if let pending { parts.append(#""pendingHatchID":\#(pending)"#) }
    if let prayers { parts.append(#""prayers":{"count":\#(prayers)}"#) }
    return "{" + parts.joined(separator: ",") + "}"
}
private func eggSlot(_ id: String, usage: Int, tier: Rarity? = nil, pending: Int? = nil, prayers: Int? = nil) -> String {
    #"{"id":"\#(id)","egg":\#(eggJSON(usage: usage, tier: tier, pending: pending, prayers: prayers))}"#
}
private func box(mons: [String] = [], eggs: [String] = []) -> String {
    #"{"mons":[\#(mons.joined(separator: ","))],"eggs":[\#(eggs.joined(separator: ","))]}"#
}
private func v2State(party: [String], boxes: [String] = [box()], rep: String, balance: Int = 0) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":\#(balance),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)","dex":[]}"#
}

private struct Snapshot: Equatable {
    var party: [String]
    var boxMons: [String]
    var boxEggs: [String]
    var rep: String?
    var registered: Set<Int>
    var balance: Int
}

@MainActor
final class PartyBoxMoveScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("party-box-move-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeStore(file: URL) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "party-box-move-\(UUID().uuidString)"))
        return CompanionStore(provider: StubProvider(value: bulbLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try makeStore(file: file), file)
    }

    private func snap(_ s: CompanionStore) -> Snapshot {
        Snapshot(party: s.state.party.map(\.id),
                 boxMons: s.state.boxes.flatMap(\.mons).compactMap { $0.profile?.instanceID },
                 boxEggs: s.state.boxes.flatMap(\.eggs).map(\.id),
                 rep: s.state.representativeID,
                 registered: Set((1...30).filter { s.state.ownsSpecies($0) }),
                 balance: s.availableTokens)
    }

    private func boxedMon(_ s: CompanionStore, _ id: String) -> MonState? {
        s.state.boxes.flatMap(\.mons).first { $0.profile?.instanceID == id }
    }

    // MARK: AC1

    func test_GivenPartyWithRoomAndBoxWithShinyBlastoise_WhenMovingItToParty_ThenItEndsThePartyLeavesTheBoxWithValuesIntactAndRepresentativeStays() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur())],
                                 boxes: [box(mons: [charizard("zard"), blastoise("toise", used: 900_000, shiny: true)])], rep: "ivy"))
        let s = f.store
        XCTAssertTrue(s.moveToParty(slotID: "toise"))
        XCTAssertEqual(s.state.party.map(\.id), ["ivy", "toise"])
        XCTAssertEqual(snap(s).boxMons, ["zard"])
        let moved = try XCTUnwrap(s.state.party[1].mon)
        XCTAssertEqual(moved.profile?.instanceID, "toise")
        XCTAssertEqual(moved.pathIDs, [7, 8, 9])
        XCTAssertEqual(moved.stageIndex, 2)
        XCTAssertEqual(moved.usedAtStage, 900_000)
        XCTAssertTrue(moved.isShiny)
        XCTAssertEqual(s.state.representativeID, "ivy")
    }

    // MARK: AC2

    func test_GivenPartyWithCharmeleonAndEgg_WhenMovingCharmeleonToBox_ThenPartyIsIvysaurAndEggAndBoxHoldsCharmeleonWith400k() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), slot("cm", charmeleon("cm", used: 400_000)),
                                         eggSlot("egg", usage: 700_000, tier: .rare, pending: 25, prayers: 3)], rep: "ivy"))
        let s = f.store
        XCTAssertTrue(s.moveToBox(slotID: "cm"))
        XCTAssertEqual(s.state.party.map(\.id), ["ivy", "egg"])
        XCTAssertEqual(snap(s).boxMons, ["cm"])
        XCTAssertEqual(boxedMon(s, "cm")?.usedAtStage, 400_000)
        XCTAssertEqual(boxedMon(s, "cm")?.pathIDs, [4, 5])
        XCTAssertEqual(s.state.representativeID, "ivy")
    }

    func test_GivenPartyWithCharmeleonAndEgg_WhenMovingEggToBox_ThenPartyIsIvysaurAndCharmeleonAndBoxHoldsEggWithProgressTierAndPrayers() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), slot("cm", charmeleon("cm", used: 400_000)),
                                         eggSlot("egg", usage: 700_000, tier: .rare, pending: 25, prayers: 3)], rep: "ivy"))
        let s = f.store
        XCTAssertTrue(s.moveToBox(slotID: "egg"))
        XCTAssertEqual(s.state.party.map(\.id), ["ivy", "cm"])
        XCTAssertEqual(snap(s).boxEggs, ["egg"])
        let egg = try XCTUnwrap(s.state.boxes.flatMap(\.eggs).first?.egg)
        XCTAssertEqual(egg.usage, 700_000)
        XCTAssertEqual(egg.tier, .rare)
        XCTAssertEqual(egg.pendingHatchID, 25)
        XCTAssertEqual(egg.prayers?.count, 3)
        XCTAssertEqual(s.state.party[1].mon?.usedAtStage, 400_000)
    }

    // MARK: AC3 (failure path)

    func test_GivenRepresentativeIvysaurAndCharmeleonInParty_WhenMovingRepresentativeToBox_ThenRejectedAndNothingChanges() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), slot("cm", charmeleon("cm"))], rep: "ivy"))
        let s = f.store
        let before = snap(s)
        XCTAssertFalse(s.moveToBox(slotID: "ivy"))
        XCTAssertEqual(snap(s), before)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(snap(s).boxMons, [])
        XCTAssertEqual(s.state.representativeID, "ivy")
    }

    // MARK: AC4 (failure path)

    func test_GivenFullPartyAndOneBoxedMon_WhenMovingItToParty_ThenRejectedAndNothingChanges() throws {
        let party = (0..<6).map { slot("p\($0)", monJSON("p\($0)", base: 1, path: [1, 2], planned: [1, 2, 3], used: 1_000 * ($0 + 1))) }
        let f = try open(v2State(party: party, boxes: [box(mons: [blastoise("toise")])], rep: "p0"))
        let s = f.store
        let before = snap(s)
        XCTAssertFalse(s.moveToParty(slotID: "toise"))
        XCTAssertEqual(snap(s), before)
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(snap(s).boxMons, ["toise"])
    }

    func test_GivenPartyWithCharmeleonAndEveryBoxCellFilled_WhenMovingCharmeleonToBox_ThenRejectedAndNothingChanges() throws {
        let boxed = (0..<Box.capacity).map { rattata("b\($0)") }
        let f = try open(v2State(party: [slot("ivy", ivysaur()), slot("cm", charmeleon("cm"))],
                                 boxes: [box(mons: boxed)], rep: "ivy"))
        let s = f.store
        let before = snap(s)
        XCTAssertFalse(s.moveToBox(slotID: "cm"))
        XCTAssertEqual(snap(s), before)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(snap(s).boxMons.count, Box.capacity)
        XCTAssertEqual(s.state.boxes.count, 1)
    }

    // MARK: AC5

    func test_GivenShinyCharmeleonAndBlastoiseInBoxAndBalance300M_WhenReleasingCharmeleon_ThenOnlyBlastoiseRemainsAndCharmeleonLineIsRegisteredShinyWithoutCharizardAndBalanceUnchanged() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur())],
                                 boxes: [box(mons: [charmeleon("cm", used: 400_000, shiny: true), blastoise("toise")])],
                                 rep: "ivy", balance: 300_000_000))
        let s = f.store
        XCTAssertFalse(s.state.ownedMons.isEmpty)
        XCTAssertTrue(s.release(slotID: "cm"))
        XCTAssertEqual(snap(s).boxMons, ["toise"])
        XCTAssertEqual(s.state.party.map(\.id), ["ivy"])
        XCTAssertNil(s.state.ownedMons.first { $0.profile?.instanceID == "cm" })
        XCTAssertTrue(s.state.ownsSpecies(4))
        XCTAssertTrue(s.state.ownsSpecies(5))
        XCTAssertFalse(s.state.ownsSpecies(6))
        XCTAssertTrue(s.state.ownsShinySpecies(5))
        XCTAssertFalse(s.state.ownsShinySpecies(8), "the plain blastoise must not read as shiny")
        XCTAssertEqual(s.availableTokens, 300_000_000)
        XCTAssertEqual(s.state.representativeID, "ivy")
    }

    // MARK: AC6

    func test_GivenPartyWithRepresentativeAndRattata_WhenReleasingRattata_ThenPartyIsRepresentativeOnlyAndRattataStaysRegistered() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), slot("rat", rattata("rat"))], rep: "ivy"))
        let s = f.store
        XCTAssertTrue(s.release(slotID: "rat"))
        XCTAssertEqual(s.state.party.map(\.id), ["ivy"])
        XCTAssertEqual(s.state.representativeID, "ivy")
        XCTAssertNil(s.state.ownedMons.first { $0.profile?.instanceID == "rat" })
        XCTAssertTrue(s.state.ownsSpecies(19))
        XCTAssertFalse(s.state.ownsSpecies(20))
    }

    // MARK: AC7 (failure path)

    func test_GivenPartyWithRepresentativeAndRattata_WhenReleasingTheRepresentative_ThenRejectedAndPartyAndRegistrationUnchanged() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), slot("rat", rattata("rat"))], rep: "ivy"))
        let s = f.store
        let before = snap(s)
        XCTAssertFalse(s.release(slotID: "ivy"))
        XCTAssertEqual(snap(s), before)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(s.state.representativeID, "ivy")
    }

    // MARK: AC8

    func test_GivenEggInPartyAndEggInBoxBesideCharizard_WhenReleasingBothEggs_ThenOnlyTheEggsGoAndRegisteredSpeciesStayTheSame() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), eggSlot("eggA", usage: 300_000, tier: .rare)],
                                 boxes: [box(mons: [charizard("zard")], eggs: [eggSlot("eggB", usage: 900_000, pending: 25, prayers: 2)])],
                                 rep: "ivy", balance: 123_000))
        let s = f.store
        let registeredBefore = snap(s).registered
        XCTAssertEqual(registeredBefore, [1, 2, 4, 5, 6])
        XCTAssertTrue(s.release(slotID: "eggA"))
        XCTAssertTrue(s.release(slotID: "eggB"))
        XCTAssertEqual(s.state.party.map(\.id), ["ivy"])
        XCTAssertEqual(snap(s).boxMons, ["zard"])
        XCTAssertEqual(snap(s).boxEggs, [])
        XCTAssertEqual(snap(s).registered, registeredBefore)
        XCTAssertEqual(s.availableTokens, 123_000)
    }

    // MARK: AC9 (failure path)

    func test_GivenPartyAndBoxWithCharizard_WhenMovingOrReleasingAnUnknownId_ThenAllRejectedAndNothingChanges() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur())], boxes: [box(mons: [charizard("zard")])], rep: "ivy"))
        let s = f.store
        let before = snap(s)
        XCTAssertFalse(s.moveToParty(slotID: "ghost"))
        XCTAssertEqual(snap(s), before)
        XCTAssertFalse(s.moveToBox(slotID: "ghost"))
        XCTAssertEqual(snap(s), before)
        XCTAssertFalse(s.release(slotID: "ghost"))
        XCTAssertEqual(snap(s), before)
    }

    // MARK: AC10

    func test_GivenPartyAndBoxWithDistinctSlots_WhenMovingAndReleasingThenReopeningFromSamePath_ThenOrderCompositionRepresentativeAndRegistrationMatch() throws {
        let f = try open(v2State(party: [slot("ivy", ivysaur()), eggSlot("egg", usage: 700_000, tier: .rare, prayers: 3)],
                                 boxes: [box(mons: [charizard("zard"), blastoise("toise", used: 900_000, shiny: true), rattata("rat")])],
                                 rep: "ivy"))
        let s = f.store
        XCTAssertTrue(s.moveToParty(slotID: "toise"))
        XCTAssertTrue(s.moveToBox(slotID: "egg"))
        XCTAssertTrue(s.release(slotID: "rat"))
        let s2 = try makeStore(file: f.file)
        let expected = snap(s)
        XCTAssertEqual(snap(s2), expected)
        XCTAssertEqual(snap(s2).party, ["ivy", "toise"])
        XCTAssertEqual(snap(s2).boxMons, ["zard"])
        XCTAssertEqual(snap(s2).boxEggs, ["egg"])
        XCTAssertEqual(snap(s2).rep, "ivy")
        XCTAssertTrue(s2.state.ownsSpecies(19))
        XCTAssertEqual(s2.state.boxes.flatMap(\.eggs).first?.egg?.usage, 700_000)
        XCTAssertEqual(s2.state.party[1].mon?.usedAtStage, 900_000)
        XCTAssertTrue(s2.state.party[1].mon?.isShiny ?? false)
    }
}
