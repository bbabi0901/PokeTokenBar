import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #102 (trade screen: nearby list, trade table, result; epic #93; D28, D50, D52, D53).
// Two real `CompanionStore`s on temp saves (never the real save, never `UserDefaults.standard`) each get a `TradeScreenModel`.
// The models talk through `TradeNearby` over a fake transport pair: a request reaches the other Mac's incoming prompt, accepting opens
// an in-memory channel pair whose messages are delivered by an explicit pump (so a test can hold a message type). No network, no rendering.
//
// Interface these tests assume (new; see report). Nothing else of the existing API changes.
//   Core/TradeScreenModel.swift
//     enum TradeScreenResult: Equatable, Sendable {
//         case received(id: String, species: Int?, evolvedFrom: Int?)   // species = what it is now (nil = egg); evolvedFrom = the species before the arrival evolution
//         case cancelled(TradeCancelReason)
//         case interrupted                                               // the link died after this side journaled its commit
//         case recovered(applied: Bool)                                  // reconnect reconciliation of a journal
//         func title(in l: L, name: String) -> String                    // name = the received individual's shown name (ignored by non-received)
//         func detail(in l: L, name: String, fromName: String? = nil) -> String?   // rework 1: fromName = the species name before the evolution; cancelled: the reason line; received after an evolution: "... evolved into <name>!"; plain received: nil
//     }
//     enum TradeScreenNotice: Equatable, Sendable { case declined, connectionFailed; func text(in l: L) -> String }
//     @MainActor @Observable final class TradeScreenModel {
//         enum Phase: Equatable { case lobby, requesting(TradePeer), incoming(TradePeer), table, trading, result(TradeScreenResult) }
//         init(store: CompanionStore, nearby: TradeNearby)               // trainer name = nearby.displayName, device id = nearby.deviceID; starts nothing
//         private(set) var phase: Phase
//         private(set) var peers: [TradePeer]                            // nearby.peers, kept current
//         private(set) var notice: TradeScreenNotice?                    // set by a decline / a failed connect; the phase is .lobby then
//         var trainerName: String { get }
//         var hasPendingTrade: Bool { get }                              // store.state.pendingTrade != nil
//         private(set) var isConfirmingClear: Bool                       // "clear the record" asked once, not yet confirmed
//         private(set) var myOffer: String?                              // slot id on my card
//         private(set) var theirOffer: TradePartnerOffer?
//         private(set) var iConfirmed: Bool; private(set) var theyConfirmed: Bool
//         var canConfirm: Bool { get }                                   // both offered, not confirmed yet, not trading
//         let boxes: BoxController                                       // the table's box paging (boxIndex / goNext())
//         func canOffer(_ slotID: String) -> Bool                        // a boxed individual/egg, table open, I have not confirmed, not trading
//         func open()  func close()                                      // start / stop advertising and browsing; close also ends a session in progress
//         func request(_ peer: TradePeer)  func cancelRequest()
//         func accept()  func decline()                                  // for the incoming request
//         func toggleOffer(_ slotID: String)                             // offers it; the same slot again withdraws; another slot replaces
//         func confirm()  func unconfirm()  func cancelTrade()
//         func dismissResult()                                           // result -> lobby
//         func askClearPendingTrade()  func clearPendingTrade()          // two steps: ask (isConfirmingClear), then clear (store.clearPendingTrade())
//     }
//   UI/PopoverView.swift  PopoverNavigation gains
//     private(set) var tradeScreen: TradeScreenModel?                    // non-nil = the trade screen replaces the Box tab's content (tab stays .box)
//     func openTrade(_ model: TradeScreenModel)                          // sets tradeScreen, model.open()
//     func closeTrade()                                                  // model.close(), tradeScreen = nil
//     reset() and leaving the .box tab also do closeTrade()
//   Behavior the tests rely on: the model advances by itself as the session / transport report (no extra "refresh" call); the requester
//   goes to .table when its connect succeeds, the receiver when accept() succeeds; both confirmed = .trading until the result; a result
//   comes from the session outcome; request(peer) while a journal names another partner does nothing.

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
    private(set) var closeCalls = 0
    init(isA: Bool, link: FakeLink) { self.isA = isA; self.link = link }
    func send(_ data: Data) { link.enqueue(data, fromA: isA) }
    func close() { closeCalls += 1; link.hangUp(byA: isA) }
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

/// Holds one accept (the receiving Mac's connection is "not up yet") until opened.
@MainActor private final class Latch { var open = false }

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
    /// The next incoming request's `accept()` does not finish until `releaseHeld()`.
    var holdNextAccept = false
    private var latches: [Latch] = []
    func releaseHeld() { latches.forEach { $0.open = true } }
    init(_ kind: TradeTransportKind, me: TradePeer, world: World) { self.kind = kind; self.me = me; self.world = world }

    func start() { starts += 1; running = true }
    func stop() { stops += 1; running = false }
    func show(_ peers: [TradePeer]) { onPeersChanged?(peers) }

    func connect(to peer: TradePeer) async throws -> any TradeChannel {
        connectCalls.append(peer.deviceID)
        if let failure { throw failure }
        guard let remote = world.transports[peer.deviceID] else { throw TradeNearbyError.peerNotFound }
        let call = Call(), me = me, world = world
        let latch: Latch? = remote.holdNextAccept ? Latch() : nil
        if let latch { remote.holdNextAccept = false; remote.latches.append(latch) }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<any TradeChannel, Error>) in
                call.cont = cont
                guard let handler = remote.onIncoming else { call.finish(.failure(TradeNearbyError.declined)); return }
                handler(TradeIncomingRequest(peer: me, accept: {
                    if let latch { while !latch.open { try? await Task.sleep(for: .milliseconds(5)) } }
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
    let transports: [FakeTransport]
    let nearby: TradeNearby
    let model: TradeScreenModel
    var transport: FakeTransport { transports[0] }
    var peer: TradePeer { TradePeer(deviceID: id, displayName: name) }
}

@MainActor
final class TradeScreenScenarioTests: XCTestCase {
    // MARK: Plumbing

    private func tempFile(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-screen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state-\(name).json")
    }

    private func launch(file: URL, missing: Set<Int> = []) throws -> CompanionStore {
        let suite = "trade-screen-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(missing: missing), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func device(_ id: String, _ name: String, json: String, world: World, missing: Set<Int> = [], kinds: [TradeTransportKind] = [.network]) throws -> Device {
        let file = try tempFile(id)
        try Data(json.utf8).write(to: file)
        let store = try launch(file: file, missing: missing)
        let me = TradePeer(deviceID: id, displayName: name)
        let transports = kinds.map { FakeTransport($0, me: me, world: world) }
        world.transports[id] = transports[0]
        let nearby = TradeNearby(deviceID: id, displayName: name, transports: transports, connectTimeout: .milliseconds(500))
        return Device(id: id, name: name, store: store, file: file, transports: transports, nearby: nearby,
                      model: TradeScreenModel(store: store, nearby: nearby))
    }

    private func bytes(_ f: URL) throws -> Data { try Data(contentsOf: f) }
    private func ids(_ s: CompanionStore, _ box: Int = 0) -> [String?] { s.state.boxes[box].mons.map { $0.profile?.instanceID } }

    /// Pumps the links and yields until `cond` holds (up to ~2 s).
    private func until(_ w: World, _ cond: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if cond() { return true }
            await w.pump()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
        return cond()
    }

    /// Lets everything that is going to happen happen.
    private func settle(_ w: World) async {
        for _ in 0..<5 {
            await w.pump()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// A requests B, B accepts, both are at the table.
    private func toTable(_ a: Device, _ b: Device, _ w: World, file: StaticString = #filePath, line: UInt = #line) async {
        a.model.open()
        b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted, "B was asked: \(b.model.phase)", file: file, line: line)
        b.model.accept()
        let seated = await until(w) { a.model.phase == .table && b.model.phase == .table }
        XCTAssertTrue(seated, "A: \(a.model.phase) B: \(b.model.phase)", file: file, line: line)
        await settle(w)
    }

    /// Both at the table with A offering `offerA` and B `offerB`.
    private func offered(_ a: Device, _ b: Device, _ w: World, _ offerA: String, _ offerB: String, file: StaticString = #filePath, line: UInt = #line) async {
        await toTable(a, b, w, file: file, line: line)
        a.model.toggleOffer(offerA)
        b.model.toggleOffer(offerB)
        let seen = await until(w) { a.model.theirOffer != nil && b.model.theirOffer != nil }
        XCTAssertTrue(seen, "offers crossed", file: file, line: line)
    }

    private func world2(a: String, b: String, missingB: Set<Int> = []) throws -> (Device, Device, World) {
        let w = World()
        return (try device("device-A", "Red", json: a, world: w), try device("device-B", "Blue", json: b, world: w, missing: missingB), w)
    }

    /// Standard Given: A boxes a Kadabra (and a second one), B boxes a Pikachu (and an egg).
    private func kadabraPikachu() throws -> (Device, Device, World) {
        try world2(a: save(boxes: [([kadabra("kad"), kadabra("kad2", level: 20)], [])], partyMates: [slot("mate", monBody("mate", path: [1], planned: [1, 2, 3], level: 9))]),
                   b: save(boxes: [([pikachu("pik")], [eggSlot("egg-b")])]))
    }

    private func isResult(_ p: TradeScreenModel.Phase) -> Bool { if case .result = p { return true }; return false }

    // MARK: AC1 — the entry, and browsing only while the screen is open

    func test_Given_ABoxTab_When_TheTradeScreenIsOpenedAndThenBackIsPressed_Then_TheScreenShowsBrowsingStartsAndStopsAndTheTabStaysBox() throws {
        let (a, _, _) = try kadabraPikachu()
        let nav = PopoverNavigation()
        nav.tab = .box
        XCTAssertNil(nav.tradeScreen)
        XCTAssertEqual(a.transport.starts, 0, "nothing advertises before the screen opens")
        nav.openTrade(a.model)
        XCTAssertTrue(nav.tradeScreen === a.model)
        XCTAssertEqual(nav.tab, .box)
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertEqual(a.transport.starts, 1)
        XCTAssertTrue(a.transport.running)
        nav.closeTrade()
        XCTAssertNil(nav.tradeScreen)
        XCTAssertEqual(nav.tab, .box, "back returns to the box")
        XCTAssertEqual(a.transport.stops, 1)
        XCTAssertFalse(a.transport.running)
    }

    func test_Given_TheTradeScreenIsOpen_When_ThePopoverResetsOrTheTabLeavesBox_Then_BrowsingStopsAndTheScreenIsGone() throws {
        for leave in ["reset", "tab"] {
            let (a, _, _) = try kadabraPikachu()
            let nav = PopoverNavigation()
            nav.tab = .box
            nav.openTrade(a.model)
            XCTAssertTrue(a.transport.running, leave)
            if leave == "reset" { nav.reset() } else { nav.tab = .shop }
            XCTAssertNil(nav.tradeScreen, leave)
            XCTAssertFalse(a.transport.running, leave)
            XCTAssertEqual(a.transport.stops, 1, leave)
        }
    }

    func test_Given_AModelThatWasNeverOpened_When_OpenedClosedAndOpenedAgain_Then_TheTransportStartsOnlyWhenOpenAndPeersAreGoneAfterClose() throws {
        let (a, b, _) = try kadabraPikachu()
        XCTAssertEqual(a.transport.starts, 0)
        XCTAssertEqual(a.model.trainerName, "Red")
        a.model.open()
        a.transport.show([b.peer])
        XCTAssertEqual(a.model.peers, [b.peer])
        a.model.close()
        XCTAssertFalse(a.transport.running)
        XCTAssertEqual(a.model.peers, [], "closing forgets the list")
        a.model.open()
        XCTAssertEqual(a.transport.starts, 2)
        XCTAssertTrue(a.transport.running)
    }

    // MARK: AC2 — list, request, cancel, decline

    func test_Given_TwoPeersVisible_When_OneDisappears_Then_TheListShowsTwoRowsThenOne() throws {
        let (a, b, _) = try kadabraPikachu()
        let carol = TradePeer(deviceID: "device-C", displayName: "Carol Mac")
        a.model.open()
        a.transport.show([carol, b.peer])
        XCTAssertEqual(a.model.peers, [b.peer, carol], "sorted by name: Blue, Carol Mac")
        a.transport.show([carol])
        XCTAssertEqual(a.model.peers, [carol])
        a.transport.show([])
        XCTAssertEqual(a.model.peers, [])
    }

    func test_Given_APeerInTheList_When_ARequestsAndThenCancels_Then_AWaitsThenIsBackInTheListWithoutANoticeAndNoSessionRuns() async throws {
        let (a, b, w) = try kadabraPikachu()
        a.model.open()
        b.model.open()
        a.transport.show([b.peer])
        a.model.request(b.peer)
        let waiting = await until(w) { a.model.phase == .requesting(b.peer) }
        XCTAssertTrue(waiting, "\(a.model.phase)")
        XCTAssertEqual(a.transport.connectCalls, ["device-B"])
        a.model.cancelRequest()
        XCTAssertEqual(a.model.phase, .lobby)
        await settle(w)
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertNil(a.model.notice, "a cancel is not a failure")
        XCTAssertFalse(a.store.isTradeSessionRunning)
        XCTAssertEqual(a.model.peers, [b.peer])
    }

    func test_Given_AHasRequestedB_When_BDeclines_Then_AShowsTheDeclinedNoticeAndIsBackInTheList() async throws {
        let (a, b, w) = try kadabraPikachu()
        a.model.open()
        b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        b.model.decline()
        let back = await until(w) { a.model.notice != nil }
        XCTAssertTrue(back)
        XCTAssertEqual(a.model.notice, .declined)
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertEqual(a.model.peers, [b.peer], "still in the list")
        XCTAssertFalse(a.store.isTradeSessionRunning)
        XCTAssertFalse(b.store.isTradeSessionRunning)
    }

    // MARK: AC3 — incoming request

    func test_Given_ARequestedB_When_BAccepts_Then_BothMovesToTheTableAndEachRunsASession() async throws {
        let (a, b, w) = try kadabraPikachu()
        await toTable(a, b, w)
        XCTAssertEqual(a.model.phase, .table)
        XCTAssertEqual(b.model.phase, .table)
        XCTAssertTrue(a.store.isTradeSessionRunning)
        XCTAssertTrue(b.store.isTradeSessionRunning)
        XCTAssertNil(a.model.myOffer)
        XCTAssertNil(b.model.theirOffer)
    }

    func test_Given_ARequestedB_When_BDeclines_Then_BStaysInTheListAndNothingOpens() async throws {
        let (a, b, w) = try kadabraPikachu()
        a.model.open()
        b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        b.model.decline()
        await settle(w)
        XCTAssertEqual(b.model.phase, .lobby)
        XCTAssertEqual(b.model.peers, [a.peer])
        XCTAssertTrue(w.links.isEmpty, "no channel was opened")
        XCTAssertFalse(b.store.isTradeSessionRunning)
    }

    // MARK: AC4 — table: offer, withdraw, confirm

    func test_Given_ATable_When_AOffersKadabraAndBOffersPikachu_Then_EachSeesTheOthersCardAndConfirmEnablesOnlyOnceBothOffered() async throws {
        let (a, b, w) = try kadabraPikachu()
        await toTable(a, b, w)
        XCTAssertFalse(a.model.canConfirm)
        a.model.toggleOffer("kad")
        XCTAssertEqual(a.model.myOffer, "kad")
        let sent = await until(w) { b.model.theirOffer != nil }
        XCTAssertTrue(sent, "the offer reached B")
        XCTAssertEqual(b.model.theirOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
        XCTAssertFalse(a.model.canConfirm, "B has offered nothing yet")
        XCTAssertFalse(b.model.canConfirm, "B itself has offered nothing yet")
        b.model.toggleOffer("pik")
        let both = await until(w) { a.model.theirOffer != nil }
        XCTAssertTrue(both)
        XCTAssertEqual(a.model.theirOffer, TradePartnerOffer(speciesID: 25, isEgg: false))
        XCTAssertEqual(b.model.myOffer, "pik")
        XCTAssertTrue(a.model.canConfirm)
        XCTAssertTrue(b.model.canConfirm)
    }

    func test_Given_BOffersAnEgg_When_ALooksAtTheTable_Then_TheCardIsAnEggWithNoSpecies() async throws {
        let (a, b, w) = try kadabraPikachu()
        await toTable(a, b, w)
        b.model.toggleOffer("egg-b")
        let seen = await until(w) { a.model.theirOffer != nil }
        XCTAssertTrue(seen)
        XCTAssertEqual(a.model.theirOffer, TradePartnerOffer(speciesID: nil, isEgg: true))
    }

    func test_Given_AOfferedKadabra_When_ATapsTheSameCellAgain_Then_TheCardIsEmptyAConfirmDoesNothingAndBConfirmingAloneTradesNothing() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        a.model.toggleOffer("kad")
        XCTAssertNil(a.model.myOffer)
        XCTAssertFalse(a.model.canConfirm)
        a.model.confirm()
        XCTAssertFalse(a.model.iConfirmed)
        b.model.confirm()
        await settle(w)
        XCTAssertEqual(a.model.phase, .table)
        XCTAssertEqual(b.model.phase, .table)
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
    }

    func test_Given_APartyMemberTheRepresentativeAndAnUnknownId_When_TheyAreTapped_Then_NoneIsOfferedAndNothingReachesB() async throws {
        let (a, b, w) = try kadabraPikachu()
        await toTable(a, b, w)
        XCTAssertTrue(a.model.canOffer("kad"))
        for refused in ["mate", "me", "nope"] {
            XCTAssertFalse(a.model.canOffer(refused), refused)
            a.model.toggleOffer(refused)
            XCTAssertNil(a.model.myOffer, refused)
        }
        await settle(w)
        XCTAssertNil(b.model.theirOffer)
        XCTAssertEqual(a.model.phase, .table, "a refused tap does not end the table")
    }

    func test_Given_ABoxOnThePageAfterTheFirst_When_ATurnsThePageAndTapsIt_Then_ItIsOfferedAndBSeesIt() async throws {
        let (a, b, w) = try world2(a: save(boxes: [([kadabra("kad")], []), ([monBody("far", path: [172, 25], planned: [172, 25, 26], level: 12)], [])]),
                                   b: save(boxes: [([pikachu("pik")], [])]))
        await toTable(a, b, w)
        XCTAssertEqual(a.model.boxes.boxIndex, 0)
        a.model.boxes.goNext()
        XCTAssertEqual(a.model.boxes.boxIndex, 1)
        XCTAssertTrue(a.model.canOffer("far"))
        a.model.toggleOffer("far")
        let seen = await until(w) { b.model.theirOffer != nil }
        XCTAssertTrue(seen)
        XCTAssertEqual(a.model.myOffer, "far")
        XCTAssertEqual(b.model.theirOffer, TradePartnerOffer(speciesID: 25, isEgg: false))
    }

    func test_Given_BothOffered_When_AConfirmsThenWithdrawsTheConfirm_Then_BSeesItAppearAndDisappearAndABoxCellsAreDimmedWhileConfirmed() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        a.model.confirm()
        XCTAssertTrue(a.model.iConfirmed)
        XCTAssertFalse(a.model.canConfirm, "already confirmed")
        XCTAssertFalse(a.model.canOffer("kad2"), "cells are dimmed while confirmed")
        let seen = await until(w) { b.model.theyConfirmed }
        XCTAssertTrue(seen)
        XCTAssertFalse(b.model.iConfirmed)
        XCTAssertEqual(b.model.phase, .table, "one confirm is not a trade")
        a.model.unconfirm()
        XCTAssertFalse(a.model.iConfirmed)
        XCTAssertTrue(a.model.canOffer("kad2"))
        let gone = await until(w) { !b.model.theyConfirmed }
        XCTAssertTrue(gone, "B no longer sees A's confirm")
        XCTAssertEqual(b.model.theirOffer, TradePartnerOffer(speciesID: 64, isEgg: false), "the offer itself stays")
        XCTAssertEqual(a.model.phase, .table)
    }

    func test_Given_BConfirmedOnAsKadabra_When_AChangesToAnotherKadabra_Then_BothConfirmsClearNothingTradesAndOnlyTheNewOneTradesAfterBothConfirmAgain() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        b.model.confirm()
        let seen = await until(w) { a.model.theyConfirmed }
        XCTAssertTrue(seen)
        a.model.toggleOffer("kad2")
        XCTAssertEqual(a.model.myOffer, "kad2", "another cell replaces the offer")
        let cleared = await until(w) { !a.model.theyConfirmed && !b.model.iConfirmed }
        XCTAssertTrue(cleared, "both confirms are gone")
        XCTAssertFalse(a.model.iConfirmed)
        XCTAssertFalse(b.model.theyConfirmed)
        await settle(w)
        XCTAssertEqual(a.model.phase, .table)
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done)
        XCTAssertEqual(a.model.phase, .result(.received(id: "pik", species: 25, evolvedFrom: nil)))
        XCTAssertTrue(a.store.owns(id: "kad"), "the first offer stayed with A")
        XCTAssertFalse(a.store.owns(id: "kad2"))
        XCTAssertTrue(b.store.owns(id: "kad2"))
        XCTAssertFalse(b.store.owns(id: "kad"))
    }

    func test_Given_BothConfirmedButTheReadyStepIsHeld_When_ATriesToChangeOrCancel_Then_BothShowTradingTheButtonsAreBlockedAndTheTradeStillCompletes() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let link = try XCTUnwrap(w.links.last)
        link.held = ["ready"]
        a.model.confirm()
        b.model.confirm()
        let trading = await until(w) { a.model.phase == .trading && b.model.phase == .trading }
        XCTAssertTrue(trading, "A: \(a.model.phase) B: \(b.model.phase)")
        XCTAssertFalse(a.model.canConfirm)
        XCTAssertFalse(a.model.canOffer("kad2"))
        a.model.toggleOffer("kad2")
        a.model.cancelTrade()
        XCTAssertEqual(a.model.myOffer, "kad", "the offer cannot change while trading")
        XCTAssertEqual(a.model.phase, .trading)
        link.held = []
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done)
        XCTAssertEqual(a.model.phase, .result(.received(id: "pik", species: 25, evolvedFrom: nil)))
    }

    // MARK: AC5 — the trade, the result, the evolution

    func test_Given_AKadabraAndBPikachuBothConfirmed_When_TheTradeRuns_Then_AResultShowsPikachuBResultShowsKadabraEvolvingToAlakazamAndBothSavesAreSwapped() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done, "A: \(a.model.phase) B: \(b.model.phase)")
        XCTAssertEqual(a.model.phase, .result(.received(id: "pik", species: 25, evolvedFrom: nil)))
        XCTAssertEqual(b.model.phase, .result(.received(id: "kad", species: 65, evolvedFrom: 64)))
        XCTAssertEqual(ids(a.store), ["kad2", "pik"])
        XCTAssertEqual(ids(b.store), ["kad"])
        XCTAssertEqual(b.store.state.individual(id: "kad")?.currentID, 65)
        XCTAssertNil(a.store.state.pendingTrade)
        XCTAssertFalse(a.store.isTradeSessionRunning)
        XCTAssertFalse(b.store.isTradeSessionRunning)
        // The original trainer is the other Mac's device id and trainer name (#100).
        XCTAssertEqual(a.store.state.individual(id: "pik")?.originalTrainer, OriginalTrainer(id: "device-B", name: "Blue"))
        XCTAssertEqual(b.store.state.individual(id: "kad")?.originalTrainer, OriginalTrainer(id: "device-A", name: "Red"))
        let reopenedA = try launch(file: a.file), reopenedB = try launch(file: b.file)
        XCTAssertEqual(reopenedA.state.boxes[0].mons.map { $0.profile?.instanceID }, ["kad2", "pik"], "written to the save")
        XCTAssertEqual(reopenedB.state.individual(id: "kad")?.currentID, 65)
        // Closing the result goes back to the list, ready for the next trade.
        a.model.dismissResult()
        b.model.dismissResult()
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertEqual(b.model.phase, .lobby)
    }

    func test_Given_AnEggFromAAndPikachuFromB_When_BothConfirm_Then_BsResultIsAnEggWithNoSpeciesAndAGetsPikachu() async throws {
        let (a, b, w) = try world2(a: save(boxes: [([], [eggSlot("egg-a")])]), b: save(boxes: [([pikachu("pik", level: 12)], [])]))
        await offered(a, b, w, "egg-a", "pik")
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done)
        XCTAssertEqual(b.model.phase, .result(.received(id: "egg-a", species: nil, evolvedFrom: nil)))
        XCTAssertEqual(a.model.phase, .result(.received(id: "pik", species: 25, evolvedFrom: nil)))
        XCTAssertEqual(b.store.state.boxes[0].eggs.map(\.id), ["egg-a"])
        XCTAssertEqual(a.store.state.boxes[0].eggs.count, 0)
    }

    // MARK: AC6 — an unfinished trade record

    private func journal(for a: Device, partner: String, id: String = "t-1") {
        a.store.beginPendingTrade(PendingTrade(tradeID: id, partnerDeviceID: partner, givenID: "kad", receivedID: "pik",
                                               receivedSlot: Data(slot("pik", pikachu("pik")).utf8), givenSpeciesID: 64))
    }

    func test_Given_AJournalWithAnotherMac_When_ARequestsB_Then_TheBannerShowsNothingIsRequestedAndClearingNeedsTwoStepsAfterWhichRequestsWork() async throws {
        let (a, b, w) = try kadabraPikachu()
        journal(for: a, partner: "device-C")
        XCTAssertTrue(a.model.hasPendingTrade)
        a.model.open()
        b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        await settle(w)
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertEqual(a.transport.connectCalls, [], "no connection attempt while the record names someone else")
        XCTAssertEqual(b.model.phase, .lobby)
        a.model.askClearPendingTrade()
        XCTAssertTrue(a.model.isConfirmingClear)
        XCTAssertNotNil(a.store.state.pendingTrade, "asking once clears nothing")
        a.model.clearPendingTrade()
        XCTAssertNil(a.store.state.pendingTrade)
        XCTAssertFalse(a.model.hasPendingTrade)
        XCTAssertFalse(a.model.isConfirmingClear)
        XCTAssertNil(try launch(file: a.file).state.pendingTrade, "cleared in the save")
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted, "requests work again: \(b.model.phase)")
    }

    func test_Given_AJournalWithBWhoAlreadyApplied_When_AReconnectsToB_Then_TheRecordIsReconciledAndAShowsTheRecoveredResultWithPikachuInTheBox() async throws {
        let w = World()
        let a = try device("device-A", "Red", json: save(boxes: [([kadabra("kad")], [])]), world: w)
        let b = try device("device-B", "Blue", json: save(boxes: [([monBody("kad", path: [63, 64, 65], planned: [63, 64, 65])], [])], applied: ["t-AB"]), world: w)
        journal(for: a, partner: "device-B", id: "t-AB")
        a.model.open()
        b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted, "the same partner may be requested while the record is open: \(a.model.phase)")
        b.model.accept()
        let reconciled = await until(w) { a.model.phase == .result(.recovered(applied: true)) }
        XCTAssertTrue(reconciled, "A: \(a.model.phase)")
        XCTAssertNil(a.store.state.pendingTrade)
        XCTAssertFalse(a.model.hasPendingTrade)
        XCTAssertEqual(ids(a.store), ["pik"])
        XCTAssertEqual(ids(try launch(file: a.file)), ["pik"], "the recovery is saved")
        XCTAssertFalse(a.store.isTradeSessionRunning)
    }

    // MARK: AC7 — failure paths

    func test_Given_ATableWithBothOffered_When_TheLinkIsCut_Then_BothShowACancelledResultForDisconnectAndBothSavesAreByteIdentical() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        try XCTUnwrap(w.links.last).cut()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done, "A: \(a.model.phase) B: \(b.model.phase)")
        XCTAssertEqual(a.model.phase, .result(.cancelled(.disconnected)))
        XCTAssertEqual(b.model.phase, .result(.cancelled(.disconnected)))
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
        XCTAssertNil(a.store.state.pendingTrade)
        XCTAssertFalse(a.store.isTradeSessionRunning)
        a.model.dismissResult()
        XCTAssertEqual(a.model.phase, .lobby)
    }

    func test_Given_ATable_When_BPressesCancel_Then_ASeesACancelledResultAndBsSessionIsOverWithBothSavesByteIdentical() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        b.model.cancelTrade()
        let seen = await until(w) { self.isResult(a.model.phase) }
        XCTAssertTrue(seen, "A: \(a.model.phase)")
        XCTAssertEqual(a.model.phase, .result(.cancelled(.disconnected)), "the partner hanging up reads as a cut")
        XCTAssertFalse(b.store.isTradeSessionRunning)
        XCTAssertNotEqual(b.model.phase, .table)
        XCTAssertNotEqual(b.model.phase, .trading)
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
    }

    func test_Given_AAlreadyOwnsTheIdBOffers_When_BothConfirm_Then_AShowsDuplicateRejectedByMeBShowsItRejectedByThePartnerAndSavesAreByteIdentical() async throws {
        let (a, b, w) = try world2(a: save(boxes: [([kadabra("kad")], [])], partyMates: [slot("pik", monBody("pik", path: [1], planned: [1, 2, 3], level: 8))]),
                                   b: save(boxes: [([pikachu("pik")], [])]))
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done, "A: \(a.model.phase) B: \(b.model.phase)")
        XCTAssertEqual(a.model.phase, .result(.cancelled(.rejected(by: .me, .duplicateID))))
        XCTAssertEqual(b.model.phase, .result(.cancelled(.rejected(by: .partner, .duplicateID))))
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
    }

    func test_Given_BCannotFetchTheKadabraLine_When_BothConfirm_Then_BShowsLineUnavailableRejectedByMeAShowsItRejectedByThePartner() async throws {
        let (a, b, w) = try world2(a: save(boxes: [([kadabra("kad")], [])]), b: save(boxes: [([pikachu("pik")], [])]), missingB: [63])
        await offered(a, b, w, "kad", "pik")
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done)
        XCTAssertEqual(b.model.phase, .result(.cancelled(.rejected(by: .me, .lineUnavailable))))
        XCTAssertEqual(a.model.phase, .result(.cancelled(.rejected(by: .partner, .lineUnavailable))))
        XCTAssertTrue(a.store.owns(id: "kad"))
        XCTAssertTrue(b.store.owns(id: "pik"))
    }

    func test_Given_ATableWithBothOffered_When_ALeavesTheScreen_Then_TheSessionIsCancelledBrowsingStopsBSeesTheCutAndSavesAreByteIdentical() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        a.model.close()
        XCTAssertFalse(a.transport.running)
        XCTAssertFalse(a.store.isTradeSessionRunning)
        XCTAssertEqual(a.model.peers, [])
        let seen = await until(w) { self.isResult(b.model.phase) }
        XCTAssertTrue(seen, "B: \(b.model.phase)")
        XCTAssertEqual(b.model.phase, .result(.cancelled(.disconnected)))
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
        XCTAssertNil(a.store.state.pendingTrade)
        XCTAssertTrue(b.transport.running, "B's screen is still open")
    }

    func test_Given_APeerSeenOnBothTransports_When_EveryConnectFails_Then_AShowsTheConnectionFailedNoticeAndIsBackInTheListAfterTryingBoth() async throws {
        let w = World()
        let a = try device("device-A", "Red", json: save(boxes: [([kadabra("kad")], [])]), world: w, kinds: [.network, .multipeer])
        let b = try device("device-B", "Blue", json: save(boxes: [([pikachu("pik")], [])]), world: w)
        a.model.open()
        for t in a.transports { t.failure = .connectionFailed; t.show([b.peer]) }
        a.model.request(b.peer)
        let failed = await until(w) { a.model.notice != nil }
        XCTAssertTrue(failed, "\(a.model.phase)")
        XCTAssertEqual(a.model.notice, .connectionFailed)
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertEqual(a.transports.map(\.connectCalls), [["device-B"], ["device-B"]], "network first, then the fallback")
        XCTAssertEqual(a.model.peers, [b.peer])
        XCTAssertFalse(a.store.isTradeSessionRunning)
    }

    // MARK: Texts — pure, 8 languages

    func test_Given_FiveDifferentCancelReasons_When_TheirLinesAreBuiltInEveryLanguage_Then_EachIsNonEmptyAndTheFiveAreDistinct() {
        let reasons: [TradeCancelReason] = [.disconnected, .versionMismatch, .rejected(by: .partner, .boxFull), .rejected(by: .partner, .duplicateID), .rejected(by: .partner, .lineUnavailable)]
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let texts = reasons.map { TradeScreenResult.cancelled($0).detail(in: l, name: "Mew") ?? "" }
            XCTAssertTrue(texts.allSatisfy { !$0.isEmpty }, "\(lang)")
            XCTAssertEqual(Set(texts).count, reasons.count, "\(lang): every reason reads differently")
            let title = TradeScreenResult.cancelled(.disconnected).title(in: l, name: "Mew")
            XCTAssertFalse(title.isEmpty, "\(lang)")
            XCTAssertFalse(title.contains("Mew"), "\(lang): a cancel names nobody")
        }
    }

    func test_Given_AReceivedResultWithAndWithoutAnEvolution_When_TextsAreBuiltInEveryLanguage_Then_TheTitleNamesItTheEvolutionLineNamesBothFormsAndAPlainReceiveHasNoLine() throws {
        let evolved = TradeScreenResult.received(id: "kad", species: 65, evolvedFrom: 64)
        let plain = TradeScreenResult.received(id: "pik", species: 25, evolvedFrom: nil)
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertTrue(plain.title(in: l, name: "Pikachu").contains("Pikachu"), "\(lang)")
            XCTAssertTrue(evolved.title(in: l, name: "Alakazam").contains("Alakazam"), "\(lang)")
            let line = try XCTUnwrap(evolved.detail(in: l, name: "Alakazam", fromName: "Kadabra"), "\(lang)")
            XCTAssertTrue(line.contains("Alakazam") && line.contains("Kadabra"), "\(lang)")
            XCTAssertNil(plain.detail(in: l, name: "Pikachu"), "\(lang)")
            XCTAssertNotEqual(plain.title(in: l, name: "Pikachu"), TradeScreenResult.cancelled(.disconnected).title(in: l, name: "Pikachu"), "\(lang)")
        }
    }

    func test_Given_TheTwoNotices_When_TheirTextsAreBuiltInEveryLanguage_Then_BothAreNonEmptyAndDifferent() {
        for lang in AppLanguage.allCases {
            let l = L(lang)
            XCTAssertFalse(TradeScreenNotice.declined.text(in: l).isEmpty, "\(lang)")
            XCTAssertFalse(TradeScreenNotice.connectionFailed.text(in: l).isEmpty, "\(lang)")
            XCTAssertNotEqual(TradeScreenNotice.declined.text(in: l), TradeScreenNotice.connectionFailed.text(in: l), "\(lang)")
        }
    }

    // MARK: Rework 1 — R1 popover close

    func test_Given_TheTradeScreenOpenInTheLobby_When_ThePopoverCloses_Then_TheScreenIsGoneAndBrowsingAndAdvertisingStop() throws {
        let (a, _, _) = try kadabraPikachu()
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.openTrade(a.model)
        XCTAssertTrue(a.transport.running)
        nav.popoverDidClose()
        XCTAssertNil(nav.tradeScreen)
        XCTAssertFalse(a.transport.running)
        XCTAssertEqual(a.transport.stops, 1)
    }

    func test_Given_ATableWithBothOffered_When_ThePopoverCloses_Then_TheScreenIsGoneTheSessionIsCancelledAndBSeesTheCutWithBothSavesByteIdentical() async throws {
        let (a, b, w) = try kadabraPikachu()
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.openTrade(a.model)
        await offered(a, b, w, "kad", "pik")
        let beforeA = try bytes(a.file), beforeB = try bytes(b.file)
        nav.popoverDidClose()
        XCTAssertNil(nav.tradeScreen)
        XCTAssertFalse(a.transport.running)
        XCTAssertFalse(a.store.isTradeSessionRunning)
        let seen = await until(w) { self.isResult(b.model.phase) }
        XCTAssertTrue(seen, "B: \(b.model.phase)")
        XCTAssertEqual(b.model.phase, .result(.cancelled(.disconnected)))
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
    }

    // MARK: Rework 1 — R2 accept then decline before the connection is up

    func test_Given_BAcceptedButTheConnectionIsNotUp_When_BDeclines_Then_BIsInTheLobbyTheLateChannelIsClosedNoTableOpensAndRequestingAnotherPeerWorks() async throws {
        let (a, b, w) = try kadabraPikachu()
        let c = try device("device-C", "Green", json: save(boxes: [([pikachu("pc")], [])]), world: w)
        b.transport.holdNextAccept = true
        a.model.open(); b.model.open(); c.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer, c.peer])
        c.transport.show([b.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        b.model.accept()
        b.model.decline()
        XCTAssertEqual(b.model.phase, .lobby)
        b.transport.releaseHeld()
        let closed = await until(w) { (w.links.last?.b.closeCalls ?? 0) >= 1 }
        XCTAssertTrue(closed, "the channel that came up late is closed")
        await settle(w)
        XCTAssertEqual(b.model.phase, .lobby, "no table opened")
        XCTAssertFalse(b.store.isTradeSessionRunning)
        b.model.request(c.peer)
        let prompt = await until(w) { c.model.phase == .incoming(b.peer) }
        XCTAssertTrue(prompt, "B reaches C: \(b.model.phase)")
        XCTAssertEqual(b.model.phase, .requesting(c.peer))
        XCTAssertEqual(b.transport.connectCalls, ["device-C"])
        c.model.accept()
        let seated = await until(w) { b.model.phase == .table && c.model.phase == .table }
        XCTAssertTrue(seated, "B: \(b.model.phase)")
    }

    func test_Given_BAcceptedAndDeclinedWhileConnectingAndTheSameRequesterAsksAgain_When_TheOldConnectionFinishesLate_Then_TheNewPromptStaysAndAcceptingItOpensTheTable() async throws {
        let (a, b, w) = try kadabraPikachu()
        b.transport.holdNextAccept = true
        a.model.open(); b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let first = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(first)
        b.model.accept()
        b.model.decline()
        a.model.cancelRequest()
        await settle(w)
        a.model.request(b.peer)
        let again = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(again, "a new request is a fresh prompt: \(b.model.phase)")
        b.transport.releaseHeld()
        await settle(w)
        XCTAssertEqual(b.model.phase, .incoming(a.peer), "the old accept must not touch the new prompt")
        XCTAssertNil(b.model.notice)
        b.model.accept()
        let seated = await until(w) { a.model.phase == .table && b.model.phase == .table }
        XCTAssertTrue(seated, "A: \(a.model.phase) B: \(b.model.phase)")
    }

    // MARK: Rework 1 — R3

    func test_Given_TheClearConfirmationIsShowing_When_ARequestArrivesOrIsMade_Then_TheConfirmationIsReset() async throws {
        let (a, b, w) = try kadabraPikachu()
        b.store.beginPendingTrade(PendingTrade(tradeID: "t-C", partnerDeviceID: "device-C", givenID: "pik", receivedID: "x", receivedSlot: Data(), givenSpeciesID: 25))
        a.model.open(); b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        b.model.askClearPendingTrade()
        XCTAssertTrue(b.model.isConfirmingClear)
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        XCTAssertFalse(b.model.isConfirmingClear, "an incoming request resets it")
        XCTAssertNotNil(b.store.state.pendingTrade)
        // Outgoing: A has a record naming B, asks to clear, then requests B.
        let (a2, b2, w2) = try kadabraPikachu()
        journal(for: a2, partner: "device-B")
        a2.model.open(); b2.model.open()
        a2.transport.show([b2.peer])
        a2.model.askClearPendingTrade()
        XCTAssertTrue(a2.model.isConfirmingClear)
        a2.model.request(b2.peer)
        let waiting = await until(w2) { a2.model.phase == .requesting(b2.peer) }
        XCTAssertTrue(waiting)
        XCTAssertFalse(a2.model.isConfirmingClear, "a request resets it")
    }

    func test_Given_TheTradeScreenIsOpen_When_AnotherScreenIsOpenedOverIt_Then_TheFirstIsClosedAndStopped() throws {
        let (a, b, _) = try kadabraPikachu()
        let nav = PopoverNavigation()
        nav.tab = .box
        nav.openTrade(a.model)
        nav.openTrade(b.model)
        XCTAssertTrue(nav.tradeScreen === b.model)
        XCTAssertFalse(a.transport.running, "the first model was closed")
        XCTAssertTrue(b.transport.running)
    }

    // MARK: Rework 1 — Q1 requests

    func test_Given_ARequestInFlight_When_ARequestsAgainOrAnotherPeer_Then_OnlyOneConnectHappensAndAfterDeclineCancelAndFailureTheSamePeerCanBeRequestedAgain() async throws {
        let (a, b, w) = try kadabraPikachu()
        let carol = TradePeer(deviceID: "device-C", displayName: "Carol Mac")
        a.model.open(); b.model.open()
        a.transport.show([b.peer, carol])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        a.model.request(b.peer)
        a.model.request(carol)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        await settle(w)
        XCTAssertEqual(a.transport.connectCalls, ["device-B"], "taps while one is in flight are ignored")
        XCTAssertFalse(a.model.canRequest(carol))
        // declined, then again
        b.model.decline()
        let declined = await until(w) { a.model.notice == .declined }
        XCTAssertTrue(declined)
        a.model.request(b.peer)
        var again = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(again, "after a decline")
        // cancelled, then again
        a.model.cancelRequest()
        b.model.decline()
        await settle(w)
        a.model.request(b.peer)
        again = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(again, "after a cancel")
        b.model.decline()
        _ = await until(w) { a.model.notice == .declined }
        // failed, then again
        a.transport.failure = .connectionFailed
        a.model.request(b.peer)
        let failed = await until(w) { a.model.notice == .connectionFailed }
        XCTAssertTrue(failed)
        a.transport.failure = nil
        a.model.request(b.peer)
        again = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(again, "after a failure")
        XCTAssertNil(a.model.notice, "a new request clears the old notice")
    }

    func test_Given_AnIncomingRequest_When_BRequestsAnotherPeer_Then_NothingHappens() async throws {
        let (a, b, w) = try kadabraPikachu()
        let carol = TradePeer(deviceID: "device-C", displayName: "Carol Mac")
        a.model.open(); b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer, carol])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        XCTAssertFalse(b.model.canRequest(carol))
        b.model.request(carol)
        await settle(w)
        XCTAssertEqual(b.transport.connectCalls, [])
        XCTAssertEqual(b.model.phase, .incoming(a.peer))
    }

    // MARK: Rework 1 — Q2 accepting side fails

    func test_Given_AnIncomingRequestWhoseRequesterGaveUp_When_BAccepts_Then_BShowsTheConnectionFailedNoticeAndIsInTheLobby() async throws {
        let (a, b, w) = try kadabraPikachu()
        a.model.open(); b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        a.model.cancelRequest()
        await settle(w)
        b.model.accept()
        let failed = await until(w) { b.model.notice != nil }
        XCTAssertTrue(failed, "B: \(b.model.phase)")
        XCTAssertEqual(b.model.notice, .connectionFailed)
        XCTAssertEqual(b.model.phase, .lobby)
        XCTAssertFalse(b.store.isTradeSessionRunning)
    }

    // MARK: Rework 1 — Q3 interrupted

    func test_Given_BothJournaledTheirCommitAndTheLinkIsCutBeforeTheCommitsArrive_When_TheResultShows_Then_BothShowInterruptedAndTheRecordRemainsAfterDismissing() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let link = try XCTUnwrap(w.links.last)
        link.held = ["commit"]
        a.model.confirm()
        b.model.confirm()
        let trading = await until(w) { a.model.phase == .trading && b.model.phase == .trading }
        XCTAssertTrue(trading)
        await settle(w)
        XCTAssertTrue(a.model.hasPendingTrade, "journaled right before the commit")
        link.cut()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done, "A: \(a.model.phase) B: \(b.model.phase)")
        XCTAssertEqual(a.model.phase, .result(.interrupted))
        XCTAssertEqual(b.model.phase, .result(.interrupted))
        a.model.dismissResult()
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertTrue(a.model.hasPendingTrade, "the record stays until reconciled or cleared")
        XCTAssertTrue(a.store.owns(id: "kad"))
        XCTAssertFalse(a.model.canRequest(TradePeer(deviceID: "device-Z", displayName: "Zed")), "the record names B only")
    }

    // MARK: Rework 1 — Q4 texts through the types

    func test_Given_EveryResultKindAndBothNotices_When_TextsAreBuiltInKorean_Then_TheyAreTheExactSentences() {
        let ko = L(.ko)
        let plain = TradeScreenResult.received(id: "pik", species: 25, evolvedFrom: nil)
        let evolved = TradeScreenResult.received(id: "kad", species: 65, evolvedFrom: 64)
        XCTAssertEqual(plain.title(in: ko, name: "피카츄"), "피카츄를 받았다!")
        XCTAssertNil(plain.detail(in: ko, name: "피카츄"))
        XCTAssertEqual(evolved.title(in: ko, name: "후딘"), "후딘으로 진화했다!")
        XCTAssertEqual(evolved.detail(in: ko, name: "후딘", fromName: "윤겔라"), "윤겔라가 후딘으로 진화했다!")
        XCTAssertEqual(TradeScreenResult.cancelled(.disconnected).title(in: ko, name: "x"), "교환이 취소됐다")
        XCTAssertEqual(TradeScreenResult.cancelled(.disconnected).detail(in: ko, name: "x"), "연결이 끊겼거나 상대가 취소했다")
        XCTAssertEqual(TradeScreenResult.cancelled(.versionMismatch).detail(in: ko, name: "x"), "상대 앱의 버전이 달라 교환할 수 없다")
        XCTAssertEqual(TradeScreenResult.interrupted.title(in: ko, name: "x"), "교환이 끝나지 않았다")
        XCTAssertEqual(TradeScreenResult.interrupted.detail(in: ko, name: "x"), "연결이 끊겼다. 같은 상대와 다시 연결하면 마무리된다.")
        XCTAssertEqual(TradeScreenResult.recovered(applied: true).title(in: ko, name: "x"), "중단된 교환을 마무리했다")
        XCTAssertEqual(TradeScreenResult.recovered(applied: true).detail(in: ko, name: "x"), "받은 포켓몬이 박스에 들어갔다.")
        XCTAssertEqual(TradeScreenResult.recovered(applied: false).title(in: ko, name: "x"), "교환 기록을 맞췄다")
        XCTAssertEqual(TradeScreenResult.recovered(applied: false).detail(in: ko, name: "x"), "바뀐 것이 없다.")
        XCTAssertEqual(TradeScreenNotice.declined.text(in: ko), "상대가 교환을 거절했다")
        XCTAssertEqual(TradeScreenNotice.connectionFailed.text(in: ko), "연결하지 못했다. 두 Mac이 같은 네트워크에 있는지 확인할 것.")
    }

    func test_Given_EveryResultKind_When_TextsAreBuiltInEveryLanguage_Then_TheTitlesAreDistinctTheDetailsAreDistinctAndTheSpeciesNamesLandInTheRightPlace() {
        let kinds: [TradeScreenResult] = [.received(id: "a", species: 25, evolvedFrom: nil), .received(id: "b", species: 65, evolvedFrom: 64),
                                          .cancelled(.disconnected), .interrupted, .recovered(applied: true), .recovered(applied: false)]
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let titles = kinds.map { $0.title(in: l, name: "Aaa") }
            XCTAssertEqual(Set(titles).count, kinds.count, "\(lang): titles")
            let details = kinds.compactMap { $0.detail(in: l, name: "Aaa", fromName: "Bbb") }
            XCTAssertEqual(details.count, kinds.count - 1, "\(lang): only a plain receive has no detail")
            XCTAssertEqual(Set(details).count, details.count, "\(lang): details")
            XCTAssertTrue(kinds[1].title(in: l, name: "Aaa").contains("Aaa"), "\(lang)")
            XCTAssertFalse(kinds[1].title(in: l, name: "Aaa").contains("Bbb"), "\(lang)")
            let evolvedLine = kinds[1].detail(in: l, name: "Aaa", fromName: "Bbb") ?? ""
            XCTAssertTrue(evolvedLine.contains("Aaa") && evolvedLine.contains("Bbb"), "\(lang)")
            XCTAssertNotEqual(TradeScreenNotice.declined.text(in: l), TradeScreenNotice.connectionFailed.text(in: l), "\(lang)")
        }
    }

    // MARK: Rework 1 — Q5 the link closes

    func test_Given_ACompletedTradeOnTheResultScreen_When_ALeavesTheScreenAndBDismissesTheResult_Then_EachClosesItsLink() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let link = try XCTUnwrap(w.links.last)
        a.model.confirm()
        b.model.confirm()
        let done = await until(w) { self.isResult(a.model.phase) && self.isResult(b.model.phase) }
        XCTAssertTrue(done)
        let bClosedBefore = link.b.closeCalls
        a.model.close()
        XCTAssertGreaterThanOrEqual(link.a.closeCalls, 1, "leaving the screen closes the link")
        b.model.dismissResult()
        XCTAssertGreaterThan(link.b.closeCalls, bClosedBefore, "dismissing the result closes the link")
        XCTAssertEqual(b.model.phase, .lobby)
    }

    func test_Given_ATable_When_ALeavesTheScreen_Then_AsChannelRecordsTheCloseAndBSeesTheDisconnect() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        let link = try XCTUnwrap(w.links.last)
        a.model.close()
        XCTAssertGreaterThanOrEqual(link.a.closeCalls, 1)
        let seen = await until(w) { self.isResult(b.model.phase) }
        XCTAssertTrue(seen)
        XCTAssertEqual(b.model.phase, .result(.cancelled(.disconnected)))
    }

    // MARK: Rework 1 — Q6 Settings and Recap cover the screen

    func test_Given_TheTradeScreenIsOpen_When_SettingsOrTheRecapCoverIt_Then_TheScreenClosesAndBrowsingStopsWhileTheTabStaysBox() throws {
        for cover in ["settings", "recap"] {
            let (a, _, _) = try kadabraPikachu()
            let nav = PopoverNavigation()
            nav.tab = .box
            nav.openTrade(a.model)
            XCTAssertTrue(a.transport.running, cover)
            if cover == "settings" { nav.showSettings = true } else { nav.showingRecap = true }
            XCTAssertNil(nav.tradeScreen, cover)
            XCTAssertFalse(a.transport.running, cover)
            XCTAssertEqual(nav.tab, .box, cover)
        }
    }

    // MARK: Rework 1 — Q7 rules from the issue body

    func test_Given_ARecordNamingAnotherMacAndAnIncomingRequestAccepted_When_TheTableIsOpen_Then_TheRecordedIndividualCannotBeOfferedAndNothingReachesTheRequester() async throws {
        let (a, b, w) = try kadabraPikachu()
        b.store.beginPendingTrade(PendingTrade(tradeID: "t-C", partnerDeviceID: "device-C", givenID: "pik", receivedID: "x", receivedSlot: Data(), givenSpeciesID: 25))
        await toTable(a, b, w)
        XCTAssertEqual(b.model.phase, .table, "an incoming request may be accepted while a record names someone else")
        XCTAssertFalse(b.model.canOffer("pik"))
        b.model.toggleOffer("pik")
        XCTAssertNil(b.model.myOffer)
        await settle(w)
        XCTAssertNil(a.model.theirOffer)
        XCTAssertEqual(b.model.phase, .table)
    }

    func test_Given_NoTableOpen_When_ACellIsTappedOrConfirmAsked_Then_NothingIsOfferableAndAfterACutResultNeitherOfferNorConfirmWorks() async throws {
        let (a, b, w) = try kadabraPikachu()
        XCTAssertFalse(a.model.canOffer("kad"), "no table yet")
        XCTAssertFalse(a.model.canConfirm)
        await offered(a, b, w, "kad", "pik")
        XCTAssertTrue(a.model.canConfirm)
        try XCTUnwrap(w.links.last).cut()
        let done = await until(w) { self.isResult(a.model.phase) }
        XCTAssertTrue(done)
        XCTAssertFalse(a.model.canConfirm, "a result screen has no confirm")
        XCTAssertFalse(a.model.canOffer("kad2"))
    }

    func test_Given_BConfirmedAndAHasNot_When_APressesUnconfirm_Then_BsConfirmStays() async throws {
        let (a, b, w) = try kadabraPikachu()
        await offered(a, b, w, "kad", "pik")
        b.model.confirm()
        let seen = await until(w) { a.model.theyConfirmed }
        XCTAssertTrue(seen)
        a.model.unconfirm()
        await settle(w)
        XCTAssertTrue(a.model.theyConfirmed)
        XCTAssertTrue(b.model.iConfirmed)
    }

    func test_Given_AnotherSessionRunningOnTheRequestersStore_When_BAccepts_Then_TheRequesterShowsConnectionFailedInTheLobbyAndItsChannelIsClosed() async throws {
        let (a, b, w) = try kadabraPikachu()
        a.store.isTradeSessionRunning = true   // a stranger session holds the one slot
        a.model.open(); b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        b.model.accept()
        let failed = await until(w) { a.model.notice != nil }
        XCTAssertTrue(failed, "A: \(a.model.phase)")
        XCTAssertEqual(a.model.notice, .connectionFailed)
        XCTAssertEqual(a.model.phase, .lobby)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(w.links.last).a.closeCalls, 1)
    }

    func test_Given_AnotherSessionRunningOnTheAcceptersStore_When_BAccepts_Then_BShowsConnectionFailedInTheLobby() async throws {
        let (a, b, w) = try kadabraPikachu()
        b.store.isTradeSessionRunning = true
        a.model.open(); b.model.open()
        a.transport.show([b.peer])
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        b.model.accept()
        let failed = await until(w) { b.model.notice != nil }
        XCTAssertTrue(failed, "B: \(b.model.phase)")
        XCTAssertEqual(b.model.notice, .connectionFailed)
        XCTAssertEqual(b.model.phase, .lobby)
    }

    // MARK: Rework 1 — lifecycle details (qa survivors)

    func test_Given_PeersSeenBeforeTheScreenOpens_When_OpenedTwiceAndClosedTwiceWithANoticeAndAConfirmationShowing_Then_ItStartsAndStopsOnceAndEverythingIsReset() async throws {
        let (a, b, w) = try kadabraPikachu()
        a.model.request(b.peer)
        await settle(w)
        XCTAssertEqual(a.transport.connectCalls, [], "a closed screen requests nothing")
        XCTAssertEqual(a.model.phase, .lobby)
        a.transport.show([b.peer])
        a.model.open()
        a.model.open()
        XCTAssertEqual(a.transport.starts, 1)
        XCTAssertEqual(a.model.peers, [b.peer], "the list is current right at open")
        b.model.open()
        b.transport.show([a.peer])
        a.model.request(b.peer)
        let prompted = await until(w) { b.model.phase == .incoming(a.peer) }
        XCTAssertTrue(prompted)
        b.model.decline()
        let declined = await until(w) { a.model.notice == .declined }
        XCTAssertTrue(declined)
        journal(for: a, partner: "device-B")
        a.model.askClearPendingTrade()
        XCTAssertTrue(a.model.isConfirmingClear)
        a.model.close()
        a.model.close()
        XCTAssertEqual(a.transport.stops, 1)
        XCTAssertNil(a.model.notice)
        XCTAssertFalse(a.model.isConfirmingClear)
        XCTAssertEqual(a.model.phase, .lobby)
    }

    // MARK: #153 — the held stone on the table

    func test_Given_AStoneHolderInTheBox_When_ItsCellIsClickedOnTheHeldIconAndOffered_Then_ItIsOfferedAndMyCardNamesTheStone() async throws {
        let venu = monBody("venu", path: [1, 2, 3], planned: [1, 2, 3])
            .replacingOccurrences(of: #""friendship":0"#, with: #""friendship":0,"megaStone":"venusaurite""#)
        let (a, b, w) = try world2(a: save(boxes: [([venu], [])]).replacingOccurrences(of: #""saveVersion":2"#, with: #""saveVersion":2,"language":"en""#), b: save(boxes: [([pikachu("pik")], [])]))
        await toTable(a, b, w)
        XCTAssertEqual(a.store.state.individual(id: "venu")?.megaStone, "venusaurite")
        let probe = HeldProbe(self, TradeTableView(store: a.store, model: a.model, spriteStore: .shared, onBack: {}),
                              width: PopoverMetrics.contentWidth, height: 620)
        await probe.settle()
        let grid = try XCTUnwrap(probe.scrollViewFrame(), "the box grid scroll view")
        try probe.click(CGPoint(x: grid.minX + 25, y: grid.minY + 25))
        await probe.settle()
        XCTAssertEqual(a.model.myOffer, "venu", "control: the cell's middle offers")
        a.model.toggleOffer("venu")
        try probe.click(CGPoint(x: grid.minX + 49.5, y: grid.minY + 49.5))   // the icon's centre, cell 0
        await probe.settle()
        XCTAssertEqual(a.model.myOffer, "venu")
        if a.model.myOffer == nil { a.model.toggleOffer("venu") }
        let seen = try await probe.waits("Venusaurite")
        XCTAssertTrue(seen, "the card names the stone")
    }
}
