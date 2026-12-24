import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #115, part 4 (AC6): Pokérus travels with a traded individual (D58). Two real stores on temp saves, two real
// `TradeSession`s over an in-memory paired channel. Protocol version stays 1. No new interface beyond MonState.pokerus (see part 1).

private func singleLine(_ id: Int) -> EvoLine { EvoLine(baseID: id, tree: EvoNode(speciesID: id, children: []), rarity: .common, names: [id: ["en": "P\(id)"]]) }
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { singleLine(baseSpeciesID) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}
private func monBody(_ id: String, species: Int, pokerus: String? = nil) -> String {
    let extra = pokerus.map { #","pokerus":\#($0)"# } ?? ""
    return #"{"baseID":\#(species),"pathIDs":[\#(species)],"plannedPathIDs":[\#(species)],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":1,"isShiny":false,"nature":"hardy","friendship":0\#(extra),"profile":{"instanceID":"\#(id)","seed":4242,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":12,"growthTokens":0,"experienceTokens":0,"evolutionCheckedLevel":12,"moves":[]}}"#
}
private func save(box: [String]) -> String {
    let me = #"{"id":"me","mon":\#(monBody("me", species: 335))}"#
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"2026-12-01","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(me)],"boxes":[{"mons":[\#(box.joined(separator: ","))],"eggs":[]}],"representativeID":"me","dex":[],"inventory":{},"friendshipDate":"2026-12-01","candyFeatureSeeded":true}"#
}

@MainActor private final class Chan: TradeChannel {
    var onReceive: ((Data) async -> Void)?
    var onDisconnect: (() async -> Void)?
    fileprivate let side: Int
    fileprivate unowned let link: Link
    init(side: Int, link: Link) { self.side = side; self.link = link }
    func send(_ data: Data) { if link.connected { link.queue.append((1 - side, data)) } }
    func close() { link.connected = false; link.queue.removeAll() }
}
@MainActor private final class Link {
    var queue: [(to: Int, data: Data)] = []
    var connected = true
    private(set) var chans: [Chan] = []
    init() { chans = [Chan(side: 0, link: self), Chan(side: 1, link: self)] }
    func pump() async {
        while connected, !queue.isEmpty { let m = queue.removeFirst(); await chans[m.to].onReceive?(m.data) }
    }
}

@MainActor
final class PokerusTradeScenarioTests: XCTestCase {
    private func mac(_ box: [String]) throws -> (store: CompanionStore, file: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokerus-trade-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(save(box: box).utf8).write(to: file)
        let suite = "pokerus-trade-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return (CompanionStore(provider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                               rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults), file)
    }

    /// A gives `a-mon` (with `status`), B gives `b-mon`; both confirm. Returns B's store.
    private func trade(_ status: PokerusStatus?) async throws -> (a: CompanionStore, b: CompanionStore) {
        let a = try mac([monBody("a-mon", species: 335)]), b = try mac([monBody("b-mon", species: 1)])
        a.store.mutateState { s in
            guard var m = s.individual(id: "a-mon") else { return }
            m.pokerus = status
            s.setIndividual(id: "a-mon", m)
        }
        a.store.save()
        let link = Link()
        let sa = TradeSession(store: a.store, channel: link.chans[0], deviceID: "dev-A", trainerName: "A")
        let sb = TradeSession(store: b.store, channel: link.chans[1], deviceID: "dev-B", trainerName: "B")
        try sa.start(); try sb.start()
        try sa.offer(slotID: "a-mon"); try sb.offer(slotID: "b-mon")
        await link.pump()
        try sa.confirm(); try sb.confirm()
        await link.pump()
        XCTAssertEqual(sb.outcome, .completed(gave: "b-mon", received: "a-mon", evolvedTo: nil))
        return (a.store, b.store)
    }

    func test_Given_AnIndividualInfectedWithStrain4And2DaysLeft_When_Traded_Then_TheReceiverHasTheSameStrainAndDays() async throws {
        let (a, b) = try await trade(inf(4, 2))
        XCTAssertEqual(b.state.individual(id: "a-mon")?.pokerus, inf(4, 2))
        XCTAssertNil(a.state.individual(id: "a-mon"), "it left the sender")
    }

    func test_Given_ACuredIndividual_When_Traded_Then_TheReceiverHasItCured() async throws {
        let (_, b) = try await trade(.cured)
        XCTAssertEqual(b.state.individual(id: "a-mon")?.pokerus, .cured)
    }

    func test_Given_AnIndividualWithNoPokerus_When_Traded_Then_TheReceiverHasNone() async throws {
        let (a, b) = try await trade(nil)
        XCTAssertNotNil(b.state.individual(id: "a-mon"))
        XCTAssertNil(b.state.individual(id: "a-mon")?.pokerus)
        XCTAssertNil(a.state.individual(id: "b-mon")?.pokerus, "the other direction too")
    }

    func test_Given_AReceivedPayloadWithoutAPokerusField_When_Received_Then_ItIsNone() async throws {
        let m = try mac([])
        let slot = #"{"id":"x","mon":\#(monBody("x", species: 335))}"#
        XCTAssertFalse(slot.contains("pokerus"))
        guard case .success(let prepared) = await m.store.prepareReceive(Data(slot.utf8), partnerSpeciesID: nil) else { return XCTFail("rejected") }
        XCTAssertEqual(m.store.placeReceived(prepared), .received(instanceID: "x", evolvedTo: nil))
        XCTAssertNotNil(m.store.state.individual(id: "x"))
        XCTAssertNil(pokerus(m.store))
    }

    /// The receiver side of a trade for one raw slot payload: the same receive step the session uses, then the placement.
    /// Returns the receiving store, which now holds individual "x" in its box.
    private func receive(pokerus: String?) async throws -> CompanionStore {
        let m = try mac([])
        let slot = #"{"id":"x","mon":\#(monBody("x", species: 335, pokerus: pokerus))}"#
        guard case .success(let prepared) = await m.store.prepareReceive(Data(slot.utf8), partnerSpeciesID: nil) else {
            XCTFail("rejected"); throw CancellationError()
        }
        XCTAssertEqual(m.store.placeReceived(prepared), .received(instanceID: "x", evolvedTo: nil))
        let mon = try XCTUnwrap(m.store.state.individual(id: "x"), "the individual arrived intact")
        XCTAssertEqual(mon.baseID, 335)
        return m.store
    }
    private func pokerus(_ s: CompanionStore) -> PokerusStatus? { s.state.individual(id: "x")?.pokerus }

    func test_Given_AWellFormedInfectedPayload_When_Received_Then_ItKeepsStrain3AndDays1() async throws {
        let s = try await receive(pokerus: #"{"infected":{"strainDays":3,"daysLeft":1}}"#)
        XCTAssertEqual(pokerus(s), inf(3, 1))
    }

    func test_Given_AStrainOf5_When_Received_Then_ItIsNone() async throws {
        let s = try await receive(pokerus: #"{"infected":{"strainDays":5,"daysLeft":2}}"#)
        XCTAssertNil(pokerus(s))
    }

    func test_Given_0DaysLeft_When_Received_Then_ItIsNone() async throws {
        let s = try await receive(pokerus: #"{"infected":{"strainDays":3,"daysLeft":0}}"#)
        XCTAssertNil(pokerus(s))
    }

    func test_Given_MoreDaysLeftThanTheStrain_When_Received_Then_ItIsNone() async throws {
        let s = try await receive(pokerus: #"{"infected":{"strainDays":2,"daysLeft":3}}"#)
        XCTAssertNil(pokerus(s))
    }

    func test_Given_AStrainOf0_When_Received_Then_ItIsNone() async throws {
        let s = try await receive(pokerus: #"{"infected":{"strainDays":0,"daysLeft":1}}"#)
        XCTAssertNil(pokerus(s))
    }

    func test_Given_ANegativeStrain_When_Received_Then_ItIsNone() async throws {
        let s = try await receive(pokerus: #"{"infected":{"strainDays":-1,"daysLeft":1}}"#)
        XCTAssertNil(pokerus(s))
    }

    func test_Given_Pokerus_When_ReadingTheProtocolVersion_Then_StillVersion1() {
        XCTAssertEqual(TradeSession.protocolVersion, 1)
    }
}
