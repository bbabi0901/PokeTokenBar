import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #100 (original trainer record and trainer name; epic #93; D52).
// Real `CompanionStore`s on temp saves are driven by real `TradeSession`s over a minimal in-memory paired channel (no network).
// Settings go to throwaway `UserDefaults` suites, never `.standard`. "Unchanged" is a byte compare of the save file.
//
// Interface these tests assume (new):
//   Core/CompanionModel.swift
//     struct OriginalTrainer: Codable, Sendable, Equatable { var id: String; var name: String }   // wire/save keys "id", "name"
//     MonState.originalTrainer: OriginalTrainer?   // JSON key "originalTrainer"; nil (omitted) = I am the original trainer
//   Core/TrainerName.swift
//     enum TrainerName {
//         static let maxLength = 24
//         static func normalized(_ raw: String?, fallback: String) -> String   // trim whitespace, cut to maxLength Characters; empty -> fallback
//         static func current(defaults: UserDefaults, hostName: String) -> String   // stored value normalized, else hostName
//         static func set(_ raw: String, defaults: UserDefaults)
//     }
//   Core/TradeSession.swift
//     TradeSession.init(store:channel:deviceID:trainerName: String = "", protocolVersion:)
//       - the sender stamps (deviceID, trainerName) into the OFFERED slot bytes for an individual whose originalTrainer is nil; an existing value is sent as is.
//         The sender's own save never changes (the journal and the removal at commit aside).
//       - the receiver passes its own deviceID to the receive step: originalTrainer.id == my deviceID -> cleared; the name is trimmed and cut to
//         24 characters (a name that is empty afterwards is stored as ""); an id under 1 or over 128 UTF-8 bytes -> .corrupt, nothing written.
//   Core/TradeNearby.swift
//     TradeNearby.displayName: String                       // what is advertised
//     TradeNearby.live(defaults:displayName: String? = nil, ...)   // nil -> TrainerName.current(defaults:hostName: host name)
//   Core/OriginalTrainerText.swift
//     enum OriginalTrainerText { static func line(for original: OriginalTrainer?, myName: String, l: L) -> String }
//       nil -> myName; empty name -> l.trainerUnknown; ko result is "어버이 <name>"
//   Core/Localization.swift: L.trainerUnknown: String ("알 수 없음" in ko), eight languages.

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
private let lines: [Int: EvoLine] = [1: line(1, node(1)), 63: line(63, node(63, [node(64, [node(65)])]))]
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

// MARK: Fixtures (raw JSON in today's on-disk shape)

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
/// `ot`: the raw JSON object of the individual's original trainer, nil = none.
private func monBody(_ id: String, path: [Int], planned: [Int]? = nil, level: Int = 30, nature: String = "hardy", ot: String? = nil) -> String {
    let planned = planned ?? path
    let otJSON = ot.map { #","originalTrainer":\#($0)"# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"\#(nature)","friendship":0\#(otJSON),"profile":{"instanceID":"\#(id)","seed":4242,"gender":"male","ivs":{"hp":31,"attack":7,"defense":19,"specialAttack":2,"specialDefense":28,"speed":13},"abilitySlot":3,"abilityName":"static","abilityIsHidden":true,"level":\#(level),"growthTokens":0,"experienceTokens":\#(start(level, path.last!)),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func slot(_ id: String, path: [Int], planned: [Int]? = nil, ot: String? = nil) -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, planned: planned, ot: ot))}"#
}
private func otJSON(_ id: String, _ name: String) -> String { #"{"id":"\#(id)","name":"\#(name)"}"# }
private func eggSlot(_ id: String, usage: Int = 0) -> String { #"{"id":"\#(id)","egg":{"usage":\#(usage),"pendingHatchID":1}}"# }
private func save(mons: [String], eggs: [String] = []) -> String {
    let party = slot("me", path: [1])
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party)],"boxes":[{"mons":[\#(mons.joined(separator: ","))],"eggs":[\#(eggs.joined(separator: ","))]}],"representativeID":"me","dex":[],"inventory":{},"friendshipDate":"d1","candyFeatureSeeded":true}"#
}
private func kadabra(_ id: String, ot: String? = nil) -> String { monBody(id, path: [63, 64], planned: [63, 64, 65], level: 36, nature: "calm", ot: ot) }
private func plain(_ id: String, ot: String? = nil) -> String { monBody(id, path: [1], level: 12, ot: ot) }

// MARK: Minimal paired channel

@MainActor private final class Chan: TradeChannel {
    var onReceive: ((Data) async -> Void)?
    var onDisconnect: (() async -> Void)?
    fileprivate let side: Int
    fileprivate unowned let link: Link
    init(side: Int, link: Link) { self.side = side; self.link = link }
    func send(_ data: Data) { if link.connected { link.queue.append((1 - side, data)) } }
    func close() { link.hangUp(by: side) }
}
@MainActor private final class Link {
    var queue: [(to: Int, data: Data)] = []
    var connected = true
    /// The link dies right before the first message of this type is delivered to this side; that message is lost.
    var cutBeforeDelivering: (type: String, to: Int)?
    private var closedBy: Int?
    private(set) var chans: [Chan] = []
    init() { chans = [Chan(side: 0, link: self), Chan(side: 1, link: self)] }
    var a: Chan { chans[0] }
    var b: Chan { chans[1] }
    func hangUp(by side: Int) { if connected { connected = false; closedBy = side; queue.removeAll() } }
    func deliver(_ data: Data, to side: Int) async { await chans[side].onReceive?(data) }
    func pump() async {
        if let who = closedBy { closedBy = nil; await chans[1 - who].onDisconnect?() }
        while connected, !queue.isEmpty {
            let m = queue.removeFirst()
            if let cut = cutBeforeDelivering, cut.to == m.to,
               (try? JSONSerialization.jsonObject(with: m.data) as? [String: Any])?["type"] as? String == cut.type {
                connected = false
                queue.removeAll()
                await chans[0].onDisconnect?()
                await chans[1].onDisconnect?()
                return
            }
            await chans[m.to].onReceive?(m.data)
            if let who = closedBy { closedBy = nil; await chans[1 - who].onDisconnect?() }
        }
    }
}

private struct Mac {
    var store: CompanionStore
    var file: URL
    var device: String
    var name: String
}

@MainActor
final class OriginalTrainerScenarioTests: XCTestCase {
    // MARK: Plumbing

    private func suite() throws -> UserDefaults {
        let name = "original-trainer-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func open(_ file: URL) throws -> CompanionStore {
        let defaults = try suite()
        defaults.set(1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func mac(_ device: String, _ name: String, mons: [String], eggs: [String] = []) throws -> Mac {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("original-trainer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state-\(device).json")
        try Data(save(mons: mons, eggs: eggs).utf8).write(to: file)
        return Mac(store: try open(file), file: file, device: device, name: name)
    }

    /// Both offer and confirm; everything delivered. Returns both sessions.
    @discardableResult
    private func swap(_ x: Mac, give: String, _ y: Mac, give other: String) async throws -> (x: TradeSession, y: TradeSession) {
        let link = Link()
        let sx = TradeSession(store: x.store, channel: link.a, deviceID: x.device, trainerName: x.name)
        let sy = TradeSession(store: y.store, channel: link.b, deviceID: y.device, trainerName: y.name)
        try sx.start(); try sy.start()
        try sx.offer(slotID: give); try sy.offer(slotID: other)
        await link.pump()
        try sx.confirm(); try sy.confirm()
        await link.pump()
        return (sx, sy)
    }

    private func ot(_ mac: Mac, _ id: String) -> OriginalTrainer? { mac.store.state.individual(id: id)?.originalTrainer }
    private func bytes(_ f: URL) throws -> Data { try Data(contentsOf: f) }

    // MARK: AC1 — trainer name setting

    func test_Given_NoSavedTrainerName_When_ReadingTheCurrentName_Then_ItIsTheMacName() throws {
        let d = try suite()
        XCTAssertEqual(TrainerName.current(defaults: d, hostName: "Yoonsoo의 MacBook"), "Yoonsoo의 MacBook")
    }

    func test_Given_NameWithSurroundingSpaces_When_Set_Then_TheTrimmedNameIsSavedAndKeptForANewReader() throws {
        let suiteName = "original-trainer-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { d.removePersistentDomain(forName: suiteName) }
        TrainerName.set("  지우  ", defaults: d)
        XCTAssertEqual(TrainerName.current(defaults: d, hostName: "Mac-A"), "지우")
        let relaunched = try XCTUnwrap(UserDefaults(suiteName: suiteName))   // "run again": a fresh handle on the same store
        XCTAssertEqual(TrainerName.current(defaults: relaunched, hostName: "Mac-B"), "지우")
    }

    func test_Given_AThirtyCharacterName_When_Set_Then_ItIsCutToTwentyFourCharacters() throws {
        let d = try suite()
        let thirty = String("가나다라마바사아자차카타파하".prefix(14)) + "abcdefghijklmnop"   // 30 characters
        XCTAssertEqual(thirty.count, 30)
        TrainerName.set(thirty, defaults: d)
        let current = TrainerName.current(defaults: d, hostName: "Mac")
        XCTAssertEqual(current.count, 24)
        XCTAssertEqual(current, String(thirty.prefix(24)))
        XCTAssertEqual(TrainerName.maxLength, 24)
        XCTAssertEqual(TrainerName.normalized("   " + thirty, fallback: "Mac"), String(thirty.prefix(24)), "trim first, then cut")
    }

    func test_Given_AllWhitespaceOrASavedNameThenWhitespace_When_ReadingTheCurrentName_Then_ItIsTheMacName() throws {
        let d = try suite()
        TrainerName.set("   \n ", defaults: d)
        XCTAssertEqual(TrainerName.current(defaults: d, hostName: "Mac-C"), "Mac-C")
        TrainerName.set("윤수", defaults: d)
        TrainerName.set("   ", defaults: d)
        XCTAssertEqual(TrainerName.current(defaults: d, hostName: "Mac-D"), "Mac-D")
        XCTAssertEqual(TrainerName.normalized(nil, fallback: "Mac-E"), "Mac-E")
    }

    // MARK: AC2 — advertised display name

    func test_Given_TrainerNameYunsu_When_BuildingTheNearbyTrader_Then_TheAdvertisedDisplayNameIsYunsu() throws {
        let d = try suite()
        TrainerName.set("윤수", defaults: d)
        XCTAssertEqual(TradeNearby.live(defaults: d, useNetwork: false, useMultipeer: false).displayName, "윤수")
        let e = try suite()
        TrainerName.set("지우", defaults: e)
        XCTAssertEqual(TradeNearby.live(defaults: e, useNetwork: false, useMultipeer: false).displayName, "지우", "follows the name, not a constant")
    }

    // MARK: AC3 — the sender becomes the original trainer

    func test_Given_AsKadabraHatchedOnAWithTrainerNameYunsu_When_TradedToB_Then_BsAlakazamKeepsDeviceAAndYunsuAndAGetsBsOwnMark() async throws {
        let a = try mac("device-A", "윤수", mons: [kadabra("kad")])
        let b = try mac("device-B", "지우", mons: [plain("pik")])
        XCTAssertNil(ot(a, "kad"), "a hatched-here individual carries no record")
        let (sa, sb) = try await swap(a, give: "kad", b, give: "pik")
        XCTAssertEqual(sa.outcome, .completed(gave: "kad", received: "pik", evolvedTo: nil))
        XCTAssertEqual(sb.outcome, .completed(gave: "pik", received: "kad", evolvedTo: 65))
        let got = try XCTUnwrap(b.store.state.individual(id: "kad"))
        XCTAssertEqual(got.currentID, 65, "it evolved on arrival")
        XCTAssertEqual(got.originalTrainer, OriginalTrainer(id: "device-A", name: "윤수"), "evolving does not change the original trainer")
        XCTAssertEqual(ot(a, "pik"), OriginalTrainer(id: "device-B", name: "지우"))
        let reopened = try open(b.file)
        XCTAssertEqual(reopened.state.individual(id: "kad")?.originalTrainer, OriginalTrainer(id: "device-A", name: "윤수"), "saved to disk")
    }

    // MARK: AC4 — a third party keeps the first record; going home clears it

    func test_Given_BHoldsAnIndividualOriginallyFromA_When_BTradesItToC_Then_CKeepsAsRecordAndLaterWhenCTradesItBackToAItHasNoRecord() async throws {
        let a = try mac("device-A", "윤수", mons: [kadabra("kad"), plain("a-spare")])
        let b = try mac("device-B", "지우", mons: [plain("pik")])
        let c = try mac("device-C", "민수", mons: [plain("c-mon"), plain("c-spare")])
        try await swap(a, give: "kad", b, give: "pik")
        XCTAssertEqual(ot(b, "kad"), OriginalTrainer(id: "device-A", name: "윤수"))
        try await swap(b, give: "kad", c, give: "c-mon")
        XCTAssertEqual(ot(c, "kad"), OriginalTrainer(id: "device-A", name: "윤수"), "B did not overwrite the first record")
        XCTAssertEqual(ot(b, "c-mon"), OriginalTrainer(id: "device-C", name: "민수"))
        let (sc, sa) = try await swap(c, give: "kad", a, give: "a-spare")
        XCTAssertEqual(sc.outcome, .completed(gave: "kad", received: "a-spare", evolvedTo: nil))
        XCTAssertEqual(sa.outcome, .completed(gave: "a-spare", received: "kad", evolvedTo: nil))
        XCTAssertNotNil(a.store.state.individual(id: "kad"))
        XCTAssertNil(ot(a, "kad"), "my individual came home: the record is cleared")
        XCTAssertEqual(ot(c, "a-spare"), OriginalTrainer(id: "device-A", name: "윤수"), "what A sent in return is stamped as usual")
        XCTAssertNil(try open(a.file).state.individual(id: "kad")?.originalTrainer, "cleared on disk too")
    }

    // MARK: AC5 — eggs have no original trainer; the hatcher is it

    func test_Given_AnEggOnA_When_TradedToBAndHatchedThere_Then_TheHatchlingHasNoOriginalTrainer() async throws {
        let a = try mac("device-A", "윤수", mons: [plain("a-mon")], eggs: [eggSlot("egg-a", usage: 6_000_000)])
        let b = try mac("device-B", "지우", mons: [plain("pik")])
        let (_, sb) = try await swap(a, give: "egg-a", b, give: "pik")
        XCTAssertEqual(sb.outcome, .completed(gave: "pik", received: "egg-a", evolvedTo: nil))
        XCTAssertTrue(b.store.state.boxes.flatMap(\.eggs).contains { $0.id == "egg-a" })
        XCTAssertTrue(b.store.moveToParty(slotID: "egg-a"))
        await b.store.settleSharedParty()
        let hatched = try XCTUnwrap(b.store.state.party.compactMap(\.mon).first { $0.baseID == 1 && $0.profile?.instanceID != "me" && $0.profile?.instanceID != "pik" })
        XCTAssertNil(hatched.originalTrainer, "B hatched it: B is the original trainer")
        XCTAssertFalse(b.store.state.party.contains { $0.egg != nil }, "the egg did hatch")
    }

    // MARK: AC6 — the detail line

    func test_Given_AnIndividualOriginallyFromYunsu_When_BuildingTheDetailLine_Then_KoreanShowsEobeoiYunsu() {
        XCTAssertEqual(OriginalTrainerText.line(for: OriginalTrainer(id: "device-A", name: "윤수"), myName: "지우", l: L(.ko)), "어버이 윤수")
    }

    func test_Given_MyOwnIndividualAndTrainerNameJiu_When_BuildingTheDetailLine_Then_KoreanShowsEobeoiJiu() {
        XCTAssertEqual(OriginalTrainerText.line(for: nil, myName: "지우", l: L(.ko)), "어버이 지우")
    }

    func test_Given_EachOfTheEightLanguages_When_BuildingTheLineForARecordedAndAnUnknownTrainer_Then_EveryLanguageHasItsOwnLabelAndUnknownWord() {
        XCTAssertEqual(AppLanguage.allCases.count, 8)
        XCTAssertEqual(L(.ko).trainerUnknown, "알 수 없음")
        var recorded: [String] = [], unknown: [String] = []
        for lang in AppLanguage.allCases {
            let l = L(lang)
            let named = OriginalTrainerText.line(for: OriginalTrainer(id: "device-A", name: "Zed"), myName: "Mine", l: l)
            let mine = OriginalTrainerText.line(for: nil, myName: "Mine", l: l)
            let blank = OriginalTrainerText.line(for: OriginalTrainer(id: "device-A", name: ""), myName: "Mine", l: l)
            XCTAssertTrue(named.contains("Zed") && !named.contains("Mine"), "\(lang): \(named)")
            XCTAssertTrue(mine.contains("Mine") && !mine.contains("Zed"), "\(lang): \(mine)")
            XCTAssertNotEqual(named, "Zed", "\(lang): a label is shown")
            XCTAssertFalse(l.trainerUnknown.isEmpty, "\(lang)")
            XCTAssertTrue(blank.contains(l.trainerUnknown), "\(lang): \(blank)")
            recorded.append(named)
            unknown.append(l.trainerUnknown)
        }
        XCTAssertEqual(Set(recorded).count, 8, "\(recorded)")
        XCTAssertEqual(Set(unknown).count, 8, "\(unknown)")
    }

    // MARK: AC7 — received values are checked; cancelled trades leave no mark

    /// B (real) trades with a raw partner whose offered slot is `slotJSON`. Returns B's session after the raw partner's confirm/ready/commit.
    private func receiveRaw(_ slotJSON: String, into b: Mac, finish: Bool) async throws -> TradeSession {
        let link = Link()
        let sb = TradeSession(store: b.store, channel: link.b, deviceID: b.device, trainerName: b.name)
        try sb.start()
        await link.deliver(Data(#"{"type":"hello","version":\#(TradeSession.protocolVersion),"deviceID":"device-X","nonce":"nx"}"#.utf8), to: 1)
        await link.deliver(Data(#"{"type":"offer","slot":"\#(Data(slotJSON.utf8).base64EncodedString())","rev":1}"#.utf8), to: 1)
        try sb.offer(slotID: "pik")
        try sb.confirm()
        await link.deliver(Data(#"{"type":"confirm","rev":1,"seen":1}"#.utf8), to: 1)
        guard finish else { return sb }
        await link.deliver(Data(#"{"type":"ready"}"#.utf8), to: 1)
        await link.deliver(Data(#"{"type":"commit"}"#.utf8), to: 1)
        return sb
    }

    func test_Given_AnOfferWhoseOriginalTrainerDeviceIDIsEmptyOr129BytesOrMore_When_BPrepares_Then_BRejectsItAsCorruptAndTheSaveIsByteIdentical() async throws {
        let cases: [(String, String)] = [("empty id", ""), ("200-byte id", String(repeating: "x", count: 200)), ("129-byte id", String(repeating: "y", count: 129))]
        for (name, id) in cases {
            let b = try mac("device-B", "지우", mons: [plain("pik")])
            let before = try bytes(b.file)
            let sb = try await receiveRaw(slot("in", path: [1], ot: otJSON(id, "윤수")), into: b, finish: false)
            XCTAssertEqual(sb.outcome, .cancelled(.rejected(by: .me, .corrupt)), name)
            XCTAssertEqual(try bytes(b.file), before, name)
            XCTAssertNil(b.store.state.pendingTrade, name)
            XCTAssertNil(b.store.state.individual(id: "in"), name)
            XCTAssertFalse(b.store.isTradeSessionRunning, name)
        }
    }

    func test_Given_AnOriginalTrainerDeviceIDOfOneByteOr128Bytes_When_BReceives_Then_TheIndividualIsTakenWithItsRecord() async throws {
        for id in ["d", String(repeating: "z", count: 128)] {
            let b = try mac("device-B", "지우", mons: [plain("pik")])
            let sb = try await receiveRaw(slot("in", path: [1], ot: otJSON(id, "윤수")), into: b, finish: true)
            XCTAssertEqual(sb.outcome, .completed(gave: "pik", received: "in", evolvedTo: nil), "\(id.utf8.count) bytes")
            XCTAssertEqual(ot(b, "in"), OriginalTrainer(id: id, name: "윤수"))
        }
    }

    func test_Given_AnOriginalTrainerNameOf40CharactersAndOneOfOnlySpaces_When_BReceives_Then_TheLongOneIsCutTo24AndTheBlankOneIsStoredEmpty() async throws {
        let forty = String(repeating: "abcdefghij", count: 4)
        let longB = try mac("device-B", "지우", mons: [plain("pik")])
        _ = try await receiveRaw(slot("in", path: [1], ot: otJSON("device-X", forty)), into: longB, finish: true)
        XCTAssertEqual(ot(longB, "in")?.name, String(forty.prefix(24)))
        let blankB = try mac("device-B", "지우", mons: [plain("pik")])
        _ = try await receiveRaw(slot("in", path: [1], ot: otJSON("device-X", "    ")), into: blankB, finish: true)
        XCTAssertEqual(ot(blankB, "in"), OriginalTrainer(id: "device-X", name: ""), "shown as the unknown word")
        let paddedB = try mac("device-B", "지우", mons: [plain("pik")])
        _ = try await receiveRaw(slot("in", path: [1], ot: otJSON("device-X", "  윤수 ")), into: paddedB, finish: true)
        XCTAssertEqual(ot(paddedB, "in")?.name, "윤수")
    }

    func test_Given_BothHaveOfferedButNeitherConfirmed_When_ACancels_Then_BothSavesAreByteIdenticalAndNoRecordWasWritten() async throws {
        let a = try mac("device-A", "윤수", mons: [kadabra("kad")])
        let b = try mac("device-B", "지우", mons: [plain("pik")])
        let (beforeA, beforeB) = (try bytes(a.file), try bytes(b.file))
        let link = Link()
        let sa = TradeSession(store: a.store, channel: link.a, deviceID: a.device, trainerName: a.name)
        let sb = TradeSession(store: b.store, channel: link.b, deviceID: b.device, trainerName: b.name)
        try sa.start(); try sb.start()
        try sa.offer(slotID: "kad"); try sb.offer(slotID: "pik")
        await link.pump()
        XCTAssertNotNil(sb.partnerOffer)
        sa.cancel()
        await link.pump()
        XCTAssertEqual(sa.outcome, .cancelled(.cancelledByUser))
        XCTAssertEqual(sb.outcome, .cancelled(.disconnected))
        XCTAssertEqual(try bytes(a.file), beforeA)
        XCTAssertEqual(try bytes(b.file), beforeB)
        XCTAssertNil(ot(a, "kad"))
        XCTAssertNil(ot(b, "pik"))
    }

    // MARK: Rework 1

    func test_Given_BReceivedAnIndividualFromAAndMakesItTheRepresentative_When_ReadingItsDexEntry_Then_TheDetailLineShowsYunsuNotBsName() throws {
        let b = try mac("device-B", "지우", mons: [plain("in", ot: otJSON("device-A", "윤수")), plain("own")])
        XCTAssertTrue(b.store.moveToParty(slotID: "in"))
        XCTAssertTrue(b.store.setRepresentative(slotID: "in"))
        let entry = try XCTUnwrap(b.store.dexEntries.first { b.store.isActiveDexEntry($0) })
        XCTAssertEqual(entry.originalTrainer, OriginalTrainer(id: "device-A", name: "윤수"))
        XCTAssertEqual(OriginalTrainerText.line(for: entry.originalTrainer, myName: "지우", l: L(.ko)), "어버이 윤수")
        // and my own individual as representative still reads as mine
        XCTAssertTrue(b.store.moveToParty(slotID: "own"))
        XCTAssertTrue(b.store.setRepresentative(slotID: "own"))
        let mine = try XCTUnwrap(b.store.dexEntries.first { b.store.isActiveDexEntry($0) })
        XCTAssertNil(mine.originalTrainer)
        XCTAssertEqual(OriginalTrainerText.line(for: mine.originalTrainer, myName: "지우", l: L(.ko)), "어버이 지우")
    }

    func test_Given_AnOriginalTrainerIDOf50HangulCharacters_When_BPrepares_Then_ItIsRejectedAsCorruptByByteCountAndTheSaveIsByteIdentical() async throws {
        let id = String(repeating: "가", count: 50)
        XCTAssertEqual(id.count, 50)
        XCTAssertEqual(id.utf8.count, 150)
        let b = try mac("device-B", "지우", mons: [plain("pik")])
        let before = try bytes(b.file)
        let sb = try await receiveRaw(slot("in", path: [1], ot: otJSON(id, "윤수")), into: b, finish: false)
        XCTAssertEqual(sb.outcome, .cancelled(.rejected(by: .me, .corrupt)))
        XCTAssertEqual(try bytes(b.file), before)
        XCTAssertNil(b.store.state.pendingTrade)
    }

    func test_Given_AnOriginalTrainerIDOf42HangulCharacters_When_BReceives_Then_ItIsAcceptedWithItsRecord() async throws {
        let id = String(repeating: "가", count: 42)
        XCTAssertEqual(id.utf8.count, 126)
        let b = try mac("device-B", "지우", mons: [plain("pik")])
        let sb = try await receiveRaw(slot("in", path: [1], ot: otJSON(id, "윤수")), into: b, finish: true)
        XCTAssertEqual(sb.outcome, .completed(gave: "pik", received: "in", evolvedTo: nil))
        XCTAssertEqual(ot(b, "in"), OriginalTrainer(id: id, name: "윤수"))
    }

    func test_Given_CTradesBackAnIndividualOriginallyFromAAndTheLinkDropsBeforeAGetsTheCommit_When_AReconnectsAndRecovers_Then_TheRecordIsClearedOnAInMemoryAndOnDisk() async throws {
        let a = try mac("device-A", "윤수", mons: [plain("a-spare")])
        let c = try mac("device-C", "민수", mons: [kadabra("kad", ot: otJSON("device-A", "윤수"))])
        let link = Link()
        link.cutBeforeDelivering = ("commit", 0)
        let sa = TradeSession(store: a.store, channel: link.a, deviceID: a.device, trainerName: a.name)
        let sc = TradeSession(store: c.store, channel: link.b, deviceID: c.device, trainerName: c.name)
        try sa.start(); try sc.start()
        try sa.offer(slotID: "a-spare"); try sc.offer(slotID: "kad")
        await link.pump()
        try sa.confirm(); try sc.confirm()
        await link.pump()
        XCTAssertEqual(sa.outcome, .interrupted)
        XCTAssertNotNil(a.store.state.pendingTrade, "A journaled but did not apply")
        XCTAssertNil(a.store.state.individual(id: "kad"))
        XCTAssertNil(c.store.state.individual(id: "kad"), "C applied")

        let again = Link()
        let ra = TradeSession(store: a.store, channel: again.a, deviceID: a.device, trainerName: a.name)
        let rc = TradeSession(store: c.store, channel: again.b, deviceID: c.device, trainerName: c.name)
        try ra.start(); try rc.start()
        await again.pump()
        XCTAssertEqual(ra.outcome, .recovered(applied: true))
        XCTAssertNotNil(a.store.state.individual(id: "kad"))
        XCTAssertNil(ot(a, "kad"), "came home through recovery: cleared")
        XCTAssertNil(try open(a.file).state.individual(id: "kad")?.originalTrainer, "cleared on disk too")
    }

    // MARK: Save export and import keep the record

    func test_Given_AnIndividualWithAnOriginalTrainer_When_ExportedAndImported_Then_TheRecordIsKept() throws {
        let b = try mac("device-B", "지우", mons: [plain("pik", ot: otJSON("device-A", "윤수")), plain("mine")])
        let data = try SaveTransfer.encode(state: b.store.state, appVersion: "t", deviceName: "t", now: Date(timeIntervalSince1970: 1_700_000_000))
        let imported = try SaveTransfer.decode(data).state
        XCTAssertEqual(imported.individual(id: "pik")?.originalTrainer, OriginalTrainer(id: "device-A", name: "윤수"))
        XCTAssertNil(imported.individual(id: "mine")?.originalTrainer)
    }
}
