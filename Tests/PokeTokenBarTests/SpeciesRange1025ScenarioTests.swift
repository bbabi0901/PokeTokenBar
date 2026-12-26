import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #42: the species range grows from #1...649 to #1...1025.
//
// Interface these tests assume (new or changed; everything else reuses existing names):
//   PokedexRegion: four new cases `.kalos` (650...721), `.alola` (722...809), `.galar` (810...905),
//                  `.paldea` (906...1025), appended after `.unova` in that order (rawValues = case names, they feed the
//                  persisted badge keys "region.kalos" ...). `PokedexRegion.nationalRange` becomes 1...1025 and is the only
//                  range value: `PokemonAssets.animatedSpeciesIDs`, the type table, the hatch-candidate query and the
//                  last region all derive from it.
//   L.regionName(_:) returns a non-empty, language-specific name for the four new regions in all 8 languages.
//   DexBadge.national.notificationKey is NOT "national": "national" stays what it always was in saves, the record of
//                  finishing #1...649, and is never reinterpreted as the all-species completion.
//   L.notifDexNationalCompleteBody / dexBadgeLabel(.national): no longer say "Gen 1-5" (no standalone digit 5) in any language.
//   PokeAPIClient.init(baseIndexFile: URL? = nil): nil = the real Application Support file. The client's network goes
//                  through URLSession.shared (stubbed here with a URLProtocol on host graphql.pokeapi.co), so the only new
//                  seam is where the candidate cache lives.
//   Candidate cache (`base-index.json`): the JSON written by the new code carries a range marker, so a file WITHOUT it
//                  (the old shape, reproduced below) is not used. The marker's key name and shape are the implementer's
//                  choice; these tests never read it. A cache written by the new code must be used by a new client.
//   Offline with an old cache: baseSpeciesIndex() returns the old entries, but a later call on the SAME client asks the
//                  provider again (the old entries must not be pinned in the client's memory cache).
//   Sprites: PokemonAssets.hasAnimatedSprite(speciesID:) is true for 1...1025; a GIF that fails (any number) falls back to
//                  the static sprite through the existing SpriteLoader path. No exception list.

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // PokeTokenBarTests
    .deletingLastPathComponent()   // Tests
    .deletingLastPathComponent()   // repo root

// MARK: - Stubs

/// Catch-all registered BEFORE the stub (URLProtocol consults the latest registration first): anything the
/// stub does not claim lands here, fails, and is recorded, so an open gate can never reach the real network.
private final class UnstubbedRequestGuard: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [URL] = []
    static var requests: [URL] { lock.withLock { seen } }
    static func reset() { lock.withLock { seen = [] } }
    override class func canInit(with request: URLRequest) -> Bool { ["http", "https"].contains(request.url?.scheme) }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if let url = request.url { Self.lock.withLock { Self.seen.append(url) } }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}


private struct OfflineProvider: PokeProviding, PokemonDetailProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
}

/// Candidates fixed by the test; `line` answers per requested base so a wrong pick shows up as a wrong species.
private struct RangeIndexProvider: PokeProviding {
    let index: [BaseSpecies]
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        EvoLine(baseID: baseSpeciesID,
                tree: EvoNode(speciesID: baseSpeciesID, children: [
                    EvoNode(speciesID: baseSpeciesID + 1, children: [EvoNode(speciesID: baseSpeciesID + 2, children: [])])]),
                rarity: .common,
                names: [baseSpeciesID: ["en": "P\(baseSpeciesID)"]])
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { index }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { index.first { $0.id == id } }
}

/// Stands in for graphql.pokeapi.co. Records every request body; answers per the configured mode.
private final class GraphQLStubProtocol: URLProtocol, @unchecked Sendable {
    enum Mode { case failing, success([(id: Int, captureRate: Int)]) }
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var mode: Mode = .failing
        private var bodies: [String] = []
        func configure(_ mode: Mode) { lock.withLock { self.mode = mode; bodies = [] } }
        func setMode(_ mode: Mode) { lock.withLock { self.mode = mode } }   // keeps the request log
        func receive(_ body: String) -> Mode { lock.withLock { bodies.append(body); return mode } }
        var requests: [String] { lock.withLock { bodies } }
    }
    static let state = State()

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "graphql.pokeapi.co" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        switch Self.state.receive(Self.bodyText(request)) {
        case .failing:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case .success(let rows):
            let list = rows.map { #"{"id":\#($0.id),"capture_rate":\#($0.captureRate)}"# }.joined(separator: ",")
            let data = Data(#"{"data":{"pokemonspecies":[\#(list)]}}"#.utf8)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}

    /// URLSession turns `httpBody` into a stream before it reaches the protocol.
    private static func bodyText(_ request: URLRequest) -> String {
        if let body = request.httpBody { return String(decoding: body, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Stands in for pokeapi.co REST `pokemon-species/{id}`: every id is a base species with capture rate 45 (#1025: 3)
/// except `evolved`; ids in `failing` fail with a network error. Records every requested id.
private final class RESTStubProtocol: URLProtocol, @unchecked Sendable {
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var failing = Set<Int>()
        private var evolved = Set<Int>()
        private var ids: [Int] = []
        func configure(failing: Set<Int> = [], evolved: Set<Int> = [2, 3]) {
            lock.withLock { self.failing = failing; self.evolved = evolved; ids = [] }
        }
        func receive(_ id: Int) -> (fails: Bool, evolved: Bool) {
            lock.withLock { ids.append(id); return (failing.contains(id), evolved.contains(id)) }
        }
        var requested: [Int] { lock.withLock { ids } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "pokeapi.co" && request.url?.path.hasPrefix("/api/v2/pokemon-species/") == true
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let id = Int(url.lastPathComponent) else { return }
        let (fails, evolved) = Self.state.receive(id)
        if fails {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let from = evolved ? #"{"name":"prior","url":"https://pokeapi.co/api/v2/pokemon-species/1/"}"# : "null"
        let rate = id == 1025 ? 3 : 45
        let json = #"{"capture_rate":\#(rate),"is_legendary":false,"is_mythical":false,"names":[],"#
            + #""evolution_chain":{"url":"https://pokeapi.co/api/v2/evolution-chain/1/"},"evolves_from_species":\#(from)}"#
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// How one GIF request is answered (default: a network error). The PNGs always answer with `png`.
private enum GifReply { case fail, status(Int), gif(Data) }

/// Stands in for raw.githubusercontent.com sprites: GIFs follow `gifPlan`, every PNG answers with `png`.
private final class SpriteStubProtocol: URLProtocol, @unchecked Sendable {
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        private var png = Data()
        private var pngFails = false
        private var plan: @Sendable (URL, Int) -> GifReply = { _, _ in .fail }
        /// `gifPlan(url, n)`: the answer to the n-th (0-based) request of that exact URL.
        func configure(png: Data, pngFails: Bool = false, gifPlan: @escaping @Sendable (URL, Int) -> GifReply = { _, _ in .fail }) {
            lock.withLock { urls = []; self.png = png; self.pngFails = pngFails; plan = gifPlan }
        }
        func receive(_ url: URL) -> (Data, Bool, GifReply) {
            lock.withLock {
                let attempt = urls.filter { $0 == url }.count
                urls.append(url)
                return (png, pngFails, url.pathExtension == "gif" ? plan(url, attempt) : .fail)
            }
        }
        var requests: [URL] { lock.withLock { urls } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "raw.githubusercontent.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let (png, pngFails, gifReply) = Self.state.receive(url)
        var status = 200, body = png, type = "image/png"
        if url.pathExtension == "gif" {
            switch gifReply {
            case .fail:
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            case .status(let code): status = code; body = Data()
            case .gif(let data): body = data; type = "image/gif"
            }
        } else if pngFails {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                       headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
final class SpeciesRange1025ScenarioTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() {
        super.setUp()
        GraphQLStubProtocol.state.configure(.failing)
        SpriteStubProtocol.state.configure(png: Data())
        UnstubbedRequestGuard.reset()
        URLProtocol.registerClass(UnstubbedRequestGuard.self)   // first = lowest priority: catches what no stub claims
        URLProtocol.registerClass(GraphQLStubProtocol.self)
        URLProtocol.registerClass(SpriteStubProtocol.self)
        RESTStubProtocol.state.configure()
        URLProtocol.registerClass(RESTStubProtocol.self)
        AppEnv.allowLiveFetchForTesting = true   // the gate opens only behind the stubs above
    }
    override func tearDown() {
        AppEnv.allowLiveFetchForTesting = false
        let escaped = UnstubbedRequestGuard.requests
        URLProtocol.unregisterClass(UnstubbedRequestGuard.self)
        XCTAssertEqual(escaped, [], "a request escaped the stubs")
        URLProtocol.unregisterClass(GraphQLStubProtocol.self)
        URLProtocol.unregisterClass(SpriteStubProtocol.self)
        URLProtocol.unregisterClass(RESTStubProtocol.self)
        GraphQLStubProtocol.state.configure(.failing)
        SpriteStubProtocol.state.configure(png: Data())
        super.tearDown()
    }

    // MARK: Fixtures

    private func entry(_ id: Int, _ name: String, shiny: Bool = false) -> DexEntry {
        DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common, caughtAt: now,
                 isShiny: shiny, names: [id: ["en": name]], form: nil)
    }

    private func makeStore(_ dex: [DexEntry]) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("range-1025-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        var state = CompanionState()
        state.dex = dex
        state.language = .en
        try? JSONEncoder().encode(state).write(to: url)
        return CompanionStore(provider: OfflineProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 42))
    }

    private func tempFile(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("range-1025-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent(name)
    }

    private func numbers(_ cells: [DexCell]) -> [Int] { cells.map(\.number) }

    private func allCells(_ store: CompanionStore) -> [DexCell] {
        store.dexCells(query: "", ownership: .all, type: nil, shinyOnly: false, region: nil, sort: .numberAsc)
    }

    // MARK: AC1 cell list and totals

    func test_GivenOwned1And700_WhenNoFilter_Then1025CellsWith700thOwnedAndLastMissing1025() {
        let cells = allCells(makeStore([entry(1, "Bulbasaur"), entry(700, "Sylveon")]))
        XCTAssertEqual(cells.count, 1025)
        XCTAssertEqual(numbers(cells), Array(1...1025))
        XCTAssertEqual(cells[0], .owned(id: 1, collectionID: "1", isShiny: false))
        XCTAssertEqual(cells[699], .owned(id: 700, collectionID: "700", isShiny: false))
        XCTAssertEqual(cells[1024], .missing(number: 1025))
        XCTAssertEqual(cells.filter(\.isOwned).map(\.number), [1, 700])
        // Sixteen cells per page: 1025 cells are 65 pages, and #1025 is the single cell of the last one.
        XCTAssertEqual(DexCells.page(containing: "700", in: cells, pageSize: 16), 43)
    }

    func test_GivenOwned1And700_WhenReadingProgress_ThenOwned2OfTotal1025AndOwned1023Missing() {
        let progress = makeStore([entry(1, "Bulbasaur"), entry(700, "Sylveon")]).nationalDexProgress
        XCTAssertEqual(progress.owned, 2)
        XCTAssertEqual(progress.total, 1025)
        XCTAssertEqual(progress.total - progress.owned, 1023)
    }

    /// Three owned numbers (not two, not 1 + one out of range) so a count that stopped at 649 or counted the
    /// out-of-range #1026 as a species gives a different owned number.
    func test_GivenOwned649And650And1026_WhenReadingProgress_ThenOwned2BecauseOnly649And650AreInRange() {
        let progress = makeStore([entry(649, "Genesect"), entry(650, "Chespin"), entry(1026, "Nothing")]).nationalDexProgress
        XCTAssertEqual(progress.owned, 2)
        XCTAssertEqual(progress.total, 1025)
    }

    func test_GivenOwned700And1026OutOfRange_WhenNoFilter_Then1026CellsWithOutOfRangeLast() {
        let cells = allCells(makeStore([entry(700, "Sylveon"), entry(1026, "Nothing")]))
        XCTAssertEqual(cells.count, 1026)
        XCTAssertEqual(cells.last, .owned(id: 1026, collectionID: "1026", isShiny: false))
    }

    func test_GivenOwned700_WhenOwnershipOwnedAndMissing_ThenOneOwnedCellAndOnly1024MissingCells() {
        let store = makeStore([entry(700, "Sylveon")])
        XCTAssertEqual(store.dexCells(query: "", ownership: .owned, type: nil, shinyOnly: false, region: nil, sort: .numberAsc),
                       [.owned(id: 700, collectionID: "700", isShiny: false)])
        let missing = store.dexCells(query: "", ownership: .missing, type: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(missing.count, 1024)
        XCTAssertEqual(missing.last, .missing(number: 1025))
    }

    func test_GivenOwned1To1025_WhenOwnershipMissing_ThenNoCellsAndTheMissingChipCountIsZero() {
        let store = makeStore((1...1025).map { entry($0, "Mon\($0)") })
        XCTAssertTrue(store.dexCells(query: "", ownership: .missing, type: nil, shinyOnly: false, region: nil,
                                     sort: .numberAsc).isEmpty)
        XCTAssertEqual(store.nationalDexProgress.total - store.nationalDexProgress.owned, 0)
    }

    // MARK: AC1 mounted header and chips

    func test_GivenOwned1And700_WhenTheUnfilteredDexIsDrawn_ThenTheHeaderReadsTwoOf1025() async throws {
        let (root, _) = try mount(dex: [entry(1, "Maple"), entry(700, "Pine")])
        try await waitUntil("header count 2 / 1025", in: root) { $0.contains("2/1025") }
    }

    func test_GivenOwned1And700_WhenTheUnfilteredDexIsDrawn_ThenTheChipsReadOwned2AndNotOwned1023() async throws {
        let (root, _) = try mount(dex: [entry(1, "Maple"), entry(700, "Pine")])
        try await waitUntil("Owned 2 and 1023 chips, no 1025 - 1", in: root) {
            $0.contains("Owned2") && $0.contains("1023") && !$0.containsTop("Owned3")
        }
    }

    // MARK: AC2 regions

    private let expectedRanges: [(region: PokedexRegion, range: ClosedRange<Int>)] = [
        (.kanto, 1...151), (.johto, 152...251), (.hoenn, 252...386), (.sinnoh, 387...493), (.unova, 494...649),
        (.kalos, 650...721), (.alola, 722...809), (.galar, 810...905), (.paldea, 906...1025),
    ]

    func test_GivenTheRegionList_WhenListingRangesInOrder_ThenNineRegionsWithTheDocumentedRanges() {
        XCTAssertEqual(PokedexRegion.allCases, expectedRanges.map(\.region))
        XCTAssertEqual(PokedexRegion.allCases.map(\.dexRange), expectedRanges.map(\.range))
        XCTAssertEqual(PokedexRegion.allCases.map(\.total), [151, 100, 135, 107, 156, 72, 88, 96, 120])
        XCTAssertEqual(PokedexRegion.allCases.map(\.rawValue),
                       ["kanto", "johto", "hoenn", "sinnoh", "unova", "kalos", "alola", "galar", "paldea"])
    }

    func test_GivenTheRegionList_WhenConcatenatingRanges_ThenEveryNumberFrom1To1025ExactlyOnce() {
        let all = PokedexRegion.allCases.flatMap { Array($0.dexRange) }
        XCTAssertEqual(all, Array(1...1025))
        XCTAssertEqual(PokedexRegion.nationalRange, 1...1025)
        XCTAssertEqual(PokedexRegion.nationalTotal, 1025)
        XCTAssertEqual(PokedexRegion.allCases.map(\.total).reduce(0, +), PokedexRegion.nationalTotal)
    }

    func test_GivenBoundaryNumbers_WhenAskingTheirRegion_ThenEachSideOfEveryGenerationEdge() {
        let expected: [(Int, PokedexRegion?)] = [
            (649, .unova), (650, .kalos), (721, .kalos), (722, .alola), (809, .alola), (810, .galar),
            (905, .galar), (906, .paldea), (1025, .paldea), (1026, nil), (0, nil),
        ]
        for (number, region) in expected {
            XCTAssertEqual(PokedexRegion.region(forDexNumber: number), region, "#\(number)")
        }
    }

    func test_GivenOwnedOneSpeciesInEachNewRegion_WhenReadingRegionProgress_ThenEachRegionCountsItsOwnNumbers() {
        // Distinct per region: Kalos 1 (650), Alola 1 (722), Galar 2 (810 shiny, 905), Paldea 3 (906, 1000, 1025).
        let owned: [(id: Int, isShiny: Bool)] = [(650, false), (722, false), (810, true), (905, false),
                                                 (906, false), (1000, false), (1025, false)]
        let byRegion = Dictionary(uniqueKeysWithValues: DexProgress.regionCompletions(owned: owned).map { ($0.region, $0) })
        XCTAssertEqual(byRegion.count, 9)
        XCTAssertEqual([byRegion[.kalos]?.owned, byRegion[.alola]?.owned, byRegion[.galar]?.owned, byRegion[.paldea]?.owned],
                       [1, 1, 2, 3])
        XCTAssertEqual([byRegion[.kalos]?.shinyOwned, byRegion[.galar]?.shinyOwned], [0, 1])
        XCTAssertEqual([byRegion[.kalos]?.total, byRegion[.alola]?.total, byRegion[.galar]?.total, byRegion[.paldea]?.total],
                       [72, 88, 96, 120])
        XCTAssertEqual(byRegion[.unova]?.owned, 0)
    }

    func test_GivenOwnedRegionRanges_WhenChoosingKalosOrPaldea_ThenCellsAreExactlyThatRangeWithOwnedMarked() {
        let store = makeStore([entry(650, "Chespin"), entry(721, "Volcanion"), entry(722, "Rowlet"), entry(1025, "Pecharunt")])
        let kalos = store.dexCells(query: "", ownership: .all, type: nil, shinyOnly: false, region: .kalos, sort: .numberAsc)
        XCTAssertEqual(numbers(kalos), Array(650...721))
        XCTAssertEqual(kalos.filter(\.isOwned).map(\.number), [650, 721])
        let paldea = store.dexCells(query: "", ownership: .all, type: nil, shinyOnly: false, region: .paldea, sort: .numberAsc)
        XCTAssertEqual(numbers(paldea), Array(906...1025))
        XCTAssertEqual(paldea.filter(\.isOwned).map(\.number), [1025])
        XCTAssertEqual(paldea.last, .owned(id: 1025, collectionID: "1025", isShiny: false))
    }

    func test_GivenKalosCompletelyOwned_WhenReadingBadges_ThenKalosBadgeIsEarnedButNationalIsNot() {
        let owned = PokedexRegion.kalos.dexRange.map { (id: $0, isShiny: false) }
        let badges = DexProgress.earnedBadges(owned: owned, unownFormsCollected: 0)
        XCTAssertEqual(badges, [.region(.kalos)])
    }

    func test_GivenEveryRegionLanguagePair_WhenNamingTheNineRegionChips_ThenNonEmptyAndDistinctPerLanguage() {
        for language in AppLanguage.allCases {
            let names = PokedexRegion.allCases.map { L(language).regionName($0) }
            XCTAssertTrue(names.allSatisfy { !$0.isEmpty }, "\(language)")
            XCTAssertEqual(Set(names).count, 9, "\(language): \(names)")
        }
        for region in [PokedexRegion.kalos, .alola, .galar, .paldea] {
            let perLanguage = AppLanguage.allCases.map { L($0).regionName(region) }
            XCTAssertEqual(perLanguage.count, 8)
            XCTAssertTrue(perLanguage.allSatisfy { !$0.isEmpty }, "\(region)")
        }
    }

    func test_GivenKoreanEnglishAndJapanese_WhenNamingTheFourNewRegions_ThenTheOfficialNames() {
        XCTAssertEqual([PokedexRegion.kalos, .alola, .galar, .paldea].map { L(.ko).regionName($0) }, ["칼로스", "알로라", "가라르", "팔데아"])
        XCTAssertEqual([PokedexRegion.kalos, .alola, .galar, .paldea].map { L(.en).regionName($0) }, ["Kalos", "Alola", "Galar", "Paldea"])
        XCTAssertEqual([PokedexRegion.kalos, .alola, .galar, .paldea].map { L(.ja).regionName($0) }, ["カロス", "アローラ", "ガラル", "パルデア"])
    }

    // MARK: AC3 type table

    func test_GivenTypeTable_WhenReadingAll1025_ThenEachHasOneOrTwoDistinctKnownTypes() {
        XCTAssertEqual(SpeciesTypes.table.count, 1025)
        for number in 1...1025 {
            let types = SpeciesTypes.types(of: number)
            XCTAssertTrue((1...2).contains(types.count), "#\(number) has \(types.count) types")
            XCTAssertEqual(Set(types).count, types.count, "#\(number) repeats a type")
        }
        XCTAssertEqual(SpeciesTypes.types(of: 1026), [])
    }

    func test_GivenTypeTable_WhenReadingSamplesFromGen6To9_ThenTheirTypesMatchInApiOrder() {
        let samples: [(Int, [PokemonType])] = [
            (650, [.grass]), (658, [.water, .dark]), (700, [.fairy]), (721, [.fire, .water]),
            (778, [.ghost, .fairy]), (887, [.dragon, .ghost]), (906, [.grass]), (1000, [.steel, .ghost]),
            (1025, [.poison, .ghost]),
        ]
        for (number, types) in samples {
            XCTAssertEqual(SpeciesTypes.types(of: number), types, "#\(number)")
        }
    }

    func test_GivenOwned700_WhenTypeFairy_ThenOwned700IsThereAndFireDoesNotListIt() {
        let store = makeStore([entry(700, "Sylveon")])
        let fairy = store.dexCells(query: "", ownership: .owned, type: .fairy, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(fairy, [.owned(id: 700, collectionID: "700", isShiny: false)])
        let fire = store.dexCells(query: "", ownership: .owned, type: .fire, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertTrue(fire.isEmpty)
        let ghost = store.dexCells(query: "", ownership: .missing, type: .ghost, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertTrue(ghost.contains(.missing(number: 1025)), "#1025 is ghost as its second type")
        XCTAssertTrue(ghost.contains(.missing(number: 778)))
    }

    // MARK: AC4 hatch candidates

    func test_GivenNoCacheAndAWorkingProvider_WhenRequestingCandidates_ThenTheQueryUpperBoundIs1025() async throws {
        GraphQLStubProtocol.state.configure(.success([(650, 45), (700, 45)]))
        let client = PokeAPIClient(baseIndexFile: tempFile("base-index.json"))
        _ = try await client.baseSpeciesIndex()
        let requests = GraphQLStubProtocol.state.requests
        XCTAssertEqual(requests.count, 1)
        let query = try XCTUnwrap(requests.first.flatMap { body -> String? in
            (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["query"] as? String
        })
        XCTAssertTrue(query.contains("_lte: 1025"), query)
        XCTAssertFalse(query.contains("649"), query)
        XCTAssertTrue(query.contains("_is_null: true"), "still only the start of an evolution line: \(query)")
    }

    func test_GivenCandidatesWithOnly650_WhenTheEggHatches_ThenTheSpeciesIs650() async {
        let store = hatchStore(RangeIndexProvider(index: [BaseSpecies(id: 650, captureRate: 45)]))
        await hatch(store)
        XCTAssertEqual(store.state.active?.baseID, 650)
        XCTAssertEqual(store.state.active?.pathIDs, [650])
        XCTAssertEqual(store.state.active?.plannedPathIDs, [650, 651, 652])
    }

    func test_GivenCandidatesWithOnly1025_WhenTheEggHatches_ThenTheSpeciesIs1025() async {
        let store = hatchStore(RangeIndexProvider(index: [BaseSpecies(id: 1025, captureRate: 3)]))
        await hatch(store)
        XCTAssertEqual(store.state.active?.baseID, 1025)
    }

    func test_GivenCandidatesOf3And700And900_WhenManyEggsHatchWithDifferentSeeds_ThenOnlyThoseThreeAppearAndTheNewOnesDo() async {
        var seen = Set<Int>()
        for seed in 1...40 {
            let store = hatchStore(RangeIndexProvider(index: [BaseSpecies(id: 3, captureRate: 45),
                                                         BaseSpecies(id: 700, captureRate: 45),
                                                         BaseSpecies(id: 900, captureRate: 45)]), seed: UInt64(seed))
            await hatch(store)
            if let id = store.state.active?.baseID { seen.insert(id) }
        }
        XCTAssertEqual(seen, [3, 700, 900])
    }

    private func hatchStore(_ provider: some PokeProviding, seed: UInt64 = 7) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("range-hatch-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return CompanionStore(provider: provider, clock: { self.now }, fileURL: url, rng: SeededRNG(seed: seed))
    }

    private func hatch(_ store: CompanionStore) async {
        func feed(_ today: Int) {
            store.update(todayTokensByProvider: ["test": today], todayDate: "d1", monthTotal: 0,
                         burnTier: .idle, limitWarning: false, hasUsageData: true)
        }
        feed(0)
        feed(PokemonBalance.eggHatchThreshold)
        await store.hatchIfNeeded()
    }

    // MARK: AC5 / AC8 candidate cache

    /// The exact shape the pre-#42 code wrote: `BaseIndexSnapshot { fetchedAt: Date, entries: [BaseSpecies] }` encoded with a
    /// default JSONEncoder (Date = seconds since 2001-01-01, BaseSpecies keys `id` / `captureRate`). Fresh (an hour old), so
    /// the 30-day TTL is not what makes the client refetch.
    private func writeOldFormatCache(_ file: URL, ids: [(Int, Int)]) throws {
        let rows = ids.map { #"{"id":\#($0.0),"captureRate":\#($0.1)}"# }.joined(separator: ",")
        let fetchedAt = Date().timeIntervalSinceReferenceDate - 3600
        try Data(#"{"fetchedAt":\#(fetchedAt),"entries":[\#(rows)]}"#.utf8).write(to: file)
    }

    func test_GivenAnOldFormatCacheUpTo649_WhenRequestingCandidates_ThenTheProviderIsCalledOnceAndItsAnswerIsUsed() async throws {
        let file = tempFile("base-index.json")
        try writeOldFormatCache(file, ids: [(1, 45), (4, 45), (649, 3)])
        GraphQLStubProtocol.state.configure(.success([(650, 45), (700, 190)]))
        let client = PokeAPIClient(baseIndexFile: file)

        let first = try await client.baseSpeciesIndex()
        XCTAssertEqual(first.map(\.id), [650, 700])
        XCTAssertEqual(first.map(\.captureRate), [45, 190])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1)

        let second = try await client.baseSpeciesIndex()
        XCTAssertEqual(second.map(\.id), [650, 700])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1, "the second request must not call the provider again")
    }

    func test_GivenTheCacheWrittenByTheNewCode_WhenANewClientRequestsCandidates_ThenItUsesTheFileWithoutCallingTheProvider() async throws {
        let file = tempFile("base-index.json")
        try writeOldFormatCache(file, ids: [(7, 45)])
        GraphQLStubProtocol.state.configure(.success([(906, 45), (1000, 120), (1025, 3)]))
        _ = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1)

        GraphQLStubProtocol.state.setMode(.failing)   // a call now would fail: the file has to answer
        let again = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        XCTAssertEqual(again.map(\.id), [906, 1000, 1025])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1, "a cache from the new range is not refetched")
    }

    func test_GivenNoCacheFile_WhenRequestingTwiceFromTwoClients_ThenTheProviderIsCalledOnce() async throws {
        let file = tempFile("base-index.json")
        GraphQLStubProtocol.state.configure(.success([(650, 45)]))
        _ = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        let second = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        XCTAssertEqual(second.map(\.id), [650])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1)
    }

    func test_GivenAnOldCacheAndAFailingProvider_WhenRequestingCandidates_ThenTheOldCandidatesAreReturnedInsteadOfAnError() async throws {
        let file = tempFile("base-index.json")
        try writeOldFormatCache(file, ids: [(1, 45), (4, 45), (649, 3)])
        GraphQLStubProtocol.state.configure(.failing)
        let client = PokeAPIClient(baseIndexFile: file)

        let offline = try await client.baseSpeciesIndex()
        XCTAssertEqual(offline.map(\.id), [1, 4, 649])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1, "it tried the provider first")
    }

    func test_GivenOldCacheServedOffline_WhenTheProviderRecoversAndTheSameClientIsAskedAgain_ThenItFetchesTheNewCandidates() async throws {
        let file = tempFile("base-index.json")
        try writeOldFormatCache(file, ids: [(1, 45), (4, 45), (649, 3)])
        GraphQLStubProtocol.state.configure(.failing)
        let client = PokeAPIClient(baseIndexFile: file)
        _ = try await client.baseSpeciesIndex()

        GraphQLStubProtocol.state.setMode(.success([(650, 45), (887, 45)]))
        let recovered = try await client.baseSpeciesIndex()
        XCTAssertEqual(recovered.map(\.id), [650, 887])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 2)

        let settled = try await client.baseSpeciesIndex()
        XCTAssertEqual(settled.map(\.id), [650, 887])
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 2, "once refreshed, no more calls")
    }

    func test_GivenOldCandidatesFromAnOfflineClient_WhenTheEggHatches_ThenTheSpeciesComesFromTheOldCandidates() async throws {
        // The egg does not stall: the store gets the old cache's candidates through the real client while offline.
        let file = tempFile("base-index.json")
        try writeOldFormatCache(file, ids: [(1, 45)])
        GraphQLStubProtocol.state.configure(.failing)
        let candidates = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        let store = hatchStore(RangeIndexProvider(index: candidates))
        await hatch(store)
        XCTAssertEqual(store.state.active?.baseID, 1)
    }

    // MARK: AC6 sprites

    private func pngData(red: Bool = true) throws -> Data {
        let image = NSImage(size: NSSize(width: 96, height: 96))
        image.lockFocus()
        (red ? NSColor.red : NSColor.black).setFill()
        NSRect(x: 0, y: 0, width: 96, height: 96).fill()
        image.unlockFocus()
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
    }

    func test_GivenAGifThatFailsForEachOf650And700And1025_WhenRecoveringAnimationFrames_ThenTheGifIsRequestedAndTheStaticFallbackIsDrawn() async throws {
        for id in [650, 700, 1025] {
            SpriteStubProtocol.state.configure(png: try pngData())
            let directory = tempFile("sprites").deletingLastPathComponent().appendingPathComponent("sprites-\(id)")
            let store = SpriteStore(directory: directory)
            var fallback: NSImage?
            let frames = await SpriteLoader.recoveringAnimationFrames(
                speciesID: id, shiny: false, store: store,
                waitBeforeRetry: { _ in throw CancellationError() },
                onUnavailable: { fallback = await SpriteLoader.image(speciesID: id, store: store) })
            XCTAssertTrue(frames.isEmpty, "#\(id)")
            XCTAssertNotNil(fallback, "#\(id): the static sprite is drawn")
            let urls = SpriteStubProtocol.state.requests
            XCTAssertEqual(urls.first, SpriteStore.spriteURL(speciesID: id, animated: true, shiny: false), "#\(id)")
            XCTAssertTrue(urls.contains(SpriteStore.spriteURL(speciesID: id, animated: false, shiny: false)), "#\(id)")
            SpriteLoader.imageCache.removeAllObjects()
        }
    }

    func test_GivenGifAndStaticBothFailingFor700_WhenRecoveringAnimationFrames_ThenNothingCrashesAndNoImageIsReturned() async throws {
        SpriteStubProtocol.state.configure(png: Data(), pngFails: true)
        let store = SpriteStore(directory: tempFile("sprites").deletingLastPathComponent().appendingPathComponent("sprites-offline"))
        var fallback: NSImage? = NSImage(size: NSSize(width: 1, height: 1))
        let frames = await SpriteLoader.recoveringAnimationFrames(
            speciesID: 700, shiny: false, store: store,
            waitBeforeRetry: { _ in throw CancellationError() },
            onUnavailable: { fallback = await SpriteLoader.image(speciesID: 700, store: store) })
        XCTAssertTrue(frames.isEmpty)
        XCTAssertNil(fallback, "offline with nothing cached is a missing image (the view draws its egg), not a crash")
        XCTAssertEqual(SpriteStubProtocol.state.requests.first, SpriteStore.spriteURL(speciesID: 700, animated: true, shiny: false))
    }

    func test_GivenAFailingGifFor700_WhenTheAnimatedSpriteViewIsDrawn_ThenTheStaticSpriteIsOnScreen() async throws {
        SpriteStubProtocol.state.configure(png: try pngData())
        let directory = tempFile("sprites").deletingLastPathComponent().appendingPathComponent("sprites-view")
        let size = NSSize(width: 120, height: 120)
        let host = NSHostingView(rootView: SpriteView(speciesID: 700, size: 96, animated: true,
                                                      spriteStore: SpriteStore(directory: directory))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        addTeardownBlock { @MainActor in
            window.close()
            SpriteLoader.imageCache.removeAllObjects()
        }
        let deadline = ContinuousClock.now + .seconds(5)
        var red = 0
        while red < 2000, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            red = try redPixels(host)
        }
        XCTAssertGreaterThanOrEqual(red, 2000, "the static sprite of #700 is drawn")
        XCTAssertTrue(SpriteStubProtocol.state.requests.contains(SpriteStore.spriteURL(speciesID: 700, animated: true, shiny: false)),
                      "the animated sprite was requested first")
    }

    private func redPixels(_ host: NSView) throws -> Int {
        host.layoutSubtreeIfNeeded()
        let raw = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: raw)
        let png = try XCTUnwrap(raw.representation(using: .png, properties: [:]))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.redComponent > 0.8, c.greenComponent < 0.45, c.blueComponent < 0.3 { count += 1 }
            }
        }
        return count
    }

    func test_GivenTheSpriteRange_WhenAskingWhichNumbersHaveAnAnimatedSprite_ThenExactly1To1025() {
        XCTAssertEqual(PokemonAssets.animatedSpeciesIDs, PokedexRegion.nationalRange)
        for id in [1, 649, 650, 716, 722, 810, 906, 1025] { XCTAssertTrue(PokemonAssets.hasAnimatedSprite(speciesID: id), "#\(id)") }
        for id in [0, -1, 1026] { XCTAssertFalse(PokemonAssets.hasAnimatedSprite(speciesID: id), "#\(id)") }
    }

    /// An evolution line that runs into Gen 6+ keeps its late forms now: Chespin (#650) -> Quilladin -> Chesnaught.
    func test_GivenALineThatRunsIntoGen6_WhenBuildingTheEvoLine_ThenItKeepsAllThreeForms() {
        let line = EvoLine(baseID: 650, tree: EvoNode(speciesID: 650, children: [
            EvoNode(speciesID: 651, children: [EvoNode(speciesID: 652, children: [])])]), rarity: .common, names: [:])
        XCTAssertEqual(line.totalForms, 3)
        XCTAssertEqual(line.tree.finalIDs, [652])
        let beyond = EvoLine(baseID: 1025, tree: EvoNode(speciesID: 1025, children: [EvoNode(speciesID: 1026, children: [])]),
                             rarity: .legendary, names: [:])
        XCTAssertEqual(beyond.tree.finalIDs, [1025], "a number past the range is still cut off")
    }

    // MARK: Large sprites (fit by the long side)

    func test_GivenSpritesLargerThan96px_WhenFittingThemIntoACell_ThenTheLongSideTouchesTheBoxAndRatioStays() {
        func fit(_ w: CGFloat, _ h: CGFloat, box: CGFloat) -> CGSize {
            SpriteView.imageSize(for: NSImage(size: NSSize(width: w, height: h)), box: box)
        }
        let wide = fit(160, 120, box: 96)
        XCTAssertEqual(wide.width, 96, accuracy: 0.001)
        XCTAssertEqual(wide.height, 72, accuracy: 0.001)
        let tall = fit(100, 200, box: 96)
        XCTAssertEqual(tall.height, 96, accuracy: 0.001)
        XCTAssertEqual(tall.width, 48, accuracy: 0.001)
        let cell = fit(300, 150, box: 40)
        XCTAssertEqual(cell.width, 40, accuracy: 0.001)
        XCTAssertEqual(cell.height, 20, accuracy: 0.001)
    }

    // MARK: AC7 completion record

    private func legacySave(ownedRange: ClosedRange<Int>, notified: [String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("range-save-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let chain = ownedRange.map(String.init).joined(separator: ",")
        let keys = notified.map { "\"\($0)\"" }.joined(separator: ",")
        let json = "{\"installBaselineSet\":true,\"lastDate\":\"d\","
            + "\"dex\":[{\"baseID\":\(ownedRange.lowerBound),\"finalID\":\(ownedRange.upperBound),"
            + "\"chainOrder\":[\(chain)],\"rarity\":\"common\"}],"
            + "\"dexCompletionsSeeded\":true,\"notifiedDexCompletions\":[\(keys)]}"
        try Data(json.utf8).write(to: url)
        return url
    }

    private let gen1to5Record = ["national", "region.kanto", "region.johto", "region.hoenn", "region.sinnoh", "region.unova"]

    func test_GivenASaveWithTheGen1To5CompletionRecord_WhenOpened_ThenTheRecordIsKeptAndNoAllSpeciesRecordAppears() throws {
        let url = try legacySave(ownedRange: 1...649, notified: gen1to5Record)
        let store = CompanionStore(provider: OfflineProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertEqual(store.state.notifiedDexCompletions, Set(gen1to5Record), "the record survives the load")
        XCTAssertFalse(store.earnedDexBadges.contains(.national), "649 of 1025 is not the full dex")
        XCTAssertFalse(store.earnedDexBadges.contains(.nationalShiny))
        XCTAssertTrue(store.earnedDexBadges.contains(.region(.unova)), "Gen 5 itself is still complete")
        XCTAssertEqual(store.nationalDexProgress.owned, 649)
        XCTAssertEqual(store.nationalDexProgress.total, 1025)
        XCTAssertNotEqual(DexBadge.national.notificationKey, "national",
                          "the all-species badge must not share the key the Gen 1-5 record already uses")

        store.checkDexCompletions()
        XCTAssertEqual(store.state.notifiedDexCompletions, Set(gen1to5Record),
                       "nothing is announced or added: the old medal is not promoted to the full one")
    }

    func test_GivenASaveWithOnlyTheGen1To5RecordButAll1025Owned_WhenChecked_ThenTheFullRecordIsAddedBesideTheOldOne() throws {
        let url = try legacySave(ownedRange: 1...1025, notified: gen1to5Record)
        let store = CompanionStore(provider: OfflineProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 1))
        XCTAssertTrue(store.earnedDexBadges.contains(.national))
        store.checkDexCompletions()
        let record = store.state.notifiedDexCompletions
        XCTAssertTrue(record.contains("national"), "the old record is still there")
        XCTAssertTrue(record.contains(DexBadge.national.notificationKey), "the full completion is announced separately")
        XCTAssertNotEqual(DexBadge.national.notificationKey, "national")
        for region in ["kalos", "alola", "galar", "paldea"] { XCTAssertTrue(record.contains("region.\(region)"), region) }
    }

    func test_GivenOwned1To1025ButNoRecordYet_WhenComparedWith1To649_ThenOnlyTheFullDexEarnsTheNationalBadge() {
        let gen5 = (1...649).map { (id: $0, isShiny: false) }
        let all = (1...1025).map { (id: $0, isShiny: false) }
        XCTAssertFalse(DexProgress.earnedBadges(owned: gen5, unownFormsCollected: 0).contains(.national))
        XCTAssertTrue(DexProgress.earnedBadges(owned: all, unownFormsCollected: 0).contains(.national))
        XCTAssertEqual(DexProgress.earnedBadges(owned: all, unownFormsCollected: 0).filter {
            if case .region = $0 { return true } else { return false } }.count, 9)
    }

    func test_GivenTheNationalCompletionTexts_WhenReadInEveryLanguage_ThenNoneStillSaysGen1To5AndEachLanguageDiffers() {
        let standaloneFive = try! NSRegularExpression(pattern: "(?<![0-9])5(?![0-9])")
        func mentionsFive(_ text: String) -> Bool {
            standaloneFive.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        var bodies = Set<String>()
        for language in AppLanguage.allCases {
            let body = L(language).notifDexNationalCompleteBody
            XCTAssertFalse(body.isEmpty, "\(language)")
            XCTAssertFalse(mentionsFive(body), "\(language): \(body)")
            XCTAssertFalse(mentionsFive(L(language).notifDexNationalCompleteTitle), "\(language)")
            XCTAssertFalse(mentionsFive(L(language).dexBadgeLabel(.national)), "\(language)")
            bodies.insert(body)
        }
        XCTAssertEqual(bodies.count, 8)
    }

    // MARK: AC6 sprites without a front GIF (404) are not retried

    private func gifFixture() throws -> Data {
        func pixels(_ red: CGFloat, _ green: CGFloat) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: red, green: green, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            return try XCTUnwrap(context.makeImage())
        }
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
        for (red, green) in [(CGFloat(1), CGFloat(0)), (CGFloat(0), CGFloat(1))] {
            CGImageDestinationAddImage(destination, try pixels(red, green),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private final class Waits: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Duration] = []
        func add(_ d: Duration) -> Int { lock.withLock { values.append(d); return values.count } }
        var all: [Duration] { lock.withLock { values } }
    }

    /// Runs the production recovery loop. Backoff sleeps return at once (the clock "advances" past every interval) and are
    /// recorded; after 6 waits (2+4+8+16+30+30 s) the loop is cancelled so a runaway retry ends the test instead of hanging.
    private func recover(_ id: Int, shiny: Bool, waits: Waits) async -> (frames: Int, fallback: NSImage?, fallbackCalls: Int) {
        let store = SpriteStore(directory: tempFile("sprites").deletingLastPathComponent().appendingPathComponent("sprites-\(UUID())"))
        var fallback: NSImage?
        var calls = 0
        let frames = await SpriteLoader.recoveringAnimationFrames(
            speciesID: id, shiny: shiny, store: store,
            waitBeforeRetry: { d in if waits.add(d) >= 6 { throw CancellationError() } },
            onUnavailable: { calls += 1; fallback = await SpriteLoader.image(speciesID: id, shiny: shiny, store: store) })
        SpriteLoader.imageCache.removeAllObjects()
        return (frames.count, fallback, calls)
    }

    private func gifRequests(_ id: Int, shiny: Bool? = nil) -> Int {
        SpriteStubProtocol.state.requests.filter {
            $0.pathExtension == "gif" && $0.lastPathComponent == "\(id).gif" && (shiny == nil || $0.path.contains("/shiny/") == shiny)
        }.count
    }

    func test_GivenTheFrontGifOf716Is404AndTheStaticExists_WhenTheAnimatedSpriteIsRequestedAndTimePassesPastTheBackoff_ThenTheStaticSpriteIsShownAndTheGifWasRequestedOnce() async throws {
        SpriteStubProtocol.state.configure(png: try pngData(), gifPlan: { _, _ in .status(404) })
        let waits = Waits()
        let result = await recover(716, shiny: false, waits: waits)
        XCTAssertEqual(result.frames, 0)
        XCTAssertNotNil(result.fallback, "the static sprite of #716 is shown")
        XCTAssertEqual(result.fallbackCalls, 1)
        XCTAssertEqual(gifRequests(716), 1, "a 404 front GIF is final: no retry")
        XCTAssertEqual(waits.all, [], "no backoff wait for a sprite the server says does not exist")
    }

    func test_GivenTheShinyAndPlainFrontGifsOf716Are404_WhenTheShinyAnimatedSpriteIsRequestedAndTimePasses_ThenTheStaticSpriteIsShownAndEachGifWasRequestedOnce() async throws {
        SpriteStubProtocol.state.configure(png: try pngData(), gifPlan: { _, _ in .status(404) })
        let waits = Waits()
        let result = await recover(716, shiny: true, waits: waits)
        XCTAssertEqual(result.frames, 0)
        XCTAssertNotNil(result.fallback, "the static (shiny) sprite of #716 is shown")
        XCTAssertEqual(gifRequests(716, shiny: true), 1)
        XCTAssertEqual(gifRequests(716, shiny: false), 1)
        XCTAssertEqual(waits.all, [], "no backoff wait")
    }

    func test_GivenOnlyTheShinyFrontGifOf716Is404AndThePlainOneExists_WhenTheShinyAnimatedSpriteIsRequested_ThenThePlainGifPlaysWithoutWaiting() async throws {
        let gif = try gifFixture()
        SpriteStubProtocol.state.configure(png: try pngData(), gifPlan: { url, _ in
            url.path.contains("/shiny/") ? .status(404) : .gif(gif)
        })
        let waits = Waits()
        let result = await recover(716, shiny: true, waits: waits)
        XCTAssertEqual(result.frames, 2)
        XCTAssertEqual(result.fallbackCalls, 0)
        XCTAssertEqual(waits.all, [])
        XCTAssertEqual(gifRequests(716, shiny: true), 1)
    }

    func test_GivenTheGifOf700FailsOnceWithHttp500_WhenRecoveringAnimationFrames_ThenItIsRetriedAfterTwoSecondsAndTheGifPlays() async throws {
        let gif = try gifFixture()
        SpriteStubProtocol.state.configure(png: try pngData(), gifPlan: { _, attempt in attempt == 0 ? .status(500) : .gif(gif) })
        let waits = Waits()
        let result = await recover(700, shiny: false, waits: waits)
        XCTAssertEqual(result.frames, 2, "a transient server error still recovers")
        XCTAssertEqual(result.fallbackCalls, 1)
        XCTAssertEqual(gifRequests(700), 2)
        XCTAssertEqual(waits.all, [.seconds(2)])
    }

    func test_GivenTheGifOf700TimesOutTwice_WhenRecoveringAnimationFrames_ThenItIsRetriedWithGrowingBackoffAndTheGifPlays() async throws {
        let gif = try gifFixture()
        SpriteStubProtocol.state.configure(png: try pngData(), gifPlan: { _, attempt in attempt < 2 ? .fail : .gif(gif) })
        let waits = Waits()
        let result = await recover(700, shiny: false, waits: waits)
        XCTAssertEqual(result.frames, 2)
        XCTAssertEqual(gifRequests(700), 3)
        XCTAssertEqual(waits.all, [.seconds(2), .seconds(4)])
    }

    // MARK: AC4 REST index fallback

    private func restFallbackClient() -> (PokeAPIClient, URL) {
        let file = tempFile("base-index.json")
        GraphQLStubProtocol.state.configure(.failing)
        return (PokeAPIClient(baseIndexFile: file), file)
    }

    /// Rule pinned: the REST build covers #1...1025 (every id is requested) and, when no request failed, the result is written
    /// with the current-range marker, so a later client uses the file without asking GraphQL or REST again.
    func test_GivenGraphQLDownAndEveryRestSpeciesAnswers_WhenTheRestIndexIsBuilt_ThenItCoversUpTo1025AndALaterClientUsesTheFile() async throws {
        RESTStubProtocol.state.configure(evolved: [2, 3])
        let (client, file) = restFallbackClient()
        await client.buildBaseIndexViaREST()
        let index = try await client.baseSpeciesIndex()
        let ids = index.map(\.id)
        XCTAssertEqual(ids.max(), 1025, "species above 649 are candidates")
        XCTAssertTrue(ids.contains(650))
        XCTAssertEqual(index.first { $0.id == 1025 }?.captureRate, 3)
        XCTAssertFalse(ids.contains(2), "an evolved species is not a candidate")
        XCTAssertFalse(ids.contains(132), "Ditto stays out of the pool")
        XCTAssertEqual(ids.count, 1025 - 2 - 1)
        let requestsAfterBuild = RESTStubProtocol.state.requested.count
        XCTAssertEqual(Set(RESTStubProtocol.state.requested).max(), 1025)

        let later = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        XCTAssertEqual(later.map(\.id), ids, "the complete REST index was written with the current marker")
        XCTAssertEqual(RESTStubProtocol.state.requested.count, requestsAfterBuild)
    }

    /// Rule pinned: a REST-built index is written with the current-range marker only when no species request failed
    /// (a nil "evolved" answer is not a failure, a thrown error is). A partial build (here #700...705 failed, 1019 bases
    /// answered, well above the old 150 floor) is still used for the rest of this session, but a later client does not
    /// trust the file: it asks GraphQL again.
    func test_GivenGraphQLDownAndSomeRestBatchesFail_WhenTheRestIndexIsBuilt_ThenThisSessionHatchesFromItAndALaterClientRefetches() async throws {
        RESTStubProtocol.state.configure(failing: Set(700...705), evolved: [2, 3])
        let (client, file) = restFallbackClient()
        await client.buildBaseIndexViaREST()
        let session = try await client.baseSpeciesIndex()
        XCTAssertTrue(session.map(\.id).contains(650), "hatching works this session")
        XCTAssertTrue(session.map(\.id).contains(1025))
        XCTAssertFalse(session.map(\.id).contains(702), "a failed species is not invented")

        GraphQLStubProtocol.state.configure(.success([(800, 45), (900, 190)]))
        let later = try await PokeAPIClient(baseIndexFile: file).baseSpeciesIndex()
        XCTAssertEqual(later.map(\.id), [800, 900], "the partial file is not trusted as a complete 1025 index")
        XCTAssertEqual(GraphQLStubProtocol.state.requests.count, 1)
    }

    // MARK: No 649 as a range bound (source scan)

    /// Rule: in the non-comment lines of every `Sources/**/*.swift`, the literal `649` must not be a range bound. A line
    /// is flagged when `649` is an operand of `...`, `..<`, `<`, `<=`, `>`, `>=`, `≤`, or follows `_lte`/`_lt`/`upperBound`.
    /// Data keyed by 649 (`649: [...]` in the type table and form table, `[351, 479, 646, 649]`) is not a bound, so it passes.
    /// A trailing `// ...` comment is removed before matching, so explanations that mention 649 do not count.
    func test_GivenTheSources_WhenSearchingFor649AsARangeBound_ThenNoLineUsesItThatWay() throws {
        let bound = try NSRegularExpression(pattern:
            #"(\.\.[.<]\s*649(?![0-9])|(?<![0-9])649\s*\.\.[.<]|[<>]=?\s*649(?![0-9])|(?<![0-9])649\s*[<>]|≤\s*649(?![0-9])|(_lte|_lt|upperBound)\W{0,6}649(?![0-9]))"#)
        let sources = repoRoot.appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 50, "the scan must find the sources")
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, raw) in text.components(separatedBy: "\n").enumerated() {
                var line = raw
                if let comment = line.range(of: #"(^|\s)//.*$"#, options: .regularExpression) { line.removeSubrange(comment) }
                if bound.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    offenders.append("\(file.lastPathComponent):\(index + 1): \(raw.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertEqual(offenders, [], "649 still marks the end of a range")
    }

    // MARK: Hosting and OCR

    private func mount(dex: [DexEntry]) throws -> (NSView, PopoverNavigation) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("range-view-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = dex
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: OfflineProvider(), fileURL: file)
        let spriteDir = FileManager.default.temporaryDirectory.appendingPathComponent("range-view-sprites-\(UUID())")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: spriteDir) }
        for number in 1...16 {
            try Data("not a png".utf8).write(to: spriteDir.appendingPathComponent(
                SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png"))
        }
        let navigation = PopoverNavigation()
        navigation.tab = .collection

        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let hosting = NSHostingView(rootView: CollectionView(store: store, navigation: navigation, spriteStore: SpriteStore(directory: spriteDir))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .environment(\.colorScheme, .light))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.orderFront(nil)
        addTeardownBlock { @MainActor in
            window.close()
            SpriteLoader.imageCache.removeAllObjects()
        }
        return (hosting, navigation)
    }

    /// Recognized text, as Vision's top readings per observation. Spaces and thousands separators are stripped
    /// ("1,023" reads as "1023"), because the UI draws "1,025" and OCR may or may not keep the comma.
    private struct Seen {
        let readings: [[String]]
        func contains(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").contains(text) } }
        }
        /// First candidate only, for absence checks (lower candidates are partial misreads).
        func containsTop(_ text: String) -> Bool {
            readings.contains { $0.first?.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").contains(text) == true }
        }
    }

    private func read(_ host: NSView) throws -> Seen {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
        return Seen(readings: results.map { $0.topCandidates(10).map(\.string) })
    }

    private func waitUntil(_ what: String, in host: NSView, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: (Seen) -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        var seen = Seen(readings: [])
        repeat {
            seen = try read(host)
            if condition(seen) { return }
            try await Task.sleep(for: .milliseconds(50))
        } while ContinuousClock.now < deadline
        XCTFail("Timed out waiting for: \(what). Seen: \(seen.readings)", file: file, line: line)
    }
}
