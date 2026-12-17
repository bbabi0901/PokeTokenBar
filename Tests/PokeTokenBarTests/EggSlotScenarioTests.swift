import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #7 (eggs occupy party/box slots, buying adds one, pick the representative).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   PartySlot.egg: EggState?       EggState { usage: Int; tier: Rarity?; pendingHatchID: Int?; prayers: PrayerRecord? }
//                                  an egg slot has mon == nil && egg != nil; an individual has egg == nil
//   Box.eggs: [PartySlot]          eggs stored in the box (Box.mons stays individuals only)
//   Box JSON: {"mons":[MonState..],"eggs":[{"id":..,"egg":{"usage":..,"tier":..,"pendingHatchID":..,"prayers":{"count":..}}}]}
//   CompanionStore.setRepresentative(slotID: String) -> Bool   (party slot ids only; persists on success)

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

private func monJSON(_ id: String, stage: Int = 1, used: Int = 1_200_000) -> String {
    let path = Array([1, 2, 3].prefix(stage + 1))
    return #"{"baseID":1,"pathIDs":\#(path),"plannedPathIDs":[1,2,3],"stageIndex":\#(stage),"usedAtStage":\#(used),"rarity":"common","totalForms":3,"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1200000,"moves":[]}}"#
}
private func monSlot(_ id: String, stage: Int = 1, used: Int = 1_200_000) -> String {
    #"{"id":"\#(id)","mon":\#(monJSON(id, stage: stage, used: used))}"#
}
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
private func v2State(party: [String], boxes: [String] = [box()], rep: String, balance: Int) -> String {
    #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":\#(balance),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"\#(rep)"}"#
}

private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

@MainActor
final class EggSlotScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("egg-slot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeStore(file: URL) throws -> CompanionStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "egg-slot-\(UUID().uuidString)"))
        return CompanionStore(provider: StubProvider(value: bulbLine), clock: { epoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try makeStore(file: file), file)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["test": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    private func boxEggs(_ s: CompanionStore) -> [PartySlot] { s.state.boxes.flatMap(\.eggs) }
    private func boxMons(_ s: CompanionStore) -> [MonState] { s.state.boxes.flatMap(\.mons) }
    private func boxFilled(_ s: CompanionStore) -> Int { boxEggs(s).count + boxMons(s).count }

    // MARK: AC1, AC2

    func test_GivenRepresentativeIvysaurAndBalanceAbovePrice_WhenBuyingCommonEgg_ThenPartyGainsEggAtEndRepresentativeStaysNoReleaseRecordAndBalancePaysPrice() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let f = try open(v2State(party: [monSlot("inst-ivy")], rep: "inst-ivy", balance: price + 123_456))
        let s = f.store
        let dexBefore = s.state.dex.count
        XCTAssertTrue(s.canBuyEgg(nil))
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(s.state.party[0].id, "inst-ivy")
        XCTAssertNotNil(s.state.party[0].mon)
        XCTAssertNil(s.state.party[1].mon)
        XCTAssertNotNil(s.state.party[1].egg)
        XCTAssertEqual(s.state.party[1].egg?.usage, 0)
        XCTAssertEqual(s.state.representativeID, "inst-ivy")
        XCTAssertFalse(s.isEgg)
        XCTAssertEqual(s.state.dex.count, dexBefore)
        XCTAssertTrue(s.state.dex.filter(\.isReleased).isEmpty, "no release record")
        XCTAssertEqual(s.availableTokens, 123_456)
        XCTAssertEqual(boxFilled(s), 0)
    }

    func test_GivenRepresentativeIsAnEggWithProgress_WhenBuyingTheEgg_ThenPartyHasTwoEggsAndFirstStaysRepresentative() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let f = try open(v2State(party: [eggSlot("egg-first", usage: 3_000_000, pending: 25)], rep: "egg-first",
                                 balance: price + 777))
        let s = f.store
        XCTAssertTrue(s.canBuyEgg(nil))
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertEqual(s.state.party[0].id, "egg-first")
        XCTAssertEqual(s.state.representativeID, "egg-first")
        XCTAssertEqual(s.state.party[0].egg?.usage, 3_000_000)
        XCTAssertNil(s.state.party[1].egg?.tier)
        XCTAssertTrue(s.state.dex.filter(\.isReleased).isEmpty)
        XCTAssertEqual(s.availableTokens, 777)
    }

    // MARK: AC3

    func test_GivenFullPartyAndBoxWithRoom_WhenBuyingEgg_ThenPartyStaysSixAndBoxGainsOneEgg() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let party = (0..<6).map { monSlot("p\($0)") }
        let boxed = (0..<3).map { monJSON("b\($0)") }
        let f = try open(v2State(party: party, boxes: [box(mons: boxed)], rep: "p0", balance: price + 5_000))
        let s = f.store
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertTrue(s.state.party.allSatisfy { $0.egg == nil && $0.mon != nil })
        XCTAssertEqual(boxEggs(s).count, 1)
        XCTAssertNotNil(boxEggs(s)[0].egg)
        XCTAssertNil(boxEggs(s)[0].mon)
        XCTAssertEqual(boxMons(s).count, 3)
        XCTAssertEqual(boxFilled(s), 4)
        XCTAssertEqual(s.state.representativeID, "p0")
        XCTAssertEqual(s.availableTokens, 5_000)
    }

    // MARK: AC4 (failure path)

    func test_GivenFullPartyAndFullBox_WhenBuyingEgg_ThenRejectedAndNothingChanges() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let party = (0..<6).map { monSlot("p\($0)") }
        let boxed = (0..<Box.capacity).map { monJSON("b\($0)") }
        let f = try open(v2State(party: party, boxes: [box(mons: boxed)], rep: "p0", balance: price * 3))
        let s = f.store
        XCTAssertFalse(s.canBuyEgg(nil))
        XCTAssertFalse(s.buyEgg(nil))
        XCTAssertEqual(s.state.party.count, 6)
        XCTAssertEqual(boxFilled(s), Box.capacity)
        XCTAssertTrue(boxEggs(s).isEmpty)
        XCTAssertEqual(s.state.boxes.count, 1, "no extra box is created")
        XCTAssertEqual(s.availableTokens, price * 3)
    }

    // MARK: AC5 (failure path)

    func test_GivenBalanceBelowPrice_WhenBuyingEgg_ThenRejectedAndPartyAndBalanceUnchanged() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let f = try open(v2State(party: [monSlot("inst-ivy")], rep: "inst-ivy", balance: price - 1_000_000))
        let s = f.store
        XCTAssertFalse(s.canBuyEgg(nil))
        XCTAssertFalse(s.buyEgg(nil))
        XCTAssertEqual(s.state.party.count, 1)
        XCTAssertNotNil(s.state.party[0].mon)
        XCTAssertEqual(s.state.representativeID, "inst-ivy")
        XCTAssertEqual(boxFilled(s), 0)
        XCTAssertEqual(s.availableTokens, price - 1_000_000)
    }

    // MARK: AC6

    func test_GivenRepresentativeEggWithProgressAndPrayersAndNoGuarantee_WhenBuyingTheEgg_ThenOldEggKeepsItsStateAndNewEggStartsFreshWithNoGuarantee() throws {
        let price = FreshEgg.price(guaranteeing: nil)
        let f = try open(v2State(party: [eggSlot("egg-old", usage: 3_000_000, prayers: 4)], rep: "egg-old",
                                 balance: price))
        let s = f.store
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.state.party.count, 2)
        let old = try XCTUnwrap(s.state.party[0].egg)
        XCTAssertEqual(old.usage, 3_000_000)
        XCTAssertEqual(old.prayers?.count, 4)
        XCTAssertNil(old.tier)
        let new = try XCTUnwrap(s.state.party[1].egg)
        XCTAssertEqual(new.usage, 0)
        XCTAssertEqual(new.prayers?.count ?? 0, 0)
        XCTAssertNil(new.tier)
        XCTAssertEqual(s.state.representativeID, "egg-old")
    }

    // MARK: AC7

    func test_GivenIvysaurRepresentativeAndEgg_WhenEggBecomesRepresentativeAndTokensArrive_ThenOnlyEggProgresses() async throws {
        let f = try open(v2State(party: [monSlot("inst-ivy", used: 1_200_000), eggSlot("egg-a", usage: 500_000)],
                                 rep: "inst-ivy", balance: 0))
        let s = f.store
        XCTAssertTrue(s.setRepresentative(slotID: "egg-a"))
        XCTAssertEqual(s.state.representativeID, "egg-a")
        XCTAssertTrue(s.isEgg)
        push(s, 700_000)
        XCTAssertEqual(s.state.party[1].egg?.usage, 1_200_000)
        XCTAssertEqual(s.state.party[0].mon?.usedAtStage, 1_200_000)
    }

    func test_GivenEggRepresentativeAndIvysaur_WhenIvysaurBecomesRepresentativeAndTokensArrive_ThenOnlyIvysaurProgresses() async throws {
        let f = try open(v2State(party: [monSlot("inst-ivy", used: 1_200_000), eggSlot("egg-a", usage: 500_000)],
                                 rep: "egg-a", balance: 0))
        let s = f.store
        XCTAssertTrue(s.setRepresentative(slotID: "inst-ivy"))
        XCTAssertEqual(s.state.representativeID, "inst-ivy")
        XCTAssertFalse(s.isEgg)
        push(s, 0)   // kicks the evolution line load
        _ = await waitUntil { s.currentLine != nil }
        let before = try XCTUnwrap(s.state.party[0].mon?.profile?.experienceTokens, "the opened save carries experience")
        push(s, 300_000)
        XCTAssertEqual(s.state.party[0].mon?.profile?.experienceTokens, before + 300_000)
        XCTAssertEqual(s.state.party[1].egg?.usage, 500_000, "the egg is not the representative and takes nothing")
    }

    // MARK: AC8

    func test_GivenRepresentativeEggNearThresholdBesideMaxedMon_WhenTokensPushItOver_ThenSecondSlotHatchesIntoRepresentativeAndFirstSlotIsUntouched() async throws {
        let f = try open(v2State(party: [monSlot("inst-max", stage: 2, used: 374_000_000),
                                         eggSlot("egg-b", usage: 0, pending: 1)],
                                 rep: "egg-b", balance: 0))
        let s = f.store
        let threshold = s.eggHatchThreshold
        // set the egg 100k short of the threshold through the public path: tokens arrive
        push(s, threshold - 100_000)
        XCTAssertEqual(s.state.party[1].egg?.usage, threshold - 100_000)
        XCTAssertNil(s.state.party[1].mon, "still an egg below the threshold")
        push(s, threshold + 100_000)   // +200k crosses it
        await s.hatchIfNeeded()
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched)
        XCTAssertEqual(s.state.party.count, 2)
        XCTAssertNil(s.state.party[1].egg)
        XCTAssertEqual(s.state.representativeID, s.state.party[1].id)
        XCTAssertFalse(s.isEgg)
        XCTAssertEqual(s.state.party[1].mon?.baseID, 1)
        XCTAssertEqual(s.state.party[0].id, "inst-max")
        XCTAssertEqual(s.state.party[0].mon?.usedAtStage, 374_000_000)
        XCTAssertEqual(s.state.party[0].mon?.stageIndex, 2)
    }

    // MARK: AC9 (failure path)

    func test_GivenBoxedMonAndUnknownId_WhenSettingRepresentative_ThenRejectedAndRepresentativeUnchanged() throws {
        let f = try open(v2State(party: [monSlot("inst-ivy")], boxes: [box(mons: [monJSON("box-blastoise", stage: 2)])],
                                 rep: "inst-ivy", balance: 0))
        let s = f.store
        XCTAssertFalse(s.setRepresentative(slotID: "box-blastoise"))
        XCTAssertEqual(s.state.representativeID, "inst-ivy")
        XCTAssertFalse(s.setRepresentative(slotID: "no-such-slot"))
        XCTAssertEqual(s.state.representativeID, "inst-ivy")
        XCTAssertEqual(s.currentSpeciesID, 2)
    }

    func test_GivenBoxedEgg_WhenSettingItAsRepresentative_ThenRejectedAndRepresentativeUnchanged() throws {
        let f = try open(v2State(party: [monSlot("inst-ivy")], boxes: [box(eggs: [eggSlot("egg-boxed", usage: 10)])],
                                 rep: "inst-ivy", balance: 0))
        let s = f.store
        XCTAssertFalse(s.setRepresentative(slotID: "egg-boxed"))
        XCTAssertEqual(s.state.representativeID, "inst-ivy")
    }

    // MARK: AC10

    func test_GivenPartyAndBoxEggsWithDistinctStates_WhenSavedAndReopenedFromSamePath_ThenEggsStatesPositionsAndRepresentativeMatch() throws {
        let json = v2State(
            party: [monSlot("inst-ivy"),
                    eggSlot("egg-a", usage: 3_000_000, pending: 25, prayers: 4),
                    eggSlot("egg-b", usage: 0, tier: .rare)],
            boxes: [box(eggs: [eggSlot("egg-c", usage: 700_000, tier: .uncommon, prayers: 1)])],
            rep: "egg-a", balance: 0)
        let f = try open(json)
        push(f.store, 0)   // persists through the normal update path
        let s2 = try makeStore(file: f.file)

        XCTAssertEqual(s2.state.party.map(\.id), ["inst-ivy", "egg-a", "egg-b"])
        XCTAssertEqual(s2.state.representativeID, "egg-a")
        let a = try XCTUnwrap(s2.state.party[1].egg)
        XCTAssertEqual(a.usage, 3_000_000)
        XCTAssertNil(a.tier)
        XCTAssertEqual(a.pendingHatchID, 25)
        XCTAssertEqual(a.prayers?.count, 4)
        let b = try XCTUnwrap(s2.state.party[2].egg)
        XCTAssertEqual(b.usage, 0)
        XCTAssertEqual(b.tier, .rare)
        XCTAssertNil(b.pendingHatchID)
        XCTAssertEqual(b.prayers?.count ?? 0, 0)
        XCTAssertEqual(boxEggs(s2).map(\.id), ["egg-c"])
        let c = try XCTUnwrap(boxEggs(s2).first?.egg)
        XCTAssertEqual(c.usage, 700_000)
        XCTAssertEqual(c.tier, .uncommon)
        XCTAssertEqual(c.prayers?.count, 1)
        XCTAssertNotNil(s2.state.party[0].mon)
    }
}
