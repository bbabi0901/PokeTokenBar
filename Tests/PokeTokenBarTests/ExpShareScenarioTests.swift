import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #63 (Exp. Share: party members share experience, non-representative eggs hatch; D40).
// Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not drift with the implementation.
//
// Interface these tests assume (see report):
//   Core/CompanionModel.swift
//     ItemKind.expShare                        // rawValue "expShare", stored in `state.inventory["expShare"]`; ItemKind.allCases == [shinyCharm, expShare]
//     enum ExpShare { static let price = 1_500_000_000 }   // difficulty 1.0; `price(of: .expShare)` = price x shop difficulty
//     CompanionState.expShareEnabled: Bool     // save key "expShareEnabled", the on/off toggle (absent -> false)
//   Core/CompanionStore.swift
//     var ownsExpShare: Bool                   // itemCount(.expShare) > 0
//     var isExpShareEnabled: Bool              // ownsExpShare && state.expShareEnabled (the effective switch)
//     func setExpShareEnabled(_ on: Bool)      // persists; has no effect while the item is not owned
//     buy(.expShare)                           // existing buy(_:): 1 purchase only, sets state.expShareEnabled = true
//     shopEntries                              // contains .item(.expShare) while not owned
//     update(...) usage delta D                // representative D; every other PARTY individual floor(D/2) experience
//                                              // (profile.experienceTokens, raw); every other PARTY egg floor(D/2) usage;
//                                              // boxes and Lv.100 individuals get nothing; only while isExpShareEnabled.
//                                              // A non-representative individual evolves in its own slot (planned path, same
//                                              // rule as the representative); the line may load later (evolution deferred
//                                              // until a later update tick). A non-representative egg that reaches the
//                                              // hatch threshold hatches in its own slot (index kept), and the usage past the
//                                              // threshold becomes the hatchling's experience (as for the representative).
//                                              // Shared hatch / evolution events do NOT touch `latestEvent` (the floating pet's
//                                              // bubble feed: notifyCompanionEvent(..., showsOnPet: false)); the representative's do.

private let esEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let esM = 1_000_000
private let billion = 1_000_000_000

// MARK: Fixtures

private func esNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func esLine(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let esLines: [Int: EvoLine] = [
    1: esLine(1, esNode(1, [esNode(2, [esNode(3)])])),
    4: esLine(4, esNode(4, [esNode(5, [esNode(6)])])),
    7: esLine(7, esNode(7, [esNode(8, [esNode(9)])])),
    129: esLine(129, esNode(129, [esNode(130)])),
]

/// Lets a test hold a line back (the offline / not-yet-loaded case) and release it later.
private final class LineGate: @unchecked Sendable {
    private let lock = NSLock()
    private var blocked: Set<Int> = []
    func block(_ id: Int) { lock.lock(); blocked.insert(id); lock.unlock() }
    func release(_ id: Int) { lock.lock(); blocked.remove(id); lock.unlock() }
    func isBlocked(_ id: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return blocked.contains(id) }
}

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown or blocked ids throw.
private struct ESProvider: PokeProviding {
    let gate: LineGate
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard !gate.isBlocked(baseSpeciesID), let line = esLines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private func start(_ level: Int, _ group: ExperienceGroup = .mediumSlow) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: group, difficulty: 1, growthMultiplier: 1)
}
private func levelOf(_ exp: Int, _ group: ExperienceGroup = .mediumSlow) -> Int {
    PokemonBalance.level(cumulative: exp, group: group, difficulty: 1, growthMultiplier: 1)
}

/// A party/box individual that already carries its experience (a save written after #59). Level derives from `exp`.
private func esMonBody(_ id: String, path: [Int], planned: [Int], exp: Int, group: ExperienceGroup = .mediumSlow) -> String {
    let level = levelOf(exp, group)
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func esMon(_ id: String, path: [Int], planned: [Int], exp: Int, group: ExperienceGroup = .mediumSlow) -> String {
    #"{"id":"\#(id)","mon":\#(esMonBody(id, path: path, planned: planned, exp: exp, group: group))}"#
}
private func esEgg(_ id: String, usage: Int, pending: Int? = nil) -> String {
    let pend = pending.map { #","pendingHatchID":\#($0)"# } ?? ""
    return #"{"id":"\#(id)","egg":{"usage":\#(usage)\#(pend)}}"#
}

/// `owned`: expShare count in the inventory (nil = no inventory key at all, as an older save). `enabled`: the toggle key (nil = absent).
private func esSave(party: [String], rep: String, boxMons: [String] = [], boxEggs: [String] = [],
                    owned: Int? = 1, enabled: Bool? = true, used: Int = 0) -> String {
    let inv = owned.map { #","inventory":{"expShare":\#($0)}"# } ?? ""
    let flag = enabled.map { #","expShareEnabled":\#($0)"# } ?? ""
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[\#(boxEggs.joined(separator: ","))]}],"representativeID":"\#(rep)","dex":[]\#(inv)\#(flag)}"#
}

/// Two different species trees for the Ivysaur/Venusaur path and so on.
private let bulbPath = [1], bulbPlan = [1, 2, 3]
private let charPath = [4], charPlan = [4, 5, 6]
private let squirtPath = [7], squirtPlan = [7, 8, 9]
private let magiPath = [129], magiPlan = [129, 130]

/// The same individual as `esMon`, with the `evolutionCheckedLevel` key absent (a fresh hatchling or an older save).
private func esMonNoChecked(_ id: String, path: [Int], planned: [Int], exp: Int, group: ExperienceGroup = .mediumSlow) -> String {
    let json = esMon(id, path: path, planned: planned, exp: exp, group: group)
    let stripped = json.replacingOccurrences(of: #""evolutionCheckedLevel":\d+,"#, with: "", options: .regularExpression)
    precondition(stripped != json, "fixture must drop the key")
    return stripped
}

private final class ClockBox: @unchecked Sendable {
    var date = esEpoch
}

/// Records every `line` request (per base id) and fails the ones the gate blocks.
private final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [Int] = []
    func record(_ id: Int) { lock.lock(); lines.append(id); lock.unlock() }
    func count(_ id: Int) -> Int { lock.lock(); defer { lock.unlock() }; return lines.filter { $0 == id }.count }
}

private struct SpyProvider: PokeProviding {
    let gate: LineGate
    let log: CallLog
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        log.record(baseSpeciesID)
        guard !gate.isBlocked(baseSpeciesID), let line = esLines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return line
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

@MainActor
final class ExpShareScenarioTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exp-share-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func launch(file: URL, gate: LineGate = LineGate(), shopDifficulty: Double? = nil) throws -> CompanionStore {
        let suite = "exp-share-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let shopDifficulty { defaults.set(shopDifficulty, forKey: "shopDifficulty") }
        return CompanionStore(provider: ESProvider(gate: gate), clock: { esEpoch }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, gate: LineGate = LineGate(), shopDifficulty: Double? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try launch(file: file, gate: gate, shopDifficulty: shopDifficulty), file)
    }

    private func push(_ s: CompanionStore, _ total: Int) {
        s.update(todayTokensByProvider: ["t": total], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    /// One zero-token tick so the representative's line loads, then waits for it.
    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
    }

    private func exp(_ s: CompanionStore, _ slot: Int) -> Int? { s.state.party[slot].mon?.profile?.experienceTokens }
    private func boxExp(_ s: CompanionStore, _ index: Int) -> Int? { s.state.boxes[0].mons[index].profile?.experienceTokens }
    private func level(_ s: CompanionStore, _ slot: Int) -> Int? { s.state.party[slot].mon?.profile?.level }

    // MARK: AC1 — buying

    func test_Given_35BTokens_When_BuyingExpShare_Then2BLeftOffTheShopAndInTheBagEnabled() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: nil, enabled: nil, used: 3_500 * esM))
        let s = f.store
        XCTAssertEqual(ExpShare.price, 1_500 * esM)
        XCTAssertEqual(s.price(of: ItemKind.expShare), 1_500 * esM)
        XCTAssertTrue(s.shopEntries.contains(.item(.expShare)))
        XCTAssertTrue(s.canBuy(.expShare))
        XCTAssertTrue(s.buy(.expShare))
        XCTAssertEqual(s.availableTokens, 2_000 * esM)
        XCTAssertFalse(s.shopEntries.contains(.item(.expShare)), "gone from the shop")
        XCTAssertEqual(s.itemCount(.expShare), 1)
        XCTAssertTrue(s.ownedItems.contains { $0.kind == .expShare && $0.count == 1 })
        XCTAssertTrue(s.ownsExpShare)
        XCTAssertTrue(s.isExpShareEnabled, "a fresh purchase is on")
        // the purchase is saved
        let reopened = try launch(file: f.file)
        XCTAssertTrue(reopened.ownsExpShare)
        XCTAssertTrue(reopened.isExpShareEnabled)
        XCTAssertEqual(reopened.availableTokens, 2_000 * esM)
    }

    func test_Given_ShopDifficultyHalf_When_ReadingAndBuying_Then750MAndA2BWalletLeaves1250M() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: nil, enabled: nil, used: 2 * billion), shopDifficulty: 0.5)
        XCTAssertEqual(f.store.price(of: ItemKind.expShare), 750 * esM)
        XCTAssertTrue(f.store.buy(.expShare))
        XCTAssertEqual(f.store.availableTokens, 1_250 * esM)
    }

    func test_Given_Exactly1_5B_When_BuyingExpShare_ThenItSucceedsAndTheWalletIsEmpty() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: nil, enabled: nil, used: 1_500 * esM))
        XCTAssertTrue(f.store.buy(.expShare))
        XCTAssertEqual(f.store.availableTokens, 0)
    }

    func test_Given_14B_When_BuyingExpShare_ThenItFailsAndTheTokensStay() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: nil, enabled: nil, used: 1_400 * esM))
        let s = f.store
        XCTAssertFalse(s.canBuy(.expShare))
        XCTAssertFalse(s.buy(.expShare))
        XCTAssertEqual(s.availableTokens, 1_400 * esM)
        XCTAssertEqual(s.itemCount(.expShare), 0)
        XCTAssertFalse(s.ownsExpShare)
        XCTAssertFalse(s.isExpShareEnabled)
        XCTAssertTrue(s.shopEntries.contains(.item(.expShare)), "still for sale")
    }

    // MARK: AC2 — sharing

    func test_Given_OnWithBulbasaurCharmanderMagikarpAndBoxedSquirtle_When_100MArrives_ThenRepGets100MPartyGets50MBoxGetsNothingAndWalletRisesBy100M() async throws {
        let bulb = start(8) + 5 * esM, char = start(9) + 7 * esM, magi = start(12, .slow) + 3 * esM, squirt = start(10) + 11 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esMon("char", path: charPath, planned: charPlan, exp: char),
                    esMon("magi", path: magiPath, planned: magiPlan, exp: magi, group: .slow)],
            rep: "bulb", boxMons: [esMonBody("squirt", path: squirtPath, planned: squirtPlan, exp: squirt)],
            used: 250 * esM))
        let s = f.store
        await settle(s)
        push(s, 100 * esM)
        XCTAssertEqual(exp(s, 0), bulb + 100 * esM)
        XCTAssertEqual(exp(s, 1), char + 50 * esM)
        XCTAssertEqual(exp(s, 2), magi + 50 * esM)
        XCTAssertEqual(boxExp(s, 0), squirt, "the box gets nothing")
        XCTAssertEqual(s.availableTokens, 350 * esM, "the wallet rises by the delta only")
        // each individual levels by its own experience group (slow Magikarp 46M/level, medium slow 39M/level)
        XCTAssertEqual(level(s, 1), levelOf(char + 50 * esM))
        XCTAssertEqual(level(s, 2), levelOf(magi + 50 * esM, .slow))
        XCTAssertEqual(s.state.boxes[0].mons[0].profile?.level, levelOf(squirt))
    }

    func test_Given_On_When_ADeltaOf3Arrives_ThenEachOtherPartyMemberGets1() async throws {
        let bulb = start(8), char = start(9) + 4 * esM, magi = start(12, .slow) + 9 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esMon("char", path: charPath, planned: charPlan, exp: char),
                    esMon("magi", path: magiPath, planned: magiPlan, exp: magi, group: .slow)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        push(s, 3)
        XCTAssertEqual(exp(s, 0), bulb + 3)
        XCTAssertEqual(exp(s, 1), char + 1)
        XCTAssertEqual(exp(s, 2), magi + 1)
    }

    func test_Given_OnAndTheRepresentativeIsAnEgg_When_1000001Arrives_ThenTheEggGetsAllAndPartyMembersGetHalfRoundedDown() async throws {
        let bulb = start(8) + 2 * esM
        let f = try open(esSave(
            party: [esEgg("repegg", usage: 1 * esM, pending: 4),
                    esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esEgg("egg2", usage: 2 * esM, pending: 7)],
            rep: "repegg", boxEggs: [esEgg("boxegg", usage: 700_000, pending: 7)]))
        let s = f.store
        push(s, 1_000_001)
        XCTAssertEqual(s.state.party[0].egg?.usage, 1 * esM + 1_000_001)
        XCTAssertEqual(exp(s, 1), bulb + 500_000)
        XCTAssertEqual(s.state.party[2].egg?.usage, 2 * esM + 500_000)
        XCTAssertEqual(s.state.boxes[0].eggs[0].egg?.usage, 700_000, "the box egg gets nothing")
    }

    // MARK: AC3 — off or not owned

    func test_Given_OwnedButOff_When_100MArrives_ThenOnlyTheRepresentativeGainsExperience() async throws {
        let bulb = start(8), char = start(9) + 6 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esMon("char", path: charPath, planned: charPlan, exp: char),
                    esEgg("egg", usage: 1 * esM, pending: 7)],
            rep: "bulb", enabled: false))
        let s = f.store
        XCTAssertTrue(s.ownsExpShare)
        XCTAssertFalse(s.isExpShareEnabled)
        await settle(s)
        push(s, 100 * esM)
        XCTAssertEqual(exp(s, 0), bulb + 100 * esM)
        XCTAssertEqual(exp(s, 1), char)
        XCTAssertEqual(s.state.party[2].egg?.usage, 1 * esM)
    }

    func test_Given_NotOwnedEvenWithAStrayOnFlagInTheSave_When_1Arrives_ThenOnlyTheRepresentativeGains() async throws {
        let bulb = start(8), magi = start(12, .slow) + 2 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esMon("magi", path: magiPath, planned: magiPlan, exp: magi, group: .slow)],
            rep: "bulb", owned: nil, enabled: true))
        let s = f.store
        XCTAssertFalse(s.isExpShareEnabled)
        await settle(s)
        push(s, 50 * esM)
        XCTAssertEqual(exp(s, 0), bulb + 50 * esM)
        XCTAssertEqual(exp(s, 1), magi)
    }

    func test_Given_OwnedAndOn_When_TurnedOffThenOnAcrossUpdatesAndARelaunch_ThenSharingFollowsTheSwitchAndItPersists() async throws {
        let bulb = start(8), char = start(9) + 1 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esMon("char", path: charPath, planned: charPlan, exp: char)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        s.setExpShareEnabled(false)
        XCTAssertFalse(s.isExpShareEnabled)
        XCTAssertTrue(s.ownsExpShare, "turning it off keeps the item")
        push(s, 10 * esM)
        XCTAssertEqual(exp(s, 1), char, "off: nothing shared")
        s.setExpShareEnabled(true)
        XCTAssertTrue(s.isExpShareEnabled)
        push(s, 30 * esM)   // delta 20M
        XCTAssertEqual(exp(s, 0), bulb + 30 * esM)
        XCTAssertEqual(exp(s, 1), char + 10 * esM)
        s.setExpShareEnabled(false)
        let reopened = try launch(file: f.file)
        XCTAssertTrue(reopened.ownsExpShare)
        XCTAssertFalse(reopened.isExpShareEnabled, "the switch is saved")
    }

    // MARK: AC4 — evolving in the slot

    func test_Given_OnAndNonRepresentativeCharmanderLv15AndMagikarpLv19_When_SharedExperienceCrossesTheirEvolutionLevels_ThenEachEvolvesInItsOwnSlotAndTheRepresentativeStays() async throws {
        let char = start(16) - 10 * esM            // Lv.15, 10M short of Lv.16
        let magi = start(20, .slow) - 5 * esM      // Lv.19, 5M short of Lv.20
        let squirt = start(12) + 1 * esM           // Lv.12: gains a level but is far from 16
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(10)),
                    esMon("char", path: charPath, planned: charPlan, exp: char),
                    esMon("magi", path: magiPath, planned: magiPlan, exp: magi, group: .slow),
                    esMon("squirt", path: squirtPath, planned: squirtPlan, exp: squirt)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        let eventsBefore = s.latestEvent?.seq ?? 0
        push(s, 40 * esM)   // Charmander +20M -> Lv.16, Magikarp +20M -> Lv.20, Squirtle +20M
        let evolved = await waitUntil { s.state.party[1].mon?.currentID == 5 && s.state.party[2].mon?.currentID == 130 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(s.state.party.map(\.id), ["bulb", "char", "magi", "squirt"], "slots keep their place")
        XCTAssertEqual(s.state.party[1].mon?.pathIDs, [4, 5])
        XCTAssertEqual(s.state.party[1].mon?.stageIndex, 1)
        XCTAssertEqual(level(s, 1), 16)
        XCTAssertEqual(s.state.party[2].mon?.pathIDs, [129, 130])
        XCTAssertEqual(level(s, 2), 20)
        XCTAssertEqual(s.state.party[3].mon?.currentID, 7, "Squirtle is not at its evolution level")
        XCTAssertEqual(s.state.party[0].mon?.currentID, 1)
        XCTAssertEqual(s.state.representativeID, "bulb")
        XCTAssertEqual(s.state.active?.currentID, 1, "the menu bar subject stays the representative")
        XCTAssertEqual(s.latestEvent?.seq ?? 0, eventsBefore, "a shared evolution is not the pet's subject: no bubble")
    }

    func test_Given_OnAndTheCharmanderLineNotLoaded_When_ItCrossesLv16_ThenOnlyTheLevelRisesAndItEvolvesAfterTheLineLoads() async throws {
        let char = start(16) - 10 * esM
        let gate = LineGate()
        gate.block(4)
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(10)),
                    esMon("char", path: charPath, planned: charPlan, exp: char)],
            rep: "bulb"), gate: gate)
        let s = f.store
        await settle(s)
        push(s, 40 * esM)
        XCTAssertEqual(exp(s, 1), char + 20 * esM, "experience is kept even with no line")
        XCTAssertEqual(level(s, 1), 16)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(s.state.party[1].mon?.currentID, 4, "no evolution before the line is known")
        gate.release(4)
        push(s, 40 * esM)   // a later tick, no new tokens
        let evolved = await waitUntil { s.state.party[1].mon?.currentID == 5 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(s.state.party[1].id, "char")
        XCTAssertEqual(s.state.party[0].mon?.currentID, 1)
    }

    func test_Given_OffAndCharmanderLv15_When_ItWouldHaveCrossedLv16_ThenItDoesNotEvolve() async throws {
        let char = start(16) - 10 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(10)),
                    esMon("char", path: charPath, planned: charPlan, exp: char)],
            rep: "bulb", enabled: false))
        let s = f.store
        await settle(s)
        push(s, 100 * esM)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(exp(s, 1), char)
        XCTAssertEqual(s.state.party[1].mon?.currentID, 4)
    }

    func test_Given_OnAndNonRepresentativeCharmanderLv15WithNoCheckedLevelInTheSave_When_SharedExperienceCrossesLv16_ThenItEvolvesToCharmeleon() async throws {
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(10)),
                    esMonNoChecked("char", path: charPath, planned: charPlan, exp: start(16) - 10 * esM)],
            rep: "bulb"))
        let s = f.store
        XCTAssertNil(s.state.party[1].mon?.profile?.evolutionCheckedLevel, "Given: the key is really absent")
        await settle(s)
        push(s, 40 * esM)   // Charmander +20M -> Lv.16
        let evolved = await waitUntil { s.state.party[1].mon?.currentID == 5 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(level(s, 1), 16)
        XCTAssertEqual(s.state.party[0].mon?.currentID, 1)
    }

    func test_Given_OnAndANonRepresentativeEggHatchedByShare_When_LaterSharedExperienceCarriesItPastLv16_ThenTheFreshHatchlingEvolves() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(2)),
                    esEgg("e1", usage: threshold - 100_000, pending: 4)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        push(s, 200_000)
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched)
        XCTAssertEqual(s.state.party[1].mon?.currentID, 4)
        XCTAssertEqual(s.state.party[1].mon?.profile?.evolutionCheckedLevel, PokemonBalance.hatchLevel, "a hatchling is created with its checked level (so the nil case is a loaded-save one)")
        push(s, 200_000 + 2 * (start(16) + esM))   // half of it takes Charmander past Lv.16
        let evolved = await waitUntil { s.state.party[1].mon?.currentID == 5 }
        XCTAssertTrue(evolved)
        XCTAssertGreaterThanOrEqual(level(s, 1) ?? 0, 16)
    }

    // MARK: Shared hatch retry back-off (30 s per slot)

    func test_Given_ASharedEggWhoseLineFails_When_TickingAtPlus0Plus10AndPlus31Seconds_ThenOneAttemptThenNoneThenARetryThatHatches() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let json = esSave(party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(2)),
                                  esEgg("e1", usage: threshold, pending: 4)], rep: "bulb")
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "exp-share-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let (gate, log, clock) = (LineGate(), CallLog(), ClockBox())
        gate.block(4)
        let s = CompanionStore(provider: SpyProvider(gate: gate, log: log), clock: { clock.date }, fileURL: file,
                               rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        func pause() async { try? await Task.sleep(nanoseconds: 150_000_000) }

        push(s, 2)
        _ = await waitUntil { log.count(4) >= 1 }
        await pause()
        XCTAssertEqual(log.count(4), 1, "first tick attempts once")
        XCTAssertNil(s.state.party[1].mon)

        clock.date = esEpoch.addingTimeInterval(10)
        push(s, 4)
        await pause()
        XCTAssertEqual(log.count(4), 1, "inside the 30 s back-off: no new provider call")

        gate.release(4)
        clock.date = esEpoch.addingTimeInterval(31)
        push(s, 6)
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched, "past the back-off the retry runs and hatches")
        XCTAssertEqual(log.count(4), 2)
        XCTAssertEqual(s.state.party[1].mon?.baseID, 4)
    }

    // MARK: AC5 — non-representative eggs

    func test_Given_OnAndANonRepresentativeEgg100kShort_When200kArrives_ThenItHatchesInItsSlotAndOtherEggsAndTheRepresentativeStay() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let bulb = start(8)
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esEgg("e1", usage: threshold - 100_000, pending: 4),
                    esEgg("e2", usage: 1 * esM, pending: 7)],
            rep: "bulb", boxEggs: [esEgg("e3", usage: threshold - 100_000, pending: 7)]))
        let s = f.store
        await settle(s)
        let eventsBefore = s.latestEvent?.seq ?? 0
        push(s, 200_000)
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched)
        XCTAssertEqual(s.state.party.count, 3)
        XCTAssertNil(s.state.party[1].egg)
        XCTAssertEqual(s.state.party[1].mon?.baseID, 4, "the egg's own pending species")
        XCTAssertEqual(s.state.party[2].egg?.usage, 1 * esM + 100_000, "the other party egg only progresses")
        XCTAssertNil(s.state.party[2].mon)
        XCTAssertEqual(s.state.boxes[0].eggs[0].egg?.usage, threshold - 100_000, "the box egg does not progress")
        XCTAssertEqual(s.state.representativeID, "bulb")
        XCTAssertEqual(s.state.active?.currentID, 1)
        XCTAssertEqual(exp(s, 0), bulb + 200_000, "the representative gets the full delta")
        XCTAssertEqual(s.latestEvent?.seq ?? 0, eventsBefore, "a shared hatch is not the pet's subject: no bubble")
    }

    func test_Given_OnAndANonRepresentativeEgg100kShort_When200100000Arrives_ThenTheHatchlingCarriesTheOverflowAs100MExperience() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(2)),
                    esEgg("e1", usage: threshold - 100_000, pending: 4)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        push(s, 200_100_000)   // the egg gets half: 100.05M, 100k to hatch, 100M-ish past the threshold
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched)
        let overflow = 100_050_000 - 100_000
        XCTAssertEqual(exp(s, 1), overflow, "the usage past the threshold is not thrown away")
        XCTAssertEqual(level(s, 1), levelOf(overflow))
        XCTAssertGreaterThan(levelOf(overflow), levelOf(0), "the overflow is big enough to move the level")
        XCTAssertEqual(s.state.party[1].mon?.baseID, 4)
    }

    func test_Given_OnAndAnEggAtExactlyTheThreshold_When2Arrives_ThenTheHatchlingStartsWithNoExperience() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(2)),
                    esEgg("e1", usage: threshold - 1, pending: 7)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        push(s, 2)   // +1 -> exactly the threshold, overflow 0
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched)
        XCTAssertEqual(exp(s, 1) ?? 0, 0)
        XCTAssertEqual(level(s, 1), levelOf(0))
    }

    // MARK: Same tick — everything at once

    func test_Given_OnAndRepEggAndOtherEggBothReadyAndCharmanderOneStepFromLv16_When40MArrives_ThenRepHatchesInPlaceTheOtherHatchesItsOwnSpeciesAndCharmanderEvolves() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let char = start(16) - 10 * esM
        let f = try open(esSave(
            party: [esEgg("repegg", usage: threshold - 100_000, pending: 1),
                    esEgg("e2", usage: threshold - 100_000, pending: 7),
                    esMon("char", path: charPath, planned: charPlan, exp: char)],
            rep: "repegg"))
        let s = f.store
        push(s, 0)
        let eventsBefore = s.latestEvent?.seq ?? 0
        push(s, 40 * esM)
        let done = await waitUntil {
            s.state.party[0].mon != nil && s.state.party[1].mon != nil && s.state.party[2].mon?.currentID == 5
        }
        XCTAssertTrue(done)
        XCTAssertEqual(s.state.party.count, 3)
        XCTAssertEqual(s.state.party[0].mon?.baseID, 1, "the representative egg's species, in slot 0")
        XCTAssertEqual(s.state.party[1].mon?.baseID, 7, "the other egg's own species, in slot 1")
        XCTAssertEqual(s.state.party[2].id, "char")
        XCTAssertEqual(s.state.party[2].mon?.pathIDs, [4, 5])
        XCTAssertEqual(level(s, 2), 16)
        XCTAssertEqual(s.state.representativeID, s.state.party[0].id, "the representative id follows its slot")
        XCTAssertEqual(Set(s.state.party.map(\.id)).count, 3, "slot ids stay unique")
        XCTAssertEqual(s.state.active?.baseID, 1)
        XCTAssertEqual(s.latestEvent?.seq ?? 0, eventsBefore + 1, "only the representative's hatch reaches the pet")
    }

    // MARK: The floating pet's bubble

    func test_Given_OnAndTheRepresentativeIsAboutToEvolveAndTheOthersAreToo_When40MArrives_ThenOnlyTheRepresentativeEvolutionFeedsThePetBubble() async throws {
        let bulb = start(16) - 10 * esM
        let char = start(16) - 10 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: bulb),
                    esMon("char", path: charPath, planned: charPlan, exp: char)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        let before = s.latestEvent?.seq ?? 0
        push(s, 40 * esM)
        let both = await waitUntil { s.state.party[1].mon?.currentID == 5 && s.state.party[0].mon?.currentID == 2 }
        XCTAssertTrue(both)
        XCTAssertEqual(s.latestEvent?.seq ?? 0, before + 1, "exactly one bubble: the representative's")
        XCTAssertNotNil(s.latestEvent?.text)
    }

    func test_Given_OnAndAnEggAtThresholdMinus2_When3ArrivesTwice_ThenFirstOnlyMoves1AndSecondHatches() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(8)),
                    esEgg("e1", usage: threshold - 2, pending: 7)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        push(s, 3)
        XCTAssertEqual(s.state.party[1].egg?.usage, threshold - 1, "floor(3/2) = 1, not 2")
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNotNil(s.state.party[1].egg, "still an egg one token short")
        push(s, 6)
        let hatched = await waitUntil { s.state.party[1].mon != nil }
        XCTAssertTrue(hatched)
        XCTAssertEqual(s.state.party[1].mon?.baseID, 7)
    }

    func test_Given_OffAndANonRepresentativeEgg100kShort_When2MArrives_ThenTheEggDoesNotProgress() async throws {
        let threshold = PokemonBalance.eggHatchThreshold
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(8)),
                    esEgg("e1", usage: threshold - 100_000, pending: 4)],
            rep: "bulb", enabled: false))
        let s = f.store
        await settle(s)
        push(s, 2 * esM)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(s.state.party[1].egg?.usage, threshold - 100_000)
        XCTAssertNil(s.state.party[1].mon)
    }

    func test_Given_NotOwnedAndANonRepresentativeEgg_When2MArrives_ThenTheEggDoesNotProgress() async throws {
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(8)),
                    esEgg("e1", usage: 3 * esM, pending: 4)],
            rep: "bulb", owned: nil, enabled: nil))
        let s = f.store
        await settle(s)
        push(s, 2 * esM)
        XCTAssertEqual(s.state.party[1].egg?.usage, 3 * esM)
    }

    // MARK: AC6 — Lv.100

    func test_Given_OnAndTheRepresentativeIsLv100_When100MArrives_ThenItStaysAndIvysaurGets50M() async throws {
        let ivy = start(31) + 3 * esM
        let f = try open(esSave(
            party: [esMon("venu", path: [1, 2, 3], planned: bulbPlan, exp: start(100)),
                    esMon("ivy", path: [1, 2], planned: bulbPlan, exp: ivy)],
            rep: "venu"))
        let s = f.store
        await settle(s)
        push(s, 100 * esM)
        XCTAssertEqual(exp(s, 0), start(100), "a Lv.100 representative takes nothing more")
        XCTAssertEqual(level(s, 0), 100)
        XCTAssertEqual(exp(s, 1), ivy + 50 * esM, "the rest still get half (D11)")
    }

    func test_Given_OnAndANonRepresentativeLv100Gyarados_When100MArrives_ThenItIsUnchangedAndTheOtherGets50M() async throws {
        let char = start(9) + 2 * esM
        let f = try open(esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(10)),
                    esMon("gyara", path: [129, 130], planned: magiPlan, exp: start(100, .slow), group: .slow),
                    esMon("char", path: charPath, planned: charPlan, exp: char)],
            rep: "bulb"))
        let s = f.store
        await settle(s)
        push(s, 100 * esM)
        XCTAssertEqual(exp(s, 1), start(100, .slow))
        XCTAssertEqual(level(s, 1), 100)
        XCTAssertEqual(exp(s, 2), char + 50 * esM)
        XCTAssertEqual(exp(s, 0), start(10) + 100 * esM)
    }

    // MARK: AC7 — failure paths

    func test_Given_ExpShareAlreadyOwned_When_BuyingAgain_ThenItFailsAndTheTokensStay() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: 1, enabled: true, used: 100 * billion))
        let s = f.store
        XCTAssertFalse(s.shopEntries.contains(.item(.expShare)), "not in the shop once owned")
        XCTAssertFalse(s.canBuy(.expShare))
        XCTAssertFalse(s.buy(.expShare))
        XCTAssertEqual(s.availableTokens, 100 * billion)
        XCTAssertEqual(s.itemCount(.expShare), 1)
    }

    func test_Given_AnOlderSaveWithoutAnyExpShareField_When_Opened_ThenItIsNotOwnedOffAndForSale() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: nil, enabled: nil))
        let s = f.store
        XCTAssertFalse(s.ownsExpShare)
        XCTAssertFalse(s.isExpShareEnabled)
        XCTAssertEqual(s.itemCount(.expShare), 0)
        XCTAssertFalse(s.ownedItems.contains { $0.kind == .expShare })
        XCTAssertTrue(s.shopEntries.contains(.item(.expShare)))
    }

    func test_Given_NotOwned_When_TurningTheSwitchOn_ThenItStaysOff() throws {
        let f = try open(esSave(party: [esMon("a", path: bulbPath, planned: bulbPlan, exp: start(8))], rep: "a",
                                owned: nil, enabled: nil))
        f.store.setExpShareEnabled(true)
        XCTAssertFalse(f.store.isExpShareEnabled)
        XCTAssertFalse(f.store.ownsExpShare)
    }

    func test_Given_AnImportedSaveWithIntMaxExpShareCountAndExtremeShareTargets_When_ImportedAndTokensArrive_ThenNoCrashAndBoundsHold() async throws {
        let json = esSave(
            party: [esMon("bulb", path: bulbPath, planned: bulbPlan, exp: start(8)),
                    esMon("char", path: charPath, planned: charPlan, exp: Int.max),
                    esEgg("egg", usage: Int.max, pending: 7)],
            rep: "bulb", owned: Int.max, enabled: true)
        let state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        let data = try SaveTransfer.encode(state: state, appVersion: "t", deviceName: "t", now: esEpoch)
        let envelope = try SaveTransfer.decode(data)
        let store = try launch(file: try tempDir().appendingPathComponent("companion-state.json"))
        try store.applySave(envelope, todayTokensByProvider: ["t": 0], todayDate: "d1", hasUsageData: true)
        // Guards so a missing clamp shows up as an assertion instead of an overflow trap that kills the run.
        guard let charExp = exp(store, 1), charExp <= SaveTransfer.maxTokenValue else {
            return XCTFail("shared target's experience left unbounded after import")
        }
        if let eggUsage = store.state.party[2].egg?.usage {
            guard eggUsage <= SaveTransfer.maxTokenValue else { return XCTFail("egg usage left unbounded after import") }
        }
        await settle(store)
        push(store, 100 * esM)
        push(store, 200 * esM)
        XCTAssertEqual(store.state.party.count, 3)
        XCTAssertLessThanOrEqual(exp(store, 1) ?? 0, SaveTransfer.maxTokenValue)
        XCTAssertTrue(store.ownsExpShare)
        XCTAssertFalse(store.buy(.expShare), "an owned item is never bought again, whatever the count")
    }
}
