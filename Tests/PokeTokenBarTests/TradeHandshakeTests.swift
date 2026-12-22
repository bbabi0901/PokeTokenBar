import XCTest
@testable import PokeTokenBar

@MainActor
private final class PipeEnd: TradeByteStream {
    var isClosed = false
    var onBytes: ((Data) -> Void)?
    var onClosed: (() -> Void)?
    weak var other: PipeEnd?
    private(set) var closeCalls = 0
    func write(_ bytes: Data) { let o = other; DispatchQueue.main.async { MainActor.assumeIsolated { o?.onBytes?(bytes) } } }
    func close() { closeCalls += 1; isClosed = true; let o = other; DispatchQueue.main.async { MainActor.assumeIsolated { o?.onClosed?() } } }
}

@MainActor
final class TradeHandshakeTests: XCTestCase {
    private func pipe() -> (PipeEnd, PipeEnd) {
        let a = PipeEnd(), b = PipeEnd()
        a.other = b; b.other = a
        return (a, b)
    }
    private let me = TradePeer(deviceID: "dev-A", displayName: "Alpha")
    private func settle() async { try? await Task.sleep(for: .milliseconds(50)) }

    func test_Given_AnIntro_When_TheListenerAccepts_Then_TheRequesterGetsAChannelAndMessagesFlowBothWays() async throws {
        let (a, b) = pipe()
        var request: TradeIncomingRequest?
        let l = TradeHandshakeListener { request = $0 }; l.listen(on: b)
        let channelA = Task { try await TradeHandshake.request(channel: TradeFramedChannel(stream: a), me: me) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(request?.peer, me, "the intro names the requester")
        let channelB = try await XCTUnwrap(request).accept()
        let ca = try await channelA.value
        var gotB: [Data] = [], gotA: [Data] = []
        channelB.onReceive = { gotB.append($0) }
        ca.onReceive = { gotA.append($0) }
        ca.send(Data("to B".utf8)); channelB.send(Data("to A".utf8))
        await settle()
        XCTAssertEqual(gotB, [Data("to B".utf8)])
        XCTAssertEqual(gotA, [Data("to A".utf8)])
    }

    func test_Given_AnIntro_When_TheListenerDeclines_Then_TheRequesterThrowsDeclinedAndBothLinksClose() async throws {
        let (a, b) = pipe()
        var request: TradeIncomingRequest?
        let l = TradeHandshakeListener { request = $0 }; l.listen(on: b)
        let task = Task { try await TradeHandshake.request(channel: TradeFramedChannel(stream: a), me: me) }
        try await Task.sleep(for: .milliseconds(100))
        request?.decline()
        do { _ = try await task.value; XCTFail("should throw") } catch { XCTAssertEqual(error as? TradeNearbyError, .declined) }
        XCTAssertGreaterThanOrEqual(a.closeCalls, 1)
        XCTAssertGreaterThanOrEqual(b.closeCalls, 1)
    }

    func test_Given_TheRequesterVanishesBeforeTheVerdict_When_TheListenerAccepts_Then_ItThrowsConnectionFailed() async throws {
        let (a, b) = pipe()
        var request: TradeIncomingRequest?
        let l = TradeHandshakeListener { request = $0 }; l.listen(on: b)
        let ca = TradeFramedChannel(stream: a)
        let task = Task { try await TradeHandshake.request(channel: ca, me: me) }
        try await Task.sleep(for: .milliseconds(100))
        ca.close()
        task.cancel()
        _ = try? await task.value
        await settle()
        do { _ = try await XCTUnwrap(request).accept(); XCTFail("should throw") } catch { XCTAssertEqual(error as? TradeNearbyError, .connectionFailed) }
    }

    func test_Given_AnUnreadableIntro_When_ItArrives_Then_NoRequestIsMadeAndTheLinkCloses() async throws {
        let (a, b) = pipe()
        var delivered = 0
        let l = TradeHandshakeListener { _ in delivered += 1 }; l.listen(on: b)
        a.write(TradeFrame.encode(Data("not json".utf8)))
        await settle()
        XCTAssertEqual(delivered, 0)
        XCTAssertGreaterThanOrEqual(b.closeCalls, 1)
    }

    func test_Given_ATimeoutGate_When_NothingResolvesIt_Then_WaitThrowsConnectionFailedAndAnEarlyResultIsKept() async throws {
        let slow = TradeGate()
        do { try await slow.wait(timeout: .milliseconds(30)); XCTFail("should throw") } catch { XCTAssertEqual(error as? TradeNearbyError, .connectionFailed) }
        let early = TradeGate()
        early.open(); early.fail()
        try await early.wait()
        XCTAssertFalse(early.hasFailed)
    }
}
