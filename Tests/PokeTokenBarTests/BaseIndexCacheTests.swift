import XCTest
@testable import PokeTokenBar

/// Stands in for graphql.pokeapi.co: always fails offline, counting the calls.
private final class OfflineGraphQLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var calls = 0
    static var callCount: Int { lock.withLock { calls } }
    static func reset() { lock.withLock { calls = 0 } }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "graphql.pokeapi.co" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.withLock { Self.calls += 1 }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}

/// Branches of the candidate cache that the #42 scenarios do not reach.
final class BaseIndexCacheTests: XCTestCase {
    override func setUp() {
        super.setUp()
        OfflineGraphQLProtocol.reset()
        URLProtocol.registerClass(OfflineCatchAllProtocol.self)   // anything the stub does not claim fails locally
        URLProtocol.registerClass(OfflineGraphQLProtocol.self)
        AppEnv.allowLiveFetchForTesting = true   // keep exercising the real request path against the offline stub
    }
    override func tearDown() {
        AppEnv.allowLiveFetchForTesting = false
        URLProtocol.unregisterClass(OfflineGraphQLProtocol.self)
        URLProtocol.unregisterClass(OfflineCatchAllProtocol.self)
        super.tearDown()
    }

    /// A cache written for the current range but past its 30-day TTL: offline it is still served, and (unlike a cache from
    /// another range) it is kept in memory, so the next call does not hit the network again.
    func testStaleCacheOfTheCurrentRangeIsServedOfflineAndPinnedInMemory() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("base-index-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("base-index.json")
        let fortyDaysAgo = Date().addingTimeInterval(-40 * 86400).timeIntervalSinceReferenceDate
        let json = #"{"fetchedAt":\#(fortyDaysAgo),"entries":[{"id":906,"captureRate":45}],"maxID":\#(PokedexRegion.nationalRange.upperBound)}"#
        try Data(json.utf8).write(to: file)

        let client = PokeAPIClient(baseIndexFile: file)
        let first = try await client.baseSpeciesIndex()
        XCTAssertEqual(first.map(\.id), [906])
        XCTAssertEqual(OfflineGraphQLProtocol.callCount, 1, "stale: it tried the network first")
        let second = try await client.baseSpeciesIndex()
        XCTAssertEqual(second.map(\.id), [906])
        XCTAssertEqual(OfflineGraphQLProtocol.callCount, 1, "pinned: no second network call")
    }
}
