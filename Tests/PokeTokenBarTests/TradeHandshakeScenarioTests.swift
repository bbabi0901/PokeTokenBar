import MultipeerConnectivity
import Network
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #98 rework 1: the intro/accept handshake, its pre-accept limits, a link that ends before the channel exists, and encryption.
//
// Interface these tests assume (new in rework 1; the rest is from TradeTransportScenarioTests.swift):
//   Core/TradeFramedChannel.swift
//     TradeByteStream gains `var isClosed: Bool { get }` — the stream already ended (peer or link). A `TradeFramedChannel` made over such a stream
//     reports `onDisconnect` once as soon as a handler is set (like a link that ended right after creation), and `send` is dropped.
//   Core/TradeHandshake.swift
//     @MainActor final class TradeHandshakeListener {
//         init(introTimeout: Duration = .seconds(10), deliver: @escaping (TradeIncomingRequest) -> Void)
//         func listen(on stream: any TradeByteStream)     // replaces the static `TradeHandshake.listen`; one listener per transport, so it can count pending requests
//     }
//     Pre-accept rules: after the intro and before accept/decline any further frame closes the link and kills the request (`accept()` then throws .connectionFailed);
//     no intro within `introTimeout` closes the link; at most one request is pending per listener, a second valid intro gets "decline" and is closed;
//     intro bounds: id 1...128 UTF-8 bytes, name <= 256 bytes, else closed with no request. A pending request whose link drops frees the slot.
//     Intro frame = JSON {"id": String, "n": String, "v": Int}; verdict frames are the UTF-8 texts "accept" / "decline".
//     `TradeHandshake.request(channel:me:)` fails with .connectionFailed when the channel's link is already dead, and when the reply is neither accept nor decline.
//   Core/TradeNetworkTransport.swift
//     `static func parameters() -> NWParameters` (internal, was private); `private(set) var listenerPort: UInt16?` (set once the listener is ready).
//   Core/TradeMultipeerTransport.swift: `TradeMPCLink(myPeerID:remote:).session` stays reachable (it is today) for the encryption check.

private func frame(_ text: String) -> Data { TradeFrame.encode(Data(text.utf8)) }
private func introFrame(id: String, name: String = "Peer Mac", v: Int = 1) -> Data {
    TradeFrame.encode(try! JSONSerialization.data(withJSONObject: ["id": id, "n": name, "v": v] as [String: Any]))
}
private func settle(_ ms: Int = 30) async { for _ in 0..<5 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(ms)) }

@MainActor private final class Requests { var all: [TradeIncomingRequest] = [] }
@MainActor private final class Finished { var done = false; var error: Error? }

@MainActor
final class TradeHandshakeScenarioTests: XCTestCase {
    private func listener(timeout: Duration = .seconds(10)) -> (TradeHandshakeListener, Requests) {
        let r = Requests()
        return (TradeHandshakeListener(introTimeout: timeout) { r.all.append($0) }, r)
    }

    /// Runs `work` and reports whether it finished within 3 s and how.
    private func run(_ work: @escaping @MainActor () async throws -> Void) async -> Finished {
        let f = Finished()
        let t = Task { @MainActor in do { try await work() } catch { f.error = error }; f.done = true }
        for _ in 0..<60 where !f.done { try? await Task.sleep(for: .milliseconds(50)) }
        if !f.done { t.cancel(); await settle() }
        return f
    }

    // MARK: Listener side

    func test_Given_AValidIntro_When_TheUserDeclines_Then_TheRequesterIsToldAndTheLinkIsClosed() async {
        let (l, r) = listener(), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: "dev-B", name: "Bob Mac")); await settle()
        XCTAssertEqual(r.all.map(\.peer), [TradePeer(deviceID: "dev-B", displayName: "Bob Mac")])
        r.all[0].decline(); await settle()
        XCTAssertEqual(s.written.reduce(Data(), +), frame("decline"))
        XCTAssertEqual(s.closeCalls, 1)
    }

    func test_Given_AValidIntro_When_TheUserAccepts_Then_AcceptIsSentAndLaterFramesReachTheChannel() async throws {
        let (l, r) = listener(), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: "dev-C", name: "Carol Mac")); await settle()
        let channel = try await r.all[0].accept()
        XCTAssertEqual(s.written.reduce(Data(), +), frame("accept"))
        var got: [Data] = []
        channel.onReceive = { got.append($0) }
        s.receive(frame("hello")); await settle()
        XCTAssertEqual(got, [Data("hello".utf8)])
        XCTAssertEqual(s.closeCalls, 0)
    }

    func test_Given_APendingRequest_When_AnotherFrameArrivesBeforeTheAnswer_Then_TheLinkIsClosedTheRequestIsDeadAndTheSlotIsFree() async {
        let (l, r) = listener(), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: "dev-B")); await settle()
        s.receive(frame("offer")); await settle()
        XCTAssertEqual(s.closeCalls, 1)
        let dead = await run { _ = try await r.all[0].accept() }
        XCTAssertEqual(dead.error as? TradeNearbyError, .connectionFailed)
        let s2 = TradeFakeStream(); l.listen(on: s2)
        s2.receive(introFrame(id: "dev-C")); await settle()
        XCTAssertEqual(r.all.last?.peer.deviceID, "dev-C", "the next intro is a normal request, not auto-declined")
        XCTAssertEqual(s2.closeCalls, 0)
    }

    func test_Given_AnIntroAndAnotherFrameInTheSameRead_When_Received_Then_TheLinkIsClosedAndNoRequestStaysUsable() async {
        let (l, r) = listener(), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: "dev-B") + frame("offer")); await settle()
        XCTAssertEqual(s.closeCalls, 1)
        if let first = r.all.first {
            let dead = await run { _ = try await first.accept() }
            XCTAssertEqual(dead.error as? TradeNearbyError, .connectionFailed)
        }
        let s2 = TradeFakeStream(); l.listen(on: s2)
        s2.receive(introFrame(id: "dev-C")); await settle()
        XCTAssertEqual(r.all.last?.peer.deviceID, "dev-C")
    }

    func test_Given_ANewLinkThatSendsNoIntro_When_TheIntroTimeoutPasses_Then_ItIsClosed() async {
        let (l, r) = listener(timeout: .milliseconds(150)), s = TradeFakeStream()
        l.listen(on: s)
        await settle(60)
        XCTAssertEqual(s.closeCalls, 0, "not before the timeout")
        await settle(400)
        XCTAssertEqual(s.closeCalls, 1)
        XCTAssertTrue(r.all.isEmpty)
        s.receive(introFrame(id: "dev-B")); await settle()
        XCTAssertTrue(r.all.isEmpty, "a late intro is ignored")
    }

    func test_Given_AnIntroInTime_When_TheTimeoutWouldHavePassed_Then_ThePendingRequestIsNotClosed() async {
        let (l, r) = listener(timeout: .milliseconds(150)), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: "dev-B")); await settle(500)
        XCTAssertEqual(r.all.count, 1)
        XCTAssertEqual(s.closeCalls, 0, "the user may take longer than the intro timeout to answer")
    }

    func test_Given_OneRequestPending_When_AnotherValidIntroArrivesOnAnotherLink_Then_ItIsDeclinedAndClosedAndOnlyOneRequestWasDelivered() async {
        let (l, r) = listener(), s1 = TradeFakeStream(), s2 = TradeFakeStream()
        l.listen(on: s1); l.listen(on: s2)
        s1.receive(introFrame(id: "dev-B")); await settle()
        s2.receive(introFrame(id: "dev-C")); await settle()
        XCTAssertEqual(r.all.map(\.peer.deviceID), ["dev-B"])
        XCTAssertEqual(s2.written.reduce(Data(), +), frame("decline"))
        XCTAssertEqual(s2.closeCalls, 1)
        XCTAssertEqual(s1.closeCalls, 0)
        r.all[0].decline(); await settle()
        let s3 = TradeFakeStream(); l.listen(on: s3)
        s3.receive(introFrame(id: "dev-D")); await settle()
        XCTAssertEqual(r.all.map(\.peer.deviceID), ["dev-B", "dev-D"], "once answered, the slot is free")
    }

    func test_Given_APendingRequest_When_ItsLinkDrops_Then_AcceptFailsAndTheSlotIsFree() async {
        let (l, r) = listener(), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: "dev-B")); await settle()
        s.peerGoesAway(); await settle()
        let dead = await run { _ = try await r.all[0].accept() }
        XCTAssertEqual(dead.error as? TradeNearbyError, .connectionFailed)
        let s2 = TradeFakeStream(); l.listen(on: s2)
        s2.receive(introFrame(id: "dev-C")); await settle()
        XCTAssertEqual(r.all.last?.peer.deviceID, "dev-C")
    }

    func test_Given_IntrosOutOfBounds_When_Received_Then_NoRequestAndTheLinkIsClosed() async {
        let cases: [(String, Data)] = [
            ("id of 129 bytes", introFrame(id: String(repeating: "i", count: 129))),
            ("empty id", introFrame(id: "")),
            ("name of 257 bytes", introFrame(id: "dev-B", name: String(repeating: "n", count: 257))),
            ("not JSON", frame("hi there")),
            ("JSON without an id", TradeFrame.encode(Data(#"{"n":"x","v":1}"#.utf8))),
        ]
        for (label, bytes) in cases {
            let (l, r) = listener(), s = TradeFakeStream()
            l.listen(on: s)
            s.receive(bytes); await settle()
            XCTAssertTrue(r.all.isEmpty, label)
            XCTAssertEqual(s.closeCalls, 1, label)
        }
    }

    func test_Given_IntrosExactlyAtTheBounds_When_Received_Then_TheyAreNormalRequests() async {
        let (l, r) = listener(), s = TradeFakeStream()
        l.listen(on: s)
        s.receive(introFrame(id: String(repeating: "i", count: 128), name: String(repeating: "n", count: 256))); await settle()
        XCTAssertEqual(r.all.count, 1)
        XCTAssertEqual(s.closeCalls, 0)
    }

    // MARK: Requester side

    private func me() -> TradePeer { TradePeer(deviceID: "dev-A", displayName: "Alpha Mac") }

    func test_Given_ALiveLink_When_RequestingAndThePeerAccepts_Then_TheIntroWentOutAndTheChannelIsReturned() async {
        let s = TradeFakeStream(), channel = TradeFramedChannel(stream: s)
        let f = Finished()
        Task { @MainActor in do { _ = try await TradeHandshake.request(channel: channel, me: me()) } catch { f.error = error }; f.done = true }
        await settle()
        let sent = (try? JSONSerialization.jsonObject(with: s.written.reduce(Data(), +).dropFirst(4))) as? [String: Any]
        XCTAssertEqual(sent?["id"] as? String, "dev-A")
        XCTAssertEqual(sent?["n"] as? String, "Alpha Mac")
        s.receive(frame("accept")); await settle()
        XCTAssertTrue(f.done)
        XCTAssertNil(f.error)
    }

    func test_Given_ALiveLink_When_ThePeerAnswersDecline_Then_DeclinedIsThrown() async {
        let s = TradeFakeStream(), channel = TradeFramedChannel(stream: s)
        let f = Finished()
        Task { @MainActor in do { _ = try await TradeHandshake.request(channel: channel, me: me()) } catch { f.error = error }; f.done = true }
        await settle()
        s.receive(frame("decline")); await settle()
        XCTAssertEqual(f.error as? TradeNearbyError, .declined)
    }

    func test_Given_ALiveLink_When_TheReplyIsNeitherAcceptNorDecline_Then_ConnectionFailedNotDeclined() async {
        for reply in ["banana", "ACCEPT", ""] {
            let s = TradeFakeStream(), channel = TradeFramedChannel(stream: s)
            let f = Finished()
            Task { @MainActor in do { _ = try await TradeHandshake.request(channel: channel, me: me()) } catch { f.error = error }; f.done = true }
            await settle()
            s.receive(frame(reply)); await settle()
            XCTAssertEqual(f.error as? TradeNearbyError, .connectionFailed, "reply \"\(reply)\"")
            XCTAssertEqual(s.closeCalls, 1, "reply \"\(reply)\"")
        }
    }

    func test_Given_ALinkThatEndedBeforeTheChannelWasMade_When_Requesting_Then_ConnectionFailedInsteadOfWaitingForever() async {
        let s = TradeFakeStream(); s.isClosed = true
        let channel = TradeFramedChannel(stream: s)
        let f = await run { _ = try await TradeHandshake.request(channel: channel, me: self.me()) }
        XCTAssertTrue(f.done, "the request must not hang")
        XCTAssertEqual(f.error as? TradeNearbyError, .connectionFailed)
    }

    func test_Given_ALinkThatEndsBetweenReadyAndTheRequest_When_Requesting_Then_ConnectionFailed() async {
        let s = TradeFakeStream()
        let channel = TradeFramedChannel(stream: s)   // made while alive, then the link ends before `request` installs its handlers
        s.peerGoesAway(); await settle()
        let f = await run { _ = try await TradeHandshake.request(channel: channel, me: self.me()) }
        XCTAssertTrue(f.done, "the request must not hang")
        XCTAssertEqual(f.error as? TradeNearbyError, .connectionFailed)
    }

    // MARK: Encryption

    func test_Given_TheMultipeerLink_When_ItsSessionIsInspected_Then_EncryptionIsRequired() {
        let link = TradeMPCLink(myPeerID: MCPeerID(displayName: "a"), remote: MCPeerID(displayName: "b"))
        XCTAssertEqual(link.session.encryptionPreference, .required)
    }

    func test_Given_TheNetworkParameters_When_Inspected_Then_TheyUseTLSAndPeerToPeer() {
        let p = TradeNetworkTransport.parameters()
        XCTAssertTrue(p.defaultProtocolStack.applicationProtocols.contains { $0 is NWProtocolTLS.Options }, "TLS (PSK) is part of the stack")
        XCTAssertTrue(p.includePeerToPeer)
    }

    func test_Given_TheNetworkListener_When_APlainTCPClientSendsAValidIntro_Then_NoRequestIsRaised() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["PTB_SKIP_NETWORK_TESTS"] == "1", "PTB_SKIP_NETWORK_TESTS=1")
        let t = TradeNetworkTransport(deviceID: "dev-listener", displayName: "Listener", readyTimeout: .seconds(5))
        var requests = 0
        t.onIncoming = { _ in requests += 1 }
        t.start()
        addTeardownBlock { await MainActor.run { t.stop() } }
        for _ in 0..<100 where t.listenerPort == nil { try await Task.sleep(for: .milliseconds(100)) }
        let port = try XCTUnwrap(t.listenerPort, "the listener never became ready")
        let plain = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        plain.start(queue: .main)
        addTeardownBlock { plain.cancel() }
        plain.send(content: introFrame(id: "dev-intruder"), completion: .idempotent)
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(requests, 0, "a client without the TLS-PSK handshake never reaches the intro")
    }
}
