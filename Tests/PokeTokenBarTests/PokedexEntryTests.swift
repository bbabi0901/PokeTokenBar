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
        let rows = try XCTUnwrap(dto.flavor_text_entries).map { FlavorText(language: $0.language.name, text: $0.flavor_text) }
        let picked = try XCTUnwrap(PokedexEntryText.pick(rows, language: .en))
        XCTAssertEqual(PokedexEntryText.clean(picked), "It can build electricity and store it.")
    }

    func test_GivenASpeciesResponseWithoutFlavorTexts_WhenDecoding_ThenItStillDecodes() throws {
        let json = #"{"capture_rate":45,"is_legendary":false,"is_mythical":false,"names":[],"evolution_chain":{"url":"x"}}"#
        XCTAssertNil(try JSONDecoder().decode(SpeciesDTO.self, from: Data(json.utf8)).flavor_text_entries)
    }
}
