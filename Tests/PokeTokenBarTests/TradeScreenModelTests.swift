import XCTest
@testable import PokeTokenBar

/// Unit tests for the trade screen's branches the scenario tests do not reach (#102). Temp save, fake transport, no network.
@MainActor
final class TradeScreenModelTests: XCTestCase {
    private struct NoProvider: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    private final class Transport: TradeTransport {
        let kind = TradeTransportKind.network
        var onPeersChanged: (([TradePeer]) -> Void)?
        var onIncoming: ((TradeIncomingRequest) -> Void)?
        func start() {}
        func stop() {}
        var connects = 0
        /// When set, `connect` waits for it, then hands out this channel (ignoring cancellation, like a real one that was already up).
        var gate: Gate?
        func connect(to peer: TradePeer) async throws -> any TradeChannel {
            connects += 1
            guard let gate else { throw TradeNearbyError.connectionFailed }
            while !gate.open { try? await Task.sleep(for: .milliseconds(2)) }
            return gate.channel
        }
    }

    @MainActor private final class Stub: TradeChannel {
        var onReceive: ((Data) async -> Void)?
        var onDisconnect: (() async -> Void)?
        var closes = 0
        func send(_ data: Data) {}
        func close() { closes += 1 }
    }
    @MainActor private final class Gate { var open = false; let channel = Stub() }

    private func make() throws -> (TradeScreenModel, Transport, CompanionStore) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let suite = "trade-model-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: NoProvider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                                   fileURL: dir.appendingPathComponent("companion-state.json"), rng: SeededRNG(seed: 1),
                                   dittoDisguiseRollingEnabled: false, defaults: defaults)
        let transport = Transport()
        let nearby = TradeNearby(deviceID: "me", displayName: "Me", transports: [transport])
        return (TradeScreenModel(store: store, nearby: nearby), transport, store)
    }

    private func request(from name: String, declined: Box) -> TradeIncomingRequest {
        TradeIncomingRequest(peer: TradePeer(deviceID: name, displayName: name), accept: { throw TradeNearbyError.connectionFailed },
                             decline: { declined.count += 1 })
    }
    private final class Box { var count = 0 }

    func test_Given_AnOpenLobby_When_TwoRequestsArriveOneAfterTheOther_Then_TheFirstIsShownAndTheSecondIsDeclined() throws {
        let (model, transport, _) = try make()
        model.open()
        let first = Box(), second = Box()
        transport.onIncoming?(request(from: "A", declined: first))
        transport.onIncoming?(request(from: "B", declined: second))
        XCTAssertEqual(model.phase, .incoming(TradePeer(deviceID: "A", displayName: "A")))
        XCTAssertEqual(first.count, 0)
        XCTAssertEqual(second.count, 1)
    }

    func test_Given_AnIncomingRequest_When_TheScreenIsClosed_Then_ItIsDeclinedAndTheLobbyIsReset() throws {
        let (model, transport, _) = try make()
        model.open()
        let declined = Box()
        transport.onIncoming?(request(from: "A", declined: declined))
        model.close()
        XCTAssertEqual(declined.count, 1)
        XCTAssertEqual(model.phase, .lobby)
    }

    func test_Given_AClosedScreen_When_ARequestArrives_Then_ItIsDeclined() throws {
        let (model, transport, _) = try make()
        model.open()
        model.close()
        let declined = Box()
        transport.onIncoming?(request(from: "A", declined: declined))
        XCTAssertEqual(declined.count, 1, "closed: the nearby handler is gone")
        XCTAssertEqual(model.phase, .lobby)
    }

    func test_Given_AJournal_When_ClearIsAskedAndThenWithdrawn_Then_NothingIsClearedAndAskingWithoutARecordDoesNothing() throws {
        let (model, _, store) = try make()
        model.askClearPendingTrade()
        XCTAssertFalse(model.isConfirmingClear, "no record, nothing to ask")
        store.beginPendingTrade(PendingTrade(tradeID: "t", partnerDeviceID: "p", givenID: "g", receivedID: "r", receivedSlot: Data(), givenSpeciesID: nil))
        model.clearPendingTrade()
        XCTAssertTrue(store.state.pendingTrade != nil, "clearing without asking first does nothing")
        model.askClearPendingTrade()
        model.cancelClearPendingTrade()
        XCTAssertFalse(model.isConfirmingClear)
        XCTAssertNotNil(store.state.pendingTrade)
        let partner = TradePeer(deviceID: "p", displayName: "P"), other = TradePeer(deviceID: "q", displayName: "Q")
        XCTAssertTrue(model.canRequest(partner))
        XCTAssertFalse(model.canRequest(other))
    }

    func test_Given_ARequestThatHasNotStartedYet_When_TheScreenCloses_Then_ItNeverConnectsAndNeverWritesTheClosedModel() async throws {
        let (model, transport, _) = try make()
        model.open()
        transport.onPeersChanged?([TradePeer(deviceID: "p", displayName: "P")])
        model.request(TradePeer(deviceID: "p", displayName: "P"))
        model.close()
        for _ in 0..<10 { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(transport.connects, 0)
        XCTAssertEqual(model.phase, .lobby)
        XCTAssertNil(model.notice)
    }

    func test_Given_ARequestInFlight_When_ItIsCancelledAndTheConnectionComesUpLate_Then_TheLateChannelIsClosedAndNoTableOpens() async throws {
        let (model, transport, _) = try make()
        let peer = TradePeer(deviceID: "p", displayName: "P")
        let gate = Gate()
        transport.gate = gate
        model.open()
        transport.onPeersChanged?([peer])
        model.request(peer)
        for _ in 0..<50 where model.phase != .requesting(peer) { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(model.phase, .requesting(peer))
        model.cancelRequest()
        gate.open = true
        for _ in 0..<50 where gate.channel.closes == 0 { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(gate.channel.closes, 1, "the stale channel is closed")
        XCTAssertEqual(model.phase, .lobby)
    }

    func test_Given_ARequestInFlight_When_TheConnectionComesUpInTime_Then_TheChannelIsSeatedAndNotClosedByTheStaleGuard() async throws {
        let (model, transport, _) = try make()
        let peer = TradePeer(deviceID: "p", displayName: "P")
        let gate = Gate()
        gate.open = true
        transport.gate = gate
        model.open()
        transport.onPeersChanged?([peer])
        model.request(peer)
        for _ in 0..<50 where model.phase != .table { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(model.phase, .table)
        XCTAssertEqual(gate.channel.closes, 0)
        model.close()
    }

    func test_Given_ARequestThatRunsToItsFailure_When_ItEnds_Then_TheNoticeShowsAndAnotherRequestIsAccepted() async throws {
        let (model, transport, _) = try make()
        let peer = TradePeer(deviceID: "p", displayName: "P")
        model.open()
        transport.onPeersChanged?([peer])
        model.request(peer)
        for _ in 0..<50 where model.notice == nil { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(model.notice, .connectionFailed)
        model.request(peer)
        for _ in 0..<50 where transport.connects < 2 { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(transport.connects, 2, "the finished request freed the slot")
    }

    func test_Given_AnEvolvedResult_When_TheDetailIsBuiltWithAndWithoutTheOldName_Then_OnlyTheNamedFormMentionsIt() {
        let evolved = TradeScreenResult.received(id: "k", species: 65, evolvedFrom: 64)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let named = try? XCTUnwrap(evolved.detail(in: l, name: "Aaa", fromName: "Bbb"))
            let bare = try? XCTUnwrap(evolved.detail(in: l, name: "Aaa"))
            XCTAssertTrue(named?.contains("Bbb") == true, "\(lang)")
            XCTAssertTrue(bare?.contains("Aaa") == true && bare?.contains("Bbb") == false, "\(lang)")
        }
    }

    func test_Given_NotOpened_When_ARequestIsMade_Then_NothingHappens() throws {
        let (model, _, _) = try make()
        model.request(TradePeer(deviceID: "p", displayName: "P"))
        XCTAssertEqual(model.phase, .lobby)
    }

    func test_Given_TheLobby_When_ActionsForOtherPhasesAreCalledAndTheScreenIsOpenedAndClosedTwice_Then_NothingChangesAndTheOfferIsRefused() throws {
        let (model, _, _) = try make()
        model.open()
        model.open()
        model.cancelRequest(); model.decline(); model.accept(); model.dismissResult(); model.unconfirm(); model.cancelTrade(); model.confirm()
        model.toggleOffer("x")
        XCTAssertEqual(model.phase, .lobby)
        XCTAssertNil(model.myOffer)
        XCTAssertFalse(model.canOffer("x"), "no table")
        model.close()
        model.close()
        XCTAssertEqual(model.phase, .lobby)
    }

    func test_Given_EveryResultKind_When_TextsAreBuiltInEveryLanguage_Then_TitlesAndDetailsExistAndRejectionsReadDifferentlyBySide() {
        let kinds: [TradeScreenResult] = [.interrupted, .recovered(applied: true), .recovered(applied: false), .cancelled(.protocolViolation),
                                          .cancelled(.cancelledByUser), .cancelled(.offerGone), .cancelled(.rejected(by: .me, .corrupt))]
        for lang in AppLanguage.allCases {
            let l = L(lang)
            for kind in kinds {
                XCTAssertFalse(kind.title(in: l, name: "x").isEmpty, "\(lang) \(kind)")
                XCTAssertFalse(try XCTUnwrap(kind.detail(in: l, name: "x"), "\(lang) \(kind)").isEmpty)
            }
            XCTAssertNotEqual(l.tradeCancelReason(.rejected(by: .me, .boxFull)), l.tradeCancelReason(.rejected(by: .partner, .boxFull)), "\(lang)")
            XCTAssertNotEqual(l.tradeCancelReason(.rejected(by: .me, .duplicateID)), l.tradeCancelReason(.rejected(by: .partner, .duplicateID)), "\(lang)")
            XCTAssertNotEqual(l.tradeCancelReason(.rejected(by: .me, .lineUnavailable)), l.tradeCancelReason(.rejected(by: .partner, .lineUnavailable)), "\(lang)")
            XCTAssertNotEqual(l.tradeCancelReason(.rejected(by: .me, .corrupt)), l.tradeCancelReason(.rejected(by: .partner, .unknownSpecies)), "\(lang)")
        }
    }
}
