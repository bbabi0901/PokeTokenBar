import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #105, part 1: withdrawing an offer at the trade table (D54; builds on #96 session, #102 screen).
// Session level: two real `CompanionStore`s on temp saves, two `TradeSession`s over a paired in-memory channel with explicit delivery.
// Screen level: two `TradeScreenModel`s over fake transports, as in `TradeScreenScenarioTests` (their helpers are file-private, so these are copies).
//
// Interface these tests assume (new; see report).
//   Core/TradeSession.swift
//     func withdraw() throws
//       // Takes back my offer. Nothing offered -> returns, nothing sent. Once the ready step began -> throws .tooLate; ended -> .notActive.
//       // Afterwards: no offer of mine (confirm() throws .noOffer), rev + 1, both confirmations cleared, store.tradeOfferedID nil (the individual is free).
//       // The partner's session: partnerOffer nil, both confirmations cleared, confirm() throws .noOffer, a confirm made for the old rev is ignored.
//   Wire form the failure tests rely on: a withdraw is `{"type":"offer","rev":N}` with NO "slot" key, N = the sender's next rev.
//     Received strictly: no rev, a rev that is not above the partner's last rev, a non-number rev, or one after the ready step began
//     -> the receiving session ends .cancelled(.protocolViolation) and closes the channel (the other side then sees .cancelled(.disconnected)).
//   TradeScreenModel.toggleOffer(slot) on my own offered cell calls session.withdraw(): the partner model's theirOffer becomes nil
//     (theirName ""), both confirms clear, canConfirm is false on both models until both offer again; offering another cell shows on the partner again.
//   TradeScreenScenarioTests (existing): no assertion there contradicts the new behavior, so none was changed.

// MARK: Fixtures (raw JSON in today's on-disk shape)

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let lines: [Int: EvoLine] = [
    1: line(1, node(1, [node(2, [node(3)])])),
    63: line(63, node(63, [node(64, [node(65)])])),
    172: line(172, node(172, [node(25, [node(26)])])),
]
private struct Provider: PokeProviding {
    var missing: Set<Int> = []
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard !missing.contains(baseSpeciesID), let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
private func monBody(_ id: String, path: [Int], planned: [Int], level: Int = 40, nature: String = "hardy") -> String {
    let exp = start(level, path.last!)
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"\#(nature)","friendship":0,"profile":{"instanceID":"\#(id)","seed":4242,"gender":"male","ivs":{"hp":31,"attack":7,"defense":19,"specialAttack":2,"specialDefense":28,"speed":13},"abilitySlot":3,"abilityName":"static","abilityIsHidden":true,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func kadabra(_ id: String, level: Int = 36) -> String { monBody(id, path: [63, 64], planned: [63, 64, 65], level: level) }
private func pikachu(_ id: String, level: Int = 40) -> String { monBody(id, path: [172, 25], planned: [172, 25, 26], level: level) }
private func slot(_ id: String, _ mon: String) -> String { #"{"id":"\#(id)","mon":\#(mon)}"# }
private func eggSlot(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }

/// `boxes`: each box's individuals, then its eggs. The party is the representative "me" plus `partyMates`.
private func save(boxes: [(mons: [String], eggs: [String])], partyMates: [String] = [], applied: [String] = []) -> String {
    let boxJSON = boxes.map { #"{"mons":[\#($0.mons.joined(separator: ","))],"eggs":[\#($0.eggs.joined(separator: ","))]}"# }.joined(separator: ",")
    let party = ([slot("me", monBody("me", path: [1], planned: [1], level: 5))] + partyMates).joined(separator: ",")
    let appliedJSON = applied.map { "\"\($0)\"" }.joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party)],"boxes":[\#(boxJSON)],"representativeID":"me","dex":[],"inventory":{},"friendshipDate":"d1","candyFeatureSeeded":true,"appliedTradeIDs":[\#(appliedJSON)]}"#
}

// MARK: Fake link (in-memory channel pair, explicit delivery)

private func messageType(_ data: Data) -> String? {
    ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["type"] as? String
}

@MainActor private final class FakeChannel: TradeChannel {
    var onReceive: ((Data) async -> Void)?
    var onDisconnect: (() async -> Void)?
    fileprivate let isA: Bool
    fileprivate unowned let link: FakeLink
    init(isA: Bool, link: FakeLink) { self.isA = isA; self.link = link }
    private(set) var sent: [Data] = []
    var sentTypes: [String] { sent.compactMap(messageType) }
    func send(_ data: Data) { sent.append(data); link.enqueue(data, fromA: isA) }
    func close() { link.hangUp(byA: isA) }
}

@MainActor private final class FakeLink {
    private var queue: [(toA: Bool, data: Data)] = []
    private var tell: [Bool] = []   // sides that still have to hear the link went away
    private(set) var connected = true
    /// Message types that stay queued until removed from this set.
    var held: Set<String> = []
    private(set) var a: FakeChannel!
    private(set) var b: FakeChannel!
    init() { a = FakeChannel(isA: true, link: self); b = FakeChannel(isA: false, link: self) }

    fileprivate func enqueue(_ data: Data, fromA: Bool) { if connected { queue.append((!fromA, data)) } }
    fileprivate func hangUp(byA: Bool) { if connected { connected = false; queue.removeAll(); tell.append(!byA) } }
    /// Bytes delivered now, bypassing the queue (a raw injection).
    func deliver(_ data: Data, to side: Side) async { await (side == .a ? a : b).onReceive?(data) }
    enum Side { case a, b }
    /// The link dies under both sides.
    func cut() { if connected { connected = false; queue.removeAll(); tell = [true, false] } }

    func pump() async {
        while true {
            if !tell.isEmpty {
                let toA = tell.removeFirst()
                await (toA ? a : b).onDisconnect?()
                continue
            }
            guard connected, let i = queue.firstIndex(where: { !held.contains(messageType($0.data) ?? "?") }) else { return }
            let m = queue.remove(at: i)
            await (m.toA ? a : b).onReceive?(m.data)
        }
    }
}

// MARK: Fake transport (records calls, answers by peer)

@MainActor private final class Call {
    var cont: CheckedContinuation<any TradeChannel, Error>?
    private(set) var finished = false
    @discardableResult func finish(_ r: Result<any TradeChannel, Error>) -> Bool {
        guard !finished, let cont else { return false }
        finished = true
        cont.resume(with: r)
        return true
    }
}

@MainActor private final class World {
    var transports: [String: FakeTransport] = [:]
    var links: [FakeLink] = []
    func pump() async { for l in links { await l.pump() } }
}

@MainActor private final class FakeTransport: TradeTransport {
    let kind: TradeTransportKind
    let me: TradePeer
    private unowned let world: World
    var onPeersChanged: (([TradePeer]) -> Void)?
    var onIncoming: ((TradeIncomingRequest) -> Void)?
    private(set) var starts = 0, stops = 0
    private(set) var running = false
    private(set) var connectCalls: [String] = []
    var failure: TradeNearbyError?
    init(_ kind: TradeTransportKind, me: TradePeer, world: World) { self.kind = kind; self.me = me; self.world = world }

    func start() { starts += 1; running = true }
    func stop() { stops += 1; running = false }
    func show(_ peers: [TradePeer]) { onPeersChanged?(peers) }

    func connect(to peer: TradePeer) async throws -> any TradeChannel {
        connectCalls.append(peer.deviceID)
        if let failure { throw failure }
        guard let remote = world.transports[peer.deviceID] else { throw TradeNearbyError.peerNotFound }
        let call = Call(), me = me, world = world
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<any TradeChannel, Error>) in
                call.cont = cont
                guard let handler = remote.onIncoming else { call.finish(.failure(TradeNearbyError.declined)); return }
                handler(TradeIncomingRequest(peer: me, accept: {
                    let link = FakeLink()
                    guard call.finish(.success(link.a)) else { throw TradeNearbyError.connectionFailed }
                    world.links.append(link)
                    return link.b
                }, decline: { _ = call.finish(.failure(TradeNearbyError.declined)) }))
            }
        } onCancel: {
            Task { @MainActor in _ = call.finish(.failure(CancellationError())) }
        }
    }
}


// MARK: Device = one Mac

@MainActor
private struct Device {
    let id: String
    let name: String
    let store: CompanionStore
    let file: URL
    let transport: FakeTransport
    let nearby: TradeNearby
    let model: TradeScreenModel
    var peer: TradePeer { TradePeer(deviceID: id, displayName: name) }
}

@MainActor
final class TradeWithdrawScenarioTests: XCTestCase {
    // MARK: Plumbing

    private func tempFile(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-withdraw-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state-\(name).json")
    }

    private func launch(file: URL) throws -> CompanionStore {
        let suite = "trade-withdraw-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func bytes(_ f: URL) throws -> Data { try Data(contentsOf: f) }
    private func isResult(_ p: TradeScreenModel.Phase) -> Bool { if case .result = p { return true }; return false }
    private func json(_ data: Data?) -> [String: Any] { ((try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any]) ?? [:] }

    /// A boxes a Kadabra ("kad"), a Psyduck ("psy") and a second Kadabra ("kad2"); B boxes a Pikachu ("pik").
    private func saves() -> (a: String, b: String) {
        (save(boxes: [([kadabra("kad"), monBody("psy", path: [54], planned: [54, 55], level: 18), kadabra("kad2", level: 20)], [])]),
         save(boxes: [([pikachu("pik")], [])]))
    }

    // MARK: Session level rig

    private struct Rig {
        var storeA: CompanionStore, storeB: CompanionStore
        var fileA: URL, fileB: URL
        var link: FakeLink
        var sa: TradeSession, sb: TradeSession
    }

    private func rig() throws -> Rig {
        let fileA = try tempFile("a"), fileB = try tempFile("b")
        let s = saves()
        try Data(s.a.utf8).write(to: fileA)
        try Data(s.b.utf8).write(to: fileB)
        let storeA = try launch(file: fileA), storeB = try launch(file: fileB)
        let link = FakeLink()
        return Rig(storeA: storeA, storeB: storeB, fileA: fileA, fileB: fileB, link: link,
                   sa: TradeSession(store: storeA, channel: link.a, deviceID: "device-A", trainerName: "Red"),
                   sb: TradeSession(store: storeB, channel: link.b, deviceID: "device-B", trainerName: "Blue"))
    }

    /// Both start, A offers `a`, B offers "pik", everything delivered.
    private func offered(_ r: Rig, _ a: String = "kad") async throws {
        try r.sa.start()
        try r.sb.start()
        try r.sa.offer(slotID: a)
        try r.sb.offer(slotID: "pik")
        await r.link.pump()
    }

    private var psyduck: TradePartnerOffer { TradePartnerOffer(speciesID: 54, isEgg: false) }

    // MARK: AC1 session

    func test_Given_BothOffered_When_AWithdraws_Then_BSeesNoOfferFromAAHasNothingOfferedAndTheWireIsAnOfferWithTheNextRevAndNoSlot() async throws {
        let r = try rig()
        try await offered(r)
        XCTAssertEqual(r.sb.partnerOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
        let sentBefore = r.link.a.sent.count
        try r.sa.withdraw()
        await r.link.pump()
        XCTAssertNil(r.sb.partnerOffer, "B no longer sees A's offer")
        XCTAssertEqual(r.sa.partnerOffer, TradePartnerOffer(speciesID: 25, isEgg: false), "B's offer is untouched")
        XCTAssertEqual(r.link.a.sent.count, sentBefore + 1)
        let wire = json(r.link.a.sent.last)
        XCTAssertEqual(wire["type"] as? String, "offer")
        XCTAssertEqual(wire["rev"] as? Int, 2, "the rev went up from the first offer")
        XCTAssertNil(wire["slot"], "a withdraw carries no slot")
        XCTAssertThrowsError(try r.sa.confirm()) { XCTAssertEqual($0 as? TradeSessionError, .noOffer) }
        XCTAssertNil(r.sa.outcome)
        XCTAssertNil(r.sb.outcome)
    }

    func test_Given_AWithdrewKadabra_When_AOffersPsyduck_Then_BSeesPsyduckAgainAndANewWithdrawUsesAHigherRev() async throws {
        let r = try rig()
        try await offered(r)
        try r.sa.withdraw()
        await r.link.pump()
        try r.sa.offer(slotID: "psy")
        await r.link.pump()
        XCTAssertEqual(r.sb.partnerOffer, psyduck)
        try r.sa.withdraw()
        await r.link.pump()
        XCTAssertNil(r.sb.partnerOffer)
        XCTAssertEqual(json(r.link.a.sent.last)["rev"] as? Int, 4, "offer 1, withdraw 2, offer 3, withdraw 4")
    }

    // MARK: AC2 session

    func test_Given_BConfirmedAndAConfirmedToo_When_AWithdraws_Then_BothConfirmationsAreClearedOnBothSides() async throws {
        let r = try rig()
        try await offered(r)
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sa.partnerConfirmed)
        try r.sa.withdraw()
        await r.link.pump()
        XCTAssertFalse(r.sb.iConfirmed, "B's confirm is cleared")
        XCTAssertFalse(r.sa.partnerConfirmed)
        let r2 = try rig()
        try await offered(r2)
        try r2.sa.confirm()
        await r2.link.pump()
        XCTAssertTrue(r2.sb.partnerConfirmed)
        try r2.sa.withdraw()
        await r2.link.pump()
        XCTAssertFalse(r2.sa.iConfirmed, "the withdrawer's own confirm is cleared")
        XCTAssertFalse(r2.sb.partnerConfirmed)
    }

    func test_Given_BConfirmedAndAWithdrew_When_AOffersPsyduckAndBothConfirmAgain_Then_TheTradeCompletesWithPsyduckAndBothSavesAreSwapped() async throws {
        let r = try rig()
        try await offered(r)
        try r.sb.confirm()
        await r.link.pump()
        try r.sa.withdraw()
        await r.link.pump()
        try r.sa.offer(slotID: "psy")
        await r.link.pump()
        XCTAssertNil(r.sa.outcome, "B's old confirm did not carry over")
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertNil(r.sa.outcome, "A's confirm alone is not enough")
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .completed(gave: "psy", received: "pik", evolvedTo: nil))
        XCTAssertEqual(r.sb.outcome, .completed(gave: "pik", received: "psy", evolvedTo: nil))
        XCTAssertTrue(r.storeA.owns(id: "kad"), "the withdrawn Kadabra stayed")
        XCTAssertTrue(r.storeA.owns(id: "pik"))
        XCTAssertFalse(r.storeA.owns(id: "psy"))
        XCTAssertTrue(r.storeB.owns(id: "psy"))
    }

    // MARK: AC3 session

    func test_Given_AWithdrew_When_EitherSideConfirms_Then_BothAreRefusedNothingTradesAndBothSavesAreByteIdentical() async throws {
        let r = try rig()
        try await offered(r)
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try r.sa.withdraw()
        await r.link.pump()
        XCTAssertThrowsError(try r.sa.confirm()) { XCTAssertEqual($0 as? TradeSessionError, .noOffer) }
        XCTAssertThrowsError(try r.sb.confirm()) { XCTAssertEqual($0 as? TradeSessionError, .noOffer) }
        await r.link.pump()
        XCTAssertNil(r.sa.outcome)
        XCTAssertNil(r.sb.outcome)
        XCTAssertFalse(r.sa.iConfirmed)
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertFalse(r.link.b.sentTypes.contains("confirm"))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
    }

    // MARK: AC4 session

    func test_Given_AOfferedKadabra_When_AWithdraws_Then_TheLockIsReleasedSoItMovesToThePartyAndAnotherOneCanBeReleased() async throws {
        let r = try rig()
        try await offered(r)
        XCTAssertEqual(r.storeA.tradeOfferedID, "kad")
        XCTAssertFalse(r.storeA.moveToParty(slotID: "kad"), "locked while offered")
        try r.sa.withdraw()
        XCTAssertNil(r.storeA.tradeOfferedID)
        XCTAssertTrue(r.storeA.moveToParty(slotID: "kad"), "free again")
        try r.sa.offer(slotID: "kad2")
        XCTAssertFalse(r.storeA.release(slotID: "kad2"))
        try r.sa.withdraw()
        XCTAssertTrue(r.storeA.release(slotID: "kad2"))
        XCTAssertNil(r.storeA.state.pendingTrade)
    }

    // MARK: AC6 session — failure paths

    func test_Given_BConfirmedOnAsKadabraAndAWithdrawsAtTheSameTime_When_BothMessagesCross_Then_TheStaleConfirmIsIgnoredAndNothingTrades() async throws {
        let r = try rig()
        try await offered(r)
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try r.sa.withdraw()   // A's withdraw is queued for B ...
        try r.sb.confirm()    // ... while B confirms the old offer
        await r.link.pump()
        XCTAssertNil(r.sa.outcome)
        XCTAssertNil(r.sb.outcome)
        XCTAssertNil(r.sb.partnerOffer)
        XCTAssertFalse(r.sa.partnerConfirmed, "B's confirm belonged to the withdrawn offer")
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertThrowsError(try r.sa.confirm())
        try r.sa.offer(slotID: "psy")
        await r.link.pump()
        XCTAssertNil(r.sa.outcome, "the old confirm does not come back with the new offer")
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
    }

    func test_Given_BothConfirmedAndTheReadyStepIsHeld_When_AWithdrawIsCalledAndOneArrivesFromThePartner_Then_TheLocalCallThrowsTooLateAndTheArrivingOneCancelsTheSessionWithBothSavesByteIdentical() async throws {
        let r = try rig()
        try await offered(r)
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        r.link.held = ["ready"]
        try r.sa.confirm()
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertNil(r.sa.outcome)
        let sentBefore = r.link.a.sent.count
        XCTAssertThrowsError(try r.sa.withdraw()) { XCTAssertEqual($0 as? TradeSessionError, .tooLate) }
        XCTAssertEqual(r.link.a.sent.count, sentBefore, "a refused withdraw sends nothing")
        await r.link.deliver(Data(#"{"type":"offer","rev":2}"#.utf8), to: .a)   // B's withdraw, after the ready step began
        XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation))
        await r.link.pump()
        XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected))
        XCTAssertThrowsError(try r.sa.withdraw()) { XCTAssertEqual($0 as? TradeSessionError, .notActive) }
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
    }

    func test_Given_NothingOffered_When_WithdrawIsCalled_Then_NothingHappensAndNothingIsSent() async throws {
        let r = try rig()
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        let sentA = r.link.a.sent.count
        XCTAssertNoThrow(try r.sa.withdraw())
        await r.link.pump()
        XCTAssertEqual(r.link.a.sent.count, sentA, "no message for a withdraw of nothing")
        XCTAssertNil(r.sb.partnerOffer)
        XCTAssertNil(r.sa.outcome)
        XCTAssertNil(r.sb.outcome)
        // A withdrawn offer cannot be withdrawn twice.
        try r.sa.offer(slotID: "kad")
        try r.sa.withdraw()
        await r.link.pump()
        let sentAfterFirst = r.link.a.sent.count
        XCTAssertEqual(sentAfterFirst, sentA + 2, "the offer and its withdraw were sent")
        XCTAssertNoThrow(try r.sa.withdraw())
        XCTAssertEqual(r.link.a.sent.count, sentAfterFirst, "the second withdraw sends nothing")
    }

    func test_Given_AMalformedWithdrawWithNoRevOrAStaleRev_When_ItArrivesAtA_Then_ASessionCancelsWithProtocolViolationBSeesTheCutAndSavesAreByteIdentical() async throws {
        let bad: [(String, String)] = [
            ("no rev", #"{"type":"offer"}"#),
            ("stale rev", #"{"type":"offer","rev":1}"#),       // B's first offer was rev 1: a withdraw must be higher
            ("rev zero", #"{"type":"offer","rev":0}"#),
            ("rev not a number", #"{"type":"offer","rev":"two"}"#),
        ]
        for (name, raw) in bad {
            let r = try rig()
            try await offered(r)
            let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
            await r.link.deliver(Data(raw.utf8), to: .a)
            await r.link.pump()
            XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation), name)
            XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected), name)
            XCTAssertEqual(try bytes(r.fileA), beforeA, name)
            XCTAssertEqual(try bytes(r.fileB), beforeB, name)
            XCTAssertNil(r.storeA.state.pendingTrade, name)
        }
    }

    func test_Given_NeitherSideHasOffered_When_ARawConfirmArrives_Then_TheReceiverCancelsWithProtocolViolationTheOtherSeesTheCutAndSavesAreByteIdentical() async throws {
        for toA in [true, false] {
            let r = try rig()
            try r.sa.start()
            try r.sb.start()
            await r.link.pump()
            let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
            await r.link.deliver(Data(#"{"type":"confirm","rev":1,"seen":1}"#.utf8), to: toA ? .a : .b)
            await r.link.pump()
            XCTAssertEqual(toA ? r.sa.outcome : r.sb.outcome, .cancelled(.protocolViolation), "toA=\(toA)")
            XCTAssertEqual(toA ? r.sb.outcome : r.sa.outcome, .cancelled(.disconnected), "toA=\(toA)")
            XCTAssertEqual(try bytes(r.fileA), beforeA)
            XCTAssertEqual(try bytes(r.fileB), beforeB)
        }
    }

    func test_Given_OnlyOneSideHasOffered_When_ARawConfirmArrivesAtEitherSide_Then_TheReceiverCancelsWithProtocolViolationTheOtherSeesTheCutAndSavesAreByteIdentical() async throws {
        for toOfferer in [true, false] {
            let r = try rig()
            try r.sa.start()
            try r.sb.start()
            try r.sa.offer(slotID: "kad")   // only A has offered
            await r.link.pump()
            let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
            await r.link.deliver(Data(#"{"type":"confirm","rev":1,"seen":1}"#.utf8), to: toOfferer ? .a : .b)
            await r.link.pump()
            XCTAssertEqual(toOfferer ? r.sa.outcome : r.sb.outcome, .cancelled(.protocolViolation), "toOfferer=\(toOfferer)")
            XCTAssertEqual(toOfferer ? r.sb.outcome : r.sa.outcome, .cancelled(.disconnected), "toOfferer=\(toOfferer)")
            XCTAssertEqual(try bytes(r.fileA), beforeA)
            XCTAssertEqual(try bytes(r.fileB), beforeB)
        }
    }

    // MARK: Screen level rig

    private func device(_ id: String, _ name: String, json: String, world: World) throws -> Device {
        let file = try tempFile(id)
        try Data(json.utf8).write(to: file)
        let store = try launch(file: file)
        let transport = FakeTransport(.network, me: TradePeer(deviceID: id, displayName: name), world: world)
        world.transports[id] = transport
        let nearby = TradeNearby(deviceID: id, displayName: name, transports: [transport], connectTimeout: .milliseconds(500))
        return Device(id: id, name: name, store: store, file: file, transport: transport, nearby: nearby, model: TradeScreenModel(store: store, nearby: nearby))
    }

    private func until(_ w: World, _ cond: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if cond() { return true }
            await w.pump()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
        return cond()
    }

    private func settle(_ w: World) async {
        for _ in 0..<5 {
            await w.pump()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Both at the table, A offering "kad" and B "pik".
    private func table(file: StaticString = #filePath, line: UInt = #line) async throws -> (Device, Device, World) {
        let w = World()
        let s = saves()
        let a = try device("device-A", "Red", json: s.a, world: w), b = try device("device-B", "Blue", json: s.b, world: w)
        a.model.open(); b.model.open()
        a.transport.show([b.peer]); b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted, file: file, line: line)
        b.model.accept()
        let seated = await until(w) { a.model.phase == .table && b.model.phase == .table }
        XCTAssertTrue(seated, file: file, line: line)
        a.model.toggleOffer("kad")
        b.model.toggleOffer("pik")
        let seen = await until(w) { a.model.theirOffer != nil && b.model.theirOffer != nil }
        XCTAssertTrue(seen, file: file, line: line)
        return (a, b, w)
    }

    // MARK: AC1 screen

    func test_Given_BothOfferedAtTheTable_When_ATapsTheOfferedCellAgain_Then_BsCardForAIsEmptyAndWhenAOffersPsyduckBSeesPsyduck() async throws {
        let (a, b, w) = try await table()
        XCTAssertEqual(b.model.theirOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
        a.model.toggleOffer("kad")
        XCTAssertNil(a.model.myOffer)
        let emptied = await until(w) { b.model.theirOffer == nil }
        XCTAssertTrue(emptied, "B still shows A's offer")
        XCTAssertEqual(b.model.theirName, "")
        XCTAssertFalse(b.model.canConfirm)
        XCTAssertEqual(a.model.theirOffer, TradePartnerOffer(speciesID: 25, isEgg: false), "B's card on A's screen is untouched")
        XCTAssertEqual(b.model.phase, .table)
        a.model.toggleOffer("psy")
        let again = await until(w) { b.model.theirOffer != nil }
        XCTAssertTrue(again)
        XCTAssertEqual(b.model.theirOffer, TradePartnerOffer(speciesID: 54, isEgg: false))
        XCTAssertEqual(a.model.myOffer, "psy")
    }

    // MARK: AC2 screen

    func test_Given_BConfirmed_When_AWithdrawsOnTheScreen_Then_BsConfirmIsClearedAndAfterAOffersAgainBothMustConfirmAgainToTrade() async throws {
        let (a, b, w) = try await table()
        b.model.confirm()
        let seen = await until(w) { a.model.theyConfirmed }
        XCTAssertTrue(seen)
        a.model.toggleOffer("kad")
        let cleared = await until(w) { !b.model.iConfirmed && !a.model.theyConfirmed }
        XCTAssertTrue(cleared, "B: \(b.model.iConfirmed) A: \(a.model.theyConfirmed)")
        a.model.toggleOffer("psy")
        let shown = await until(w) { b.model.theirOffer != nil }
        XCTAssertTrue(shown)
        await settle(w)
        XCTAssertEqual(a.model.phase, .table, "B's old confirm did not carry over")
        XCTAssertTrue(a.model.canConfirm)
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done, "A: \(a.model.phase) B: \(b.model.phase)")
        XCTAssertEqual(a.model.phase, .result(.received(id: "pik", species: 25, evolvedFrom: nil)))
        XCTAssertEqual(b.model.phase, .result(.received(id: "psy", species: 54, evolvedFrom: nil)))
        XCTAssertTrue(a.store.owns(id: "kad"))
    }

    // MARK: AC3 / AC4 screen

    func test_Given_AWithdrewOnTheScreen_When_BTriesToConfirm_Then_NobodyCanConfirmNothingTradesTheSavesAreByteIdenticalAndTheWithdrawnKadabraCanMoveToTheParty() async throws {
        let (a, b, w) = try await table()
        let beforeA = try Data(contentsOf: a.file), beforeB = try Data(contentsOf: b.file)
        a.model.toggleOffer("kad")
        let emptied = await until(w) { b.model.theirOffer == nil }
        XCTAssertTrue(emptied)
        XCTAssertFalse(a.model.canConfirm)
        XCTAssertFalse(b.model.canConfirm)
        a.model.confirm()
        b.model.confirm()
        await settle(w)
        XCTAssertFalse(a.model.iConfirmed)
        XCTAssertFalse(b.model.iConfirmed)
        XCTAssertEqual(a.model.phase, .table)
        XCTAssertEqual(b.model.phase, .table)
        XCTAssertEqual(try Data(contentsOf: a.file), beforeA)
        XCTAssertEqual(try Data(contentsOf: b.file), beforeB)
        XCTAssertTrue(a.store.moveToParty(slotID: "kad"), "the lock is gone")
    }
}
