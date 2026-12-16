import XCTest
@testable import PokeTokenBar

private actor CountingEntryProvider: PokeProviding, PokedexEntryProviding {
    private(set) var calls = 0
    func pokedexEntries(speciesID: Int) async throws -> [FlavorText] {
        calls += 1
        return [FlavorText(language: "en", text: "fresh")]
    }
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Suspends inside the request until `release()`, so a second load can arrive while the first is in flight.
private actor SuspendingEntryProvider: PokeProviding, PokedexEntryProviding {
    private(set) var calls = 0
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    func pokedexEntries(speciesID: Int) async throws -> [FlavorText] {
        calls += 1
        if !released { await withCheckedContinuation { continuation = $0 } }
        return [FlavorText(language: "en", text: "late")]
    }
    func release() { released = true; continuation?.resume(); continuation = nil }
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class PokedexEntryTests: XCTestCase {
    private func makeStore(_ provider: CountingEntryProvider, dir: URL) -> CompanionStore {
        let file = dir.appendingPathComponent("save.json")
        var state = CompanionState()
        state.language = .en
        try? JSONEncoder().encode(state).write(to: file)
        // provider is passed only as `provider`: the store must find PokedexEntryProviding by itself
        return CompanionStore(provider: provider, fileURL: file,
                              pokedexEntryDirectory: dir.appendingPathComponent("entries"))
    }

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pokedex-entry-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func test_GivenCorruptCacheFile_WhenLoading_ThenFallsBackToTheProviderAndRewritesIt() async throws {
        let dir = try tempDir()
        let entries = dir.appendingPathComponent("entries")
        try FileManager.default.createDirectory(at: entries, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: entries.appendingPathComponent("7.json"))
        let provider = CountingEntryProvider()
        let store = makeStore(provider, dir: dir)
        await store.loadPokedexEntry(speciesID: 7)
        let calls = await provider.calls
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(store.pokedexEntryText(speciesID: 7), "fresh")
        let rewritten = try JSONDecoder().decode([FlavorText].self, from: Data(contentsOf: entries.appendingPathComponent("7.json")))
        XCTAssertEqual(rewritten, [FlavorText(language: "en", text: "fresh")])
    }

    func test_GivenARealShapedSpeciesResponse_WhenDecodingAndPicking_ThenTheLatestCleanedTextComesOut() throws {
        let json = """
        {"capture_rate":45,"is_legendary":false,"is_mythical":false,"names":[],
         "evolution_chain":{"url":"x"},"evolves_from_species":null,"gender_rate":4,
         "flavor_text_entries":[
          {"flavor_text":"old\\nversion","language":{"name":"en","url":"u"},"version":{"name":"red","url":"v"}},
          {"flavor_text":"It can build elec\\u00ad\\ntricity\\fand\\nstore it.","language":{"name":"en","url":"u"},"version":{"name":"gold","url":"v"}}]}
        """
        let dto = try JSONDecoder().decode(SpeciesDTO.self, from: Data(json.utf8))
        let rows = PokedexEntryText.rows(from: dto.flavor_text_entries)
        let picked = try XCTUnwrap(PokedexEntryText.pick(rows, language: .en))
        XCTAssertEqual(PokedexEntryText.clean(picked), "It can build electricity and store it.")
    }

    func test_GivenASpeciesResponseWithoutFlavorTexts_WhenDecoding_ThenItStillDecodes() throws {
        let json = #"{"capture_rate":45,"is_legendary":false,"is_mythical":false,"names":[],"evolution_chain":{"url":"x"}}"#
        XCTAssertNil(try JSONDecoder().decode(SpeciesDTO.self, from: Data(json.utf8)).flavor_text_entries)
    }

    func test_GivenALoadInFlight_WhenTheSameIdIsLoadedAgain_ThenOneProviderCall() async throws {
        let dir = try tempDir()
        let provider = SuspendingEntryProvider()
        let file = dir.appendingPathComponent("save.json")
        try JSONEncoder().encode(CompanionState()).write(to: file)
        let store = CompanionStore(provider: provider, fileURL: file, pokedexEntryProvider: provider,
                                   pokedexEntryDirectory: dir.appendingPathComponent("entries"))
        let first = Task { await store.loadPokedexEntry(speciesID: 9) }
        while await provider.calls == 0 { await Task.yield() }   // the first load is now suspended in the provider
        await store.loadPokedexEntry(speciesID: 9)                // returns at the in-flight guard
        let during = await provider.calls
        XCTAssertEqual(during, 1)
        XCTAssertEqual(store.pokedexEntryState(speciesID: 9), .loading)
        await provider.release()
        await first.value
        let after = await provider.calls
        XCTAssertEqual(after, 1)
        XCTAssertNotEqual(store.pokedexEntryState(speciesID: 9), .loading)
    }

    func test_GivenNoEntryProviderAtAll_WhenLoading_ThenFailedNotAPermanentSpinner() async throws {
        let dir = try tempDir()
        let file = dir.appendingPathComponent("save.json")
        try JSONEncoder().encode(CompanionState()).write(to: file)
        let store = CompanionStore(provider: StubOnlyProvider(), fileURL: file,
                                   pokedexEntryDirectory: dir.appendingPathComponent("entries"))
        await store.loadPokedexEntry(speciesID: 1)
        XCTAssertEqual(store.pokedexEntryState(speciesID: 1), .failed)
    }
}

private struct StubOnlyProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}
