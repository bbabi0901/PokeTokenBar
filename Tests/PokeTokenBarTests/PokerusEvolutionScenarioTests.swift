import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 6 (AC7): the Pokérus status survives every way an individual changes form (D58).
// One test per path, each with its own status so a constant cannot pass: use item (4,3), hidden condition (3,2), Exp. Share level
// evolution (2,1), trade evolution on receive (4,2), mega evolution and revert (cured). The level evolution of the representative
// is in PokerusStoreScenarioTests. Real stores on temp saves.

private func pvNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func pvLine(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let pvLines: [Int: EvoLine] = [
    1: pvLine(1, pvNode(1, [pvNode(2, [pvNode(3)])])),
    4: pvLine(4, pvNode(4, [pvNode(5, [pvNode(6)])])),
    63: pvLine(63, pvNode(63, [pvNode(64, [pvNode(65)])])),
    172: pvLine(172, pvNode(172, [pvNode(25, [pvNode(26)])])),
    335: pvLine(335, pvNode(335)),
]
private struct PVProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = pvLines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private func pvMon(_ id: String, path: [Int], planned: [Int], level: Int, friendship: Int = 0, pokerus: String? = nil) -> String {
    let exp = PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: path.last!), difficulty: 1, growthMultiplier: 1)
    let extra = pokerus.map { #","pokerus":\#($0)"# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"hardy","friendship":\#(friendship)\#(extra),"profile":{"instanceID":"\#(id)","seed":4242,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func pvSlot(_ id: String, path: [Int], planned: [Int], level: Int = 10, friendship: Int = 0) -> String {
    #"{"id":"\#(id)","mon":\#(pvMon(id, path: path, planned: planned, level: level, friendship: friendship))}"#
}
private func pvSave(party: [String], rep: String, inventory: String = "{}", expShare: Bool = false) -> String {
    let share = expShare ? #","expShareEnabled":true"# : ""
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"2026-12-01","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[],"inventory":\#(inventory)\#(share),"friendshipDate":"2026-12-01","candyFeatureSeeded":true}"#
}

@MainActor
final class PokerusEvolutionScenarioTests: XCTestCase {
    private let d1 = "2026-12-01"

    private func open(_ json: String) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-evo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "pokerus-evo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(1.0, forKey: "growthDifficulty")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: PVProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }
    private func infect(_ s: CompanionStore, _ id: String, _ status: PokerusStatus) {
        s.mutateState { state in
            guard var mon = state.individual(id: id) else { return XCTFail("no \(id)") }
            mon.pokerus = status
            state.setIndividual(id: id, mon)
            state.pokerusDate = "2026-12-01"   // today is still being accumulated: no day is judged in these tests
        }
        s.save()
    }
    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["t": total], todayDate: d1, monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
    }
    private func waitUntil(_ condition: @MainActor @escaping () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return condition()
    }
    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { s.currentLine != nil }
    }
    private func mon(_ s: CompanionStore, _ id: String) -> MonState? { s.state.individual(id: id) }

    func test_Given_AnInfectedPikachuWithAThunderStone_When_UsingTheStone_Then_ItIsRaichuAndStillInfectedWith4And3() async throws {
        let s = try open(pvSave(party: [pvSlot("bulb", path: [1], planned: [1, 2, 3]), pvSlot("pika", path: [172, 25], planned: [172, 25, 26], level: 8)],
                                rep: "bulb", inventory: #"{"thunder-stone":1}"#))
        infect(s, "pika", inf(4, 3))
        let used = await s.useItem(.thunderStone, on: "pika")
        XCTAssertTrue(used)
        XCTAssertEqual(mon(s, "pika")?.currentID, 26)
        XCTAssertEqual(mon(s, "pika")?.pokerus, inf(4, 3))
    }

    func test_Given_AnInfectedPichuWithFriendship6_When_ItLevelsUpIntoPikachu_Then_ItIsStillInfectedWith3And2() async throws {
        let s = try open(pvSave(party: [pvSlot("r", path: [172], planned: [172, 25, 26], level: 5, friendship: 6)], rep: "r"))
        infect(s, "r", inf(3, 2))
        await settle(s)
        push(s, 400_000_000)
        let evolved = await waitUntil { s.state.party[0].mon?.currentID == 25 }
        XCTAssertTrue(evolved, "the hidden friendship evolution happened")
        XCTAssertEqual(mon(s, "r")?.pokerus, inf(3, 2))
    }

    func test_Given_AnInfectedExpSharePartnerAtLevel15_When_ItsShareTakesItPastLevel16_Then_ItEvolvesInItsSlotAndIsStillInfectedWith2And1() async throws {
        let s = try open(pvSave(party: [pvSlot("rep", path: [335], planned: [335]), pvSlot("b", path: [1], planned: [1, 2, 3], level: 15)],
                                rep: "rep", expShare: true))
        s.mutateState { $0.inventory["expShare"] = 1 }
        infect(s, "b", inf(2, 1))
        await settle(s)
        push(s, 400_000_000)
        let evolved = await waitUntil { s.state.party[1].mon?.currentID == 2 }
        XCTAssertTrue(evolved, "the shared level evolution happened")
        XCTAssertEqual(s.state.party[1].mon?.pokerus, inf(2, 1))
        XCTAssertEqual(s.state.party[1].id, "b")
    }

    func test_Given_AnInfectedKadabraWithStrain4And2DaysLeftArrivingByTrade_When_Placed_Then_ItArrivesAsAlakazamAndStillInfectedWith4And2() async throws {
        let s = try open(pvSave(party: [pvSlot("me", path: [335], planned: [335])], rep: "me"))
        let slot = #"{"id":"kad","mon":\#(pvMon("kad", path: [63, 64], planned: [63, 64, 65], level: 36, pokerus: #"{"infected":{"strainDays":4,"daysLeft":2}}"#))}"#
        guard case .success(let prepared) = await s.prepareReceive(Data(slot.utf8), partnerSpeciesID: nil) else { return XCTFail("rejected") }
        XCTAssertEqual(s.placeReceived(prepared), .received(instanceID: "kad", evolvedTo: 65))
        XCTAssertEqual(mon(s, "kad")?.currentID, 65)
        XCTAssertEqual(mon(s, "kad")?.pokerus, inf(4, 2))
    }

    func test_Given_ACuredCharizardWithAStone_When_ItMegaEvolvesAndReverts_Then_ItIsCuredAtEveryStep() throws {
        let s = try open(pvSave(party: [pvSlot("rep", path: [335], planned: [335]), pvSlot("zard", path: [4, 5, 6], planned: [4, 5, 6], level: 50)],
                                rep: "rep", inventory: #"{"charizardite-x":1}"#))
        infect(s, "zard", .cured)
        let entry = try XCTUnwrap(MegaEvolutions.entry(speciesID: 6, value: "mega-x"))
        XCTAssertTrue(s.giveMegaStone(MegaStone("charizardite-x"), to: "zard"))
        XCTAssertTrue(s.megaEvolve("zard", to: entry))
        XCTAssertEqual(mon(s, "zard")?.mega, "mega-x")
        XCTAssertEqual(mon(s, "zard")?.pokerus, .cured)
        XCTAssertTrue(s.revertMega("zard"))
        XCTAssertNil(mon(s, "zard")?.mega)
        XCTAssertEqual(mon(s, "zard")?.pokerus, .cured)
    }
}
