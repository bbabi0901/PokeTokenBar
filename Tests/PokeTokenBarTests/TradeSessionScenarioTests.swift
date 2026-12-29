import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #96 (trade session protocol: offer, confirm, prepare, commit, recovery; epic #93; D28, D50, D51).
// Two real `CompanionStore`s on temp save files (never the real save) are driven by two `TradeSession`s over a paired in-memory fake channel.
// The fake lives in this file: it records what each side sent, delivers by an explicit `pump()`, and injects faults (cut the link before a
// message type is delivered, deliver raw bytes). "Unchanged" is a byte compare of the save file.
//
// Interface these tests assume (new; see report). Nothing else of the existing API changes.
//   Core/TradeChannel.swift
//     @MainActor protocol TradeChannel: AnyObject {
//         var onReceive: ((Data) async -> Void)? { get set }       // one whole message per call; the session finishes all its work (incl. awaits) before returning
//         var onDisconnect: (() async -> Void)? { get set }        // the peer or the link went away; NOT called for a local close()
//         func send(_ data: Data)                                  // fire and forget; silently dropped on a dead link
//         func close()                                             // local hang-up; the peer gets onDisconnect
//     }
//   Core/TradeSession.swift
//     enum TradeSide: Equatable, Sendable { case me, partner }
//     enum TradeCancelReason: Equatable, Sendable { case versionMismatch, disconnected, protocolViolation, rejected(by: TradeSide, TradeRejection) }
//     enum TradeOutcome: Equatable, Sendable {
//         case completed(gave: String, received: String, evolvedTo: Int?)   // instance ids; evolvedTo = what the received one became on arrival
//         case cancelled(TradeCancelReason)                                  // nothing applied, no journal left
//         case interrupted                                                   // link lost after this side journaled its commit: the journal stays in the save
//         case recovered(applied: Bool)                                      // reconnect reconciliation finished; applied = this side applied the trade now
//     }
//     enum TradeSessionError: Error, Equatable { case alreadyInProgress, notActive, notInBox, unknownSlot, locked }
//     struct TradePartnerOffer: Equatable, Sendable { var speciesID: Int?; var isEgg: Bool }   // speciesID nil for an egg
//     @MainActor final class TradeSession {
//         static let protocolVersion = 2   // 2 = megaStone / gmaxFed travel with the individual (#153)
//         init(store: CompanionStore, channel: any TradeChannel, deviceID: String, protocolVersion: Int = TradeSession.protocolVersion)
//         private(set) var outcome: TradeOutcome?          // nil while running
//         private(set) var partnerOffer: TradePartnerOffer?
//         private(set) var iConfirmed: Bool; private(set) var partnerConfirmed: Bool
//         func start() throws                              // sends hello; .alreadyInProgress while another session of the same store is running
//         func offer(slotID: String) throws                // box individual or box egg only; .notInBox (party / representative), .unknownSlot, .locked (journaled), .notActive
//         func confirm() throws                            // .notActive after the session ended
//     }
//   Wire format the tests rely on: every message is a JSON object with a string field "type"; the types named here are exactly
//     "hello", "offer", "confirm", "ready", "commit" (the five protocol steps D28 names). Their other fields are the implementation's.
//   Sequencing the tests rely on: a side sends "commit" only after it has sent and received "ready"; it journals right before sending its own "commit";
//     it applies (one save write, journal included) once it has received the partner's "commit". A side that sees a protocol violation closes the channel.
//   Rework 1 additions (planner decisions 1-6): `TradeSession.cancel()` ends the session locally (before the own commit -> .cancelled(any reason),
//     after it -> .interrupted); `store.isTradeSessionRunning` is false after every exit; an offered individual is locked (release / moveToParty /
//     moveToBox refused) from the offer until the session ends or the offer changes; the offered individual is re-checked to still be in the box right
//     before journaling (else both cancel, nothing written); a journal from another partner makes `offer` throw (hello from the journal's partner = recovery);
//     a journaled side sends "recover" right after hello, the partner answers "recover" in any state; a side remembers applied tradeIDs (persisted, device-local)
//     and answers applied=true even after it released the received individual. Raw messages the tests inject use the existing wire fields:
//     hello {version, deviceID}, offer {slot, rev}, confirm {rev, seen}, recover {tradeID, givenID}, recoverAck {tradeID, applied}.
//   Core/CompanionModel.swift
//     struct PendingTrade: Codable, Equatable, Sendable { var tradeID: String; var partnerDeviceID: String; var givenID: String; var receivedID: String }
//     CompanionState gains `var pendingTrade: PendingTrade?` (nil omitted from the save). givenID = the individual this side offered, receivedID = the partner's.
//   While `pendingTrade` names an id: store.release / moveToParty / moveToBox return false for it and `offer(slotID:)` throws .locked.
//   Reconnect: a new session whose partner hello carries the journal's partnerDeviceID reconciles instead of starting a fresh trade:
//     partner applied -> this side applies too; partner did not -> journal cleared. Either way both journals end up nil and the outcome is .recovered.

private let billion = 1_000_000_000

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let lines: [Int: EvoLine] = [
    4: line(4, node(4, [node(5, [node(6)])])),
    1: line(1, node(1, [node(2, [node(3)])])),
    63: line(63, node(63, [node(64, [node(65)])])),
    172: line(172, node(172, [node(25, [node(26)])])),
    588: line(588, node(588, [node(589)])),
    616: line(616, node(616, [node(617)])),
]
/// Holds `line(...)` fetches until released, so a test can act while a session awaits the provider.
private actor Gate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var waiting: Int { waiters.count }
    func wait() async { if open { return }; await withCheckedContinuation { waiters.append($0) } }
    func release() { open = true; waiters.forEach { $0.resume() }; waiters = [] }
}
private struct Provider: PokeProviding {
    var missing: Set<Int> = []
    var gate: Gate?
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        await gate?.wait()
        guard !missing.contains(baseSpeciesID), let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// MARK: Fixtures (raw JSON in today's on-disk shape)

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
private struct Look {
    var level = 40
    var shiny = false
    var nature = "hardy"
    var held: String?
    var friendship = 0
    var gender = "male"
    var ivAttack = 7
}
private func monBody(_ id: String, path: [Int], planned: [Int]? = nil, _ look: Look = Look()) -> String {
    let planned = planned ?? path
    let exp = start(look.level, path.last!)
    let held = look.held.map { #","heldItem":"\#($0)""# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":\#(look.shiny),"nature":"\#(look.nature)","friendship":\#(look.friendship)\#(held),"profile":{"instanceID":"\#(id)","seed":4242,"gender":"\#(look.gender)","ivs":{"hp":31,"attack":\#(look.ivAttack),"defense":19,"specialAttack":2,"specialDefense":28,"speed":13},"abilitySlot":3,"abilityName":"static","abilityIsHidden":true,"level":\#(look.level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(look.level),"moves":[]}}"#
}
private func slot(_ id: String, path: [Int], planned: [Int]? = nil, _ look: Look = Look()) -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, planned: planned, look))}"#
}
private func eggSlot(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }
private func filler(_ id: String) -> String { monBody(id, path: [1], Look(level: 5)) }
private func fillers(_ prefix: String, _ count: Int) -> [String] { (0..<count).map { filler("\(prefix)\($0)") } }

/// `boxes`: each box's individuals, then its eggs. The party is the representative "me" plus `partyMates`.
private func save(boxes: [(mons: [String], eggs: [String])], partyMates: [String] = []) -> String {
    let boxJSON = boxes.map { #"{"mons":[\#($0.mons.joined(separator: ","))],"eggs":[\#($0.eggs.joined(separator: ","))]}"# }.joined(separator: ",")
    let party = ([slot("me", path: [1], Look(level: 5))] + partyMates).joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party)],"boxes":[\#(boxJSON)],"representativeID":"me","dex":[],"inventory":{},"friendshipDate":"d1","candyFeatureSeeded":true}"#
}

// MARK: Fake transport

private enum Side { case a, b
    var other: Side { self == .a ? .b : .a }
}

private func messageType(_ data: Data) -> String? {
    ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["type"] as? String
}

@MainActor private final class FakeChannel: TradeChannel {
    var onReceive: ((Data) async -> Void)?
    var onDisconnect: (() async -> Void)?
    private(set) var sent: [Data] = []
    fileprivate let side: Side
    fileprivate unowned let link: FakeLink
    init(side: Side, link: FakeLink) { self.side = side; self.link = link }
    var sentTypes: [String] { sent.compactMap(messageType) }
    func send(_ data: Data) { sent.append(data); link.enqueue(data, to: side.other) }
    func close() { link.hangUp(by: side) }
}

/// A pair of channels. Messages wait in a queue until `pump()` delivers them, so a test decides when the other side sees what.
@MainActor private final class FakeLink {
    private var queue: [(to: Side, data: Data)] = []
    private var cuts: [(type: String, to: Side?)] = []
    private var closedBy: Side?
    private var hooks: [(type: String, to: Side?, action: () -> Void)] = []
    private(set) var connected = true
    private(set) var deliveredTypes: [Side: [String]] = [.a: [], .b: []]
    private(set) var a: FakeChannel!
    private(set) var b: FakeChannel!
    init() { a = FakeChannel(side: .a, link: self); b = FakeChannel(side: .b, link: self) }

    func channel(_ side: Side) -> FakeChannel { side == .a ? a : b }
    fileprivate func enqueue(_ data: Data, to: Side) { if connected { queue.append((to, data)) } }
    fileprivate func hangUp(by side: Side) { if connected { connected = false; closedBy = side; queue.removeAll() } }

    /// The link dies right before the first message of `type` (to `to`, or to either side) would be delivered; that message is lost.
    func cut(beforeDelivering type: String, to: Side? = nil) { cuts.append((type, to)) }

    /// Run `action` once, right before the first message of `type` (to `to`, or to either side) would be delivered; if it closes the link that message is lost.
    func onDelivering(_ type: String, to: Side? = nil, _ action: @escaping () -> Void) { hooks.append((type, to, action)) }

    /// Deliver bytes now, bypassing the queue (a raw-byte injection).
    func deliver(_ data: Data, to: Side) async { await channel(to).onReceive?(data) }

    /// Deliver until the queue is empty. `preferring`: messages addressed to that side go first (otherwise FIFO).
    func pump(preferring: Side? = nil) async {
        if let who = closedBy { closedBy = nil; await channel(who.other).onDisconnect?() }
        while connected, !queue.isEmpty {
            let i = preferring.flatMap { p in queue.firstIndex { $0.to == p } } ?? 0
            let m = queue.remove(at: i)
            if cuts.contains(where: { $0.type == messageType(m.data) && ($0.to == nil || $0.to == m.to) }) {
                connected = false
                queue.removeAll()
                await a.onDisconnect?()
                await b.onDisconnect?()
                return
            }
            if let h = hooks.firstIndex(where: { $0.type == messageType(m.data) && ($0.to == nil || $0.to == m.to) }) {
                hooks.remove(at: h).action()
                if !connected {
                    if let who = closedBy { closedBy = nil; await channel(who.other).onDisconnect?() }
                    return
                }
            }
            deliveredTypes[m.to, default: []].append(messageType(m.data) ?? "?")
            await channel(m.to).onReceive?(m.data)
            if let who = closedBy { closedBy = nil; await channel(who.other).onDisconnect?() }
        }
    }
}

// MARK: Rig

@MainActor
private struct Rig {
    var storeA: CompanionStore, storeB: CompanionStore
    var fileA: URL, fileB: URL
    var link = FakeLink()
    var sa: TradeSession, sb: TradeSession
}

@MainActor
final class TradeSessionScenarioTests: XCTestCase {
    // MARK: Plumbing

    private func tempFile(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trade-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state-\(name).json")
    }

    private func launch(file: URL, missing: Set<Int> = [], gate: Gate? = nil) throws -> CompanionStore {
        let suite = "trade-session-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(missing: missing, gate: gate), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func rig(a: String, b: String, versionA: Int = TradeSession.protocolVersion, versionB: Int = TradeSession.protocolVersion, missingB: Set<Int> = []) throws -> Rig {
        let fileA = try tempFile("a"), fileB = try tempFile("b")
        try Data(a.utf8).write(to: fileA)
        try Data(b.utf8).write(to: fileB)
        let storeA = try launch(file: fileA), storeB = try launch(file: fileB, missing: missingB)
        let link = FakeLink()
        return Rig(storeA: storeA, storeB: storeB, fileA: fileA, fileB: fileB, link: link,
                   sa: TradeSession(store: storeA, channel: link.a, deviceID: "device-A", protocolVersion: versionA),
                   sb: TradeSession(store: storeB, channel: link.b, deviceID: "device-B", protocolVersion: versionB))
    }

    /// Both start, both offer, everything delivered.
    private func offered(_ r: Rig, a: String, b: String) async throws {
        try r.sa.start()
        try r.sb.start()
        try r.sa.offer(slotID: a)
        try r.sb.offer(slotID: b)
        await r.link.pump()
    }

    private func confirmBoth(_ r: Rig) async throws {
        try r.sa.confirm()
        try r.sb.confirm()
        await r.link.pump()
    }

    private func ids(_ s: CompanionStore, _ box: Int = 0) -> [String?] { s.state.boxes[box].mons.map { $0.profile?.instanceID } }
    private func mon(_ s: CompanionStore, _ id: String) -> MonState? { s.state.individual(id: id) }
    private func bytes(_ f: URL) throws -> Data { try Data(contentsOf: f) }

    /// Standard Given: A boxes a Kadabra, B boxes a shiny Pikachu.
    private func kadabraPikachu(extraA: [String] = [], extraB: [String] = []) throws -> Rig {
        try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65], Look(level: 36, nature: "calm", friendship: 7, gender: "female", ivAttack: 3))] + extraA, [])]),
                b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26], Look(level: 40, shiny: true, nature: "timid", friendship: 9, ivAttack: 17))] + extraB, [])]))
    }

    /// A applied nothing, B applied: the link dies before B's commit reaches A.
    private func cutAfterBApplied(_ given: Rig? = nil, a: String = "kad", b: String = "pik") async throws -> Rig {
        let r = try given ?? kadabraPikachu()
        r.link.cut(beforeDelivering: "commit", to: .a)
        try await offered(r, a: a, b: b)
        try await confirmBoth(r)
        await r.link.pump(preferring: .b)
        return r
    }

    // MARK: AC1 — one each, both confirm, the two boxes swap

    func test_Given_AKadabraInABoxAndAShinyPikachuInBBox_When_BothOfferAndConfirm_Then_ABoxHoldsPikachuAndBBoxHoldsAlakazamAndTheOfferedOnesAreGone() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        XCTAssertEqual(r.sa.partnerOffer, TradePartnerOffer(speciesID: 25, isEgg: false))
        XCTAssertEqual(r.sb.partnerOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
        XCTAssertNil(r.sa.outcome, "nothing happens before both confirm")
        XCTAssertEqual(ids(r.storeA), ["kad"])
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad", received: "pik", evolvedTo: nil))
        XCTAssertEqual(r.sb.outcome, .completed(gave: "pik", received: "kad", evolvedTo: 65))
        XCTAssertEqual(ids(r.storeA), ["pik"])
        XCTAssertEqual(ids(r.storeB), ["kad"])
        let pik = try XCTUnwrap(mon(r.storeA, "pik"))
        XCTAssertEqual(pik.currentID, 25)
        XCTAssertTrue(pik.isShiny)
        XCTAssertEqual(pik.nature, .timid)
        XCTAssertEqual(pik.profile?.level, 40)
        XCTAssertEqual(pik.profile?.ivs.attack, 17)
        XCTAssertEqual(pik.friendship, 0)
        let kad = try XCTUnwrap(mon(r.storeB, "kad"))
        XCTAssertEqual(kad.currentID, 65, "the trade evolution is applied on arrival")
        XCTAssertEqual(kad.pathIDs, [63, 64, 65])
        XCTAssertEqual(kad.nature, .calm)
        XCTAssertEqual(kad.profile?.level, 36)
        XCTAssertEqual(kad.profile?.gender, .female)
        XCTAssertEqual(kad.profile?.ivs.attack, 3)
        XCTAssertEqual(kad.friendship, 0)
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertNil(r.storeB.state.pendingTrade)
        let reopenedA = try launch(file: r.fileA), reopenedB = try launch(file: r.fileB)
        XCTAssertEqual(reopenedA.state.boxes[0].mons.map { $0.profile?.instanceID }, ["pik"], "written in one save")
        XCTAssertEqual(reopenedB.state.individual(id: "kad")?.currentID, 65)
        XCTAssertNil(reopenedA.state.individual(id: "kad"))
        XCTAssertNil(reopenedB.state.individual(id: "pik"))
        XCTAssertNil(reopenedA.state.pendingTrade)
    }

    func test_Given_AKarrablastAtLevel50AndAShelmetAtLevel22_When_BothOfferAndConfirm_Then_ABoxHoldsAccelgorAndBBoxHoldsEscavalier() async throws {
        let r = try rig(
            a: save(boxes: [(fillers("x", 2) + [monBody("karra", path: [588], planned: [588, 589], Look(level: 50, nature: "jolly"))], [])]),
            b: save(boxes: [([monBody("shel", path: [616], planned: [616, 617], Look(level: 22, nature: "bold"))], [])]))
        try await offered(r, a: "karra", b: "shel")
        XCTAssertEqual(r.sa.partnerOffer, TradePartnerOffer(speciesID: 616, isEgg: false))
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .completed(gave: "karra", received: "shel", evolvedTo: 617))
        XCTAssertEqual(r.sb.outcome, .completed(gave: "shel", received: "karra", evolvedTo: 589))
        XCTAssertEqual(mon(r.storeA, "shel")?.currentID, 617)
        XCTAssertEqual(mon(r.storeA, "shel")?.profile?.level, 22)
        XCTAssertEqual(mon(r.storeB, "karra")?.currentID, 589)
        XCTAssertEqual(mon(r.storeB, "karra")?.profile?.level, 50)
        XCTAssertEqual(ids(r.storeA), ["x0", "x1", "shel"])
        XCTAssertNil(mon(r.storeA, "karra"))
        XCTAssertNil(mon(r.storeB, "shel"))
    }

    func test_Given_AnEggInABoxAndAPikachuInBBox_When_BothOfferAndConfirm_Then_BGetsTheEggBoxedAsAnEggAndAGetsPikachu() async throws {
        let r = try rig(a: save(boxes: [([], [eggSlot("egg-a")])]),
                        b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26], Look(level: 12))], [])]))
        try await offered(r, a: "egg-a", b: "pik")
        XCTAssertEqual(r.sb.partnerOffer, TradePartnerOffer(speciesID: nil, isEgg: true))
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .completed(gave: "egg-a", received: "pik", evolvedTo: nil))
        XCTAssertEqual(r.sb.outcome, .completed(gave: "pik", received: "egg-a", evolvedTo: nil))
        XCTAssertEqual(r.storeB.state.boxes[0].eggs.map(\.id), ["egg-a"])
        XCTAssertEqual(r.storeB.state.boxes[0].mons.count, 0)
        XCTAssertEqual(r.storeA.state.boxes[0].eggs.count, 0)
        XCTAssertEqual(ids(r.storeA), ["pik"])
    }

    // MARK: AC2 — changing the offer clears both confirmations

    func test_Given_OnlyAHasConfirmed_When_AChangesToAnotherIndividual_Then_BothConfirmationsAreClearedBSeesTheNewOfferAndNothingIsApplied() async throws {
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65], Look(level: 36)), monBody("kad2", path: [63, 64], planned: [63, 64, 65], Look(level: 30))], [])]),
                        b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26])], [])]))
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sa.iConfirmed)
        XCTAssertTrue(r.sb.partnerConfirmed)
        try r.sa.offer(slotID: "kad2")
        await r.link.pump()
        XCTAssertFalse(r.sa.iConfirmed)
        XCTAssertFalse(r.sb.partnerConfirmed)
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertFalse(r.sa.partnerConfirmed)
        XCTAssertNil(r.sa.outcome)
        XCTAssertNil(r.sb.outcome)
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        // B confirming alone does not trade: A has to confirm again.
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertNil(r.sa.outcome)
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad2", received: "pik", evolvedTo: nil))
        XCTAssertEqual(r.sb.outcome, .completed(gave: "pik", received: "kad2", evolvedTo: 65))
        XCTAssertNotNil(mon(r.storeA, "kad"), "the first offer stayed with A")
        XCTAssertNil(mon(r.storeB, "kad"))
    }

    func test_Given_OnlyBHasConfirmed_When_BWithdrawsToAnEggAndOffersItInstead_Then_ABConfirmationsAreClearedAndOnlyTheNewOfferTradesAfterBothConfirmAgain() async throws {
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])]),
                        b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26])], [eggSlot("egg-b")])]))
        try await offered(r, a: "kad", b: "pik")
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sa.partnerConfirmed)
        try r.sb.offer(slotID: "egg-b")
        await r.link.pump()
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertFalse(r.sa.partnerConfirmed)
        XCTAssertEqual(r.sa.partnerOffer, TradePartnerOffer(speciesID: nil, isEgg: true))
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertNil(r.sa.outcome, "A's confirm alone is not enough: B's confirm was cleared")
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad", received: "egg-b", evolvedTo: nil))
        XCTAssertEqual(r.storeA.state.boxes[0].eggs.map(\.id), ["egg-b"])
        XCTAssertNotNil(mon(r.storeB, "pik"))
    }

    // MARK: AC3 — a refusal in the prepare step cancels both, saves untouched, reasons reported

    func test_Given_BBoxesAreAll300CellsFullIncludingThePikachuItOffers_When_BothConfirm_Then_TheTradeCompletesAndBGetsAsKadabraInTheCellPikachuFreed() async throws {
        let full: [(mons: [String], eggs: [String])] = (0..<10).map { i in
            (i == 0 ? [monBody("pik", path: [172, 25], planned: [172, 25, 26])] + fillers("f0-", 29) : fillers("f\(i)-", 30), [])
        }
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])]), b: save(boxes: full))
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad", received: "pik", evolvedTo: nil))
        XCTAssertEqual(r.sb.outcome, .completed(gave: "pik", received: "kad", evolvedTo: 65))
        XCTAssertEqual(ids(r.storeB).count, 30)
        XCTAssertEqual(ids(r.storeB).last, "kad")
        XCTAssertNil(mon(r.storeB, "pik"))
        XCTAssertEqual(r.storeB.state.boxes.map(\.filled), Array(repeating: 30, count: 10))
        XCTAssertEqual(ids(r.storeA), ["pik"])
        XCTAssertNil(r.storeB.state.pendingTrade)
        let reopened = try launch(file: r.fileB)
        XCTAssertEqual(reopened.state.individual(id: "kad")?.currentID, 65)
    }

    func test_Given_BsEvolutionLineForTheKadabraCannotBeFetched_When_BothConfirm_Then_BothCancelWithLineUnavailableFromBsSideAndBothSavesAreByteIdentical() async throws {
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])]),
                        b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26])], [])]), missingB: [63])
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .cancelled(.rejected(by: .partner, .lineUnavailable)))
        XCTAssertEqual(r.sb.outcome, .cancelled(.rejected(by: .me, .lineUnavailable)))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertEqual(ids(r.storeB), ["pik"])
        XCTAssertNil(r.storeA.state.pendingTrade, "nothing was journaled: commit never started")
        XCTAssertNil(r.storeB.state.pendingTrade)
        XCTAssertThrowsError(try r.sa.confirm())
    }

    func test_Given_AAlreadyOwnsAnIndividualWithTheIdBOffers_When_BothConfirm_Then_BothCancelWithDuplicateIDFromAsSideAndBothSavesAreByteIdentical() async throws {
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])],
                                partyMates: [slot("pik", path: [1], Look(level: 8))]),
                        b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26])], [])]))
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .cancelled(.rejected(by: .me, .duplicateID)))
        XCTAssertEqual(r.sb.outcome, .cancelled(.rejected(by: .partner, .duplicateID)))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
    }

    // MARK: AC4 — protocol version mismatch ends at hello

    func test_Given_AOnProtocol1AndBOnProtocol2_When_BothStart_Then_BothEndWithVersionMismatchNoOfferIsPossibleAndSavesAreByteIdentical() async throws {
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])]),
                        b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26])], [])]), versionA: 1, versionB: 2)
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .cancelled(.versionMismatch))
        XCTAssertEqual(r.sb.outcome, .cancelled(.versionMismatch))
        XCTAssertThrowsError(try r.sa.offer(slotID: "kad")) { XCTAssertEqual($0 as? TradeSessionError, .notActive) }
        XCTAssertThrowsError(try r.sb.offer(slotID: "pik"))
        XCTAssertFalse(r.link.a.sentTypes.contains("offer"))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
    }

    func test_Given_AOnProtocol3AndBOnProtocol1_When_BothStart_Then_BothEndWithVersionMismatch() async throws {
        let r = try rig(a: save(boxes: [([], [])]), b: save(boxes: [([], [])]), versionA: 3, versionB: 1)
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .cancelled(.versionMismatch))
        XCTAssertEqual(r.sb.outcome, .cancelled(.versionMismatch))
    }

    // MARK: AC5 — a cut at any point before commit leaves both saves unchanged

    private func assertCutLeavesSavesUnchanged(before type: String, line: UInt = #line) async throws {
        let r = try kadabraPikachu()
        r.link.cut(beforeDelivering: type)
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try await offered(r, a: "kad", b: "pik")
        if r.sa.outcome == nil { try await confirmBoth(r) }
        XCTAssertEqual(r.sa.outcome, .cancelled(.disconnected), "cut before \(type)", line: line)
        XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected), "cut before \(type)", line: line)
        XCTAssertEqual(try bytes(r.fileA), beforeA, "cut before \(type)", line: line)
        XCTAssertEqual(try bytes(r.fileB), beforeB, "cut before \(type)", line: line)
        XCTAssertNil(r.storeA.state.pendingTrade, line: line)
        XCTAssertNil(r.storeB.state.pendingTrade, line: line)
        XCTAssertFalse(r.link.a.sentTypes.contains("commit") && type != "commit", "no commit was sent before the cut", line: line)
    }

    func test_Given_TheLinkDiesBeforeHelloIsDelivered_When_Pumped_Then_BothCancelAndSavesAreByteIdentical() async throws {
        let r = try kadabraPikachu()
        r.link.cut(beforeDelivering: "hello")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .cancelled(.disconnected))
        XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
    }

    func test_Given_TheLinkDiesRightAfterHelloAndOffersAreSent_When_Pumped_Then_BothCancelAndSavesAreByteIdentical() async throws {
        try await assertCutLeavesSavesUnchanged(before: "confirm")   // offers delivered, the first confirm is lost
    }

    func test_Given_TheLinkDiesBeforeTheFirstOfferIsDelivered_When_Pumped_Then_BothCancelAndSavesAreByteIdentical() async throws {
        try await assertCutLeavesSavesUnchanged(before: "offer")
    }

    func test_Given_TheLinkDiesAfterBothConfirmedBeforeTheReadyMessages_When_Pumped_Then_BothCancelNoJournalAndSavesAreByteIdentical() async throws {
        try await assertCutLeavesSavesUnchanged(before: "ready")
    }

    // MARK: AC6 — a cut inside the commit exchange is reconciled when the same partner reconnects

    private func reconnect(_ r: Rig, a storeA: CompanionStore, b storeB: CompanionStore, preferring: Side? = nil) async throws -> (sa: TradeSession, sb: TradeSession, link: FakeLink) {
        let link = FakeLink()
        let sa = TradeSession(store: storeA, channel: link.a, deviceID: "device-A")
        let sb = TradeSession(store: storeB, channel: link.b, deviceID: "device-B")
        try sa.start()
        try sb.start()
        await link.pump(preferring: preferring)
        return (sa, sb, link)
    }

    func test_Given_BApplyOnItsSideButTheLinkDiesBeforeBsCommitReachesA_When_TheSamePeersReconnectAfterBothAppsRestart_Then_AAppliesTooAndBothSavesAgreeWithNoJournal() async throws {
        let r = try await cutAfterBApplied()
        XCTAssertEqual(r.sa.outcome, .interrupted)
        let journal = try XCTUnwrap(r.storeA.state.pendingTrade)
        XCTAssertEqual(journal.partnerDeviceID, "device-B")
        XCTAssertEqual(journal.givenID, "kad")
        XCTAssertEqual(journal.receivedID, "pik")
        XCTAssertFalse(journal.tradeID.isEmpty)
        XCTAssertEqual(ids(r.storeA), ["kad"], "A has not applied")
        XCTAssertEqual(ids(r.storeB), ["kad"], "B has applied: it holds the received Kadabra, evolved")
        XCTAssertEqual(mon(r.storeB, "kad")?.currentID, 65)
        XCTAssertNil(mon(r.storeB, "pik"))
        // Both apps restart: the journal must come back from the file.
        let a2 = try launch(file: r.fileA), b2 = try launch(file: r.fileB)
        XCTAssertEqual(a2.state.pendingTrade, journal)
        let again = try await reconnect(r, a: a2, b: b2)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: true))
        XCTAssertNil(a2.state.pendingTrade)
        XCTAssertNil(b2.state.pendingTrade)
        XCTAssertEqual(ids(a2), ["pik"])
        XCTAssertEqual(ids(b2), ["kad"])
        let pik = try XCTUnwrap(mon(a2, "pik"))
        XCTAssertEqual(pik.currentID, 25, "Pikachu has no trade evolution")
        XCTAssertTrue(pik.isShiny)
        XCTAssertEqual(pik.nature, .timid)
        XCTAssertEqual(pik.friendship, 0)
        XCTAssertEqual(mon(b2, "kad")?.currentID, 65, "B's result is not changed by the recovery")
        let a3 = try launch(file: r.fileA), b3 = try launch(file: r.fileB)
        XCTAssertEqual(a3.state.boxes[0].mons.map { $0.profile?.instanceID }, ["pik"], "the recovery is saved")
        XCTAssertNil(a3.state.pendingTrade)
        XCTAssertNil(b3.state.pendingTrade)
    }

    func test_Given_AJournaledItsCommitButTheLinkDiesBeforeBGotIt_When_TheSamePeersReconnect_Then_NobodyApplied_JournalsAreClearedAndTheSavesStillHoldTheirOwn() async throws {
        let r = try kadabraPikachu()
        r.link.cut(beforeDelivering: "commit", to: .b)
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        await r.link.pump(preferring: .b)
        XCTAssertEqual(r.sa.outcome, .interrupted)
        XCTAssertNotNil(r.storeA.state.pendingTrade, "A journaled before sending its commit")
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertEqual(ids(r.storeB), ["pik"], "B never got A's commit")
        let again = try await reconnect(r, a: r.storeA, b: r.storeB)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: false))
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertNil(r.storeB.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertEqual(ids(r.storeB), ["pik"])
        XCTAssertEqual(mon(r.storeA, "kad")?.currentID, 64, "no evolution without a trade")
        XCTAssertTrue(r.storeA.moveToParty(slotID: "kad"), "the lock is gone with the journal")
        let reopened = try launch(file: r.fileA)
        XCTAssertNil(reopened.state.pendingTrade)
    }

    func test_Given_AJournaledIndividual_When_ReleasedMovedOrOfferedAgain_Then_AllAreRefusedAndTheSaveIsByteIdentical() async throws {
        let r = try await cutAfterBApplied()
        let before = try bytes(r.fileA)
        XCTAssertFalse(r.storeA.release(slotID: "kad"))
        XCTAssertFalse(r.storeA.moveToParty(slotID: "kad"))
        XCTAssertFalse(r.storeA.moveToBox(slotID: "kad"))
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertEqual(try bytes(r.fileA), before)
        let other = FakeLink()
        let stranger = TradeSession(store: r.storeA, channel: other.a, deviceID: "device-A")
        try stranger.start()
        XCTAssertThrowsError(try stranger.offer(slotID: "kad")) { XCTAssertEqual($0 as? TradeSessionError, .locked) }
        // After a restart the lock is still there.
        let restarted = try launch(file: r.fileA)
        XCTAssertFalse(restarted.release(slotID: "kad"))
    }

    // MARK: AC7 — failure paths

    func test_Given_APartyMemberAndTheRepresentativeAndAnUnknownId_When_Offered_Then_EachIsRefusedAndNothingIsSent() async throws {
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])], partyMates: [slot("mate", path: [1], Look(level: 9))]),
                        b: save(boxes: [([], [])]))
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertThrowsError(try r.sa.offer(slotID: "mate")) { XCTAssertEqual($0 as? TradeSessionError, .notInBox) }
        XCTAssertThrowsError(try r.sa.offer(slotID: "me")) { XCTAssertEqual($0 as? TradeSessionError, .notInBox) }
        XCTAssertThrowsError(try r.sa.offer(slotID: "nope")) { XCTAssertEqual($0 as? TradeSessionError, .unknownSlot) }
        await r.link.pump()
        XCTAssertFalse(r.link.a.sentTypes.contains("offer"))
        XCTAssertNil(r.sb.partnerOffer)
        XCTAssertNil(r.sa.outcome, "a refused offer does not end the session")
        try r.sa.offer(slotID: "kad")
        await r.link.pump()
        XCTAssertEqual(r.sb.partnerOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
    }

    func test_Given_MalformedOrUnknownMessages_When_DeliveredToA_Then_ASessionCancelsWithProtocolViolationBSeesTheCutAndSavesAreByteIdentical() async throws {
        let garbage: [(String, Data)] = [
            ("broken json", Data("{not json".utf8)),
            ("empty", Data()),
            ("json array", Data("[1,2]".utf8)),
            ("no type", Data(#"{"x":1}"#.utf8)),
            ("unknown type", Data(#"{"type":"warp"}"#.utf8)),
            ("binary", Data([0xff, 0xfe, 0x00, 0x01])),
        ]
        for (name, data) in garbage {
            let r = try kadabraPikachu()
            try r.sa.start()
            try r.sb.start()
            await r.link.pump()
            let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
            await r.link.deliver(data, to: .a)
            await r.link.pump()
            XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation), name)
            XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected), name)
            XCTAssertEqual(try bytes(r.fileA), beforeA, name)
            XCTAssertEqual(try bytes(r.fileB), beforeB, name)
            XCTAssertNil(r.storeA.state.pendingTrade, name)
        }
    }

    func test_Given_OffersExchangedButNobodyConfirmed_When_ACommitMessageArrives_Then_ASessionCancelsWithProtocolViolationAndSavesAreByteIdentical() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        await r.link.deliver(Data(#"{"type":"commit"}"#.utf8), to: .a)
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation))
        XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertFalse(r.link.a.sentTypes.contains("commit"))
    }

    func test_Given_AConfirmMessageBeforeHello_When_DeliveredToA_Then_ASessionCancelsWithProtocolViolation() async throws {
        let r = try kadabraPikachu()
        try r.sa.start()
        await r.link.deliver(Data(#"{"type":"confirm"}"#.utf8), to: .a)
        XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation))
    }

    func test_Given_ASessionInProgress_When_ASecondSessionStartsOnTheSameStore_Then_ItIsRefusedTheFirstStillTradesAndAfterwardsANewOneMayStart() async throws {
        let r = try kadabraPikachu()
        try r.sa.start()
        let other = FakeLink()
        let second = TradeSession(store: r.storeA, channel: other.a, deviceID: "device-C")
        XCTAssertThrowsError(try second.start()) { XCTAssertEqual($0 as? TradeSessionError, .alreadyInProgress) }
        XCTAssertTrue(other.a.sent.isEmpty, "the refused session sends nothing")
        try r.sb.start()
        try r.sa.offer(slotID: "kad")
        try r.sb.offer(slotID: "pik")
        await r.link.pump()
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad", received: "pik", evolvedTo: nil))
        let third = TradeSession(store: r.storeA, channel: other.a, deviceID: "device-C")
        XCTAssertNoThrow(try third.start(), "the slot is free once the first session ended")
    }

    func test_Given_ASessionThatEndedByAViolation_When_ANewSessionStarts_Then_ItIsNotRefused() async throws {
        let r = try kadabraPikachu()
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        await r.link.deliver(Data("{".utf8), to: .a)
        XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation))
        let other = FakeLink()
        XCTAssertNoThrow(try TradeSession(store: r.storeA, channel: other.a, deviceID: "device-C").start())
    }

    // MARK: Rework 1 — helpers

    private func isCancelled(_ o: TradeOutcome?) -> Bool { if case .cancelled = o { return true }; return false }
    private func isRecovered(_ o: TradeOutcome?) -> Bool { if case .recovered = o { return true }; return false }
    private func helloB(_ device: String = "device-B") -> Data { Data(#"{"type":"hello","version":\#(TradeSession.protocolVersion),"deviceID":"\#(device)"}"#.utf8) }
    private func sentMessage(_ c: FakeChannel, _ type: String) -> Data? { c.sent.first { messageType($0) == type } }
    private func partySlot(_ json: String) throws -> PartySlot { try JSONDecoder().decode(PartySlot.self, from: Data(json.utf8)) }
    private func count(_ id: String, _ stores: CompanionStore...) -> Int { stores.filter { $0.owns(id: id) }.count }

    /// Ends A's session by a protocol violation (the session API has no other way to end it from outside before `cancel()`).
    private func killA(_ r: Rig) async { await r.link.deliver(Data("{".utf8), to: .a) }

    // MARK: Rework 1 (1) — an offered individual is locked, and re-checked before the journal

    func test_Given_AOffersKadabra_When_ItIsMovedToThePartyOrReleased_Then_BothAreRefusedAndOfferingAnotherOneFreesIt() async throws {
        let r = try kadabraPikachu(extraA: [monBody("kad2", path: [63, 64], planned: [63, 64, 65], Look(level: 20))])
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        try r.sa.offer(slotID: "kad")
        let before = try bytes(r.fileA)
        XCTAssertFalse(r.storeA.moveToParty(slotID: "kad"))
        XCTAssertFalse(r.storeA.release(slotID: "kad"))
        XCTAssertEqual(ids(r.storeA), ["kad", "kad2"])
        XCTAssertEqual(try bytes(r.fileA), before)
        try r.sb.offer(slotID: "pik")
        XCTAssertFalse(r.storeB.release(slotID: "pik"), "B's offered one is locked on B's side too")
        try r.sa.offer(slotID: "kad2")
        XCTAssertTrue(r.storeA.moveToParty(slotID: "kad"), "no longer offered")
        XCTAssertFalse(r.storeA.release(slotID: "kad2"), "now the offered one")
    }

    func test_Given_AOfferedKadabra_When_TheSessionEndsByACut_Then_TheLockIsGone() async throws {
        let r = try kadabraPikachu()
        r.link.cut(beforeDelivering: "confirm")
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        XCTAssertTrue(isCancelled(r.sa.outcome))
        XCTAssertTrue(r.storeA.release(slotID: "kad"))
        XCTAssertTrue(r.storeB.moveToParty(slotID: "pik"))
    }

    func test_Given_AKadabraRemovedFromAsStoreBetweenConfirmAndCommit_When_TheReadyMessagesCross_Then_BothCancelNothingIsJournaledAndNoOneEndsWithTheKadabra() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        r.link.onDelivering("ready", to: .a) {
            r.storeA.mutateState { s in for b in s.boxes.indices { s.boxes[b].mons.removeAll { $0.profile?.instanceID == "kad" } } }
        }
        try r.sa.confirm()
        try r.sb.confirm()
        await r.link.pump(preferring: .a)
        XCTAssertTrue(isCancelled(r.sa.outcome), "A: \(String(describing: r.sa.outcome))")
        XCTAssertTrue(isCancelled(r.sb.outcome), "B: \(String(describing: r.sb.outcome))")
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertNil(r.storeB.state.pendingTrade)
        XCTAssertEqual(count("kad", r.storeA, r.storeB), 0, "the Kadabra is not duplicated onto B")
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        XCTAssertEqual(ids(r.storeB), ["pik"])
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
    }

    // MARK: Rework 1 (2) — a journal from another partner blocks new trades

    func test_Given_AHasAJournalWithDeviceC_When_BConnectsAndATriesToOffer_Then_TheOfferThrowsNothingIsSentAndTheLaterReconcileWithCStillWorks() async throws {
        let r = try kadabraPikachu(extraA: [monBody("other", path: [63, 64], planned: [63, 64, 65], Look(level: 20))])
        r.storeA.beginPendingTrade(PendingTrade(tradeID: "t-C", partnerDeviceID: "device-C", givenID: "kad", receivedID: "pikC",
                                                receivedSlot: Data(slot("pikC", path: [172, 25], planned: [172, 25, 26]).utf8), givenSpeciesID: 64))
        let before = try bytes(r.fileA)
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertThrowsError(try r.sa.offer(slotID: "other"), "a journal with another partner blocks new trades")
        XCTAssertFalse(r.link.a.sentTypes.contains("offer"))
        XCTAssertFalse(r.link.a.sentTypes.contains("recover"), "B is not the journal's partner")
        XCTAssertNotNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(try bytes(r.fileA), before)
        await killA(r)
        // Later C connects: reconcile works. C never applied anything.
        let fileC = try tempFile("c")
        try Data(save(boxes: [([monBody("pikC", path: [172, 25], planned: [172, 25, 26])], [])]).utf8).write(to: fileC)
        let storeC = try launch(file: fileC)
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        let sc = TradeSession(store: storeC, channel: link.b, deviceID: "device-C")
        try sa.start()
        try sc.start()
        await link.pump()
        XCTAssertEqual(sa.outcome, .recovered(applied: false))
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["kad", "other"])
        XCTAssertEqual(ids(storeC), ["pikC"])
    }

    func test_Given_ASessionAfterAJournalWasClearedByReconcile_When_AOffersAgain_Then_TheOfferIsAllowed() async throws {
        let r = try await cutAfterBApplied()
        _ = try await reconnect(r, a: r.storeA, b: r.storeB)
        XCTAssertNil(r.storeA.state.pendingTrade)
        let link = FakeLink()
        let s = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        try s.start()
        XCTAssertNoThrow(try s.offer(slotID: "pik"))
    }

    // MARK: Rework 1 (3) — the recovery race

    func test_Given_AIsJournaledAndBOffersRightAfterHello_When_TheyReconnect_Then_BAnswersTheRecoverAndTheRecoveryCompletes() async throws {
        let r0 = try kadabraPikachu(extraB: [monBody("bx", path: [172, 25], planned: [172, 25, 26], Look(level: 15))])
        let r = try await cutAfterBApplied(r0)
        XCTAssertEqual(ids(r.storeB), ["bx", "kad"])
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        let sb = TradeSession(store: r.storeB, channel: link.b, deviceID: "device-B")
        try sa.start()
        try sb.start()
        try sb.offer(slotID: "bx")   // right after hello, before A's recover reaches B
        await link.pump()
        XCTAssertEqual(sa.outcome, .recovered(applied: true))
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["pik"])
        XCTAssertEqual(Set(ids(r.storeB).compactMap { $0 }), ["bx", "kad"], "B kept everything it had")
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
        XCTAssertThrowsError(try sa.offer(slotID: "pik"), "a finished session does not offer")
    }

    func test_Given_AIsJournaledAndNotYetReconciled_When_ATriesToOffer_Then_ItIsRefusedUntilTheRecoveryEnded() async throws {
        let r = try await cutAfterBApplied()
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        try sa.start()
        await link.deliver(helloB(), to: .a)
        XCTAssertTrue(link.a.sentTypes.contains("recover"), "right after hello")
        XCTAssertThrowsError(try sa.offer(slotID: "kad"))
        XCTAssertFalse(link.a.sentTypes.contains("offer"))
    }

    // MARK: Rework 1 (4) — applied trade ids answer a recover even after the individual is gone

    func test_Given_BAppliedAndThenReleasedTheKadabraAndBothAppsRestarted_When_AReconnects_Then_AAppliesTooAndNoKadabraExistsOnEitherSide() async throws {
        let r = try await cutAfterBApplied()
        XCTAssertTrue(r.storeB.release(slotID: "kad"), "B applied, so the received Kadabra is B's to release")
        let a2 = try launch(file: r.fileA), b2 = try launch(file: r.fileB)
        XCTAssertNil(b2.state.individual(id: "kad"))
        let again = try await reconnect(r, a: a2, b: b2)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: true))
        XCTAssertNil(a2.state.pendingTrade)
        XCTAssertEqual(ids(a2), ["pik"])
        XCTAssertEqual(count("kad", a2, b2), 0, "A's given individual is not duplicated")
        let a3 = try launch(file: r.fileA)
        XCTAssertEqual(a3.state.boxes[0].mons.map { $0.profile?.instanceID }, ["pik"])
    }

    func test_Given_BNeverAppliedAndHasNoRecordOfTheTrade_When_AReconnects_Then_AClearsItsJournalEvenIfBOwnsAnIndividualWithTheGivenId() async throws {
        let r = try kadabraPikachu()
        r.link.cut(beforeDelivering: "commit", to: .b)
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        await r.link.pump(preferring: .b)
        XCTAssertNotNil(r.storeA.state.pendingTrade)
        // B coincidentally holds an individual with A's given id, from a copied save (D28 does not forbid it): that is not an applied trade.
        r.storeB.mutateState { $0.boxes[0].mons.append(try! JSONDecoder().decode(MonState.self, from: Data(monBody("kad", path: [63, 64], planned: [63, 64, 65]).utf8))) }
        let again = try await reconnect(r, a: r.storeA, b: r.storeB)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: false))
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertNil(r.storeA.state.pendingTrade)
    }

    // MARK: Rework 1 (5) — mutant gaps

    func test_Given_BsConfirmIsInFlightWhenAChangesItsOffer_When_Delivered_Then_AIgnoresTheStaleConfirmAndNothingTradesUntilBothConfirmTheNewOffer() async throws {
        let r = try kadabraPikachu(extraA: [monBody("kad2", path: [63, 64], planned: [63, 64, 65], Look(level: 20))])
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        try r.sb.confirm()
        try r.sa.offer(slotID: "kad2")
        await r.link.pump()
        XCTAssertFalse(r.sa.partnerConfirmed, "B confirmed the old offer")
        XCTAssertFalse(r.sb.iConfirmed, "B sees the new offer: its confirmation is cleared")
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertNil(r.sa.outcome)
        XCTAssertNil(r.sb.outcome)
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad2", received: "pik", evolvedTo: nil))
    }

    func test_Given_BHasConfirmedAndAChangesItsOffer_When_BReceivesTheOffer_Then_BsOwnConfirmationIsClearedOnBsSide() async throws {
        let r = try kadabraPikachu(extraA: [monBody("kad2", path: [63, 64], planned: [63, 64, 65], Look(level: 20))])
        try await offered(r, a: "kad", b: "pik")
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sb.iConfirmed)
        XCTAssertTrue(r.sa.partnerConfirmed)
        try r.sa.offer(slotID: "kad2")
        await r.link.pump()
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertFalse(r.sb.partnerConfirmed)
        XCTAssertFalse(r.sa.partnerConfirmed)
        XCTAssertEqual(r.sb.partnerOffer, TradePartnerOffer(speciesID: 64, isEgg: false))
    }

    func test_Given_AnEggTradeCutInTheCommitExchange_When_TheSamePeersReconnect_Then_AAppliesTheEggTradeAndBHoldsTheEgg() async throws {
        let r0 = try rig(a: save(boxes: [([], [eggSlot("egg-a")])]),
                         b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26], Look(level: 12))], [])]))
        let r = try await cutAfterBApplied(r0, a: "egg-a", b: "pik")
        XCTAssertEqual(r.sa.outcome, .interrupted)
        XCTAssertEqual(r.storeA.state.boxes[0].eggs.map(\.id), ["egg-a"])
        XCTAssertEqual(r.storeB.state.boxes[0].eggs.map(\.id), ["egg-a"])
        let again = try await reconnect(r, a: r.storeA, b: r.storeB)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: true))
        XCTAssertEqual(r.storeA.state.boxes[0].eggs.count, 0)
        XCTAssertEqual(ids(r.storeA), ["pik"])
        XCTAssertEqual(r.storeB.state.boxes[0].eggs.map(\.id), ["egg-a"])
        XCTAssertNil(r.storeA.state.pendingTrade)
    }

    func test_Given_AJournalWithBAndAHelloFromAnotherDeviceId_When_TheyConnect_Then_NothingIsReconciledAndTheJournalStays() async throws {
        let r = try await cutAfterBApplied()
        let before = try bytes(r.fileA)
        let beforeB = try bytes(r.fileB)
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        let sx = TradeSession(store: r.storeB, channel: link.b, deviceID: "device-X")
        try sa.start()
        try sx.start()
        await link.pump()
        XCTAssertFalse(link.a.sentTypes.contains("recover"))
        XCTAssertFalse(isRecovered(sa.outcome))
        XCTAssertNotNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertEqual(try bytes(r.fileA), before)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
    }

    func test_Given_ARecoveringSession_When_ARecoverAckWithAnotherTradeIdArrives_Then_NothingIsAppliedAndTheJournalStays() async throws {
        let r = try await cutAfterBApplied()
        let before = try bytes(r.fileA)
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        try sa.start()
        await link.deliver(helloB(), to: .a)
        XCTAssertTrue(link.a.sentTypes.contains("recover"))
        await link.deliver(Data(#"{"type":"recoverAck","tradeID":"some-other-trade","applied":true}"#.utf8), to: .a)
        XCTAssertFalse(isRecovered(sa.outcome))
        XCTAssertNotNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertNil(r.storeA.state.individual(id: "pik"))
        XCTAssertEqual(try bytes(r.fileA), before)
    }

    func test_Given_AIdAlreadyOwnedAtRecoveryTime_When_TheyReconnect_Then_ACancelsWithDuplicateIDFromItsSideKeepsTheJournalAndClosesTheChannel() async throws {
        let r = try await cutAfterBApplied()
        r.storeA.mutateState { $0.party.append(try! JSONDecoder().decode(PartySlot.self, from: Data(slot("pik", path: [1], Look(level: 8)).utf8))) }
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        let sb = TradeSession(store: r.storeB, channel: link.b, deviceID: "device-B")
        try sa.start()
        try sb.start()
        await link.pump()
        XCTAssertEqual(sa.outcome, .cancelled(.rejected(by: .me, .duplicateID)))
        XCTAssertNotNil(r.storeA.state.pendingTrade, "the journal stays for the player to clear")
        XCTAssertFalse(link.connected, "the channel is closed")
        XCTAssertEqual(ids(r.storeA), ["kad"])
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
    }

    func test_Given_BsStoreGainsAnIndividualWithAsIdBeforeAsCommitArrives_When_TheCommitIsPlaced_Then_BEndsInterruptedWithItsJournalAndTheChannelIsClosed() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        r.link.onDelivering("commit", to: .b) {
            r.storeB.mutateState { $0.party.append(try! JSONDecoder().decode(PartySlot.self, from: Data(slot("kad", path: [1], Look(level: 8)).utf8))) }
        }
        try await confirmBoth(r)
        XCTAssertEqual(r.sb.outcome, .interrupted)
        XCTAssertNotNil(r.storeB.state.pendingTrade, "B journaled before it sent its commit")
        XCTAssertFalse(r.link.connected)
        XCTAssertFalse(r.storeB.isTradeSessionRunning)
        XCTAssertEqual(ids(r.storeB), ["pik"], "the Kadabra was not placed")
    }

    func test_Given_AnOldOfferRevisionReplayed_When_DeliveredToA_Then_ACancelsWithProtocolViolation() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA)
        await r.link.deliver(try XCTUnwrap(sentMessage(r.link.b, "offer")), to: .a)
        XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
    }

    func test_Given_AHelloAlreadyReceived_When_ASecondHelloArrives_Then_ACancelsWithProtocolViolation() async throws {
        let r = try kadabraPikachu()
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertNil(r.sa.outcome)
        await r.link.deliver(try XCTUnwrap(sentMessage(r.link.b, "hello")), to: .a)
        XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation))
    }

    func test_Given_NobodyConfirmedOrOnlyAHasConfirmed_When_AReadyMessageArrivesAtA_Then_ACancelsWithProtocolViolationAndSavesAreByteIdentical() async throws {
        for aConfirmed in [false, true] {
            let r = try kadabraPikachu()
            try await offered(r, a: "kad", b: "pik")
            if aConfirmed { try r.sa.confirm(); await r.link.pump() }
            let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
            await r.link.deliver(Data(#"{"type":"ready"}"#.utf8), to: .a)
            XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation), "A confirmed: \(aConfirmed)")
            XCTAssertEqual(try bytes(r.fileA), beforeA)
            XCTAssertEqual(try bytes(r.fileB), beforeB)
            XCTAssertNil(r.storeA.state.pendingTrade)
        }
    }

    func test_Given_AValidConfirmPaddedPast128KB_When_Delivered_Then_ItIsAViolationWhileTheSameConfirmWithoutPaddingIsAccepted() async throws {
        let plain = #"{"type":"confirm","rev":1,"seen":1}"#
        let padded = #"{"type":"confirm","rev":1,"seen":1,"pad":"\#(String(repeating: "x", count: 128 * 1024))"}"#
        XCTAssertGreaterThan(padded.utf8.count, 128 * 1024)
        let ok = try kadabraPikachu()
        try await offered(ok, a: "kad", b: "pik")
        await ok.link.deliver(Data(plain.utf8), to: .a)
        XCTAssertNil(ok.sa.outcome)
        XCTAssertTrue(ok.sa.partnerConfirmed)
        let big = try kadabraPikachu()
        try await offered(big, a: "kad", b: "pik")
        let beforeA = try bytes(big.fileA), beforeB = try bytes(big.fileB)
        await big.link.deliver(Data(padded.utf8), to: .a)
        XCTAssertEqual(big.sa.outcome, .cancelled(.protocolViolation))
        XCTAssertEqual(try bytes(big.fileA), beforeA)
        XCTAssertEqual(try bytes(big.fileB), beforeB)
    }

    // MARK: Rework 1 (6) — cancel() and the running flag on every exit

    func test_Given_OffersExchanged_When_ACancels_Then_ACancelledBSeesTheCutSavesAreByteIdenticalAndNoLockRemains() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        let beforeA = try bytes(r.fileA), beforeB = try bytes(r.fileB)
        r.sa.cancel()
        await r.link.pump()
        XCTAssertTrue(isCancelled(r.sa.outcome))
        XCTAssertEqual(r.sb.outcome, .cancelled(.disconnected))
        XCTAssertEqual(try bytes(r.fileA), beforeA)
        XCTAssertEqual(try bytes(r.fileB), beforeB)
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
        XCTAssertThrowsError(try r.sa.offer(slotID: "kad"))
        XCTAssertTrue(r.storeA.moveToParty(slotID: "kad"))
        r.sa.cancel()   // idempotent
        XCTAssertTrue(isCancelled(r.sa.outcome))
    }

    func test_Given_ASentItsCommit_When_ACancelsBeforeBGetsIt_Then_AIsInterruptedWithItsJournal() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        r.link.onDelivering("commit", to: .b) { r.sa.cancel() }
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .interrupted)
        XCTAssertNotNil(r.storeA.state.pendingTrade)
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
        XCTAssertEqual(ids(r.storeA), ["kad"])
    }

    func test_Given_EachWayASessionCanEnd_When_ItEnds_Then_TheStoreIsNoLongerMarkedAsRunning() async throws {
        // completed
        let done = try kadabraPikachu()
        try await offered(done, a: "kad", b: "pik")
        try await confirmBoth(done)
        XCTAssertNotNil(done.sa.outcome)
        XCTAssertFalse(done.storeA.isTradeSessionRunning)
        XCTAssertFalse(done.storeB.isTradeSessionRunning)
        // version mismatch
        let v = try rig(a: save(boxes: [([], [])]), b: save(boxes: [([], [])]), versionA: 1, versionB: 2)
        try v.sa.start(); try v.sb.start(); await v.link.pump()
        XCTAssertFalse(v.storeA.isTradeSessionRunning)
        XCTAssertFalse(v.storeB.isTradeSessionRunning)
        // disconnect
        let c = try kadabraPikachu()
        c.link.cut(beforeDelivering: "offer")
        try await offered(c, a: "kad", b: "pik")
        XCTAssertFalse(c.storeA.isTradeSessionRunning)
        XCTAssertFalse(c.storeB.isTradeSessionRunning)
        // violation
        let x = try kadabraPikachu()
        try x.sa.start(); try x.sb.start(); await x.link.pump()
        await x.link.deliver(Data("nope".utf8), to: .a)
        await x.link.pump()
        XCTAssertFalse(x.storeA.isTradeSessionRunning)
        XCTAssertFalse(x.storeB.isTradeSessionRunning)
        // rejected in prepare
        let rj = try rig(a: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65])], [])]),
                         b: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26])], [])]), missingB: [63])
        try await offered(rj, a: "kad", b: "pik")
        try await confirmBoth(rj)
        XCTAssertFalse(rj.storeA.isTradeSessionRunning)
        XCTAssertFalse(rj.storeB.isTradeSessionRunning)
        // interrupted, then recovered
        let i = try await cutAfterBApplied()
        XCTAssertFalse(i.storeA.isTradeSessionRunning)
        XCTAssertFalse(i.storeB.isTradeSessionRunning)
        let again = try await reconnect(i, a: i.storeA, b: i.storeB)
        XCTAssertNotNil(again.sa.outcome)
        XCTAssertFalse(i.storeA.isTradeSessionRunning)
        XCTAssertFalse(i.storeB.isTradeSessionRunning)
    }

    // MARK: Rework 2 — unique trade ids

    func test_Given_TheSameTwoIndividualsTradedAndThenBack_When_OnlyAJournaledTheSecondAndTheyReconnect_Then_ADoesNotApplyAndEachIndividualExistsOnce() async throws {
        let r = try kadabraPikachu()
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        XCTAssertEqual(r.sa.outcome, .completed(gave: "kad", received: "pik", evolvedTo: nil))
        let firstID = try XCTUnwrap(r.storeA.state.appliedTradeIDs.last)
        XCTAssertEqual(r.storeB.state.appliedTradeIDs.last, firstID, "both sides record the same id for one trade")
        // Trade back: B gives the (now evolved) Kadabra, A gives the Pikachu. The link dies before A's commit reaches B.
        let link = FakeLink()
        link.cut(beforeDelivering: "commit", to: .b)
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        let sb = TradeSession(store: r.storeB, channel: link.b, deviceID: "device-B")
        try sa.start()
        try sb.start()
        try sa.offer(slotID: "pik")
        try sb.offer(slotID: "kad")
        await link.pump()
        try sa.confirm()
        try sb.confirm()
        await link.pump(preferring: .b)
        XCTAssertEqual(sa.outcome, .interrupted)
        let secondID = try XCTUnwrap(r.storeA.state.pendingTrade?.tradeID)
        XCTAssertNotEqual(secondID, firstID, "the same pair of individuals in a new session is a new trade")
        XCTAssertEqual(ids(r.storeB), ["kad"], "B never applied the second trade")
        let again = try await reconnect(r, a: r.storeA, b: r.storeB)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: false))
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["pik"])
        XCTAssertEqual(ids(r.storeB), ["kad"])
        XCTAssertEqual(count("kad", r.storeA, r.storeB), 1)
        XCTAssertEqual(count("pik", r.storeA, r.storeB), 1)
    }

    func test_Given_TwoCompletedTradesOfDifferentIndividualsBetweenTheSamePeers_When_TheirIdsAreCompared_Then_TheyDiffer() async throws {
        let r = try kadabraPikachu(extraA: [monBody("kad2", path: [63, 64], planned: [63, 64, 65], Look(level: 20))],
                                   extraB: [monBody("pik2", path: [172, 25], planned: [172, 25, 26], Look(level: 18))])
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        let first = try XCTUnwrap(r.storeA.state.appliedTradeIDs.last)
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        let sb = TradeSession(store: r.storeB, channel: link.b, deviceID: "device-B")
        try sa.start(); try sb.start(); try sa.offer(slotID: "kad2"); try sb.offer(slotID: "pik2")
        await link.pump()
        try sa.confirm(); try sb.confirm()
        await link.pump()
        XCTAssertEqual(r.storeA.state.appliedTradeIDs.count, 2)
        XCTAssertNotEqual(r.storeA.state.appliedTradeIDs.last, first)
        XCTAssertEqual(r.storeA.state.appliedTradeIDs, r.storeB.state.appliedTradeIDs)
    }

    // MARK: Rework 2 — the receiving side of a changed offer

    func test_Given_AHasConfirmedAlone_When_BChangesItsOffer_Then_AsOwnConfirmationIsClearedOnAsSide() async throws {
        let r = try kadabraPikachu(extraB: [monBody("pik2", path: [172, 25], planned: [172, 25, 26], Look(level: 18))])
        try await offered(r, a: "kad", b: "pik")
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sa.iConfirmed)
        try r.sb.offer(slotID: "pik2")
        await r.link.pump()
        XCTAssertFalse(r.sa.iConfirmed)
        XCTAssertFalse(r.sa.partnerConfirmed)
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertFalse(r.sb.partnerConfirmed, "A's confirmation was for the old offer")
        XCTAssertEqual(r.sa.partnerOffer, TradePartnerOffer(speciesID: 25, isEgg: false))
    }

    func test_Given_BHasConfirmedAlone_When_BChangesItsOffer_Then_AsPartnerConfirmedIsClearedOnAsSide() async throws {
        let r = try kadabraPikachu(extraB: [monBody("pik2", path: [172, 25], planned: [172, 25, 26], Look(level: 18))])
        try await offered(r, a: "kad", b: "pik")
        try r.sb.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sa.partnerConfirmed)
        try r.sb.offer(slotID: "pik2")
        await r.link.pump()
        XCTAssertFalse(r.sa.partnerConfirmed, "receiving side of the changed offer")
        XCTAssertFalse(r.sa.iConfirmed)
        XCTAssertFalse(r.sb.iConfirmed)
    }

    func test_Given_AHasConfirmedAlone_When_AChangesItsOffer_Then_BsPartnerConfirmedIsClearedOnBsSide() async throws {
        let r = try kadabraPikachu(extraA: [monBody("kad2", path: [63, 64], planned: [63, 64, 65], Look(level: 20))])
        try await offered(r, a: "kad", b: "pik")
        try r.sa.confirm()
        await r.link.pump()
        XCTAssertTrue(r.sb.partnerConfirmed)
        try r.sa.offer(slotID: "kad2")
        await r.link.pump()
        XCTAssertFalse(r.sb.partnerConfirmed, "receiving side of the changed offer")
        XCTAssertFalse(r.sb.iConfirmed)
        XCTAssertFalse(r.sa.iConfirmed)
    }

    // MARK: Rework 2 — the applied-id list is bounded, newest kept

    func test_Given_64AppliedTradeIdsOnBothSides_When_AnotherTradeIsApplied_Then_TheOldestIsDroppedTheNewestIsKeptAndItSurvivesARestart() async throws {
        let r = try kadabraPikachu()
        let seed = (0..<64).map { "old-\($0)" }
        r.storeA.mutateState { $0.appliedTradeIDs = seed }
        r.storeB.mutateState { $0.appliedTradeIDs = seed }
        try await offered(r, a: "kad", b: "pik")
        try await confirmBoth(r)
        XCTAssertNotNil(r.sa.outcome)
        for store in [r.storeA, r.storeB] {
            let applied = store.state.appliedTradeIDs
            XCTAssertEqual(applied.count, 64)
            XCTAssertFalse(applied.contains("old-0"), "the oldest is dropped")
            XCTAssertEqual(Array(applied.prefix(63)), Array(seed.dropFirst()), "the rest keep their order")
            XCTAssertFalse(seed.contains(applied.last ?? ""), "the newest is the trade just applied")
        }
        XCTAssertEqual(r.storeA.state.appliedTradeIDs.last, r.storeB.state.appliedTradeIDs.last)
        XCTAssertEqual(try launch(file: r.fileA).state.appliedTradeIDs, r.storeA.state.appliedTradeIDs)
    }

    // MARK: Rework 2 — device-local records never travel with a save file

    func test_Given_AJournalAndAppliedIds_When_TheSaveIsExported_Then_TheFileHasNeitherAndAForgedFileThatHasThemLosesThemOnImport() async throws {
        let r = try await cutAfterBApplied()
        r.storeA.mutateState { $0.appliedTradeIDs = ["applied-marker-xyz"] }
        let journal = try XCTUnwrap(r.storeA.state.pendingTrade)
        let data = try r.storeA.exportedSaveData(appVersion: "test", deviceName: "A")
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("applied-marker-xyz"))
        XCTAssertFalse(text.contains(journal.tradeID))
        XCTAssertFalse(text.contains("pendingTrade"))
        let exported = try SaveTransfer.decode(data)
        XCTAssertNil(exported.state.pendingTrade)
        XCTAssertEqual(exported.state.appliedTradeIDs, [])
        // A hand-edited file that carries them.
        var root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var state = try XCTUnwrap(root["state"] as? [String: Any])
        state["appliedTradeIDs"] = ["forged-applied-id"]
        state["pendingTrade"] = ["tradeID": "forged-trade", "partnerDeviceID": "device-B", "givenID": "kad", "receivedID": "pik",
                                 "receivedSlot": Data("{}".utf8).base64EncodedString(), "givenSpeciesID": 64] as [String: Any]
        root["state"] = state
        let forged = try JSONSerialization.data(withJSONObject: root)
        XCTAssertTrue(String(decoding: forged, as: UTF8.self).contains("forged-applied-id"), "the forgery carries the fields")
        let imported = try SaveTransfer.decode(forged)
        XCTAssertNil(imported.state.pendingTrade)
        XCTAssertEqual(imported.state.appliedTradeIDs, [])
    }

    // MARK: Rework 2 — cancel() only touches its own session

    func test_Given_ARunningSession_When_ANeverStartedSessionOnTheSameStoreIsCancelled_Then_TheRunningOneAndTheStoreFlagAreUntouched() async throws {
        let r = try kadabraPikachu()
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        try r.sa.offer(slotID: "kad")
        let other = FakeLink()
        let idle = TradeSession(store: r.storeA, channel: other.a, deviceID: "device-A")
        idle.cancel()
        XCTAssertNil(idle.outcome)
        XCTAssertNil(r.sa.outcome)
        XCTAssertTrue(r.storeA.isTradeSessionRunning)
        XCTAssertFalse(r.storeA.moveToParty(slotID: "kad"), "the offer lock stays")
        XCTAssertTrue(other.connected)
        XCTAssertTrue(other.a.sent.isEmpty)
    }

    func test_Given_AnEndedSessionAndANewRunningOneOnTheSameStore_When_TheEndedOneIsCancelledAgain_Then_TheNewOneKeepsRunning() async throws {
        let r = try kadabraPikachu()
        try r.sa.start()
        r.sa.cancel()
        XCTAssertFalse(r.storeA.isTradeSessionRunning)
        let other = FakeLink()
        let next = TradeSession(store: r.storeA, channel: other.a, deviceID: "device-A")
        try next.start()
        r.sa.cancel()
        XCTAssertTrue(r.storeA.isTradeSessionRunning)
        XCTAssertNil(next.outcome)
        XCTAssertTrue(other.connected)
    }

    // MARK: Rework 2 — the recovery's provider fetch is awaited while the world moves on

    /// A holds the Pikachu, B the Kadabra; the cut leaves B applied (B holds the Pikachu) and A journaled. A is relaunched with a provider
    /// whose line fetch is held, so applying the Kadabra at recovery suspends. `act` runs while it is suspended.
    private func recoveryHeldAtTheFetch(_ act: (Rig, CompanionStore, TradeSession, FakeLink) async throws -> Void) async throws
        -> (store: CompanionStore, session: TradeSession, link: FakeLink, file: URL) {
        let r0 = try rig(a: save(boxes: [([monBody("pik", path: [172, 25], planned: [172, 25, 26], Look(level: 30))], [])]),
                         b: save(boxes: [([monBody("kad", path: [63, 64], planned: [63, 64, 65], Look(level: 36))], [])]))
        let r = try await cutAfterBApplied(r0, a: "pik", b: "kad")
        XCTAssertEqual(r.sa.outcome, .interrupted)
        XCTAssertEqual(ids(r.storeB), ["pik"])
        let gate = Gate()
        let a2 = try launch(file: r.fileA, gate: gate)
        let link = FakeLink()
        let sa = TradeSession(store: a2, channel: link.a, deviceID: "device-A")
        let sb = TradeSession(store: r.storeB, channel: link.b, deviceID: "device-B")
        try sa.start()
        try sb.start()
        let pumping = Task { await link.pump() }
        var waited = 0
        while await gate.waiting == 0, waited < 400 { try await Task.sleep(nanoseconds: 5_000_000); waited += 1 }
        let held = await gate.waiting
        XCTAssertGreaterThan(held, 0, "the recovery is suspended at the line fetch")
        try await act(r, a2, sa, link)
        await gate.release()
        await pumping.value
        return (a2, sa, link, r.fileA)
    }

    func test_Given_TheRecoveryIsAwaitingTheLineFetch_When_TheSessionIsCancelled_Then_NothingIsAppliedTheJournalStaysAndTheOutcomeIsCancelled() async throws {
        let out = try await recoveryHeldAtTheFetch { _, _, sa, _ in sa.cancel() }
        XCTAssertTrue(isCancelled(out.session.outcome), "\(String(describing: out.session.outcome))")
        XCTAssertNotNil(out.store.state.pendingTrade)
        XCTAssertEqual(ids(out.store), ["pik"])
        XCTAssertFalse(out.store.owns(id: "kad"))
        XCTAssertFalse(out.store.isTradeSessionRunning)
        let reopened = try launch(file: out.file)
        XCTAssertNotNil(reopened.state.pendingTrade)
        XCTAssertFalse(reopened.owns(id: "kad"))
    }

    func test_Given_TheRecoveryIsAwaitingTheLineFetch_When_TheLinkDisconnects_Then_NothingIsAppliedTheJournalStaysAndTheOutcomeIsCancelled() async throws {
        let out = try await recoveryHeldAtTheFetch { _, _, _, link in await link.a.onDisconnect?() }
        XCTAssertEqual(out.session.outcome, .cancelled(.disconnected))
        XCTAssertNotNil(out.store.state.pendingTrade)
        XCTAssertEqual(ids(out.store), ["pik"])
        XCTAssertFalse(out.store.owns(id: "kad"))
        XCTAssertFalse(out.store.isTradeSessionRunning)
    }

    func test_Given_TheReceivedIdAppearsInAsStoreWhileTheRecoveryAwaitsTheFetch_When_TheFetchReturns_Then_NothingIsAppliedTheJournalStaysAndTheOutcomeReportsDuplicateID() async throws {
        let out = try await recoveryHeldAtTheFetch { _, store, _, _ in
            store.mutateState { $0.party.append(try! JSONDecoder().decode(PartySlot.self, from: Data(slot("kad", path: [1], Look(level: 8)).utf8))) }
        }
        XCTAssertEqual(out.session.outcome, .cancelled(.rejected(by: .me, .duplicateID)))
        XCTAssertNotNil(out.store.state.pendingTrade)
        XCTAssertEqual(ids(out.store), ["pik"], "the given Pikachu was not taken out")
        XCTAssertFalse(out.store.state.boxes.flatMap(\.mons).contains { $0.profile?.instanceID == "kad" }, "the Kadabra was not placed in a box")
        XCTAssertFalse(out.link.connected, "the channel is closed")
        XCTAssertFalse(out.store.isTradeSessionRunning)
    }

    // MARK: Rework 2 — while recovering, the partner's offer and confirm are ignored

    func test_Given_AIsRecovering_When_ThePartnerSendsAnOfferAndAConfirm_Then_NothingChangesAndTheRecoveryStillCompletes() async throws {
        let r = try await cutAfterBApplied()
        let journal = try XCTUnwrap(r.storeA.state.pendingTrade)
        let link = FakeLink()
        let sa = TradeSession(store: r.storeA, channel: link.a, deviceID: "device-A")
        try sa.start()
        await link.deliver(helloB(), to: .a)
        XCTAssertTrue(link.a.sentTypes.contains("recover"))
        let offerSlot = Data(slot("zz", path: [1], Look(level: 8)).utf8).base64EncodedString()
        await link.deliver(Data(#"{"type":"offer","slot":"\#(offerSlot)","rev":1}"#.utf8), to: .a)
        XCTAssertNil(sa.outcome, "an offer during recovery is ignored, not a violation")
        XCTAssertNil(sa.partnerOffer)
        await link.deliver(Data(#"{"type":"confirm","rev":1,"seen":0}"#.utf8), to: .a)
        XCTAssertNil(sa.outcome, "a confirm during recovery is ignored, not a violation")
        XCTAssertFalse(sa.partnerConfirmed)
        XCTAssertFalse(sa.iConfirmed)
        XCTAssertFalse(link.a.sentTypes.contains("ready"))
        await link.deliver(Data(#"{"type":"recoverAck","tradeID":"\#(journal.tradeID)","applied":true}"#.utf8), to: .a)
        XCTAssertEqual(sa.outcome, .recovered(applied: true))
        XCTAssertNil(r.storeA.state.pendingTrade)
        XCTAssertEqual(ids(r.storeA), ["pik"])
        XCTAssertNil(sa.partnerOffer)
    }

    // MARK: Rework 3 — peer strings that reach the save are bounded in bytes (AC7: a broken message cancels the session)
    // hello.deviceID (128) and hello.nonce (64) go into the journal and the trade id, the offered slot's id (128) into both as well;
    // the trade id is then kept in `appliedTradeIDs` (64 entries), so one unbounded string would be stored 64 times over.

    private func helloB(device: String = "device-B", nonce: String) -> Data { Data(#"{"type":"hello","version":\#(TradeSession.protocolVersion),"deviceID":"\#(device)","nonce":"\#(nonce)"}"#.utf8) }
    private func offerB(_ slotJSON: String) -> Data { Data(#"{"type":"offer","slot":"\#(Data(slotJSON.utf8).base64EncodedString())","rev":1}"#.utf8) }

    func test_Given_APeerStringOutsideItsByteBounds_When_DeliveredToA_Then_ACancelsWithProtocolViolationClosesTheChannelAndTheSaveIsByteIdentical() async throws {
        // Multi-byte on purpose: each value is over its bound in bytes and far under it in characters.
        let nonce65 = String(repeating: "가", count: 21) + "ab", wide129 = String(repeating: "가", count: 43)
        XCTAssertEqual(nonce65.utf8.count, 65)
        XCTAssertEqual(wide129.utf8.count, 129)
        let cases: [(String, [Data])] = [
            ("65-byte nonce", [helloB(nonce: nonce65)]),
            ("129-byte device id", [helloB(device: wide129, nonce: "n")]),
            ("empty device id", [helloB(device: "", nonce: "n")]),
            ("129-byte slot id", [helloB(), offerB(slot(wide129, path: [1], Look(level: 8)))]),
            ("empty egg slot id", [helloB(), offerB(eggSlot(""))]),   // an egg has no instance id for the prepare step to refuse
        ]
        for (name, messages) in cases {
            let r = try kadabraPikachu()
            try r.sa.start()
            let before = try bytes(r.fileA)
            for message in messages.dropLast() { await r.link.deliver(message, to: .a) }
            XCTAssertNil(r.sa.outcome, name)
            await r.link.deliver(try XCTUnwrap(messages.last), to: .a)
            XCTAssertEqual(r.sa.outcome, .cancelled(.protocolViolation), name)
            XCTAssertFalse(r.link.connected, name)
            XCTAssertNil(r.sa.partnerOffer, name)
            XCTAssertFalse(r.storeA.isTradeSessionRunning, name)
            XCTAssertEqual(try bytes(r.fileA), before, name)
            XCTAssertNil(r.storeA.state.pendingTrade, name)
            XCTAssertEqual(r.storeA.state.appliedTradeIDs, [], name)
        }
    }

    func test_Given_APeerStringExactlyAtItsBound_When_DeliveredToA_Then_TheSessionGoesOnAndAnOfferAtTheBoundIsTaken() async throws {
        let cases: [(String, [Data], TradePartnerOffer?)] = [
            ("64-byte nonce", [helloB(nonce: String(repeating: "n", count: 64))], nil),
            ("128-byte device id", [helloB(device: String(repeating: "d", count: 128), nonce: "n")], nil),
            ("128-byte slot id", [helloB(), offerB(slot(String(repeating: "i", count: 128), path: [1], Look(level: 8)))], TradePartnerOffer(speciesID: 1, isEgg: false)),
        ]
        for (name, messages, offer) in cases {
            let r = try kadabraPikachu()
            try r.sa.start()
            for message in messages { await r.link.deliver(message, to: .a) }
            XCTAssertNil(r.sa.outcome, name)
            XCTAssertTrue(r.link.connected, name)
            XCTAssertEqual(r.sa.partnerOffer, offer, name)
            XCTAssertNoThrow(try r.sa.offer(slotID: "kad"), name)   // the hello was taken: the session is past it and usable
        }
    }

    // MARK: #153 — the individual promised in a trade keeps its hands

    /// A boxes a Charizard holding X (or `item`) and has a Max Soup, an X stone's sibling and an Everstone in the bag; B boxes a Pikachu.
    private func zardRig() throws -> Rig {
        func json(_ s: CompanionState) throws -> String { String(decoding: try JSONEncoder().encode(s), as: UTF8.self) }
        return try rig(a: json(Held.state(boxes: [[Held.mon("zard", [4, 5, 6], stone: "charizardite-x")]],
                                          inventory: ["charizardite-y": 1, "everstone": 1, heldSoup: 1])),
                       b: json(Held.state(boxes: [[Held.mon("pik", [172, 25])]])))
    }

    private func assertHandsRefused(_ s: CompanionStore, _ when: String) throws {
        let before = try XCTUnwrap(mon(s, "zard"))
        let bag = s.state.inventory
        XCTAssertFalse(s.takeBackItem(from: "zard"), "take back \(when)")
        XCTAssertFalse(s.giveItem(.everstone, to: "zard"), "give an item \(when)")
        XCTAssertFalse(s.giveMegaStone(heldZardY, to: "zard"), "give a stone \(when)")
        XCTAssertFalse(s.feedMaxSoup(to: "zard"), "feed \(when)")
        let after = try XCTUnwrap(mon(s, "zard"))
        XCTAssertEqual(after.megaStone, before.megaStone, when)
        XCTAssertEqual(after.heldItem, before.heldItem, when)
        XCTAssertEqual(after.gmaxFed, before.gmaxFed, when)
        XCTAssertEqual(s.state.inventory, bag, when)
    }

    func test_Given_AHeldStoneHolderIsOffered_When_ItsHandsAreChangedBeforeTheTradeEnds_Then_EveryChangeIsRefused() async throws {
        let r = try zardRig()
        try await offered(r, a: "zard", b: "pik")
        XCTAssertEqual(r.storeA.tradeOfferedID, "zard")
        try assertHandsRefused(r.storeA, "while offered")
    }

    func test_Given_TheLinkDiesAfterThePartnerApplied_When_ThePromisedHoldersHandsAreChangedAndTheTradeIsRecovered_Then_RefusedAndExactlyOneStoneExists() async throws {
        let r = try await cutAfterBApplied(try zardRig(), a: "zard", b: "pik")
        XCTAssertEqual(r.sa.outcome, .interrupted)
        XCTAssertEqual(r.storeA.state.pendingTrade?.givenID, "zard")
        XCTAssertEqual(mon(r.storeB, "zard")?.megaStone, "charizardite-x", "the partner already has it, stone and all")
        try assertHandsRefused(r.storeA, "while journaled")
        let again = try await reconnect(r, a: r.storeA, b: r.storeB)
        XCTAssertEqual(again.sa.outcome, .recovered(applied: true))
        XCTAssertEqual(Held.total("charizardite-x", r.storeA) + Held.total("charizardite-x", r.storeB), 1, "one stone on one side")
    }

    // MARK: #153 — an old build would drop the stone and the fed state

    func test_Given_AnOldBuildSpeakingVersion1_When_ItTradesWithThisBuild_Then_BothCancelForAVersionMismatchAndNothingIsWritten() async throws {
        XCTAssertEqual(TradeSession.protocolVersion, 2)
        let r = try rig(a: save(boxes: [([monBody("kad", path: [63, 64])], [])]),
                        b: save(boxes: [([monBody("pik", path: [172, 25])], [])]), versionB: 1)
        let before = try bytes(r.fileA)
        try r.sa.start()
        try r.sb.start()
        await r.link.pump()
        XCTAssertEqual(r.sa.outcome, .cancelled(.versionMismatch))
        XCTAssertEqual(try bytes(r.fileA), before)
    }
}
