import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #98 (trade transports: Network framework first, MultipeerConnectivity fallback; epic #93; D26, D28, D50).
//
// Interface these tests assume (new; see report). Nothing else of the existing API changes.
//   Core/TradeFraming.swift
//     enum TradeFrame { static func encode(_ message: Data) -> Data }      // 4-byte big-endian length + payload
//     struct TradeFrameDecoder {
//         init(maxBytes: Int = TradeWire.maxBytes)
//         mutating func feed(_ bytes: Data) throws -> [Data]                // whole messages completed by these bytes; throws TradeFrameError.tooLarge on a declared length > maxBytes
//         var hasPartialFrame: Bool { get }                                 // bytes of an unfinished frame (even 1-3 bytes of a prefix) are pending
//     }
//     enum TradeFrameError: Error, Equatable { case tooLarge(declared: Int) }
//   Core/TradeFramedChannel.swift
//     @MainActor protocol TradeByteStream: AnyObject {                    // what a transport gives: a byte pipe
//         var onBytes: ((Data) -> Void)? { get set }
//         var onClosed: (() -> Void)? { get set }                           // the peer or the link went away (not called for a local close())
//         func write(_ bytes: Data)
//         func close()
//     }
//     @MainActor final class TradeFramedChannel: TradeChannel { init(stream: any TradeByteStream) }
//         // frames outgoing messages, decodes incoming ones, buffers whole messages until `onReceive` is set;
//         // a broken/oversized frame or a close with a partial frame pending closes the stream and fires onDisconnect once; later bytes are ignored.
//   Core/TradeNearby.swift
//     enum TradeTransportKind: Sendable { case network, multipeer }
//     struct TradePeer: Equatable, Identifiable, Sendable { var deviceID: String; var displayName: String; var id: String { deviceID } }
//     enum TradeNearbyError: Error, Equatable { case peerNotFound, declined, connectionFailed }
//     @MainActor final class TradeIncomingRequest {
//         let peer: TradePeer
//         init(peer: TradePeer, accept: @escaping () async throws -> any TradeChannel, decline: @escaping () -> Void)
//         func accept() async throws -> any TradeChannel; func decline()
//     }
//     @MainActor protocol TradeTransport: AnyObject {
//         var kind: TradeTransportKind { get }
//         var onPeersChanged: (([TradePeer]) -> Void)? { get set }          // this transport's full current list
//         var onIncoming: ((TradeIncomingRequest) -> Void)? { get set }
//         func start(); func stop()                                          // advertise + browse / stop both
//         func connect(to peer: TradePeer) async throws -> any TradeChannel  // throws TradeNearbyError.declined when the peer declines
//     }
//     @MainActor final class TradeNearby {
//         static let defaultConnectTimeout: Duration                         // 10 s
//         init(deviceID: String, transports: [any TradeTransport], connectTimeout: Duration = TradeNearby.defaultConnectTimeout)
//         static func live(defaults: UserDefaults = .standard, displayName: String = Host.current().localizedName ?? "Mac",
//                          useNetwork: Bool = true, useMultipeer: Bool = true, connectTimeout: Duration = TradeNearby.defaultConnectTimeout) -> TradeNearby
//         static func deviceID(defaults: UserDefaults) -> String             // random, created on first call, persisted in `defaults` (never the save)
//         var deviceID: String { get }
//         private(set) var peers: [TradePeer]                                // merged by deviceID, own deviceID excluded, sorted by displayName then deviceID
//         var onPeersChanged: (([TradePeer]) -> Void)?
//         var onIncomingRequest: ((TradeIncomingRequest) -> Void)?           // no handler set = declined
//         func start(); func stop()                                          // stop also empties `peers`
//         func connect(to peer: TradePeer) async throws -> any TradeChannel  // network first; on failure or after connectTimeout, multipeer if the same deviceID is visible there; .declined never falls back
//     }
// Real-network tests run on loopback inside this process (two TradeNearby.live with different device IDs). Set PTB_SKIP_NETWORK_TESTS=1 to skip them (CI without Bonjour).

// MARK: Pure: framing

final class TradeFramingScenarioTests: XCTestCase {
    private func msg(_ s: String) -> Data { Data(s.utf8) }

    func test_Given_AMessage_When_Encoded_Then_ItIsAFourByteBigEndianLengthThenThePayload() {
        XCTAssertEqual(TradeFrame.encode(msg("abc")), Data([0, 0, 0, 3, 0x61, 0x62, 0x63]))
        XCTAssertEqual(TradeFrame.encode(Data(count: 300)).prefix(4), Data([0, 0, 1, 44]))
    }

    func test_Given_TwoMessagesInOneRead_When_Decoded_Then_TwoMessagesInOrder() throws {
        var d = TradeFrameDecoder()
        let out = try d.feed(TradeFrame.encode(msg("one")) + TradeFrame.encode(msg("second")))
        XCTAssertEqual(out, [msg("one"), msg("second")])
        XCTAssertFalse(d.hasPartialFrame)
    }

    func test_Given_OneMessageInThreePieces_When_Decoded_Then_OneMessageOnlyAfterTheLastPiece() throws {
        var d = TradeFrameDecoder()
        let whole = TradeFrame.encode(msg("hello world"))
        XCTAssertEqual(try d.feed(whole.prefix(2)), [], "half a prefix")
        XCTAssertEqual(try d.feed(whole.dropFirst(2).prefix(5)), [], "prefix done, payload incomplete")
        XCTAssertTrue(d.hasPartialFrame)
        XCTAssertEqual(try d.feed(whole.dropFirst(7)), [msg("hello world")])
        XCTAssertFalse(d.hasPartialFrame)
    }

    func test_Given_AMessageEndingAndTheNextOneStartingInTheSameRead_When_Decoded_Then_TheFirstIsOutAndTheRestWaits() throws {
        var d = TradeFrameDecoder()
        let a = TradeFrame.encode(msg("aa")), b = TradeFrame.encode(msg("bbbb"))
        XCTAssertEqual(try d.feed(a + b.prefix(6)), [msg("aa")])
        XCTAssertTrue(d.hasPartialFrame)
        XCTAssertEqual(try d.feed(b.dropFirst(6)), [msg("bbbb")])
    }

    func test_Given_ALengthOf200KB_When_Decoded_Then_ItThrowsTooLargeBeforeWaitingForThePayload() {
        var d = TradeFrameDecoder()
        XCTAssertThrowsError(try d.feed(Data([0, 3, 0x0D, 0x40]))) { XCTAssertEqual($0 as? TradeFrameError, .tooLarge(declared: 200_000)) }
    }

    func test_Given_LengthsAtAndJustOverTheCap_When_Decoded_Then_TheCapIsAllowedAndOneOverThrows() throws {
        var ok = TradeFrameDecoder()
        XCTAssertEqual(try ok.feed(TradeFrame.encode(Data(count: TradeWire.maxBytes))).first?.count, TradeWire.maxBytes)
        var over = TradeFrameDecoder()
        let n = UInt32(TradeWire.maxBytes + 1)
        XCTAssertThrowsError(try over.feed(Data([UInt8(n >> 24), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)]))) {
            XCTAssertEqual($0 as? TradeFrameError, .tooLarge(declared: TradeWire.maxBytes + 1))
        }
    }

    func test_Given_ACustomCap_When_ALargerFrameArrives_Then_ItThrows() {
        var d = TradeFrameDecoder(maxBytes: 4)
        XCTAssertThrowsError(try d.feed(TradeFrame.encode(msg("12345"))))
    }
}

// MARK: Pure: framed channel over a fake byte stream

/// `isClosed` is the new `TradeByteStream` requirement (rework 1): the stream already ended, so a channel made over it reports the end itself.
@MainActor final class TradeFakeStream: TradeByteStream {
    var isClosed = false
    var onBytes: ((Data) -> Void)?
    var onClosed: (() -> Void)?
    private(set) var written: [Data] = []
    private(set) var closeCalls = 0
    func write(_ bytes: Data) { written.append(bytes) }
    func close() { closeCalls += 1; isClosed = true }
    func receive(_ d: Data) { onBytes?(d) }
    func peerGoesAway() { isClosed = true; onClosed?() }
}

@MainActor
final class TradeFramedChannelScenarioTests: XCTestCase {
    private func make() -> (TradeFramedChannel, TradeFakeStream, Box) {
        let s = TradeFakeStream(), c = TradeFramedChannel(stream: s), box = Box()
        c.onReceive = { box.received.append($0) }
        c.onDisconnect = { box.disconnects += 1 }
        return (c, s, box)
    }
    @MainActor final class Box { var received: [Data] = []; var disconnects = 0 }

    func test_Given_AChannel_When_SendingTwoMessages_Then_TheStreamGetsTwoLengthPrefixedFrames() {
        let (c, s, _) = make()
        c.send(Data("hi".utf8)); c.send(Data("there".utf8))
        XCTAssertEqual(s.written.reduce(Data(), +), TradeFrame.encode(Data("hi".utf8)) + TradeFrame.encode(Data("there".utf8)))
    }

    func test_Given_TwoFramesInOneRead_When_BytesArrive_Then_OnReceiveGetsTwoWholeMessages() async {
        let (_, s, box) = make()
        s.receive(TradeFrame.encode(Data("one".utf8)) + TradeFrame.encode(Data("two".utf8)))
        await settle()
        XCTAssertEqual(box.received, [Data("one".utf8), Data("two".utf8)])
    }

    func test_Given_AFrameSplitInThree_When_BytesArrive_Then_OneMessage() async {
        let (_, s, box) = make()
        let f = TradeFrame.encode(Data("split me".utf8))
        s.receive(f.prefix(1)); s.receive(f.dropFirst(1).prefix(6)); await settle()
        XCTAssertEqual(box.received, [])
        s.receive(f.dropFirst(7)); await settle()
        XCTAssertEqual(box.received, [Data("split me".utf8)])
    }

    func test_Given_MessagesBeforeOnReceiveIsSet_When_ItIsSetLater_Then_NothingIsLostAndOrderIsKept() async {
        let s = TradeFakeStream(), c = TradeFramedChannel(stream: s), box = Box()
        s.receive(TradeFrame.encode(Data("early1".utf8)) + TradeFrame.encode(Data("early2".utf8)))
        await settle()
        c.onReceive = { box.received.append($0) }
        await settle()
        s.receive(TradeFrame.encode(Data("late".utf8))); await settle()
        XCTAssertEqual(box.received, ["early1", "early2", "late"].map { Data($0.utf8) })
    }

    func test_Given_ALengthOf200KB_When_BytesArrive_Then_TheStreamIsClosedOnDisconnectFiresOnceAndLaterBytesAreIgnored() async {
        let (_, s, box) = make()
        s.receive(Data([0, 3, 0x0D, 0x40])); await settle()
        XCTAssertEqual(s.closeCalls, 1)
        XCTAssertEqual(box.disconnects, 1)
        s.receive(TradeFrame.encode(Data("late".utf8))); s.peerGoesAway(); await settle()
        XCTAssertEqual(box.received, [])
        XCTAssertEqual(box.disconnects, 1, "never twice")
    }

    func test_Given_ATruncatedLengthPrefix_When_TheLinkCloses_Then_OnDisconnectFiresOnceWithoutAMessageOrCrash() async {
        let (_, s, box) = make()
        s.receive(Data([0, 0])); await settle()
        XCTAssertEqual(box.disconnects, 0, "still waiting for the rest of the prefix")
        s.peerGoesAway(); s.peerGoesAway(); await settle()
        XCTAssertEqual(box.disconnects, 1)
        XCTAssertEqual(box.received, [])
    }

    func test_Given_AHalfSentPayload_When_TheLinkCloses_Then_OnDisconnectFiresOnce() async {
        let (_, s, box) = make()
        s.receive(TradeFrame.encode(Data("abcdef".utf8)).dropLast(3)); s.peerGoesAway(); await settle()
        XCTAssertEqual(box.disconnects, 1)
        XCTAssertEqual(box.received, [])
    }

    func test_Given_ALocalClose_When_ItHappens_Then_TheStreamIsClosedAndOwnOnDisconnectIsNotCalled() async {
        let (c, s, box) = make()
        c.close(); await settle()
        XCTAssertEqual(s.closeCalls, 1)
        XCTAssertEqual(box.disconnects, 0)
        c.send(Data("x".utf8))
        XCTAssertTrue(s.written.isEmpty, "silently dropped on a closed channel")
    }

    func test_Given_AnOpenSession_When_ABrokenFrameArrives_Then_TheSessionEndsCancelledDisconnected() async throws {
        let store = try TradeTestSaves.launchStore(save: TradeTestSaves.save(boxes: [([TradeTestSaves.kadabra], [])]), addTeardown: addTeardownBlock)
        let s = TradeFakeStream(), c = TradeFramedChannel(stream: s)
        let session = TradeSession(store: store, channel: c, deviceID: "device-A")
        try session.start()
        s.receive(Data([0, 3, 0x0D, 0x40])); await settle()
        XCTAssertEqual(session.outcome, .cancelled(.disconnected))
        XCTAssertFalse(store.isTradeSessionRunning)
    }

    // Rework 1: the end notice must not be lost when the link ends before the channel exists.
    func test_Given_AStreamAlreadyClosed_When_AChannelIsMadeAndOnDisconnectIsSet_Then_OnDisconnectFiresOnce() async {
        let s = TradeFakeStream(); s.isClosed = true
        let c = TradeFramedChannel(stream: s), box = Box()
        c.onDisconnect = { box.disconnects += 1 }
        await settle()
        XCTAssertEqual(box.disconnects, 1)
        c.onReceive = { box.received.append($0) }
        await settle()
        XCTAssertEqual(box.disconnects, 1, "once, even when onReceive is set afterwards")
        c.send(Data("x".utf8))
        XCTAssertTrue(s.written.isEmpty, "a dead channel drops sends")
    }

    func test_Given_AStreamAlreadyClosed_When_HandlersAreSetReceiveFirst_Then_OnDisconnectFiresOnce() async {
        let s = TradeFakeStream(); s.isClosed = true
        let c = TradeFramedChannel(stream: s), box = Box()
        c.onReceive = { box.received.append($0) }
        c.onDisconnect = { box.disconnects += 1 }
        await settle()
        XCTAssertEqual(box.disconnects, 1)
        XCTAssertEqual(box.received, [])
    }

    func test_Given_ALinkThatEndedAfterOneMessageAndBeforeAnyHandler_When_HandlersAreSetInEitherOrder_Then_TheMessageAndTheEndArriveOnceEach() async {
        for disconnectFirst in [true, false] {
            let s = TradeFakeStream(), c = TradeFramedChannel(stream: s), box = Box()
            s.receive(TradeFrame.encode(Data("m".utf8))); s.peerGoesAway(); await settle()
            if disconnectFirst { c.onDisconnect = { box.disconnects += 1 }; c.onReceive = { box.received.append($0) } }
            else { c.onReceive = { box.received.append($0) }; c.onDisconnect = { box.disconnects += 1 } }
            await settle()
            XCTAssertEqual(box.received, [Data("m".utf8)], "disconnectFirst=\(disconnectFirst)")
            XCTAssertEqual(box.disconnects, 1, "disconnectFirst=\(disconnectFirst)")
        }
    }

    func test_Given_AMessageWhereOnlyTheLastPayloadByteIsLate_When_ItArrives_Then_OneMessageAndNoCrash() async {
        let (_, s, box) = make()
        let f = TradeFrame.encode(Data("payload".utf8))
        s.receive(f.dropLast(1)); await settle()
        XCTAssertEqual(box.received, [])
        s.receive(f.suffix(1)); await settle()
        XCTAssertEqual(box.received, [Data("payload".utf8)])
        XCTAssertEqual(box.disconnects, 0)
    }

    private func settle() async { for _ in 0..<5 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(20)) }
}

// MARK: Pure: peer list and fallback over fake transports

@MainActor private final class DummyChannel: TradeChannel {
    var onReceive: ((Data) async -> Void)?
    var onDisconnect: (() async -> Void)?
    let label: String
    init(_ label: String) { self.label = label }
    func send(_ data: Data) {}
    func close() {}
}

@MainActor private final class FakeTransport: TradeTransport {
    let kind: TradeTransportKind
    var onPeersChanged: (([TradePeer]) -> Void)?
    var onIncoming: ((TradeIncomingRequest) -> Void)?
    private(set) var starts = 0, stops = 0
    private(set) var connectCalls: [String] = []
    private(set) var connectWasCancelled = false
    var behavior: (TradePeer) async throws -> any TradeChannel
    init(_ kind: TradeTransportKind, behavior: @escaping (TradePeer) async throws -> any TradeChannel = { DummyChannel("default-\($0.deviceID)") }) {
        self.kind = kind; self.behavior = behavior
    }
    func start() { starts += 1 }
    func stop() { stops += 1 }
    func show(_ peers: [TradePeer]) { onPeersChanged?(peers) }
    func connect(to peer: TradePeer) async throws -> any TradeChannel {
        connectCalls.append(peer.deviceID)
        do { return try await behavior(peer) } catch { if Task.isCancelled { connectWasCancelled = true }; throw error }
    }
    func hang() -> (TradePeer) async throws -> any TradeChannel {
        { _ in try await Task.sleep(for: .seconds(3600)); return DummyChannel("never") }
    }
}

private let bob = TradePeer(deviceID: "dev-B", displayName: "Bob Mac")
private let carol = TradePeer(deviceID: "dev-C", displayName: "Carol Mac")
private let dave = TradePeer(deviceID: "dev-D", displayName: "Dave Mac")

@MainActor
final class TradeNearbyScenarioTests: XCTestCase {
    private func nearby(_ ts: [any TradeTransport], timeout: Duration = .milliseconds(150)) -> TradeNearby {
        TradeNearby(deviceID: "dev-A", transports: ts, connectTimeout: timeout)
    }
    private func label(_ c: any TradeChannel) -> String { (c as? DummyChannel)?.label ?? "?" }

    func test_Given_TheSamePeerSeenOnBothTransports_When_ListingPeers_Then_OneLinePerDeviceID() {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer), n = nearby([nw, mp])
        nw.show([bob, carol]); mp.show([bob, dave])
        XCTAssertEqual(n.peers.map(\.deviceID), ["dev-B", "dev-C", "dev-D"])
    }

    func test_Given_APeerOnBothTransports_When_ItVanishesFromOneThenTheOther_Then_ItStaysUntilBothAreGone() {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer), n = nearby([nw, mp])
        var seen: [[String]] = []
        n.onPeersChanged = { seen.append($0.map(\.deviceID)) }
        nw.show([bob]); mp.show([bob])
        nw.show([])
        XCTAssertEqual(n.peers.map(\.deviceID), ["dev-B"])
        mp.show([])
        XCTAssertEqual(n.peers, [])
        XCTAssertEqual(seen.last, [])
        XCTAssertTrue(seen.contains(["dev-B"]))
    }

    func test_Given_OwnDeviceIDInTheResults_When_ListingPeers_Then_ItIsLeftOut() {
        let nw = FakeTransport(.network), n = nearby([nw])
        nw.show([TradePeer(deviceID: "dev-A", displayName: "Me"), bob])
        XCTAssertEqual(n.peers.map(\.deviceID), ["dev-B"])
    }

    func test_Given_ADeviceWithTwoNames_When_ListingPeers_Then_PeersAreSortedByNameThenID() {
        let nw = FakeTransport(.network), n = nearby([nw])
        nw.show([TradePeer(deviceID: "z", displayName: "Alpha"), TradePeer(deviceID: "b", displayName: "Zed"), TradePeer(deviceID: "a", displayName: "Alpha")])
        XCTAssertEqual(n.peers.map(\.deviceID), ["a", "z", "b"])
    }

    func test_Given_TheSameDeviceWithDifferentNamesOnBothTransports_When_Listing_Then_TheNetworkNameWinsInEitherArrivalOrderAndEitherTransportOrder() {
        for networkFirst in [true, false] {
            for listOrder in [0, 1] {
                let nw = FakeTransport(.network), mp = FakeTransport(.multipeer)
                let n = nearby(listOrder == 0 ? [nw, mp] : [mp, nw])
                let viaNW = TradePeer(deviceID: "dev-B", displayName: "Bob NW"), viaMP = TradePeer(deviceID: "dev-B", displayName: "Bob MP")
                if networkFirst { nw.show([viaNW]); mp.show([viaMP]) } else { mp.show([viaMP]); nw.show([viaNW]) }
                XCTAssertEqual(n.peers, [viaNW], "networkFirst=\(networkFirst) listOrder=\(listOrder)")
            }
        }
    }

    func test_Given_AnUnchangedMergedList_When_ATransportReportsAgain_Then_OnPeersChangedDoesNotFireAgain() {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer), n = nearby([nw, mp])
        var fired = 0
        n.onPeersChanged = { _ in fired += 1 }
        nw.show([bob]); XCTAssertEqual(fired, 1)
        mp.show([bob]); nw.show([bob]); mp.show([TradePeer(deviceID: "dev-B", displayName: "Other name")])
        XCTAssertEqual(fired, 1, "the merged list never changed")
        mp.show([bob, carol]); XCTAssertEqual(fired, 2)
    }

    func test_Given_StartedNearby_When_StopIsCalled_Then_BothTransportsStopAndTheListIsEmpty() {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer), n = nearby([nw, mp])
        n.start(); nw.show([bob])
        XCTAssertEqual([nw.starts, mp.starts], [1, 1])
        n.stop()
        XCTAssertEqual([nw.stops, mp.stops], [1, 1])
        XCTAssertEqual(n.peers, [])
    }

    func test_Given_APeerOnBothTransports_When_Connecting_Then_NetworkIsUsedAndMultipeerIsNotTouched() async throws {
        let nw = FakeTransport(.network) { _ in DummyChannel("nw") }, mp = FakeTransport(.multipeer) { _ in DummyChannel("mp") }
        let n = nearby([nw, mp]); nw.show([bob]); mp.show([bob])
        let c = try await n.connect(to: bob)
        XCTAssertEqual(label(c), "nw")
        XCTAssertEqual(nw.connectCalls, ["dev-B"])
        XCTAssertEqual(mp.connectCalls, [])
    }

    func test_Given_NetworkNeverBecomesReady_When_TheTimeoutPasses_Then_MultipeerIsUsedForTheSameDeviceID() async throws {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer) { DummyChannel("mp-\($0.deviceID)") }
        nw.behavior = nw.hang()
        let n = nearby([nw, mp], timeout: .milliseconds(150)); nw.show([bob, carol]); mp.show([bob, carol])
        let t0 = ContinuousClock.now
        let c = try await n.connect(to: carol)
        XCTAssertEqual(label(c), "mp-dev-C", "the fallback connects the same device, not another")
        XCTAssertEqual(mp.connectCalls, ["dev-C"])
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - t0, .milliseconds(140), "not before the timeout")
        XCTAssertLessThan(ContinuousClock.now - t0, .seconds(5))
        XCTAssertTrue(nw.connectWasCancelled, "the stalled network attempt is cancelled so it cannot deliver a second channel later")
    }

    func test_Given_NetworkFailsImmediately_When_Connecting_Then_MultipeerIsUsedWithoutWaitingForTheTimeout() async throws {
        let nw = FakeTransport(.network) { _ in throw TradeNearbyError.connectionFailed }, mp = FakeTransport(.multipeer) { _ in DummyChannel("mp") }
        let n = nearby([nw, mp], timeout: .seconds(30)); nw.show([bob]); mp.show([bob])
        let t0 = ContinuousClock.now
        let c = try await n.connect(to: bob)
        XCTAssertEqual(label(c), "mp")
        XCTAssertLessThan(ContinuousClock.now - t0, .seconds(5))
    }

    func test_Given_APeerVisibleOnlyOnMultipeer_When_Connecting_Then_NetworkIsNotTried() async throws {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer) { _ in DummyChannel("mp") }
        let n = nearby([nw, mp]); mp.show([bob])
        let c = try await n.connect(to: bob)
        XCTAssertEqual(label(c), "mp")
        XCTAssertEqual(nw.connectCalls, [])
    }

    func test_Given_NetworkFailsAndThePeerIsNotOnMultipeer_When_Connecting_Then_ConnectionFailed() async {
        let nw = FakeTransport(.network) { _ in throw TradeNearbyError.connectionFailed }, mp = FakeTransport(.multipeer)
        let n = nearby([nw, mp]); nw.show([bob]); mp.show([carol])
        do { _ = try await n.connect(to: bob); XCTFail("should throw") } catch { XCTAssertEqual(error as? TradeNearbyError, .connectionFailed) }
        XCTAssertEqual(mp.connectCalls, [], "a different device on multipeer is never used")
    }

    func test_Given_ThePeerDeclinesOnNetwork_When_Connecting_Then_DeclinedIsThrownAndMultipeerIsNotTried() async {
        let nw = FakeTransport(.network) { _ in throw TradeNearbyError.declined }, mp = FakeTransport(.multipeer)
        let n = nearby([nw, mp]); nw.show([bob]); mp.show([bob])
        do { _ = try await n.connect(to: bob); XCTFail("should throw") } catch { XCTAssertEqual(error as? TradeNearbyError, .declined) }
        XCTAssertEqual(mp.connectCalls, [])
    }

    func test_Given_APeerNoLongerListed_When_Connecting_Then_PeerNotFoundAndNothingIsTried() async {
        let nw = FakeTransport(.network), mp = FakeTransport(.multipeer), n = nearby([nw, mp])
        nw.show([bob]); nw.show([])
        do { _ = try await n.connect(to: bob); XCTFail("should throw") } catch { XCTAssertEqual(error as? TradeNearbyError, .peerNotFound) }
        XCTAssertEqual(nw.connectCalls + mp.connectCalls, [])
    }

    func test_Given_NoOverride_When_ReadingTheDefaultTimeout_Then_ItIsTenSeconds() {
        XCTAssertEqual(TradeNearby.defaultConnectTimeout, .seconds(10))
    }

    func test_Given_AnIncomingRequest_When_TheHandlerAcceptsOrDeclines_Then_TheTransportIsToldAccordingly() async throws {
        let nw = FakeTransport(.network), n = nearby([nw])
        var declined = 0
        var got: [TradePeer] = []
        n.onIncomingRequest = { got.append($0.peer) }
        let accepting = TradeIncomingRequest(peer: bob, accept: { DummyChannel("accepted-B") }, decline: { declined += 1 })
        nw.onIncoming?(accepting)
        XCTAssertEqual(got, [bob])
        let acceptedChannel = try await accepting.accept()
        XCTAssertEqual(label(acceptedChannel), "accepted-B")
        XCTAssertEqual(declined, 0)
        let refusing = TradeIncomingRequest(peer: carol, accept: { DummyChannel("x") }, decline: { declined += 1 })
        nw.onIncoming?(refusing)
        refusing.decline()
        XCTAssertEqual(got, [bob, carol])
        XCTAssertEqual(declined, 1)
    }

    func test_Given_NoIncomingHandler_When_ARequestArrives_Then_ItIsDeclined() {
        let nw = FakeTransport(.network), n = nearby([nw]); _ = n
        var declined = 0
        nw.onIncoming?(TradeIncomingRequest(peer: bob, accept: { DummyChannel("x") }, decline: { declined += 1 }))
        XCTAssertEqual(declined, 1)
    }

    func test_Given_TwoSettingsStores_When_AskingForTheDeviceID_Then_ItIsStablePerStoreAndDifferentAcrossStores() throws {
        let d1 = try defaults(), d2 = try defaults()
        let id1 = TradeNearby.deviceID(defaults: d1)
        XCTAssertFalse(id1.isEmpty)
        XCTAssertEqual(TradeNearby.deviceID(defaults: d1), id1)
        XCTAssertNotEqual(TradeNearby.deviceID(defaults: d2), id1)
        XCTAssertEqual(TradeNearby.live(defaults: d1, displayName: "X").deviceID, id1)
    }

    private func defaults() throws -> UserDefaults {
        let suite = "trade-transport-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { d.removePersistentDomain(forName: suite) }
        return d
    }
}

// MARK: Real network on loopback (two instances in this process)

@MainActor private final class Holder<T> { var value: T? }

@MainActor
final class TradeTransportLoopbackScenarioTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["PTB_SKIP_NETWORK_TESTS"] == "1", "PTB_SKIP_NETWORK_TESTS=1")
    }

    private func defaults() throws -> UserDefaults {
        let suite = "trade-transport-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { d.removePersistentDomain(forName: suite) }
        return d
    }

    private func live(_ name: String, network: Bool = true, multipeer: Bool = true, timeout: Duration = .seconds(10)) throws -> TradeNearby {
        let n = TradeNearby.live(defaults: try defaults(), displayName: name, useNetwork: network, useMultipeer: multipeer, connectTimeout: timeout)
        addTeardownBlock { await MainActor.run { n.stop() } }
        return n
    }

    private func eventually(_ what: String, timeout: Double = 25, _ cond: @MainActor () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !cond() { if Date() > end { XCTFail("timed out: \(what)"); throw CancellationError() }; try await Task.sleep(for: .milliseconds(100)) }
    }

    /// A browses B; B accepts or declines. Returns B's accepted channel holder.
    private func request(from a: TradeNearby, to b: TradeNearby, accept: Bool) async throws -> (channelA: (any TradeChannel)?, channelB: Holder<any TradeChannel>, error: Error?) {
        let accepted = Holder<any TradeChannel>()
        b.onIncomingRequest = { req in
            if accept { Task { accepted.value = try? await req.accept() } } else { req.decline() }
        }
        a.start(); b.start()
        try await eventually("A sees B") { a.peers.contains { $0.deviceID == b.deviceID } }
        let peer = try XCTUnwrap(a.peers.first { $0.deviceID == b.deviceID })
        do { return (try await a.connect(to: peer), accepted, nil) } catch { return (nil, accepted, error) }
    }

    private func tradeKadabraForPikachu(_ ca: any TradeChannel, _ cb: any TradeChannel) async throws {
        let sa = try TradeTestSaves.launchStore(save: TradeTestSaves.save(boxes: [([TradeTestSaves.kadabra], [])]), addTeardown: addTeardownBlock)
        let sb = try TradeTestSaves.launchStore(save: TradeTestSaves.save(boxes: [([TradeTestSaves.pikachu], [])]), addTeardown: addTeardownBlock)
        let a = TradeSession(store: sa, channel: ca, deviceID: "dev-A"), b = TradeSession(store: sb, channel: cb, deviceID: "dev-B")
        try a.start(); try b.start()
        try a.offer(slotID: "kad"); try b.offer(slotID: "pik")
        try await eventually("offers arrive") { a.partnerOffer != nil && b.partnerOffer != nil }
        XCTAssertEqual(a.partnerOffer, TradePartnerOffer(speciesID: 25, isEgg: false))
        XCTAssertEqual(b.partnerOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
        try a.confirm(); try b.confirm()
        try await eventually("both finish") { a.outcome != nil && b.outcome != nil }
        XCTAssertEqual(a.outcome, .completed(gave: "kad", received: "pik", evolvedTo: nil))
        XCTAssertEqual(b.outcome, .completed(gave: "pik", received: "kad", evolvedTo: 65))
        XCTAssertEqual(sa.state.boxes[0].mons.map { $0.profile?.instanceID }, ["pik"])
        XCTAssertEqual(sb.state.boxes[0].mons.map { $0.profile?.instanceID }, ["kad"])
        XCTAssertEqual(sb.state.individual(id: "kad")?.currentID, 65)
    }

    // AC1
    func test_Given_TwoInstancesWithDifferentDeviceIDsOnNetworkOnly_When_AAsksAndBAccepts_Then_TheyConnectAndATradeCompletesOnBothSaves() async throws {
        let a = try live("Alpha Mac", multipeer: false), b = try live("Bravo Mac", multipeer: false)
        XCTAssertNotEqual(a.deviceID, b.deviceID)
        let r = try await request(from: a, to: b, accept: true)
        XCTAssertNil(r.error)
        let ca = try XCTUnwrap(r.channelA)
        try await eventually("B accepted channel") { r.channelB.value != nil }
        XCTAssertEqual(a.peers.first { $0.deviceID == b.deviceID }?.displayName, "Bravo Mac", "the display name travels in the advertisement")
        try await tradeKadabraForPikachu(ca, try XCTUnwrap(r.channelB.value))
    }

    // AC2
    func test_Given_TheNetworkPathDisabled_When_AAsksAndBAccepts_Then_MultipeerConnectsAndATradeCompletes() async throws {
        let a = try live("Alpha Mac", network: false), b = try live("Bravo Mac", network: false)
        let r = try await request(from: a, to: b, accept: true)
        XCTAssertNil(r.error)
        let ca = try XCTUnwrap(r.channelA)
        try await eventually("B accepted channel") { r.channelB.value != nil }
        try await tradeKadabraForPikachu(ca, try XCTUnwrap(r.channelB.value))
    }

    // AC3
    func test_Given_BAdvertisingOnBothTransports_When_AListsPeers_Then_OneLineAndAfterBStopsZeroLines() async throws {
        let a = try live("Alpha Mac"), b = try live("Bravo Mac")
        a.start(); b.start()
        try await eventually("A sees B") { a.peers.contains { $0.deviceID == b.deviceID } }
        try await Task.sleep(for: .seconds(3))   // give the second transport time to report the same device
        XCTAssertEqual(a.peers.filter { $0.deviceID == b.deviceID }.count, 1)
        XCTAssertFalse(a.peers.contains { $0.deviceID == a.deviceID }, "A itself is not listed")
        b.stop()
        try await eventually("B gone from A's list", timeout: 40) { !a.peers.contains { $0.deviceID == b.deviceID } }
    }

    // AC3 (#108): a foreign peer advertising on the same service must not change what is asserted about B.
    func test_Given_AThirdAdvertiserOnTheSameService_When_AListsPeers_Then_BIsStillListedOnceAndAIsNeverListed() async throws {
        let a = try live("Alpha Mac"), b = try live("Bravo Mac"), c = try live("Charlie Mac")
        a.start(); b.start(); c.start()
        try await eventually("A sees B and C") {
            a.peers.contains { $0.deviceID == b.deviceID } && a.peers.contains { $0.deviceID == c.deviceID }
        }
        XCTAssertEqual(a.peers.filter { $0.deviceID == b.deviceID }.count, 1)
        XCTAssertEqual(a.peers.first { $0.deviceID == b.deviceID }?.displayName, "Bravo Mac")
        XCTAssertFalse(a.peers.contains { $0.deviceID == a.deviceID }, "A itself is not listed")
    }

    // AC5
    func test_Given_BDeclines_When_AAsks_Then_AGetsDeclinedAndBHasNoChannel_OnNetwork() async throws {
        try await declined(network: true, multipeer: false)
    }

    func test_Given_BDeclines_When_AAsks_Then_AGetsDeclinedAndBHasNoChannel_OnMultipeer() async throws {
        try await declined(network: false, multipeer: true)
    }

    private func declined(network: Bool, multipeer: Bool) async throws {
        let a = try live("Alpha Mac", network: network, multipeer: multipeer), b = try live("Bravo Mac", network: network, multipeer: multipeer)
        let r = try await request(from: a, to: b, accept: false)
        XCTAssertNil(r.channelA)
        XCTAssertEqual(r.error as? TradeNearbyError, .declined, "network=\(network)")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(r.channelB.value)
    }

    func test_Given_BHasNoRequestHandler_When_AAsks_Then_AGetsDeclined() async throws {
        let a = try live("Alpha Mac", multipeer: false), b = try live("Bravo Mac", multipeer: false)
        a.start(); b.start()
        try await eventually("A sees B") { a.peers.contains { $0.deviceID == b.deviceID } }
        do { _ = try await a.connect(to: try XCTUnwrap(a.peers.first { $0.deviceID == b.deviceID })); XCTFail("should not connect") } catch { XCTAssertEqual(error as? TradeNearbyError, .declined) }
    }

    // AC6
    func test_Given_AConnectedTrade_When_BHangsUp_Then_AOnDisconnectFiresOnceAndTheSessionIsCancelled() async throws {
        try await hangUp(network: true, multipeer: false)
    }

    func test_Given_AConnectedTradeOverMultipeer_When_BHangsUp_Then_AOnDisconnectFiresOnceAndTheSessionIsCancelled() async throws {
        try await hangUp(network: false, multipeer: true)
    }

    private func hangUp(network: Bool, multipeer: Bool) async throws {
        let a = try live("Alpha Mac", network: network, multipeer: multipeer), b = try live("Bravo Mac", network: network, multipeer: multipeer)
        let r = try await request(from: a, to: b, accept: true)
        let ca = try XCTUnwrap(r.channelA)
        try await eventually("B accepted channel") { r.channelB.value != nil }
        let cb = try XCTUnwrap(r.channelB.value)
        let store = try TradeTestSaves.launchStore(save: TradeTestSaves.save(boxes: [([TradeTestSaves.kadabra], [])]), addTeardown: addTeardownBlock)
        let session = TradeSession(store: store, channel: ca, deviceID: "dev-A")
        var disconnects = 0
        try session.start()
        let inner = ca.onDisconnect
        ca.onDisconnect = { disconnects += 1; await inner?() }
        var bDisconnects = 0
        cb.onDisconnect = { bDisconnects += 1 }
        cb.close()
        try await eventually("A notices") { disconnects >= 1 }
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(disconnects, 1)
        XCTAssertEqual(bDisconnects, 0, "a local close does not call the closer's own onDisconnect")
        XCTAssertEqual(session.outcome, .cancelled(.disconnected))
    }
}

// MARK: Shared fixtures (a trimmed copy of the session scenario fixtures: Kadabra for A, shiny Pikachu for B)

@MainActor
enum TradeTestSaves {
    nonisolated private static let lines: [Int: EvoLine] = {
        func node(_ id: Int, _ c: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: c) }
        func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
            func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
            var names: [Int: [String: String]] = [:]
            for id in ids(tree) { names[id] = ["en": "P\(id)"] }
            return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
        }
        return [1: line(1, node(1, [node(2, [node(3)])])), 63: line(63, node(63, [node(64, [node(65)])])), 172: line(172, node(172, [node(25, [node(26)])]))]
    }()

    private struct Provider: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine {
            guard let l = TradeTestSaves.lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
            return l
        }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    private static func mon(_ id: String, path: [Int], planned: [Int], level: Int, shiny: Bool, nature: String, gender: String) -> String {
        let exp = PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: path.last!), difficulty: 1, growthMultiplier: 1)
        return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(shiny),"nature":"\#(nature)","friendship":0,"profile":{"instanceID":"\#(id)","seed":4242,"gender":"\#(gender)","ivs":{"hp":31,"attack":7,"defense":19,"specialAttack":2,"specialDefense":28,"speed":13},"abilitySlot":3,"abilityName":"static","abilityIsHidden":true,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
    }
    static var kadabra: String { mon("kad", path: [63, 64], planned: [63, 64, 65], level: 36, shiny: false, nature: "calm", gender: "female") }
    static var pikachu: String { mon("pik", path: [172, 25], planned: [172, 25, 26], level: 40, shiny: true, nature: "timid", gender: "male") }

    static func save(boxes: [(mons: [String], eggs: [String])]) -> String {
        let boxJSON = boxes.map { #"{"mons":[\#($0.mons.joined(separator: ","))],"eggs":[\#($0.eggs.joined(separator: ","))]}"# }.joined(separator: ",")
        let me = #"{"id":"me","mon":\#(mon("me", path: [1], planned: [1], level: 5, shiny: false, nature: "hardy", gender: "male"))}"#
        return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(me)],"boxes":[\#(boxJSON)],"representativeID":"me","dex":[],"inventory":{},"friendshipDate":"d1","candyFeatureSeeded":true}"#
    }

    /// A store on a temp save file (never the real save), removed at teardown.
    static func launchStore(save: String, addTeardown: (@escaping @Sendable () -> Void) -> Void) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-transport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardown { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state-test.json")
        try Data(save.utf8).write(to: file)
        let suite = "trade-transport-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardown { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        defaults.set(1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }
}
