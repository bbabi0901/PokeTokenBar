import Network
import XCTest
@testable import PokeTokenBar

/// Unit tests for the local network denial plumbing the scenarios do not reach (#109).
@MainActor
final class TradePermissionUnitTests: XCTestCase {
    private final class Fake: TradeTransport {
        let kind: TradeTransportKind
        var onPeersChanged: (([TradePeer]) -> Void)?
        var onIncoming: ((TradeIncomingRequest) -> Void)?
        var onLocalNetworkDenied: ((Bool) -> Void)?
        init(_ kind: TradeTransportKind) { self.kind = kind }
        func start() {}
        func stop() {}
        func connect(to peer: TradePeer) async throws -> any TradeChannel { throw TradeNearbyError.connectionFailed }
    }
    /// A transport that does not override the default (like Multipeer).
    private final class Silent: TradeTransport {
        let kind = TradeTransportKind.multipeer
        var onPeersChanged: (([TradePeer]) -> Void)?
        var onIncoming: ((TradeIncomingRequest) -> Void)?
        func start() {}
        func stop() {}
        func connect(to peer: TradePeer) async throws -> any TradeChannel { throw TradeNearbyError.connectionFailed }
    }

    func test_Given_TwoTransports_When_OneDeniesAndLaterBothAreFine_Then_NearbyReportsOnlyChanges() {
        let a = Fake(.network), b = Fake(.multipeer)
        let nearby = TradeNearby(deviceID: "me", transports: [a, b])
        var reports: [Bool] = []
        nearby.onLocalNetworkDenied = { reports.append($0) }
        a.onLocalNetworkDenied?(false)
        XCTAssertEqual(reports, [], "ready alone is not a change")
        a.onLocalNetworkDenied?(true)
        b.onLocalNetworkDenied?(true)
        XCTAssertEqual(reports, [true], "a second denial is not a change")
        a.onLocalNetworkDenied?(false)
        XCTAssertEqual(reports, [true], "still denied by the other")
        b.onLocalNetworkDenied?(false)
        XCTAssertEqual(reports, [true, false])
    }

    func test_Given_ADenialReported_When_NearbyStopsAndTheNextStartDeniesAgain_Then_ItIsReportedAgain() {
        let a = Fake(.network)
        let nearby = TradeNearby(deviceID: "me", transports: [a])
        var reports: [Bool] = []
        nearby.onLocalNetworkDenied = { reports.append($0) }
        a.onLocalNetworkDenied?(true)
        nearby.stop()
        a.onLocalNetworkDenied?(true)
        XCTAssertEqual(reports, [true, true])
    }

    func test_Given_ATransportWithoutTheSignal_When_ItsHandlerIsSet_Then_NothingIsStoredOrReported() {
        let s = Silent()
        let nearby = TradeNearby(deviceID: "me", transports: [s])
        nearby.onLocalNetworkDenied = { _ in XCTFail() }
        XCTAssertNil(s.onLocalNetworkDenied)
    }

    func test_Given_TheListenerAndTheBrowser_When_TheyDenyAndRecoverInTurn_Then_TheTransportReportsTheCombinedState() {
        let t = TradeNetworkTransport(deviceID: "me", displayName: "Me", readyTimeout: .seconds(1))
        var reports: [Bool] = []
        t.onLocalNetworkDenied = { reports.append($0) }
        t.setDenied(listener: true)
        t.setDenied(browser: true)
        t.setDenied(listener: false)
        XCTAssertEqual(reports, [true], "the browser still denies")
        t.setDenied(browser: false)
        XCTAssertEqual(reports, [true, false])
        t.setDenied(browser: false)
        XCTAssertEqual(reports, [true, false], "no change, no report")
    }

    func test_Given_ADeniedListenerAndBrowser_When_EachIsClearedOnFailureInTurn_Then_TheNoticeClearsOnlyWhenNeitherDenies() {
        let t = TradeNetworkTransport(deviceID: "me", displayName: "Me", readyTimeout: .seconds(1))
        var reports: [Bool] = []
        t.onLocalNetworkDenied = { reports.append($0) }
        t.setDenied(listener: true)
        t.setDenied(listener: false)   // what the listener's .failed cleanup does
        XCTAssertEqual(reports, [true, false], "a failed denied listener clears the notice when the browser is fine")
        t.setDenied(browser: true)
        t.setDenied(listener: true)
        t.setDenied(browser: false)    // the browser's .failed cleanup
        XCTAssertEqual(reports, [true, false, true], "the listener still denies")
        t.setDenied(listener: false)
        XCTAssertEqual(reports, [true, false, true, false])
    }

    func test_Given_ADenialThenStop_When_TheNextStartDeniesAgain_Then_ItIsReportedAgain() {
        let t = TradeNetworkTransport(deviceID: "me", displayName: "Me", readyTimeout: .seconds(1))
        var reports: [Bool] = []
        t.onLocalNetworkDenied = { reports.append($0) }
        t.setDenied(listener: true)
        t.stop()
        t.setDenied(browser: true)
        XCTAssertEqual(reports, [true, true], "stop() forgot the first denial, so the second is a change")
    }

    func test_Given_ABrowserDenialThenStop_When_TheNextStartDeniesAgain_Then_ItIsReportedAgain() {
        let t = TradeNetworkTransport(deviceID: "me", displayName: "Me", readyTimeout: .seconds(1))
        var reports: [Bool] = []
        t.onLocalNetworkDenied = { reports.append($0) }
        t.setDenied(browser: true)
        t.stop()
        t.setDenied(browser: true)
        XCTAssertEqual(reports, [true, true], "stop() forgot the browser's denial too")
    }

    func test_Given_EveryListenerAndBrowserState_When_MappedToTheDenialFlag_Then_OnlyPolicyDeniedWaitingTurnsItOnAndReadyOrFailedTurnsItOff() {
        let policy = NWError.dns(-65570), otherDNS = NWError.dns(-65537), posix = NWError.posix(.EPERM)
        XCTAssertEqual(TradeNetworkTransport.deniedChange(listener: .waiting(policy)), true)
        XCTAssertNil(TradeNetworkTransport.deniedChange(listener: .waiting(otherDNS)))
        XCTAssertNil(TradeNetworkTransport.deniedChange(listener: .waiting(posix)))
        XCTAssertEqual(TradeNetworkTransport.deniedChange(listener: .ready), false)
        XCTAssertEqual(TradeNetworkTransport.deniedChange(listener: .failed(policy)), false)
        XCTAssertEqual(TradeNetworkTransport.deniedChange(listener: .failed(posix)), false)
        XCTAssertNil(TradeNetworkTransport.deniedChange(listener: .setup))
        XCTAssertNil(TradeNetworkTransport.deniedChange(listener: .cancelled))
        XCTAssertEqual(TradeNetworkTransport.deniedChange(browser: .waiting(policy)), true)
        XCTAssertNil(TradeNetworkTransport.deniedChange(browser: .waiting(otherDNS)))
        XCTAssertNil(TradeNetworkTransport.deniedChange(browser: .waiting(posix)))
        XCTAssertEqual(TradeNetworkTransport.deniedChange(browser: .ready), false)
        XCTAssertEqual(TradeNetworkTransport.deniedChange(browser: .failed(policy)), false)
        XCTAssertEqual(TradeNetworkTransport.deniedChange(browser: .failed(posix)), false)
        XCTAssertNil(TradeNetworkTransport.deniedChange(browser: .setup))
        XCTAssertNil(TradeNetworkTransport.deniedChange(browser: .cancelled))
    }

    func test_Given_TheNavigation_When_TheTradeScreenOpensAndClosesAndReopensSameModel_Then_TheCallbackFiresOnlyOnFlips() throws {
        let nav = PopoverNavigation()
        var flips: [Bool] = []
        nav.onKeepsOpenChange = { flips.append($0) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("s.json")
        var state = CompanionState(); state.boxes = [Box()]
        try JSONEncoder().encode(state).write(to: file)
        let suite = "perm-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        struct P: PokeProviding {
            func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
            func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
            func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
        }
        let store = CompanionStore(provider: P(), clock: { Date(timeIntervalSince1970: 1) }, fileURL: file, rng: SeededRNG(seed: 1), dittoDisguiseRollingEnabled: false, defaults: defaults)
        let model = TradeScreenModel(store: store, nearby: TradeNearby(deviceID: "me", transports: [Fake(.network)]))
        nav.openTrade(model)
        nav.openTrade(model)
        XCTAssertEqual(flips, [true], "opening over an open screen is not a flip")
        nav.closeTrade()
        nav.closeTrade()
        XCTAssertEqual(flips, [true, false])
    }
}
