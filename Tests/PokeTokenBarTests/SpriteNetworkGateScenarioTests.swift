import XCTest
@testable import PokeTokenBar

// Issue #125 — `swift test` must not send sprite or PokéAPI requests to the network.
//
// Interface pinned for the implementer (no seam is needed: a URLProtocol registered with
// `URLProtocol.registerClass` intercepts `URLSession.shared`, which the code under test uses):
//   Core/AppEnv.swift  `static func allowsLiveContentFetch(isTestProcess:isParityRun:testFlag:) -> Bool`
//       = !isTestProcess || isParityRun || testFlag (every argument defaults to the live AppEnv value), plus
//       `static var allowsLiveContentFetch: Bool` = the call with no arguments. Outside a test process
//       (bundled app and `swift run`) downloads stay open as on fork/v2. Checked at the network boundary only
//       (cache reads stay open). Used by SpriteStore.data(speciesID:…) / data(itemName:) / eggData(),
//       PokeAPIClient.get(_:) and fetchBaseIndex(), PokemonNameClient.download(_:).
//   Gate closed: SpriteStore returns nil without recording a 404; PokeAPIClient / PokemonNameClient throw
//       (any Error; suggested `URLError(.notConnectedToInternet)`).
// The stub answers at once, so these tests never touch the real network.

final class NetGateStubProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var log: [URL] = []
    private static let hosts: Set<String> = ["raw.githubusercontent.com", "pokeapi.co", "graphql.pokeapi.co"]

    static func reset() { lock.lock(); log = []; lock.unlock() }
    static func requests(containing fragment: String) -> [URL] {
        lock.lock(); defer { lock.unlock() }
        return log.filter { $0.absoluteString.contains(fragment) }
    }

    override class func canInit(with request: URLRequest) -> Bool { hosts.contains(request.url?.host ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        Self.lock.lock(); Self.log.append(url); Self.lock.unlock()
        let path = url.path
        var status = 200
        var body = Data("STUB:\(url.absoluteString)".utf8)
        if url.host == "raw.githubusercontent.com", path.contains("/back/") {
            status = 404; body = Data()
        } else if url.host == "graphql.pokeapi.co" {
            body = Data(#"{"data":{"pokemonspecies":[{"id":1,"capture_rate":45},{"id":4,"capture_rate":45}]}}"#.utf8)
        } else if url.host == "pokeapi.co", path.contains("/pokemon-species/") {
            body = Data(#"""
            {"capture_rate":45,"is_legendary":false,"is_mythical":false,"names":[],
             "evolution_chain":{"url":"https://pokeapi.co/api/v2/evolution-chain/1/"},
             "evolves_from_species":null,"gender_rate":1,
             "flavor_text_entries":[{"flavor_text":"stub entry text","language":{"name":"en"}}]}
            """#.utf8)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class SpriteNetworkGateScenarioTests: XCTestCase {
    private let itemName = "ptb-net-gate-probe"
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("net-gate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NetGateStubProtocol.reset()
        // Registered first = consulted last: anything the stub does not claim fails locally, never on the network.
        URLProtocol.registerClass(OfflineCatchAllProtocol.self)
        URLProtocol.registerClass(NetGateStubProtocol.self)
    }

    override func tearDown() {
        URLProtocol.unregisterClass(NetGateStubProtocol.self)
        URLProtocol.unregisterClass(OfflineCatchAllProtocol.self)
        AppEnv.allowLiveFetchForTesting = false
        try? FileManager.default.removeItem(at: dir)
    }

    private func probeRequests() -> [URL] { NetGateStubProtocol.requests(containing: "githubusercontent.com") }

    // MARK: gate formula — !isTestProcess || isParityRun || testFlag

    func test_Given_not_a_test_process_and_no_other_input_When_the_gate_is_asked_Then_it_is_open() {
        XCTAssertTrue(AppEnv.allowsLiveContentFetch(isTestProcess: false, isParityRun: false, testFlag: false),
                      "the bundled app and a dev swift run keep downloading")
    }

    func test_Given_a_test_process_and_a_parity_run_When_the_gate_is_asked_Then_it_is_open() {
        XCTAssertTrue(AppEnv.allowsLiveContentFetch(isTestProcess: true, isParityRun: true, testFlag: false))
    }

    func test_Given_a_test_process_and_the_test_flag_When_the_gate_is_asked_Then_it_is_open() {
        XCTAssertTrue(AppEnv.allowsLiveContentFetch(isTestProcess: true, isParityRun: false, testFlag: true))
    }

    func test_Given_a_test_process_with_neither_parity_nor_the_flag_When_the_gate_is_asked_Then_it_is_closed() {
        XCTAssertFalse(AppEnv.allowsLiveContentFetch(isTestProcess: true, isParityRun: false, testFlag: false))
    }

    func test_Given_swift_test_by_default_When_the_no_argument_gate_is_read_Then_it_is_closed() throws {
        try XCTSkipIf(AppEnv.isParityRun, "PTB_PARITY=1 opens the gate on purpose")
        XCTAssertTrue(AppEnv.isTestProcess)
        XCTAssertFalse(AppEnv.allowsLiveContentFetch)
    }

    // MARK: AC1 — gate closed

    func test_Given_an_empty_dir_and_a_closed_gate_When_a_pokemon_an_item_and_the_egg_are_requested_Then_all_three_are_nil_and_no_request_leaves() async {
        let store = SpriteStore(directory: dir)
        let pokemon = await store.data(speciesID: 25, animated: false)
        let item = await store.data(itemName: itemName)
        let egg = await store.eggData()
        XCTAssertNil(pokemon, "a Pokémon sprite must not be downloaded under swift test")
        XCTAssertNil(item, "an item sprite must not be downloaded under swift test")
        XCTAssertNil(egg, "the egg sprite must not be downloaded under swift test")
        XCTAssertEqual(probeRequests().map(\.absoluteString), [], "no request may leave while the gate is closed")
    }

    func test_Given_files_already_in_the_dir_and_a_closed_gate_When_requested_Then_their_bytes_come_back_with_zero_requests() async throws {
        let pokemonBytes = Data("pokemon-on-disk".utf8)
        let itemBytes = Data("item-on-disk".utf8)
        let eggBytes = Data("egg-on-disk".utf8)
        try pokemonBytes.write(to: dir.appendingPathComponent(
            SpriteStore.cacheKey(speciesID: 25, animated: false, shiny: false) + ".png"))
        try itemBytes.write(to: dir.appendingPathComponent("item-\(itemName).png"))
        try eggBytes.write(to: dir.appendingPathComponent("egg.png"))

        let store = SpriteStore(directory: dir)
        let pokemon = await store.data(speciesID: 25, animated: false)
        let item = await store.data(itemName: itemName)
        let egg = await store.eggData()
        XCTAssertEqual(pokemon, pokemonBytes)
        XCTAssertEqual(item, itemBytes)
        XCTAssertEqual(egg, eggBytes)
        XCTAssertEqual(probeRequests().count, 0, "a disk hit never reaches the network")
    }

    // MARK: AC2 — gate opened by the test hook

    func test_Given_allowLiveFetchForTesting_and_a_stubbed_transport_When_requested_Then_the_stub_bytes_come_back_and_are_written_to_the_dir() async throws {
        AppEnv.allowLiveFetchForTesting = true
        let store = SpriteStore(directory: dir)
        let base = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites"

        let pokemon = await store.data(speciesID: 25, animated: false)
        let item = await store.data(itemName: itemName)
        let egg = await store.eggData()

        XCTAssertEqual(pokemon, Data("STUB:\(base)/pokemon/25.png".utf8))
        XCTAssertEqual(item, Data("STUB:\(base)/items/\(itemName).png".utf8))
        XCTAssertEqual(egg, Data("STUB:\(base)/pokemon/egg.png".utf8))
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(
            SpriteStore.cacheKey(speciesID: 25, animated: false, shiny: false) + ".png")), pokemon)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("item-\(itemName).png")), item)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("egg.png")), egg)
        XCTAssertEqual(probeRequests().count, 3)
    }

    // MARK: AC5 — failure path: a closed gate is not a 404

    func test_Given_a_closed_gate_When_a_back_sprite_is_requested_Then_nil_and_isBackAvailable_stays_true() async {
        let store = SpriteStore(directory: dir)
        let back = await store.data(speciesID: 25, animated: false, shiny: false, form: nil, back: true)
        let available = await store.isBackAvailable(speciesID: 25, shiny: false, form: nil)
        let missing = await store.isConfirmedMissing(speciesID: 25, animated: false, shiny: false, form: nil, back: true)
        XCTAssertNil(back)
        XCTAssertTrue(available, "a request that never left must not mark the back sprite as missing")
        XCTAssertFalse(missing)
        XCTAssertEqual(probeRequests().count, 0)
    }

    /// Keeps the 404 bookkeeping honest when the gate is open (so AC5 is not satisfied by never recording).
    func test_Given_an_open_gate_and_a_server_404_When_a_back_sprite_is_requested_Then_isBackAvailable_turns_false() async {
        AppEnv.allowLiveFetchForTesting = true
        let store = SpriteStore(directory: dir)
        let back = await store.data(speciesID: 25, animated: false, shiny: false, form: nil, back: true)
        let available = await store.isBackAvailable(speciesID: 25, shiny: false, form: nil)
        XCTAssertNil(back)
        XCTAssertFalse(available)
        XCTAssertEqual(probeRequests().count, 1)
    }

    // MARK: PokéAPI — PokeAPIClient.pokedexEntries(speciesID:) (REST), baseSpeciesIndex() (GraphQL),
    // PokemonNameClient.download(_:) (names)

    private func pokeAPIRequests() -> [URL] { NetGateStubProtocol.requests(containing: "pokeapi.co") }

    private struct IndexSnapshot: Codable {   // mirrors PokeAPIClient.BaseIndexSnapshot
        let fetchedAt: Date
        let entries: [BaseSpecies]
        let maxID: Int?
    }

    func test_Given_a_closed_gate_When_PokeAPIClient_asks_for_flavor_text_Then_it_throws_and_no_request_leaves() async {
        let client = PokeAPIClient(baseIndexFile: dir.appendingPathComponent("base-index.json"))
        do {
            let rows = try await client.pokedexEntries(speciesID: 25)
            XCTFail("expected a throw, got \(rows.count) rows from the stub")
        } catch {
            // expected: nothing was fetched
        }
        XCTAssertEqual(pokeAPIRequests().map(\.absoluteString), [])
    }

    func test_Given_a_closed_gate_and_no_index_cache_When_PokeAPIClient_asks_for_the_base_index_Then_it_throws_without_a_GraphQL_request() async {
        let client = PokeAPIClient(baseIndexFile: dir.appendingPathComponent("base-index.json"))
        do {
            let index = try await client.baseSpeciesIndex()
            XCTFail("expected a throw, got \(index.count) entries from the stub")
        } catch {
            // expected
        }
        XCTAssertEqual(NetGateStubProtocol.requests(containing: "graphql.pokeapi.co").map(\.absoluteString), [])
    }

    func test_Given_a_fresh_index_file_and_a_closed_gate_When_the_base_index_is_asked_Then_the_cached_entries_come_back_with_zero_requests() async throws {
        let file = dir.appendingPathComponent("base-index.json")
        let snapshot = IndexSnapshot(fetchedAt: Date(), entries: [BaseSpecies(id: 133, captureRate: 45)],
                                     maxID: PokedexRegion.nationalRange.upperBound)
        try JSONEncoder().encode(snapshot).write(to: file)
        let client = PokeAPIClient(baseIndexFile: file)
        let index = try await client.baseSpeciesIndex()
        XCTAssertEqual(index.map(\.id), [133])
        XCTAssertEqual(pokeAPIRequests().count, 0)
    }

    func test_Given_allowLiveFetchForTesting_and_a_stub_When_PokeAPIClient_is_asked_Then_the_stub_answers_for_both_endpoints() async throws {
        AppEnv.allowLiveFetchForTesting = true
        let client = PokeAPIClient(baseIndexFile: dir.appendingPathComponent("base-index.json"))
        let rows = try await client.pokedexEntries(speciesID: 25)
        XCTAssertEqual(rows.map(\.text), ["stub entry text"])
        let index = try await client.baseSpeciesIndex()
        XCTAssertEqual(index.map(\.id), [1, 4])
        XCTAssertEqual(NetGateStubProtocol.requests(containing: "/pokemon-species/25").count, 1)
        XCTAssertEqual(NetGateStubProtocol.requests(containing: "graphql.pokeapi.co").count, 1)
    }

    func test_Given_a_closed_gate_When_the_name_client_downloads_Then_it_throws_and_no_request_leaves() async {
        let url = URL(string: "https://pokeapi.co/api/v2/pokemon-form/ptb-net-gate-probe/")!
        do {
            let data = try await PokemonNameClient.download(url)
            XCTFail("expected a throw, got \(data.count) bytes from the stub")
        } catch {
            // expected
        }
        XCTAssertEqual(NetGateStubProtocol.requests(containing: "ptb-net-gate-probe").count, 0)
    }

    func test_Given_allowLiveFetchForTesting_When_the_name_client_downloads_Then_the_stub_bytes_come_back() async throws {
        AppEnv.allowLiveFetchForTesting = true
        let url = URL(string: "https://pokeapi.co/api/v2/pokemon-form/ptb-net-gate-probe/")!
        let data = try await PokemonNameClient.download(url)
        XCTAssertEqual(data, Data("STUB:\(url.absoluteString)".utf8))
    }
}
