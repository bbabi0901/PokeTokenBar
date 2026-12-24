import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #84 (regional evolutions: regional-form rules, regional-only species, origin region, Galarica items,
// the D24 regional rows; D14, D18, D24, D29, D41, D43, D46).
// Saves are raw JSON literals in today's on-disk shape on purpose so the Given does not drift with the implementation.
//
// Data below was checked against PokeAPI (evolution-chain/*, pokemon-species, pokemon/{name}, pokemon-form, item/{name}) with curl on 2026-12-21:
//   Alolan Vulpix 37->38 ice-stone (required vulpix-alola, evolved ninetales-alola), Alolan Sandshrew 27->28 ice-stone, Galarian Darumaka 554->555
//   ice-stone, Galarian Slowpoke 79->80 galarica-cuff and 79->199 galarica-wreath, Galarian Meowth 52->863 Lv.28, Galarian Linoone 264->862
//   Lv.35 night, Galarian Corsola 222->864 Lv.38, Galarian Mr. Mime 122->866 Lv.42, Paldean Wooper 194->980 Lv.20, Hisuian Qwilfish 211->904
//   (known move barb-barrage, learned at Lv.28 in Scarlet/Violet), Hisuian Sneasel 215->903 razor-claw held, day, Pikachu 25->26 thunder-stone with
//   region alola (evolved raichu-alola), Exeggcute 102->103 leaf-stone with region alola, Alolan Rattata 19->20 Lv.20 night, Alolan Meowth 52->53
//   friendship, Galarian Zigzagoon 263->264 Lv.20, Galarian Ponyta 77->78 Lv.40, white-striped Basculin 550->902 (basculegion-male / -female),
//   Galarian Farfetch'd 83->865 and Galarian Yamask 562->867 (the D24 rows are hand-written: their PokeAPI triggers are battle events).
//   Basculin white-striped: pokemon 10247, pokemon-form 10416. Basculegion female: pokemon 10248, pokemon-form 10417. Items: galarica-cuff
//   (ko 가라두구팔찌, ja ガラナツブレス, fr Bracelet Galanoa, de Galarnuss-Reif, es Brazal Galanuez), galarica-wreath (ko 가라두구머리장식, ja ガラナツリース,
//   fr Couronne Galanoa, de Galarnuss-Kranz, es Corona Galanuez); sprites items/galarica-cuff.png and items/galarica-wreath.png.
//
// Interface these tests assume (new; see report). Everything from #61 / #65 / #68 / #70 / #72 / #82 / #83 stays as it is.
//   Core/RegionalEvolutions.swift   (data only, generated once from PokeAPI; the header comment says how)
//     enum RegionalEvolutionRule: Equatable, Sendable {
//         case level(Int)                                       // a plain level evolution (SpeciesGrowth.levelEvolutions shape)
//         case item(EvolutionItem)                              // a role .use item
//         case heldLevelUp(EvolutionItem, EvolutionTimeOfDay?)  // a role .heldLevelUp item held through a level-up, with its time of day
//         case hidden(HiddenEvolution)                          // every other condition; `HiddenEvolution.to` equals the row's `to`
//     }
//     struct RegionalEvolution: Equatable, Sendable {           // memberwise init, the last three default to nil
//         var to: Int
//         var rule: RegionalEvolutionRule
//         var requiredForm: PokemonForm? = nil    // the individual's form AT `from` (regional; white-striped for Basculin). nil: any
//         var evolvedForm: PokemonForm? = nil     // the regional form the evolved species shows; nil: the form resolves like today
//         var region: PokemonForm? = nil          // hidden origin region the individual must carry (Pikachu, Exeggcute: alola)
//     }
//     enum RegionalEvolutions { static let table: [Int: [RegionalEvolution]]; static func edges(from number: Int) -> [RegionalEvolution] }
//       // every row has requiredForm != nil or region != nil; the plain tables (SpeciesGrowth, ItemEvolutions, HiddenEvolutions) keep only
//       // plain-form rows and never hold a regional-only target (#862-867, #902-904, #980) or a Galarica item.
//     Rule of use. An individual is "regional" when PokemonForm.resolved(speciesID: currentID, form: form)?.isRegional == true (white-striped
//       Basculin counts too). A regional individual evolves ONLY by rows whose requiredForm equals that form: no plain row, no plain trade row.
//       Any other individual never uses a row with a requiredForm; a row with a region needs form == region. A planned path that points to a
//       row the individual cannot take (a stale plan, a hatch roll of the other branch) is repaired: hatch plans only branches the form can take.
//   Core/EvolutionItems.swift
//     EvolutionItem.galaricaCuff = "galarica-cuff", .galaricaWreath = "galarica-wreath"   // role .use, basePrice 1_000_000_000, spriteName = rawValue
//       // displayName: ko/ja/fr/de/es from PokeAPI as in the header above, en "Galarica Cuff" / "Galarica Wreath", pt and ru fall back to English.
//       // The item list is now 28 items (24 of role .use); both are in EvolutionItemGroup.useItems. Their rows live in RegionalEvolutions only.
//   Core/HiddenEvolutions.swift
//     HiddenEvolution gains (declare AFTER `peatBlock`, all default nil):
//       var fullSegments: Int? = nil     // five-hour segments as the representative that reached 100% of the limit (Sirfetch'd: 3)
//       var fullWeeks: Int? = nil        // weekly limit hits as the representative (Runerigus: 1)
//       var partyReleases: Int? = nil    // other individuals released while the evolving one is in the party (Basculegion: 3)
//       category == .special when any of them is set; conditionText is non-empty in every language and differs per row.
//   Core/HiddenEvolutionStore.swift
//     struct EvolutionRow gains `var form: PokemonForm? = nil` as its LAST property (existing `EvolutionRow(speciesID:condition:)` still compiles):
//       the regional form the evolved species shows for THIS individual (PokemonForm.resolved(speciesID: to, form: mon.form) when it is regional,
//       else nil). Rows of a regional individual are only its form's rows; evolutionSection is nil when none is left.
//   Core/CompanionModel.swift
//     MonState.fullSegments: Int / fullSegmentKey: String?     // save keys "fullSegments", "fullSegmentKey" ("t:<unix>" like heavySegmentKey)
//     MonState.fullWeeks: Int / fullWeekKey: String?           // save keys "fullWeeks", "fullWeekKey"
//     MonState.partyReleases: Int                              // save key "partyReleases"
//       // absent -> 0; sanitized into 0...maxTokenValue like the other counters
//   Core/SpecialEvolutionStore.swift (extension of CompanionStore)
//     func fullSegments(of instanceID: String) -> Int ; func fullWeeks(of:) -> Int ; func partyReleases(of:) -> Int   // 0 when unknown
//     evolutionProgress(of:toward:) also answers for these three row kinds: (fullSegments, 3), (fullWeeks, 1), (partyReleases, 3)
//     Counting, like heavySegments (same segment key, same dedupe, on every update() with delta > 0, for the representative at that moment,
//       before the level-up check of the same update):
//       fullSegments: with a session window, its utilization >= 100; without one, the segment's tokens (summed over providers) >=
//         200_000_000 x growth difficulty (D46). Independent of heavySegments (>= 50% / 100M).
//       fullWeeks: with a weekly window known (grantCandies(from:limitsReady:) saw a weekly window), +1 once per weekly window (its epoch)
//         whose utilization has reached >= 100 while an individual was the representative (counted by the next update() with delta > 0 at the
//         latest); the token fallback is off while a weekly window is known. Without a weekly window (D46): the tokens of the last 7 days
//         (the store's injected clock's local calendar days, today and the 6 before, summed from the per-update deltas) >= 1_000_000_000 x
//         growth difficulty, +1 each time the sum crosses the threshold from below.
//       partyReleases: release(slotID:) of an INDIVIDUAL (never an egg) adds 1 to every individual that is in the PARTY at that moment (the
//         released one itself excluded; boxed individuals are not counted).
//     The hidden rows apply on a level-up (representative, or any party individual through the Exp. Share for rows without a time of day), an
//       Everstone blocks them, exactly as the hidden rows of #68 / #70.
//   Core/PokemonForm.swift
//     catalog 550: red-striped, blue-striped, .init("white-striped", formID: 10416, pokemonID: 10247) (white-striped hatches 20% like a regional
//       form; isRegional may stay false or become true for it); catalog 902: .init("male", formID: 902), .init("female", formID: 10417, pokemonID: 10248).
//       A white-striped Basculin that evolves becomes the form of its gender ("male" / "female") at 902; a hatch never rolls male / female.
//     static func displayName(_:speciesID:form:label:) / label(speciesID:form:language:names:) (existing): a regional form whose full name is not
//       loaded yet (the label would only be the bare identifier) reads "Name [Label]" ("Ponyta [Galar]"); once loaded it reads the full name.
//   Core/CompanionStore.swift
//     hatch plans only branches the form can take: Galarian Meowth plans [52, 863], every other Meowth [52, 53]; Zigzagoon galar [263, 264, 862],
//       others [263, 264]; Wooper paldea [194, 980], others [194, 195]; white-striped Basculin [550, 902], others [550].

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let billion = 1_000_000_000
private let hour: TimeInterval = 3600
private let day: TimeInterval = 24 * 3600

private let alola = PokemonForm("alola"), galar = PokemonForm("galar"), hisui = PokemonForm("hisui")
private let paldea = PokemonForm("paldea"), whiteStriped = PokemonForm("white-striped")
private let gifBase = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/versions/generation-v/black-white/animated"
private let pngBase = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon"

// MARK: Fixtures

private func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
private func line(_ base: Int, _ tree: EvoNode) -> EvoLine {
    func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
    var names: [Int: [String: String]] = [:]
    for id in ids(tree) { names[id] = ["en": "P\(id)"] }
    return EvoLine(baseID: base, tree: tree, rarity: .common, names: names)
}
/// The real PokeAPI trees: the regional-only species hang next to (or below) the plain ones.
private let lines: [Int: EvoLine] = [
    1: line(1, node(1, [node(2, [node(3)])])),
    19: line(19, node(19, [node(20)])),
    37: line(37, node(37, [node(38)])),
    52: line(52, node(52, [node(53), node(863)])),
    77: line(77, node(77, [node(78)])),
    79: line(79, node(79, [node(80), node(199)])),
    83: line(83, node(83, [node(865)])),
    102: line(102, node(102, [node(103)])),
    172: line(172, node(172, [node(25, [node(26)])])),
    194: line(194, node(194, [node(195), node(980)])),
    211: line(211, node(211, [node(904)])),
    215: line(215, node(215, [node(461), node(903)])),
    222: line(222, node(222, [node(864)])),
    263: line(263, node(263, [node(264, [node(862)])])),
    439: line(439, node(439, [node(122, [node(866)])])),
    550: line(550, node(550, [node(902)])),
    554: line(554, node(554, [node(555)])),
    562: line(562, node(562, [node(563), node(867)])),
]

/// Answers per base id (an arguments-ignoring fake would hide a swapped lookup). Unknown ids throw.
private struct Provider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let l = lines[baseSpeciesID] else { throw URLError(.notConnectedToInternet) }
        return l
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private final class ClockBox: @unchecked Sendable { var date = epoch }

private func cal(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}
private func at(_ hour: Int) -> Date { cal(2026, 12, 18, hour) }
private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }

/// The local clock the limit scenarios start from (a Tuesday 09:00).
private let t0 = cal(2026, 12, 1, 9)
/// Start of a segment counted a day before `t0`, so any segment in the scenarios is a new one.
private let oldKey = "t:\(Int(t0.timeIntervalSince1970) - 86_400)"

private func start(_ level: Int, _ species: Int) -> Int {
    PokemonBalance.cumulativeAtStart(of: level, group: SpeciesGrowth.group(of: species), difficulty: 1, growthMultiplier: 1)
}
/// Raw tokens that take an individual of `species` from `level` to `level + 1` exactly.
private func oneLevel(_ level: Int, _ species: Int) -> Int { start(level + 1, species) - start(level, species) }

/// Individual at the start of `level`. `form`: the raw "form" value (nil = key absent: a save written before forms). `held`: raw "heldItem"
/// JSON value. `extra`: raw extra mon keys with a leading comma, e.g. `,"fullSegments":2`.
private func monBody(_ id: String, path: [Int], planned: [Int]? = nil, level: Int, form: String? = nil, gender: String = "male",
                     held: String? = nil, friendship: Int? = nil, extra: String = "") -> String {
    let planned = planned ?? path
    let exp = start(level, path.last!)
    let formKey = form.map { #","form":"\#($0)""# } ?? ""
    let heldKey = held.map { #","heldItem":\#($0)"# } ?? ""
    let friendKey = friendship.map { #","friendship":\#($0)"# } ?? ""
    return #"{"baseID":\#(path[0]),"pathIDs":\#(path),"plannedPathIDs":\#(planned),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(planned.count),"isShiny":false,"nature":"hardy"\#(formKey)\#(heldKey)\#(friendKey)\#(extra),"profile":{"instanceID":"\#(id)","seed":42,"gender":"\#(gender)","ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(level),"growthTokens":0,"experienceTokens":\#(exp),"evolutionCheckedLevel":\#(level),"moves":[]}}"#
}
private func mon(_ id: String, path: [Int], planned: [Int]? = nil, level: Int, form: String? = nil, gender: String = "male",
                 held: String? = nil, friendship: Int? = nil, extra: String = "") -> String {
    #"{"id":"\#(id)","mon":\#(monBody(id, path: path, planned: planned, level: level, form: form, gender: gender, held: held, friendship: friendship, extra: extra))}"#
}
private func egg(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0,"pendingHatchID":4}}"# }

/// The friendship day is pre-granted and the limit detection pre-seeded, so neither disturbs the scenarios.
private func save(party: [String], rep: String, boxMons: [String] = [], boxEggs: [String] = [], inventory: [String: Int] = [:],
                  used: Int = 0, expShare: Bool = false) -> String {
    var inv = inventory
    if expShare { inv["expShare"] = 1 }
    let invJSON = inv.sorted { $0.key < $1.key }.map { #""\#($0.key)":\#($0.value)"# }.joined(separator: ",")
    return #"{"saveVersion":2,"installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"t":0},"usedSinceInstall":\#(used),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[\#(boxMons.joined(separator: ","))],"eggs":[\#(boxEggs.joined(separator: ","))]}],"representativeID":"\#(rep)","dex":[],"inventory":{\#(invJSON)},"friendshipDate":"d1","candyFeatureSeeded":true\#(expShare ? #","expShareEnabled":true"# : "")}"#
}

private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    return await condition()
}

private func session(_ epoch: String, _ utilization: Double) -> CandyWindow {
    CandyWindow(key: "claude.session", name: "5h", kind: .session, utilization: utilization, epoch: epoch)
}
/// A real five-hour window as the providers report it: the epoch is the ISO-8601 reset instant, window start + 5h.
private func win(_ start: Date, _ utilization: Double) -> CandyWindow { session(iso(start.addingTimeInterval(5 * hour)), utilization) }
private func weekly(_ start: Date, _ utilization: Double) -> CandyWindow {
    CandyWindow(key: "claude.weekly", name: "7d", kind: .weekly, utilization: utilization, epoch: iso(start.addingTimeInterval(7 * day)))
}

private func edge(_ from: Int, _ to: Int) -> RegionalEvolution? { RegionalEvolutions.edges(from: from).first { $0.to == to } }

private func resolved(_ mon: MonState?) -> PokemonForm? { mon.flatMap { PokemonForm.resolved(speciesID: $0.currentID, form: $0.form) } }
private func pokemonID(_ mon: MonState?) -> Int? { mon.map { PokemonForm.pokemonID(speciesID: $0.currentID, form: $0.form) } }

@MainActor
final class RegionalEvolutionScenarioTests: XCTestCase {
    // MARK: Plumbing

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("regional-evo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func launch(file: URL, clock: ClockBox = ClockBox(), shopDifficulty: Double? = nil, growthDifficulty: Double? = nil,
                        seed: UInt64 = 7) throws -> CompanionStore {
        let suite = "regional-evo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let shopDifficulty { defaults.set(shopDifficulty, forKey: "shopDifficulty") }
        defaults.set(growthDifficulty ?? 1.0, forKey: "growthDifficulty")
        return CompanionStore(provider: Provider(), clock: { clock.date }, fileURL: file,
                              rng: SeededRNG(seed: seed), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func open(_ json: String, clock: ClockBox = ClockBox(), shopDifficulty: Double? = nil,
                      growthDifficulty: Double? = nil) throws -> (store: CompanionStore, file: URL) {
        let file = try tempDir().appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        return (try launch(file: file, clock: clock, shopDifficulty: shopDifficulty, growthDifficulty: growthDifficulty), file)
    }

    private func push(_ s: CompanionStore, _ total: Int, day: String = "d1") {
        s.update(todayTokensByProvider: ["t": total], todayDate: day, monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
    }

    /// One zero-token tick so the representative's line loads, then waits for it.
    private func settle(_ s: CompanionStore) async {
        push(s, 0)
        _ = await waitUntil { !s.hasActive || s.currentLine != nil }
    }

    /// Time for a "does not happen" assertion to have had its chance.
    private func quiet() async { try? await Task.sleep(nanoseconds: 150_000_000) }

    private func party(_ s: CompanionStore, _ i: Int) -> MonState? { s.state.party[i].mon }
    private func rep(_ s: CompanionStore) -> Int? { s.state.party[0].mon?.currentID }
    private func feed(_ s: CompanionStore, _ windows: [CandyWindow]) { s.grantCandies(from: windows, limitsReady: true) }

    /// The representative "r" (`path.last`) at `level` takes exactly one level-up at `hour`; returns the store after the dust settles.
    private func levelUp(path: [Int], planned: [Int]? = nil, form: String? = nil, level: Int, gender: String = "male", held: String? = nil,
                         friendship: Int? = nil, hour: Int = 10, extra: String = "", others: [String] = []) async throws -> CompanionStore {
        let clock = ClockBox(); clock.date = at(hour)
        let f = try open(save(party: [mon("r", path: path, planned: planned, level: level, form: form, gender: gender, held: held,
                                          friendship: friendship, extra: extra)] + others, rep: "r"), clock: clock)
        let s = f.store
        await settle(s)
        push(s, oneLevel(level, path.last!))
        let leveled = await waitUntil { s.state.party.first?.mon?.profile?.level == level + 1 }
        XCTAssertTrue(leveled, "the level-up itself happened")
        await quiet()
        return s
    }

    private func useItem(_ item: EvolutionItem, path: [Int], planned: [Int]? = nil, form: String? = nil, level: Int = 10,
                         held: String? = nil, count: Int = 1, others: [EvolutionItem: Int] = [:]) async throws -> (store: CompanionStore, used: Bool) {
        var inv = [item.rawValue: count]
        for (k, v) in others { inv[k.rawValue] = v }
        let f = try open(save(party: [mon("t", path: path, planned: planned, level: level, form: form, held: held)], rep: "t", inventory: inv))
        await settle(f.store)
        let used = await f.store.useItem(item, on: "t")
        return (f.store, used)
    }

    // MARK: AC1 — regional rows apply to their form only

    func test_Given_AlolanVulpixWithIceAndFireStones_When_UsingTheIceStone_Then_AlolanNinetalesAndOnlyTheIceStoneIsSpent() async throws {
        let (s, used) = try await useItem(.iceStone, path: [37], planned: [37, 38], form: "alola", count: 1, others: [.fireStone: 1])
        XCTAssertTrue(used)
        XCTAssertEqual(party(s, 0)?.currentID, 38)
        XCTAssertEqual(party(s, 0)?.form, alola)
        XCTAssertEqual(resolved(party(s, 0)), alola)
        XCTAssertEqual(pokemonID(party(s, 0)), 10104, "Alolan Ninetales")
        XCTAssertEqual(s.itemCount(.iceStone), 0)
        XCTAssertEqual(s.itemCount(.fireStone), 1)
    }

    func test_Given_AlolanVulpixWithIceAndFireStones_When_UsingTheFireStone_Then_FailsTheCountsStayAndTheTargetListDisablesIt() async throws {
        let f = try open(save(party: [mon("v", path: [37], planned: [37, 38], level: 10, form: "alola")], rep: "v",
                              inventory: ["ice-stone": 1, "fire-stone": 1]))
        let s = f.store
        await settle(s)
        XCTAssertFalse(s.canUseItem(.fireStone, on: "v"))
        let used = await s.useItem(.fireStone, on: "v")
        XCTAssertFalse(used)
        XCTAssertEqual(party(s, 0)?.currentID, 37)
        XCTAssertEqual(s.itemCount(.fireStone), 1)
        XCTAssertEqual(s.itemCount(.iceStone), 1)
        XCTAssertEqual(s.itemTargets(for: .fireStone), [ItemTarget(instanceID: "v", isEligible: false)])
        XCTAssertEqual(s.itemTargets(for: .iceStone), [ItemTarget(instanceID: "v", isEligible: true)])
    }

    func test_Given_APlainVulpixWithBothStones_When_UsingThem_Then_OnlyTheFireStoneWorksAndNinetalesIsTheRegularOne() async throws {
        let f = try open(save(party: [mon("v", path: [37], planned: [37, 38], level: 10)], rep: "v",
                              inventory: ["ice-stone": 1, "fire-stone": 1]))
        let s = f.store
        await settle(s)
        XCTAssertEqual(s.itemTargets(for: .iceStone), [ItemTarget(instanceID: "v", isEligible: false)], "the Ice Stone row is Alolan only")
        let ice = await s.useItem(.iceStone, on: "v")
        XCTAssertFalse(ice)
        XCTAssertEqual(s.itemCount(.iceStone), 1)
        let fire = await s.useItem(.fireStone, on: "v")
        XCTAssertTrue(fire)
        XCTAssertEqual(party(s, 0)?.currentID, 38)
        XCTAssertNotEqual(resolved(party(s, 0)), alola)
        XCTAssertEqual(pokemonID(party(s, 0)), 38)
    }

    func test_Given_AVulpixSavedWithoutAFormKey_When_UsingTheFireStone_Then_ItStillEvolvesTheOldWay() async throws {
        let (s, used) = try await useItem(.fireStone, path: [37], planned: [37, 38], form: nil)
        XCTAssertTrue(used)
        XCTAssertEqual(party(s, 0)?.currentID, 38)
        XCTAssertNil(party(s, 0)?.form)
    }

    func test_Given_GalarianDarumakaWithAnIceStone_When_UsingIt_Then_GalarianDarmanitanAndAPlainDarumakaCannotUseIt() async throws {
        let (s, used) = try await useItem(.iceStone, path: [554], planned: [554, 555], form: "galar")
        XCTAssertTrue(used)
        XCTAssertEqual(party(s, 0)?.currentID, 555)
        XCTAssertEqual(resolved(party(s, 0)), galar)
        XCTAssertEqual(pokemonID(party(s, 0)), 10177, "Galarian Darmanitan")
        let (plain, plainUsed) = try await useItem(.iceStone, path: [554], planned: [554, 555])
        XCTAssertFalse(plainUsed)
        XCTAssertEqual(party(plain, 0)?.currentID, 554)
        XCTAssertEqual(plain.itemCount(.iceStone), 1)
    }

    func test_Given_AlolanVulpixAndAPlainOne_When_ReadingTheirEvolutionSections_Then_EachShowsOnlyItsOwnStoneAndTheResultForm() throws {
        let f = try open(save(party: [mon("a", path: [37], planned: [37, 38], level: 10, form: "alola"),
                                      mon("p", path: [37], planned: [37, 38], level: 10)], rep: "a", inventory: ["ice-stone": 1]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "a")?.rows, [EvolutionRow(speciesID: 38, condition: .item(.iceStone, inBag: true), form: alola)])
        XCTAssertEqual(s.evolutionSection(for: "p")?.rows, [EvolutionRow(speciesID: 38, condition: .item(.fireStone, inBag: false))])
        XCTAssertNil(s.evolutionSection(for: "p")?.rows.first?.form)
    }

    // MARK: AC2 — regional-only evolutions

    func test_Given_GalarianMeowthLv27WithAStalePlanToPersian_When_ItReachesLv28_Then_PerrserkerNotPersian() async throws {
        let s = try await levelUp(path: [52], planned: [52, 53], form: "galar", level: 27)
        XCTAssertEqual(rep(s), 863)
        XCTAssertEqual(party(s, 0)?.pathIDs, [52, 863])
        XCTAssertEqual(party(s, 0)?.form, galar)
    }

    func test_Given_GalarianMeowthLv26_When_ItReachesLv27_Then_StillMeowth() async throws {
        let s = try await levelUp(path: [52], planned: [52, 863], form: "galar", level: 26)
        XCTAssertEqual(rep(s), 52)
    }

    func test_Given_APlainMeowthAndAnOldSaveWithoutAForm_When_ItReachesLv28_Then_PersianEvenWhenItsPlanPointedToPerrserker() async throws {
        let plain = try await levelUp(path: [52], planned: [52, 863], form: nil, level: 27)
        XCTAssertEqual(rep(plain), 53, "a Meowth without a form value follows the plain rows; the plan is repaired")
        let alolan = try await levelUp(path: [52], planned: [52, 863], form: "alola", level: 27, friendship: 6)
        XCTAssertEqual(rep(alolan), 53)
        XCTAssertEqual(resolved(party(alolan, 0)), alola)
        XCTAssertEqual(pokemonID(party(alolan, 0)), 10108, "Alolan Persian")
    }

    func test_Given_AlolanMeowthAtLv27_When_ItLevelsUpWithoutAndWithFriendship_Then_OnlyTheFriendlyOneBecomesAlolanPersian() async throws {
        let cold = try await levelUp(path: [52], planned: [52, 53], form: "alola", level: 27, friendship: 0)
        XCTAssertEqual(rep(cold), 52, "Lv.28 alone is the plain Meowth row; the Alolan row needs friendship")
        let warm = try await levelUp(path: [52], planned: [52, 53], form: "alola", level: 27, friendship: 6)
        XCTAssertEqual(rep(warm), 53)
        XCTAssertEqual(resolved(party(warm, 0)), alola)
    }

    func test_Given_GalarianLinoone_When_ItReachesLv35ByNightAndByDay_Then_ObstagoonOnlyByNight() async throws {
        let night = try await levelUp(path: [263, 264], planned: [263, 264, 862], form: "galar", level: 34, hour: 22)
        XCTAssertEqual(rep(night), 862)
        XCTAssertEqual(party(night, 0)?.pathIDs, [263, 264, 862])
        let dayTime = try await levelUp(path: [263, 264], planned: [263, 264, 862], form: "galar", level: 34, hour: 10)
        XCTAssertEqual(rep(dayTime), 264)
        let early = try await levelUp(path: [263, 264], planned: [263, 264, 862], form: "galar", level: 33, hour: 22)
        XCTAssertEqual(rep(early), 264, "Lv.34 is not enough")
    }

    func test_Given_APlainLinooneAndANonRepresentativeGalarianOne_When_TheyReachLv35ByNight_Then_NeitherBecomesObstagoon() async throws {
        let plain = try await levelUp(path: [263, 264], planned: [263, 264], form: nil, level: 34, hour: 22)
        XCTAssertEqual(rep(plain), 264)
        let clock = ClockBox(); clock.date = at(22)
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("li", path: [263, 264], planned: [263, 264, 862], level: 34, form: "galar")],
                              rep: "bulb", expShare: true), clock: clock)
        await settle(f.store)
        push(f.store, 2 * oneLevel(34, 264))
        let leveled = await waitUntil { self.party(f.store, 1)?.profile?.level == 35 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(party(f.store, 1)?.currentID, 264, "the night condition needs the representative")
    }

    func test_Given_GalarianZigzagoonAndPonyta_When_TheyReachTheirLevels_Then_TheyEvolveIntoTheirGalarianForms() async throws {
        let zig = try await levelUp(path: [263], planned: [263, 264], form: "galar", level: 19)
        XCTAssertEqual(rep(zig), 264)
        XCTAssertEqual(pokemonID(party(zig, 0)), 10175, "Galarian Linoone")
        let pony = try await levelUp(path: [77], planned: [77, 78], form: "galar", level: 39)
        XCTAssertEqual(rep(pony), 78)
        XCTAssertEqual(pokemonID(party(pony, 0)), 10163, "Galarian Rapidash")
        let ponyEarly = try await levelUp(path: [77], planned: [77, 78], form: "galar", level: 38)
        XCTAssertEqual(rep(ponyEarly), 77)
    }

    func test_Given_PaldeanWooperLv19AndAPlainOne_When_TheyReachLv20_Then_ClodsireAndQuagsireRespectively() async throws {
        let paldean = try await levelUp(path: [194], planned: [194, 195], form: "paldea", level: 19)
        XCTAssertEqual(rep(paldean), 980, "the stale plan to Quagsire is not followed")
        XCTAssertEqual(party(paldean, 0)?.pathIDs, [194, 980])
        let plain = try await levelUp(path: [194], planned: [194, 195], form: nil, level: 19)
        XCTAssertEqual(rep(plain), 195)
        let plainWithBadPlan = try await levelUp(path: [194], planned: [194, 980], form: nil, level: 19)
        XCTAssertEqual(rep(plainWithBadPlan), 195)
        let early = try await levelUp(path: [194], planned: [194, 980], form: "paldea", level: 18)
        XCTAssertEqual(rep(early), 194)
    }

    func test_Given_GalarianCorsolaAndMrMime_When_TheyReachTheirLevels_Then_CursolaAtLv38AndMrRimeAtLv42ButNotThePlainOnes() async throws {
        let corsola = try await levelUp(path: [222], planned: [222, 864], form: "galar", level: 37)
        XCTAssertEqual(rep(corsola), 864)
        let plainCorsola = try await levelUp(path: [222], planned: [222, 864], form: nil, level: 37)
        XCTAssertEqual(rep(plainCorsola), 222, "a plain Corsola has no evolution")
        let mime = try await levelUp(path: [439, 122], planned: [439, 122, 866], form: "galar", level: 41)
        XCTAssertEqual(rep(mime), 866)
        let mimeEarly = try await levelUp(path: [439, 122], planned: [439, 122, 866], form: "galar", level: 40)
        XCTAssertEqual(rep(mimeEarly), 122)
        let plainMime = try await levelUp(path: [439, 122], planned: [439, 122, 866], form: nil, level: 41)
        XCTAssertEqual(rep(plainMime), 122, "a plain Mr. Mime never becomes Mr. Rime")
    }

    func test_Given_HisuianQwilfishAndAPlainOne_When_ItReachesLv28_Then_OverqwilOnlyForTheHisuianOne() async throws {
        let hisuian = try await levelUp(path: [211], planned: [211, 904], form: "hisui", level: 27)
        XCTAssertEqual(rep(hisuian), 904)
        let early = try await levelUp(path: [211], planned: [211, 904], form: "hisui", level: 26)
        XCTAssertEqual(rep(early), 211, "barb-barrage comes at Lv.28")
        let plain = try await levelUp(path: [211], planned: [211, 904], form: nil, level: 27)
        XCTAssertEqual(rep(plain), 211)
    }

    func test_Given_HisuianSneaselHoldingARazorClaw_When_TheRepresentativeLevelsUpByDayOrNight_Then_SneaslerOnlyByDay() async throws {
        let dayTime = try await levelUp(path: [215], planned: [215, 903], form: "hisui", level: 30, held: #""razor-claw""#, hour: 10)
        XCTAssertEqual(rep(dayTime), 903)
        XCTAssertNil(party(dayTime, 0)?.heldItem, "the claw is used up")
        let night = try await levelUp(path: [215], planned: [215, 903], form: "hisui", level: 30, held: #""razor-claw""#, hour: 22)
        XCTAssertEqual(rep(night), 215, "Weavile is the plain Sneasel's night evolution")
        let bare = try await levelUp(path: [215], planned: [215, 903], form: "hisui", level: 30, hour: 10)
        XCTAssertEqual(rep(bare), 215, "no claw, no Sneasler")
    }

    func test_Given_APlainSneaselHoldingARazorClaw_When_ItLevelsUp_Then_WeavileByNightAndNothingByDay() async throws {
        let night = try await levelUp(path: [215], planned: [215, 461], form: nil, level: 30, held: #""razor-claw""#, hour: 22)
        XCTAssertEqual(rep(night), 461)
        let dayTime = try await levelUp(path: [215], planned: [215, 461], form: nil, level: 30, held: #""razor-claw""#, hour: 10)
        XCTAssertEqual(rep(dayTime), 215)
    }

    func test_Given_GalarianSlowpokeAndAPlainOne_When_ReachingLv37_Then_OnlyThePlainOneBecomesSlowbro() async throws {
        let galarian = try await levelUp(path: [79], planned: [79, 80], form: "galar", level: 36)
        XCTAssertEqual(rep(galarian), 79, "Galarian Slowpoke evolves by the Galarica items only")
        let plain = try await levelUp(path: [79], planned: [79, 80], form: nil, level: 36)
        XCTAssertEqual(rep(plain), 80)
    }

    func test_Given_GalarianDarumakaAndYamask_When_ReachingThePlainLevels_Then_TheyStay() async throws {
        let darumaka = try await levelUp(path: [554], planned: [554, 555], form: "galar", level: 34)
        XCTAssertEqual(rep(darumaka), 554, "Galarian Darumaka needs the Ice Stone, not Lv.35")
        let yamask = try await levelUp(path: [562], planned: [562, 563], form: "galar", level: 33)
        XCTAssertEqual(rep(yamask), 562, "Galarian Yamask never becomes Cofagrigus")
        let plainYamask = try await levelUp(path: [562], planned: [562, 563], form: nil, level: 33)
        XCTAssertEqual(rep(plainYamask), 563)
    }

    // MARK: AC2 — hatch plans

    private func hatchedPlans(base: Int, seeds: ClosedRange<UInt64>) async throws -> [(form: PokemonForm?, planned: [Int])] {
        var out: [(form: PokemonForm?, planned: [Int])] = []
        for seed in seeds {
            let file = try tempDir().appendingPathComponent("companion-state.json")
            try JSONEncoder().encode(CompanionState()).write(to: file)
            let s = try launch(file: file, seed: seed)
            await s.hatch(baseID: base)
            let a = try XCTUnwrap(s.state.active, "seed \(seed)")
            out.append((a.form, a.plannedPathIDs))
        }
        return out
    }

    func test_Given_150MeowthHatches_When_ReadingTheirPlans_Then_GalarianOnesPlanPerrserkerAndEveryOtherOnePlansPersian() async throws {
        let plans = try await hatchedPlans(base: 52, seeds: 1...150)
        XCTAssertTrue(plans.contains { $0.form == galar }, "about 15 of 150 are Galarian")
        for (form, planned) in plans {
            XCTAssertEqual(planned, form == galar ? [52, 863] : [52, 53], "form \(String(describing: form?.rawValue))")
        }
    }

    func test_Given_150ZigzagoonAndWooperHatches_When_ReadingTheirPlans_Then_TheRegionalBranchOnlyForTheRegionalForm() async throws {
        let zig = try await hatchedPlans(base: 263, seeds: 1...150)
        XCTAssertTrue(zig.contains { $0.form == galar })
        for (form, planned) in zig { XCTAssertEqual(planned, form == galar ? [263, 264, 862] : [263, 264]) }
        let wooper = try await hatchedPlans(base: 194, seeds: 1...150)
        XCTAssertTrue(wooper.contains { $0.form == paldea })
        for (form, planned) in wooper { XCTAssertEqual(planned, form == paldea ? [194, 980] : [194, 195]) }
    }

    // MARK: AC3 — hidden origin region

    func test_Given_AnAlolanOriginPikachuAndOneWithoutOrigin_When_UsingAThunderStone_Then_AlolanRaichuAndRaichu() async throws {
        let (origin, used) = try await useItem(.thunderStone, path: [172, 25], planned: [172, 25, 26], form: "alola", level: 20)
        XCTAssertTrue(used)
        XCTAssertEqual(party(origin, 0)?.currentID, 26)
        XCTAssertEqual(resolved(party(origin, 0)), alola)
        XCTAssertEqual(pokemonID(party(origin, 0)), 10100, "Alolan Raichu")
        let (plain, plainUsed) = try await useItem(.thunderStone, path: [172, 25], planned: [172, 25, 26], form: nil, level: 20)
        XCTAssertTrue(plainUsed)
        XCTAssertEqual(party(plain, 0)?.currentID, 26)
        XCTAssertNotEqual(resolved(party(plain, 0)), alola)
        XCTAssertEqual(pokemonID(party(plain, 0)), 26)
    }

    func test_Given_AnAlolanOriginExeggcuteAndAPlainOne_When_UsingALeafStone_Then_AlolanExeggutorAndExeggutorRespectively() async throws {
        let (origin, used) = try await useItem(.leafStone, path: [102], planned: [102, 103], form: "alola")
        XCTAssertTrue(used)
        XCTAssertEqual(pokemonID(party(origin, 0)), 10114, "Alolan Exeggutor")
        let (plain, plainUsed) = try await useItem(.leafStone, path: [102], planned: [102, 103], form: nil)
        XCTAssertTrue(plainUsed)
        XCTAssertEqual(pokemonID(party(plain, 0)), 103)
    }

    func test_Given_AnAlolanOriginPikachuAndOneWithout_When_ReadingTheirSections_Then_EachShowsItsResultWithTheThunderStone() throws {
        let f = try open(save(party: [mon("o", path: [172, 25], planned: [172, 25, 26], level: 20, form: "alola"),
                                      mon("p", path: [172, 25], planned: [172, 25, 26], level: 20)], rep: "o", inventory: ["thunder-stone": 1]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "o")?.rows, [EvolutionRow(speciesID: 26, condition: .item(.thunderStone, inBag: true), form: alola)])
        XCTAssertEqual(s.evolutionSection(for: "p")?.rows, [EvolutionRow(speciesID: 26, condition: .item(.thunderStone, inBag: true), form: nil)])
    }

    func test_Given_AnAlolanOriginExeggcuteAndAPlainOne_When_ReadingTheirSections_Then_TheFormIsOnlyOnTheOriginRow() throws {
        let f = try open(save(party: [mon("o", path: [102], planned: [102, 103], level: 10, form: "alola"),
                                      mon("p", path: [102], planned: [102, 103], level: 10)], rep: "o"))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "o")?.rows.first?.form, alola)
        XCTAssertEqual(s.evolutionSection(for: "o")?.rows.first?.speciesID, 103)
        XCTAssertNil(s.evolutionSection(for: "p")?.rows.first?.form)
    }

    // MARK: AC3 — hidden origin region at hatch (D46: a line base without a regional form of its own, whose line has one further on)

    /// 20 seeds x 500 rolls of the hatch form roll, counted by label ("none" = no form value, "default" = a non-regional form).
    private func originTally(baseID: Int) throws -> [String: Double] {
        var counts: [String: Int] = [:]
        for seed in UInt64(1)...20 {
            let file = try tempDir().appendingPathComponent("companion-state.json")
            try JSONEncoder().encode(CompanionState()).write(to: file)
            let s = try launch(file: file, seed: seed)
            for _ in 0..<500 {
                let form = s.rollLineForm(baseID: baseID)
                counts[form.map { $0.isRegional ? $0.rawValue : "default" } ?? "none", default: 0] += 1
            }
        }
        return counts.mapValues { Double($0) / 10_000 }
    }

    func test_Given_10000PichuHatchRolls_When_Counting_Then_AboutTwentyPercentCarryAHiddenAlolaOrigin() throws {
        let t = try originTally(baseID: 172)
        XCTAssertEqual(t["alola"] ?? 0, 0.20, accuracy: 0.01, "\(t)")
        XCTAssertEqual(t.keys.filter { !["alola", "none", "default"].contains($0) }, [], "only the Alolan region is in the line: \(t)")
    }

    func test_Given_10000CyndaquilHatchRolls_When_Counting_Then_AboutTwentyPercentCarryAHiddenHisuiOrigin() throws {
        let t = try originTally(baseID: 155)
        XCTAssertEqual(t["hisui"] ?? 0, 0.20, accuracy: 0.01, "\(t)")
        XCTAssertEqual(t.keys.filter { !["hisui", "none", "default"].contains($0) }, [], "\(t)")
    }

    func test_Given_10000BulbasaurHatchRolls_When_Counting_Then_NoneCarryAnOrigin() throws {
        XCTAssertEqual(try originTally(baseID: 1), ["none": 1.0], "no regional form anywhere in the line")
    }

    func test_Given_AnAlolanOriginPichu_When_ItShowsEvolvesToPikachuAndGetsAThunderStone_Then_DefaultPichuDefaultPikachuThenAlolanRaichu() async throws {
        var origin: CompanionStore?
        for seed in UInt64(1)...150 {
            let file = try tempDir().appendingPathComponent("companion-state.json")
            try JSONEncoder().encode(CompanionState()).write(to: file)
            let s = try launch(file: file, seed: seed)
            await s.hatch(baseID: 172)
            if s.state.active?.form == alola { origin = s; break }
        }
        let hatched = try XCTUnwrap(origin, "about 30 of 150 Pichu hatch with an Alolan origin")
        XCTAssertEqual(hatched.state.active?.form, alola)
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 172, form: alola), 172, "Pichu has no Alolan form: it shows as the default Pichu")

        // The same individual (form "alola") evolves by friendship: Pikachu has no Alolan form, so it stays the default Pikachu.
        let s = try await levelUp(path: [172], planned: [172, 25, 26], form: "alola", level: 9, friendship: 6)
        XCTAssertEqual(rep(s), 25)
        XCTAssertEqual(party(s, 0)?.form, alola, "the origin is kept")
        XCTAssertNil(resolved(party(s, 0)), "no Alolan Pikachu exists")
        XCTAssertEqual(pokemonID(party(s, 0)), 25)

        let (r, used) = try await useItem(.thunderStone, path: [172, 25], planned: [172, 25, 26], form: "alola", level: 20)
        XCTAssertTrue(used)
        XCTAssertEqual(party(r, 0)?.currentID, 26)
        XCTAssertEqual(pokemonID(party(r, 0)), 10100, "Alolan Raichu")
    }

    // MARK: AC4 — Sirfetch'd (five-hour limit 100% x3)

    private func farfetchd(count: Int, key: String = oldKey, form: String? = "galar", level: Int = 30, held: String? = nil) -> String {
        save(party: [mon("r", path: [83], planned: [83, 865], level: level, form: form, held: held,
                         extra: #","fullSegments":\#(count),"fullSegmentKey":"\#(key)""#)], rep: "r")
    }

    func test_Given_RepGalarianFarfetchdWithTwoFullSegments_When_ThirdWindowHits100AndItLevelsUp_Then_Sirfetchd() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(farfetchd(count: 2), clock: clock).store
        await settle(s)
        feed(s, [win(t0, 100)])
        push(s, 1)
        XCTAssertEqual(s.fullSegments(of: "r"), 3)
        await quiet()
        XCTAssertEqual(rep(s), 83, "no level-up yet")
        push(s, 1 + oneLevel(30, 83))
        let evolved = await waitUntil { self.rep(s) == 865 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(party(s, 0)?.pathIDs, [83, 865])
        XCTAssertEqual(party(s, 0)?.form, galar)
    }

    func test_Given_RepGalarianFarfetchdWithOnlyTwoFullSegments_When_ItLevelsUp_Then_StillFarfetchd() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(farfetchd(count: 1), clock: clock).store
        await settle(s)
        feed(s, [win(t0, 100)])
        push(s, oneLevel(30, 83))
        let leveled = await waitUntil { self.party(s, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        XCTAssertEqual(s.fullSegments(of: "r"), 2)
        await quiet()
        XCTAssertEqual(rep(s), 83)
    }

    func test_Given_Windows99And60And100Percent_When_TheRepresentativeUsesTokensInEach_Then_OnlyThe100PercentWindowCountsAsFull() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(farfetchd(count: 0), clock: clock).store
        await settle(s)
        feed(s, [win(t0, 99)])
        push(s, 1)
        XCTAssertEqual(s.fullSegments(of: "r"), 0, "99% is not the limit")
        clock.date = t0.addingTimeInterval(6 * hour)
        feed(s, [win(t0.addingTimeInterval(6 * hour - 60), 60)])
        push(s, 2)
        XCTAssertEqual(s.fullSegments(of: "r"), 0, "60% is half the limit, not all of it")
        clock.date = t0.addingTimeInterval(12 * hour)
        feed(s, [win(t0.addingTimeInterval(12 * hour - 60), 100)])
        push(s, 3)
        XCTAssertEqual(s.fullSegments(of: "r"), 1)
    }

    func test_Given_AWindowAt40PercentKnown_When_2BTokensArrive_Then_TheLimitInfoWinsAndNothingCountsAsFull() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(farfetchd(count: 0), clock: clock).store
        await settle(s)
        feed(s, [win(t0, 40)])
        push(s, 2 * billion)
        XCTAssertEqual(s.fullSegments(of: "r"), 0)
    }

    private func fullAfter(tokens: Int, difficulty: Double) async throws -> Int {
        let clock = ClockBox(); clock.date = t0
        let s = try open(farfetchd(count: 2), clock: clock, growthDifficulty: difficulty).store
        XCTAssertEqual(s.growthDifficulty, difficulty)
        await settle(s)
        push(s, tokens)
        return s.fullSegments(of: "r")
    }

    func test_Given_NoLimitInfoAndDifficultyOne_When_ASegmentUses210MAnd190M_Then_Only210MCountsAndExactly200MDoes() async throws {
        let over = try await fullAfter(tokens: 210_000_000, difficulty: 1.0)
        let under = try await fullAfter(tokens: 190_000_000, difficulty: 1.0)
        let exact = try await fullAfter(tokens: 200_000_000, difficulty: 1.0)
        let justUnder = try await fullAfter(tokens: 199_999_999, difficulty: 1.0)
        XCTAssertEqual(over, 3)
        XCTAssertEqual(under, 2)
        XCTAssertEqual(exact, 3)
        XCTAssertEqual(justUnder, 2)
    }

    func test_Given_NoLimitInfo_When_ASegmentUses150M_Then_ItIsHeavyForPrimeapeButNotFullForFarfetchd() async throws {
        let tokens = try await fullAfter(tokens: 150_000_000, difficulty: 1.0)
        XCTAssertEqual(tokens, 2, "the full threshold is 200M x difficulty, double the heavy 100M")
    }

    func test_Given_GrowthDifficultyHalfAndTwo_When_ASegmentUsesAroundTheScaledThreshold_Then_ItScalesWithTheDifficulty() async throws {
        let halfOver = try await fullAfter(tokens: 110_000_000, difficulty: 0.5)
        let halfUnder = try await fullAfter(tokens: 90_000_000, difficulty: 0.5)
        let twoOver = try await fullAfter(tokens: 410_000_000, difficulty: 2.0)
        let twoUnder = try await fullAfter(tokens: 390_000_000, difficulty: 2.0)
        XCTAssertEqual(halfOver, 3)
        XCTAssertEqual(halfUnder, 2)
        XCTAssertEqual(twoOver, 3)
        XCTAssertEqual(twoUnder, 2)
    }

    func test_Given_NoLimitInfo_When_TwoUpdatesOf120MFallInOneSegment_Then_CountedOnceWhenTheSumReaches200M() async throws {
        let clock = ClockBox(); clock.date = cal(2026, 12, 1, 9)
        let s = try open(farfetchd(count: 0), clock: clock).store
        await settle(s)
        push(s, 120_000_000)
        XCTAssertEqual(s.fullSegments(of: "r"), 0)
        clock.date = cal(2026, 12, 1, 10)
        push(s, 240_000_000)
        XCTAssertEqual(s.fullSegments(of: "r"), 1)
        push(s, 400_000_000)
        XCTAssertEqual(s.fullSegments(of: "r"), 1, "the same segment is not counted again")
        clock.date = cal(2026, 12, 1, 20)
        push(s, 400_000_000 + 250_000_000)
        XCTAssertEqual(s.fullSegments(of: "r"), 2, "the next segment counts on its own")
    }

    func test_Given_ANonRepresentativeGalarianFarfetchd_When_AFullWindowAndTokensArrive_Then_NothingIsCounted() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let f = try open(save(party: [mon("bulb", path: [1], level: 8),
                                      mon("f", path: [83], planned: [83, 865], level: 30, form: "galar",
                                          extra: #","fullSegments":2,"fullSegmentKey":"\#(oldKey)""#)], rep: "bulb"), clock: clock)
        let s = f.store
        await settle(s)
        feed(s, [win(t0, 100)])
        push(s, 300_000_000)
        XCTAssertEqual(s.fullSegments(of: "f"), 2)
    }

    func test_Given_APlainFarfetchdWithThreeFullSegments_When_ItLevelsUp_Then_ItDoesNotEvolveAndAGalarianOneWithAnEverstoneNeither() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let plain = try open(farfetchd(count: 3, form: nil), clock: clock).store
        await settle(plain)
        push(plain, oneLevel(30, 83))
        let leveled = await waitUntil { self.party(plain, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(plain), 83)
        let stoned = try open(farfetchd(count: 3, held: #""everstone""#), clock: clock).store
        await settle(stoned)
        push(stoned, oneLevel(30, 83))
        let leveled2 = await waitUntil { self.party(stoned, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled2)
        await quiet()
        XCTAssertEqual(rep(stoned), 83)
    }

    func test_Given_TwoFullSegmentsCounted_When_TheAppRelaunches_Then_TheCountAndTheSegmentKeySurvive() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let f = try open(farfetchd(count: 1), clock: clock)
        await settle(f.store)
        feed(f.store, [win(t0, 100)])
        push(f.store, 1)
        XCTAssertEqual(f.store.fullSegments(of: "r"), 2)
        let again = try launch(file: f.file, clock: clock)
        XCTAssertEqual(again.fullSegments(of: "r"), 2)
        await settle(again)
        feed(again, [win(t0, 100)])
        push(again, 2)
        XCTAssertEqual(again.fullSegments(of: "r"), 2, "the same window is not counted again after a relaunch")
    }

    // MARK: AC4 — Runerigus (weekly limit 100% x1)

    private func yamask(count: Int = 0, form: String? = "galar", level: Int = 30, held: String? = nil, asRep: Bool = true) -> String {
        let extra = #","fullWeeks":\#(count)"#
        if asRep { return save(party: [mon("r", path: [562], planned: [562, 867], level: level, form: form, held: held, extra: extra)], rep: "r") }
        return save(party: [mon("bulb", path: [1], level: 8), mon("y", path: [562], planned: [562, 867], level: level, form: form, extra: extra)], rep: "bulb")
    }

    func test_Given_RepGalarianYamask_When_TheWeeklyWindowHits100AndItLevelsUp_Then_Runerigus() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 100)])
        push(s, 1)
        XCTAssertEqual(s.fullWeeks(of: "r"), 1)
        await quiet()
        XCTAssertEqual(rep(s), 562, "no level-up yet")
        push(s, 1 + oneLevel(30, 562))
        let evolved = await waitUntil { self.rep(s) == 867 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(party(s, 0)?.pathIDs, [562, 867])
        XCTAssertEqual(party(s, 0)?.form, galar)
    }

    func test_Given_RepGalarianYamask_When_TheWeeklyWindowOnlyReaches99AndItLevelsUp_Then_StillYamask() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 99)])
        push(s, oneLevel(30, 562))
        let leveled = await waitUntil { self.party(s, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        XCTAssertEqual(s.fullWeeks(of: "r"), 0)
        await quiet()
        XCTAssertEqual(rep(s), 562)
    }

    func test_Given_AWeeklyWindowKnownAt60Percent_When_2BTokensArrive_Then_TheLimitInfoWinsAndNothingCounts() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 60)])
        push(s, 2 * billion)
        XCTAssertEqual(s.fullWeeks(of: "r"), 0)
    }

    func test_Given_ANonRepresentativeGalarianYamaskAndAPlainOne_When_TheWeeklyLimitIsHit_Then_NoneCountsAndThePlainOneStaysNoRunerigus() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let nonRep = try open(yamask(asRep: false), clock: clock).store
        await settle(nonRep)
        feed(nonRep, [weekly(t0, 100)])
        push(nonRep, 5)
        XCTAssertEqual(nonRep.fullWeeks(of: "y"), 0)
        let plain = try open(yamask(count: 1, form: nil), clock: clock).store
        await settle(plain)
        push(plain, oneLevel(30, 562))
        let leveled = await waitUntil { self.party(plain, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(plain), 562)
    }

    func test_Given_AGalarianYamaskWithAnEverstoneAndAHit_When_ItLevelsUp_Then_ItStays() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(count: 1, held: #""everstone""#), clock: clock).store
        await settle(s)
        push(s, oneLevel(30, 562))
        let leveled = await waitUntil { self.party(s, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(s), 562)
    }

    /// Without limit info: tokens of the last 7 days. Each step is (days after t0, today's cumulative tokens).
    private func weeklyHits(_ steps: [(days: Int, tokens: Int)], difficulty: Double = 1.0) async throws -> Int {
        let clock = ClockBox(); clock.date = t0
        let s = try open(yamask(), clock: clock, growthDifficulty: difficulty).store
        await settle(s)
        for step in steps {
            clock.date = t0.addingTimeInterval(Double(step.days) * day)
            push(s, step.tokens, day: "d\(step.days + 1)")
        }
        return s.fullWeeks(of: "r")
    }

    func test_Given_NoLimitInfo_When_TwoDaysAddUpToJustOver1BAndJustUnder1B_Then_OnlyTheFirstCounts() async throws {
        let over = try await weeklyHits([(0, 600_000_000), (1, 450_000_000)])
        let under = try await weeklyHits([(0, 900_000_000), (1, 99_000_000)])
        let exact = try await weeklyHits([(0, 500_000_000), (1, 500_000_000)])
        XCTAssertEqual(over, 1)
        XCTAssertEqual(under, 0)
        XCTAssertEqual(exact, 1)
    }

    func test_Given_NoLimitInfo_When_TheFirstDayIsEightDaysOld_Then_ItNoLongerCountsTowardTheSevenDayTotal() async throws {
        let stale = try await weeklyHits([(0, 900_000_000), (8, 200_000_000)])
        XCTAssertEqual(stale, 0)
        let recent = try await weeklyHits([(0, 900_000_000), (5, 200_000_000)])
        XCTAssertEqual(recent, 1)
    }

    func test_Given_NoLimitInfoAndAHitAlreadyCounted_When_MoreTokensKeepComingTheSameWeek_Then_ItStaysOne() async throws {
        let hits = try await weeklyHits([(0, 600_000_000), (1, 450_000_000), (2, 300_000_000), (3, 100_000_000)])
        XCTAssertEqual(hits, 1)
    }

    func test_Given_GrowthDifficultyTwo_When_TheWeekUses1900MAnd2100M_Then_Only2100MCounts() async throws {
        let under = try await weeklyHits([(0, 1_200_000_000), (1, 700_000_000)], difficulty: 2.0)
        let over = try await weeklyHits([(0, 1_200_000_000), (1, 900_000_000)], difficulty: 2.0)
        XCTAssertEqual(under, 0)
        XCTAssertEqual(over, 1)
        let half = try await weeklyHits([(0, 300_000_000), (1, 250_000_000)], difficulty: 0.5)
        XCTAssertEqual(half, 1, "550M >= 500M")
    }

    // MARK: AC4 — Runerigus weekly counter boundaries (rework)

    func test_Given_NoLimitInfo_When_TokensAreSixDaysOldVersusSevenDaysOld_Then_OnlyTheSixDayOldOnesCountTowardTheSevenDayTotal() async throws {
        let sixDays = try await weeklyHits([(0, 600_000_000), (6, 450_000_000)])
        let sevenDays = try await weeklyHits([(0, 600_000_000), (7, 450_000_000)])
        XCTAssertEqual(sixDays, 1, "day 0 is still inside the last 7 days on day 6")
        XCTAssertEqual(sevenDays, 0, "day 0 has dropped out on day 7")
    }

    func test_Given_AWeeklyWindowAt100_When_SeveralRefreshesAndUpdatesFallInTheSameWindow_Then_FullWeeksIsOne() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 100)])
        push(s, 1)
        clock.date = t0.addingTimeInterval(3 * hour)
        feed(s, [weekly(t0, 100)])
        push(s, 2)
        clock.date = t0.addingTimeInterval(2 * day)
        feed(s, [weekly(t0, 100)])
        push(s, 3)
        XCTAssertEqual(s.fullWeeks(of: "r"), 1)
    }

    func test_Given_AWeeklyWindowWhoseResetIsEightDaysAhead_When_TokensArrive_Then_ItIsIgnoredAndTheLedgerDecides() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0.addingTimeInterval(day), 100)])   // reset t0 + 8 days: not a weekly window
        push(s, 5)
        XCTAssertEqual(s.fullWeeks(of: "r"), 0, "a 100% window that cannot be a weekly one counts nothing")
        push(s, 1_200_000_000)
        XCTAssertEqual(s.fullWeeks(of: "r"), 1, "the 7-day token ledger decides instead")
    }

    func test_Given_AWeeklyHitCountedThenARelaunchWithoutAKnownWindow_When_1BTokensArriveInTheSameWeek_Then_StillOne() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let f = try open(yamask(), clock: clock)
        await settle(f.store)
        feed(f.store, [weekly(t0, 100)])
        push(f.store, 1)
        XCTAssertEqual(f.store.fullWeeks(of: "r"), 1)
        clock.date = t0.addingTimeInterval(3 * hour)
        let again = try launch(file: f.file, clock: clock)
        await settle(again)
        XCTAssertEqual(again.fullWeeks(of: "r"), 1, "the count survives the relaunch")
        push(again, 1_000_000_001)
        XCTAssertEqual(again.fullWeeks(of: "r"), 1, "the same 7-day period is not counted again by the ledger")
    }

    func test_Given_NoLimitInfoAndUsageHoveringJustAbove1B_When_TheSumDipsBelowAndCrossesAgainOnConsecutiveDays_Then_CountedOnceNotDaily() async throws {
        // 150M a day: the sum crosses 1B on day 6; each later rollover drops the oldest day (900M) and crosses again.
        let steps = (0...9).map { (days: $0, tokens: 150_000_000) }
        let hits = try await weeklyHits(steps)
        XCTAssertEqual(hits, 1)
        let early = try await weeklyHits(Array(steps.prefix(7)))
        XCTAssertEqual(early, 1, "the first crossing still counts")
    }

    func test_Given_AWeeklyHitCountedThenItsResetPasses_When_TheNextWeekHasNoLimitInfoAndTheLedgerCrosses1BAgain_Then_FullWeeksIsTwo() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 100)])
        push(s, 1, day: "d1")
        XCTAssertEqual(s.fullWeeks(of: "r"), 1)
        clock.date = t0.addingTimeInterval(7 * day + hour)   // the window's reset passed; no new window is known
        push(s, 1_200_000_000, day: "d8")
        XCTAssertEqual(s.fullWeeks(of: "r"), 2, "the expired window is dropped and the ledger's new crossing counts")
        push(s, 1_300_000_000, day: "d8")
        XCTAssertEqual(s.fullWeeks(of: "r"), 2, "the same period is not counted again")
    }

    func test_Given_AHitCountedLateInOneWeeklyWindow_When_TheNextWindowReaches100OnItsFirstDay_Then_ItCountsAgain() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(6 * day)   // day 6 of window A
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 100)])
        push(s, 1, day: "d7")
        XCTAssertEqual(s.fullWeeks(of: "r"), 1)
        clock.date = t0.addingTimeInterval(8 * day)   // day 1 of window B, which started at t0 + 7 days
        feed(s, [weekly(t0.addingTimeInterval(7 * day), 100)])
        push(s, 1, day: "d9")
        XCTAssertEqual(s.fullWeeks(of: "r"), 2, "window B starts exactly a week after window A, however late A was counted")
    }

    func test_Given_AWeeklyWindowWhoseResetDriftsTwentyMinutes_When_RefreshedWithinTheWindow_Then_StillOneCount() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(hour)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0.addingTimeInterval(20 * 60), 100)])
        push(s, 1, day: "d1")
        clock.date = t0.addingTimeInterval(2 * hour)
        feed(s, [weekly(t0, 100)])
        push(s, 2, day: "d1")
        clock.date = t0.addingTimeInterval(3 * hour)
        feed(s, [weekly(t0.addingTimeInterval(20 * 60), 100)])
        push(s, 3, day: "d1")
        clock.date = t0.addingTimeInterval(4 * hour)
        feed(s, [weekly(t0, 100)])
        push(s, 4, day: "d1")
        XCTAssertEqual(s.fullWeeks(of: "r"), 1, "reset drift of 20 minutes is the same window")
        // The remembered start is now t0 (the latest refresh); a mutant without tolerance would hold t0 + 20 min and need a full week after it.
        clock.date = t0.addingTimeInterval(7 * day + 2 * hour)
        feed(s, [weekly(t0.addingTimeInterval(7 * day), 100)])
        push(s, 5, day: "d8")
        XCTAssertEqual(s.fullWeeks(of: "r"), 2, "a new window within the 30-minute tolerance of a full week counts")
    }

    func test_Given_AWeeklyHitCounted_When_ANewWindowStartsExactlySevenDaysAfterItsStart_Then_ItCountsAgain() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(hour)
        let s = try open(yamask(), clock: clock).store
        await settle(s)
        feed(s, [weekly(t0, 100)])
        push(s, 1, day: "d1")
        XCTAssertEqual(s.fullWeeks(of: "r"), 1)
        clock.date = t0.addingTimeInterval(7 * day + hour)
        feed(s, [weekly(t0.addingTimeInterval(7 * day), 100)])
        push(s, 2, day: "d8")
        XCTAssertEqual(s.fullWeeks(of: "r"), 2)
    }

    func test_Given_AnExpiredWeeklyWindowAndAValidOneFromAnotherAccount_When_2BTokensArrive_Then_TheValidWindowDecides() async throws {
        let clock = ClockBox(); clock.date = t0.addingTimeInterval(60)
        let valid60 = try open(yamask(), clock: clock).store
        await settle(valid60)
        feed(valid60, [weekly(t0.addingTimeInterval(-8 * day), 100), weekly(t0, 60)])   // first reset t0 - 1 day: passed
        push(valid60, 2 * billion)
        XCTAssertEqual(valid60.fullWeeks(of: "r"), 0, "the valid 60% window wins over the expired 100% one, so no token fallback")
        let valid100 = try open(yamask(), clock: clock).store
        await settle(valid100)
        feed(valid100, [weekly(t0.addingTimeInterval(-8 * day), 30), weekly(t0, 100)])
        push(valid100, 5)
        XCTAssertEqual(valid100.fullWeeks(of: "r"), 1)
    }

    // MARK: Rework — evolution text and stale plans

    func test_Given_RepFemaleWhiteStripedBasculinWithThreeReleases_When_ItEvolves_Then_TheEventNamesTheFemaleForm() async throws {
        let s = try open(basculinSave(count: 3, gender: "female")).store
        await settle(s)
        let before = s.latestEvent?.seq ?? 0
        push(s, oneLevel(30, 550))
        let evolved = await waitUntil { self.rep(s) == 902 }
        XCTAssertTrue(evolved)
        let event = try XCTUnwrap(s.latestEvent)
        XCTAssertGreaterThan(event.seq, before)
        let plain = PokemonForm.displayName("P902", speciesID: 902, form: nil, language: s.state.language)
        let female = PokemonForm.displayName("P902", speciesID: 902, form: PokemonForm("female"), language: s.state.language)
        XCTAssertNotEqual(female, plain, "the female form has a bracket label of its own")
        XCTAssertTrue(event.text.contains(female), "event text: \(event.text)")
        let old = PokemonForm.displayName("P550", speciesID: 550, form: RegionalEvolutions.whiteStriped, language: s.state.language)
        XCTAssertTrue(event.text.contains(old), "event text: \(event.text)")
    }

    func test_Given_APreRegionalSaveWithAPlainFarfetchdPlannedTo865AndAPlainLinoonePlannedTo862_When_Loaded_Then_PlansDropTheStepsTheFormCannotTake() async throws {
        let farfetchdFile = try open(save(party: [mon("r", path: [83], planned: [83, 865], level: 10)], rep: "r"))
        await settle(farfetchdFile.store)
        let f = try XCTUnwrap(party(farfetchdFile.store, 0))
        XCTAssertEqual(f.plannedPathIDs, [83])
        XCTAssertEqual(f.totalForms, 1)
        let linooneFile = try open(save(party: [mon("r", path: [263, 264], planned: [263, 264, 862], level: 25)], rep: "r"))
        await settle(linooneFile.store)
        let l = try XCTUnwrap(party(linooneFile.store, 0))
        XCTAssertEqual(l.plannedPathIDs, [263, 264])
        XCTAssertEqual(l.totalForms, 2)
    }

    // MARK: AC4 — Basculegion (three releases while in the party)

    private func basculinSave(count: Int = 0, form: String? = "white-striped", gender: String = "male", asRep: Bool = true,
                              boxMons: [String] = [], level: Int = 30, held: String? = nil) -> String {
        let extra = #","partyReleases":\#(count)"#
        let basculin = mon(asRep ? "r" : "b", path: [550], planned: [550, 902], level: level, form: form, gender: gender, held: held, extra: extra)
        if asRep { return save(party: [basculin], rep: "r", boxMons: boxMons) }
        return save(party: [mon("bulb", path: [1], level: 8), basculin], rep: "bulb", boxMons: boxMons, expShare: true)
    }

    func test_Given_APartyBasculinAndThreeBoxedMons_When_ThreeAreReleased_Then_ItCountsThreeAndABoxedBasculinCountsNone() throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("w", path: [550], planned: [550, 902], level: 30, form: "white-striped")], rep: "bulb",
                              boxMons: [monBody("x1", path: [4], level: 5), monBody("x2", path: [4], level: 5), monBody("x3", path: [4], level: 5),
                                        monBody("bx", path: [550], planned: [550, 902], level: 30, form: "white-striped")],
                              boxEggs: [egg("e1")]))
        let s = f.store
        XCTAssertTrue(s.release(slotID: "x1"))
        XCTAssertEqual(s.partyReleases(of: "w"), 1)
        XCTAssertTrue(s.release(slotID: "e1"), "an egg")
        XCTAssertEqual(s.partyReleases(of: "w"), 1, "an egg does not count")
        XCTAssertTrue(s.release(slotID: "x2"))
        XCTAssertTrue(s.release(slotID: "x3"))
        XCTAssertEqual(s.partyReleases(of: "w"), 3)
        XCTAssertEqual(s.partyReleases(of: "bx"), 0, "it was in the box all along")
        XCTAssertEqual(s.partyReleases(of: "bulb"), 3, "every party individual counts")
        let again = try launch(file: f.file)
        XCTAssertEqual(again.partyReleases(of: "w"), 3, "saved")
    }

    func test_Given_ABasculinReleasedWhileInThePartyAmongOthers_When_ItIsTheOneReleased_Then_NobodyElseIsMiscountedForItself() throws {
        let f = try open(save(party: [mon("bulb", path: [1], level: 8), mon("w", path: [550], planned: [550, 902], level: 30, form: "white-striped"),
                                      mon("m", path: [4], level: 5)], rep: "bulb"))
        let s = f.store
        XCTAssertTrue(s.release(slotID: "w"))
        XCTAssertEqual(s.partyReleases(of: "m"), 1)
        XCTAssertEqual(s.partyReleases(of: "bulb"), 1)
        XCTAssertEqual(s.partyReleases(of: "w"), 0, "unknown now")
    }

    func test_Given_RepWhiteStripedBasculinWithThreeReleases_When_ItLevelsUp_Then_BasculegionOfItsGender() async throws {
        let male = try open(basculinSave(count: 3, gender: "male")).store
        await settle(male)
        push(male, oneLevel(30, 550))
        let maleEvolved = await waitUntil { self.rep(male) == 902 }
        XCTAssertTrue(maleEvolved)
        XCTAssertEqual(resolved(party(male, 0)), PokemonForm("male"))
        XCTAssertEqual(pokemonID(party(male, 0)), 902)
        let female = try open(basculinSave(count: 3, gender: "female")).store
        await settle(female)
        push(female, oneLevel(30, 550))
        let femaleEvolved = await waitUntil { self.rep(female) == 902 }
        XCTAssertTrue(femaleEvolved)
        XCTAssertEqual(resolved(party(female, 0)), PokemonForm("female"))
        XCTAssertEqual(pokemonID(party(female, 0)), 10248, "Basculegion female is its own PokeAPI variety")
    }

    func test_Given_WhiteStripedBasculinWithTwoReleases_When_ItLevelsUp_Then_StillBasculin() async throws {
        let s = try open(basculinSave(count: 2)).store
        await settle(s)
        push(s, oneLevel(30, 550))
        let leveled = await waitUntil { self.party(s, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(s), 550)
    }

    func test_Given_RedAndBlueStripedAndFormlessBasculinWithThreeReleases_When_TheyLevelUp_Then_NoneEvolves() async throws {
        for form in ["red-striped", "blue-striped", nil] as [String?] {
            let s = try open(basculinSave(count: 3, form: form)).store
            await settle(s)
            push(s, oneLevel(30, 550))
            let leveled = await waitUntil { self.party(s, 0)?.profile?.level == 31 }
            XCTAssertTrue(leveled, "\(form ?? "nil")")
            await quiet()
            XCTAssertEqual(rep(s), 550, "\(form ?? "nil")")
        }
    }

    func test_Given_ANonRepWhiteStripedBasculinWithThreeReleases_When_TheExpShareLevelsItUp_Then_Basculegion() async throws {
        let s = try open(basculinSave(count: 3, asRep: false)).store
        await settle(s)
        push(s, 2 * oneLevel(30, 550))
        let evolved = await waitUntil { self.party(s, 1)?.currentID == 902 }
        XCTAssertTrue(evolved)
        XCTAssertEqual(party(s, 0)?.currentID, 1, "the representative is untouched")
    }

    func test_Given_AWhiteStripedBasculinWithAnEverstoneAndThreeReleases_When_ItLevelsUp_Then_ItStays() async throws {
        let s = try open(basculinSave(count: 3, held: #""everstone""#)).store
        await settle(s)
        push(s, oneLevel(30, 550))
        let leveled = await waitUntil { self.party(s, 0)?.profile?.level == 31 }
        XCTAssertTrue(leveled)
        await quiet()
        XCTAssertEqual(rep(s), 550)
    }

    func test_Given_150BasculinHatches_When_ReadingForms_Then_WhiteStripedHasItsPlanAndTheOthersNever() async throws {
        let plans = try await hatchedPlans(base: 550, seeds: 1...150)
        XCTAssertTrue(plans.contains { $0.form == whiteStriped }, "about 30 of 150")
        for (form, planned) in plans {
            XCTAssertNotEqual(form, PokemonForm("male"))
            XCTAssertNotEqual(form, PokemonForm("female"))
            XCTAssertEqual(planned, form == whiteStriped ? [550, 902] : [550], "form \(String(describing: form?.rawValue))")
        }
    }

    func test_Given_10000BasculinHatchRolls_When_Counting_Then_WhiteStripedIs20PercentAndRedAndBlueSplitTheRest() throws {
        var counts: [String: Int] = [:]
        for seed in UInt64(1)...20 {
            let file = try tempDir().appendingPathComponent("companion-state.json")
            try JSONEncoder().encode(CompanionState()).write(to: file)
            let s = try launch(file: file, seed: seed)
            for _ in 0..<500 { counts[s.rollLineForm(baseID: 550)?.rawValue ?? "none", default: 0] += 1 }
        }
        XCTAssertEqual(Double(counts["white-striped"] ?? 0) / 10_000, 0.20, accuracy: 0.01, "\(counts)")
        XCTAssertEqual(Double(counts["red-striped"] ?? 0) / 10_000, 0.40, accuracy: 0.02, "\(counts)")
        XCTAssertEqual(Double(counts["blue-striped"] ?? 0) / 10_000, 0.40, accuracy: 0.02, "\(counts)")
        XCTAssertNil(counts["male"])
        XCTAssertNil(counts["female"])
    }

    func test_Given_TheBasculinCatalog_When_ReadingEntriesAndSprites_Then_WhiteStripedAndTheBasculegionGendersUseTheirPokemonIDs() {
        let basculin = PokemonForm.entries(speciesID: 550)
        XCTAssertEqual(basculin.map(\.form.rawValue), ["red-striped", "blue-striped", "white-striped"])
        XCTAssertEqual(basculin.last?.formID, 10416)
        XCTAssertEqual(basculin.last?.pokemonID, 10247)
        let legion = PokemonForm.entries(speciesID: 902)
        XCTAssertEqual(legion.map(\.form.rawValue), ["male", "female"])
        XCTAssertEqual(legion.map(\.formID), [902, 10417])
        XCTAssertEqual(legion.map(\.pokemonID), [nil, 10248])
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 550, animated: true, shiny: false, form: whiteStriped).absoluteString, "\(gifBase)/10247.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 550, animated: false, shiny: true, form: whiteStriped).absoluteString, "\(pngBase)/shiny/10247.png")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 902, animated: true, shiny: false, form: PokemonForm("female")).absoluteString, "\(gifBase)/10248.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 902, animated: true, shiny: false, form: PokemonForm("male")).absoluteString, "\(gifBase)/902.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 550, animated: true, shiny: false, form: PokemonForm("red-striped")).absoluteString, "\(gifBase)/550.gif")
    }

    // MARK: AC4 — evolution section and progress

    func test_Given_UnregisteredSirfetchdRunerigusAndBasculegion_When_ReadingTheSections_Then_QuestionMarksWithTheSpecialHintAndNoProgress() throws {
        let f = try open(save(party: [mon("f", path: [83], planned: [83, 865], level: 30, form: "galar", extra: #","fullSegments":2"#),
                                      mon("y", path: [562], planned: [562, 867], level: 30, form: "galar", extra: #","fullWeeks":1"#),
                                      mon("b", path: [550], planned: [550, 902], level: 30, form: "white-striped", extra: #","partyReleases":2"#)], rep: "f"))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "f")?.rows, [EvolutionRow(speciesID: 865, condition: .hidden(.special))])
        XCTAssertEqual(s.evolutionSection(for: "y")?.rows, [EvolutionRow(speciesID: 867, condition: .hidden(.special))])
        XCTAssertEqual(s.evolutionSection(for: "b")?.rows, [EvolutionRow(speciesID: 902, condition: .hidden(.special))])
        XCTAssertNil(s.evolutionProgress(of: "f", toward: 865), "a hidden row leaks no progress")
        XCTAssertNil(s.evolutionProgress(of: "y", toward: 867))
        XCTAssertNil(s.evolutionProgress(of: "b", toward: 902))
    }

    func test_Given_TheEvolvedSpeciesRegistered_When_ReadingTheSections_Then_TheConditionsAreRevealedWithTheirOwnProgress() throws {
        let f = try open(save(party: [mon("f", path: [83], planned: [83, 865], level: 30, form: "galar", extra: #","fullSegments":2"#),
                                      mon("y", path: [562], planned: [562, 867], level: 30, form: "galar", extra: #","fullWeeks":0"#),
                                      mon("b", path: [550], planned: [550, 902], level: 30, form: "white-striped", extra: #","partyReleases":1"#)], rep: "f",
                              boxMons: [monBody("s", path: [83, 865], level: 40, form: "galar"), monBody("r", path: [562, 867], level: 40, form: "galar"),
                                        monBody("l", path: [550, 902], level: 40, form: "white-striped")]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "f")?.rows, [EvolutionRow(speciesID: 865, condition: .revealed(HiddenEvolution(to: 865, fullSegments: 3)))])
        XCTAssertEqual(s.evolutionSection(for: "y")?.rows, [EvolutionRow(speciesID: 867, condition: .revealed(HiddenEvolution(to: 867, fullWeeks: 1)))])
        XCTAssertEqual(s.evolutionSection(for: "b")?.rows, [EvolutionRow(speciesID: 902, condition: .revealed(HiddenEvolution(to: 902, partyReleases: 3)))])
        XCTAssertEqual(s.evolutionProgress(of: "f", toward: 865), EvolutionProgress(current: 2, goal: 3))
        XCTAssertEqual(s.evolutionProgress(of: "y", toward: 867), EvolutionProgress(current: 0, goal: 1))
        XCTAssertEqual(s.evolutionProgress(of: "b", toward: 902), EvolutionProgress(current: 1, goal: 3))
    }

    func test_Given_ThePlainFarfetchdYamaskAndRedStripedBasculin_When_ReadingTheirSections_Then_NoRowForTheRegionalOnlyTargets() throws {
        let f = try open(save(party: [mon("f", path: [83], planned: [83, 865], level: 30), mon("y", path: [562], planned: [562, 867], level: 30),
                                      mon("b", path: [550], planned: [550, 902], level: 30, form: "red-striped")], rep: "f"))
        let s = f.store
        XCTAssertNil(s.evolutionSection(for: "f"))
        XCTAssertEqual(s.evolutionSection(for: "y")?.rows, [EvolutionRow(speciesID: 563, condition: .level(34))])
        XCTAssertNil(s.evolutionSection(for: "b"))
    }

    func test_Given_TheThreeNewSpecialFields_When_ReadingCategoryAndTexts_Then_SpecialWithFilledAndDistinctText() {
        let rows = [HiddenEvolution(to: 865, fullSegments: 3), HiddenEvolution(to: 867, fullWeeks: 1), HiddenEvolution(to: 902, partyReleases: 3)]
        for row in rows {
            XCTAssertEqual(row.category, .special, "\(row.to)")
            for language in AppLanguage.allCases { XCTAssertFalse(row.conditionText(language).isEmpty, "\(row.to) \(language)") }
        }
        XCTAssertEqual(Set(rows.map { $0.conditionText(.en) }).count, 3)
        XCTAssertEqual(Set(rows.map { $0.conditionText(.ko) }).count, 3)
    }

    func test_Given_RegionalIndividualsOfSeveralSpecies_When_ReadingTheirSections_Then_OnlyTheirFormsRows() throws {
        let f = try open(save(party: [mon("gm", path: [52], planned: [52, 863], level: 20, form: "galar"),
                                      mon("am", path: [52], planned: [52, 53], level: 20, form: "alola"),
                                      mon("pm", path: [52], planned: [52, 53], level: 20),
                                      mon("gz", path: [263], planned: [263, 264], level: 10, form: "galar"),
                                      mon("gl", path: [263, 264], planned: [263, 264, 862], level: 20, form: "galar"),
                                      mon("pl", path: [263, 264], planned: [263, 264], level: 20),
                                      mon("pw", path: [194], planned: [194, 980], level: 10, form: "paldea"),
                                      mon("ws", path: [194], planned: [194, 195], level: 10)], rep: "gm"))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "gm")?.rows, [EvolutionRow(speciesID: 863, condition: .level(28))], "no Persian for a Galarian Meowth")
        XCTAssertEqual(s.evolutionSection(for: "am")?.rows, [EvolutionRow(speciesID: 53, condition: .hidden(.friendship), form: alola)])
        XCTAssertEqual(s.evolutionSection(for: "pm")?.rows, [EvolutionRow(speciesID: 53, condition: .level(28))], "no Perrserker for a plain Meowth")
        XCTAssertEqual(s.evolutionSection(for: "gz")?.rows, [EvolutionRow(speciesID: 264, condition: .level(20), form: galar)])
        XCTAssertEqual(s.evolutionSection(for: "gl")?.rows, [EvolutionRow(speciesID: 862, condition: .hidden(.timeOfDay))])
        XCTAssertNil(s.evolutionSection(for: "pl"), "a plain Linoone has no evolution")
        XCTAssertEqual(s.evolutionSection(for: "pw")?.rows, [EvolutionRow(speciesID: 980, condition: .level(20))])
        XCTAssertEqual(s.evolutionSection(for: "ws")?.rows, [EvolutionRow(speciesID: 195, condition: .level(20))])
    }

    func test_Given_RegisteredObstagoonAndOverqwilAndSneasler_When_ReadingTheSections_Then_TheirConditionsAreRevealed() throws {
        let f = try open(save(party: [mon("gl", path: [263, 264], planned: [263, 264, 862], level: 20, form: "galar"),
                                      mon("q", path: [211], planned: [211, 904], level: 10, form: "hisui"),
                                      mon("sn", path: [215], planned: [215, 903], level: 10, form: "hisui", held: #""everstone""#)], rep: "gl",
                              boxMons: [monBody("o", path: [263, 264, 862], level: 40, form: "galar"), monBody("ov", path: [211, 904], level: 40, form: "hisui")]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "gl")?.rows,
                       [EvolutionRow(speciesID: 862, condition: .revealed(HiddenEvolution(to: 862, minLevel: 35, timeOfDay: .night)))])
        XCTAssertEqual(s.evolutionSection(for: "q")?.rows,
                       [EvolutionRow(speciesID: 904, condition: .revealed(HiddenEvolution(to: 904, minLevel: 28, move: "barb-barrage")))])
        XCTAssertEqual(s.evolutionSection(for: "sn")?.rows, [EvolutionRow(speciesID: 903, condition: .item(.razorClaw, inBag: false))])
        XCTAssertEqual(s.evolutionSection(for: "sn")?.holdsEverstone, true)
    }

    // MARK: AC5 — Galarica items

    func test_Given_1_5BTokens_When_BuyingAGalaricaCuff_Then_500MLeftAndTheWreathCostsTheSame() throws {
        let f = try open(save(party: [mon("a", path: [1], level: 5)], rep: "a", used: 1_500_000_000))
        let s = f.store
        XCTAssertEqual(EvolutionItem.galaricaCuff.basePrice, 1_000_000_000)
        XCTAssertEqual(EvolutionItem.galaricaWreath.basePrice, 1_000_000_000)
        XCTAssertEqual(s.price(of: EvolutionItem.galaricaCuff), 1_000_000_000)
        XCTAssertTrue(s.buy(EvolutionItem.galaricaCuff))
        XCTAssertEqual(s.availableTokens, 500_000_000)
        XCTAssertEqual(s.itemCount(.galaricaCuff), 1)
        XCTAssertEqual(s.itemCount(.galaricaWreath), 0, "the other item is untouched")
        XCTAssertFalse(s.buy(EvolutionItem.galaricaWreath), "500M is not enough")
        XCTAssertEqual(s.itemCount(.galaricaWreath), 0)
        XCTAssertEqual(try launch(file: f.file).itemCount(.galaricaCuff), 1, "saved")
    }

    func test_Given_ShopDifficultyTwo_When_ReadingTheGalaricaPrices_Then_2BEach() throws {
        let f = try open(save(party: [mon("a", path: [1], level: 5)], rep: "a", used: 3 * billion), shopDifficulty: 2)
        XCTAssertEqual(f.store.price(of: EvolutionItem.galaricaCuff), 2 * billion)
        XCTAssertEqual(f.store.price(of: EvolutionItem.galaricaWreath), 2 * billion)
        XCTAssertTrue(f.store.shopEntries.contains(.evolutionItem(.galaricaCuff)))
        XCTAssertTrue(f.store.shopEntries.contains(.evolutionItem(.galaricaWreath)))
    }

    func test_Given_TheGalaricaItems_When_ReadingRoleGroupNamesAndSprites_Then_UseItemsNamedInEveryLanguage() {
        for item in [EvolutionItem.galaricaCuff, .galaricaWreath] {
            XCTAssertEqual(item.role, .use)
            XCTAssertEqual(item.spriteName, item.rawValue)
            XCTAssertTrue(EvolutionItemGroup.useItems.items.contains(item))
            for language in AppLanguage.allCases { XCTAssertFalse(item.displayName(language).isEmpty, "\(item) \(language)") }
        }
        XCTAssertEqual(EvolutionItem.galaricaCuff.rawValue, "galarica-cuff")
        XCTAssertEqual(EvolutionItem.galaricaWreath.rawValue, "galarica-wreath")
        let cuff: [AppLanguage: String] = [.en: "Galarica Cuff", .ko: "가라두구팔찌", .ja: "ガラナツブレス", .fr: "Bracelet Galanoa", .de: "Galarnuss-Reif",
                                           .es: "Brazal Galanuez", .pt: "Galarica Cuff", .ru: "Galarica Cuff"]
        let wreath: [AppLanguage: String] = [.en: "Galarica Wreath", .ko: "가라두구머리장식", .ja: "ガラナツリース", .fr: "Couronne Galanoa", .de: "Galarnuss-Kranz",
                                             .es: "Corona Galanuez", .pt: "Galarica Wreath", .ru: "Galarica Wreath"]
        for language in AppLanguage.allCases {
            XCTAssertEqual(EvolutionItem.galaricaCuff.displayName(language), cuff[language], "\(language)")
            XCTAssertEqual(EvolutionItem.galaricaWreath.displayName(language), wreath[language], "\(language)")
        }
        XCTAssertNotEqual(EvolutionItem.galaricaCuff.displayName(.en), EvolutionItem.galaricaWreath.displayName(.en))
    }

    func test_Given_AGalarianSlowpokeWithBothItems_When_UsingTheCuffThenTheWreathOnAnother_Then_SlowbroAndSlowkingGalar() async throws {
        let f = try open(save(party: [mon("a", path: [79], planned: [79, 80], level: 10, form: "galar"),
                                      mon("b", path: [79], planned: [79, 199], level: 10, form: "galar")], rep: "a",
                              inventory: ["galarica-cuff": 1, "galarica-wreath": 1]))
        let s = f.store
        await settle(s)
        XCTAssertEqual(s.itemTargets(for: .galaricaCuff).map(\.isEligible), [true, true])
        let cuff = await s.useItem(.galaricaCuff, on: "a")
        XCTAssertTrue(cuff)
        XCTAssertEqual(party(s, 0)?.currentID, 80)
        XCTAssertEqual(pokemonID(party(s, 0)), 10165, "Galarian Slowbro")
        XCTAssertEqual(s.itemCount(.galaricaCuff), 0)
        XCTAssertEqual(s.itemCount(.galaricaWreath), 1, "only the used item is spent")
        let wreath = await s.useItem(.galaricaWreath, on: "b")
        XCTAssertTrue(wreath)
        XCTAssertEqual(party(s, 1)?.currentID, 199)
        XCTAssertEqual(pokemonID(party(s, 1)), 10172, "Galarian Slowking")
        XCTAssertEqual(s.itemCount(.galaricaWreath), 0)
    }

    func test_Given_TheCuffOnAGalarianSlowpoke_When_ItAlreadyIsASlowbro_Then_NoFurtherUse() async throws {
        let f = try open(save(party: [mon("a", path: [79, 80], planned: [79, 80], level: 40, form: "galar")], rep: "a",
                              inventory: ["galarica-cuff": 1, "galarica-wreath": 1]))
        await settle(f.store)
        XCTAssertEqual(f.store.itemTargets(for: .galaricaCuff), [ItemTarget(instanceID: "a", isEligible: false)])
        XCTAssertEqual(f.store.itemTargets(for: .galaricaWreath), [ItemTarget(instanceID: "a", isEligible: false)])
    }

    func test_Given_APlainSlowpokeAndOneWithoutAFormKey_When_UsingTheCuffOrTheWreath_Then_FailsAndTheCountsStay() async throws {
        let f = try open(save(party: [mon("p", path: [79], planned: [79, 80], level: 10),
                                      mon("o", path: [79], planned: [79, 80], level: 10, form: nil)], rep: "p",
                              inventory: ["galarica-cuff": 1, "galarica-wreath": 1]))
        let s = f.store
        await settle(s)
        XCTAssertEqual(s.itemTargets(for: .galaricaCuff).map(\.isEligible), [false, false])
        XCTAssertEqual(s.itemTargets(for: .galaricaWreath).map(\.isEligible), [false, false])
        for id in ["p", "o"] {
            let cuff = await s.useItem(.galaricaCuff, on: id)
            XCTAssertFalse(cuff)
            let wreath = await s.useItem(.galaricaWreath, on: id)
            XCTAssertFalse(wreath)
        }
        XCTAssertEqual(s.itemCount(.galaricaCuff), 1)
        XCTAssertEqual(s.itemCount(.galaricaWreath), 1)
        XCTAssertEqual(party(s, 0)?.currentID, 79)
    }

    func test_Given_AGalarianSlowpokeAndAPlainOne_When_ReadingTheirSections_Then_TheCuffAndWreathRowsOnlyForTheGalarianOne() throws {
        let f = try open(save(party: [mon("g", path: [79], planned: [79, 80], level: 10, form: "galar"),
                                      mon("p", path: [79], planned: [79, 80], level: 10)], rep: "g", inventory: ["galarica-cuff": 1]))
        let s = f.store
        XCTAssertEqual(s.evolutionSection(for: "g")?.rows,
                       [EvolutionRow(speciesID: 80, condition: .item(.galaricaCuff, inBag: true), form: galar),
                        EvolutionRow(speciesID: 199, condition: .item(.galaricaWreath, inBag: false), form: galar)])
        XCTAssertEqual(s.evolutionSection(for: "p")?.rows, [EvolutionRow(speciesID: 80, condition: .level(37)), EvolutionRow(speciesID: 199, condition: .trade)],
                       "a plain Slowpoke: Slowbro by level, Slowking by trade; neither Galarica item")
    }

    // MARK: AC6 — failure paths

    func test_Given_GalarianMeowthLv28_When_ReadingItsSectionAndTheTablesOfPlainRows_Then_NoPersianAnywhere() throws {
        let f = try open(save(party: [mon("gm", path: [52], planned: [52, 863], level: 20, form: "galar")], rep: "gm"))
        XCTAssertEqual(f.store.evolutionSection(for: "gm")?.rows.map(\.speciesID), [863])
        for number in [52, 263, 264, 194, 222, 122, 211, 215, 79, 554, 562, 83, 550] {
            let plainTargets = Set(SpeciesGrowth.levelEvolutions(from: number).map(\.to) + ItemEvolutions.edges(from: number).map(\.to)
                                   + HiddenEvolutions.edges(from: number).map(\.to))
            XCTAssertTrue(plainTargets.isDisjoint(with: [862, 863, 864, 865, 866, 867, 902, 903, 904, 980]),
                          "\(number): the plain tables never hold a regional-only target (\(plainTargets))")
        }
        XCTAssertTrue(ItemEvolutions.edges(from: 79).isEmpty)
        XCTAssertTrue(ItemEvolutions.table.values.flatMap { $0 }.allSatisfy { $0.item != .galaricaCuff && $0.item != .galaricaWreath })
    }

    func test_Given_NoLoadedNames_When_ShowingARegionalForm_Then_NameBracketLabelAndNeverTheBareLabel() {
        let empty = PokemonNameDisplayStore()
        let ponyta = PokemonForm.label(speciesID: 77, form: galar, language: .en, names: empty)
        XCTAssertEqual(PokemonForm.displayName("Ponyta", speciesID: 77, form: galar, label: ponyta), "Ponyta [Galar]")
        let ponytaKo = PokemonForm.label(speciesID: 77, form: galar, language: .ko, names: empty)
        XCTAssertEqual(PokemonForm.displayName("포니타", speciesID: 77, form: galar, label: ponytaKo), "포니타 [Galar]")
        let vulpix = PokemonForm.label(speciesID: 37, form: alola, language: .en, names: empty)
        XCTAssertEqual(PokemonForm.displayName("Vulpix", speciesID: 37, form: alola, label: vulpix), "Vulpix [Alola]")
        let tauros = PokemonForm.label(speciesID: 128, form: PokemonForm("paldea-combat"), language: .en, names: empty)
        XCTAssertEqual(PokemonForm.displayName("Tauros", speciesID: 128, form: PokemonForm("paldea-combat"), label: tauros), "Tauros [Paldea Combat]")
        let sneasel = PokemonForm.label(speciesID: 215, form: hisui, language: .en, names: empty)
        XCTAssertEqual(PokemonForm.displayName("Sneasel", speciesID: 215, form: hisui, label: sneasel), "Sneasel [Hisui]")
    }

    func test_Given_TheFullNameLoaded_When_ShowingAGalarianPonyta_Then_ItReadsTheFullNameWithoutBrackets() async throws {
        let client = PokemonNameClient(directory: nil, fetch: { url in
            guard url.lastPathComponent == "10321" else { throw URLError(.fileDoesNotExist) }
            func entries(_ byCode: [String: String]) -> String {
                byCode.map { #"{"language":{"name":"\#($0.key)"},"name":"\#($0.value)"}"# }.joined(separator: ",")
            }
            return Data(#"{"names":[\#(entries(["en": "Galarian Ponyta", "ko": "가라르 포니타"]))],"form_names":[\#(entries(["en": "Galarian", "ko": "가라르"]))]}"#.utf8)
        })
        let store = PokemonNameDisplayStore()
        let resource = try XCTUnwrap(PokemonForm.nameResource(speciesID: 77, form: galar))
        XCTAssertEqual(resource.name, "10321")
        let loaded = await store.load(resource, provider: client)
        XCTAssertTrue(loaded)
        let en = PokemonForm.label(speciesID: 77, form: galar, language: .en, names: store)
        XCTAssertEqual(PokemonForm.displayName("Ponyta", speciesID: 77, form: galar, label: en), "Galarian Ponyta")
        let ko = PokemonForm.label(speciesID: 77, form: galar, language: .ko, names: store)
        XCTAssertEqual(PokemonForm.displayName("포니타", speciesID: 77, form: galar, label: ko), "가라르 포니타")
    }

    func test_Given_EveryRegionalCaseOfTheIssueWithAnEverstone_When_TheyLevelUpOrGetAnItem_Then_NothingEvolves() async throws {
        let ever = #""everstone""#
        let cases: [(path: [Int], planned: [Int], form: String, level: Int, hour: Int, name: String)] = [
            ([52], [52, 863], "galar", 27, 10, "Perrserker"),
            ([263, 264], [263, 264, 862], "galar", 34, 22, "Obstagoon"),
            ([194], [194, 980], "paldea", 19, 10, "Clodsire"),
            ([222], [222, 864], "galar", 37, 10, "Cursola"),
            ([439, 122], [439, 122, 866], "galar", 41, 10, "Mr. Rime"),
            ([211], [211, 904], "hisui", 27, 10, "Overqwil"),
            ([77], [77, 78], "galar", 39, 10, "Galarian Rapidash"),
        ]
        for c in cases {
            let s = try await levelUp(path: c.path, planned: c.planned, form: c.form, level: c.level, held: ever, hour: c.hour)
            XCTAssertEqual(rep(s), c.path.last, c.name)
        }
        let sneasel = try await levelUp(path: [215], planned: [215, 903], form: "hisui", level: 30, held: ever, hour: 10)
        XCTAssertEqual(rep(sneasel), 215, "an Everstone instead of the claw")
        let slow = try open(save(party: [mon("s", path: [79], planned: [79, 80], level: 10, form: "galar", held: ever),
                                         mon("v", path: [37], planned: [37, 38], level: 10, form: "alola", held: ever),
                                         mon("p", path: [172, 25], planned: [172, 25, 26], level: 10, form: "alola", held: ever)], rep: "s",
                                 inventory: ["galarica-cuff": 1, "galarica-wreath": 1, "ice-stone": 1, "thunder-stone": 1])).store
        await settle(slow)
        for (item, id) in [(EvolutionItem.galaricaCuff, "s"), (.galaricaWreath, "s"), (.iceStone, "v"), (.thunderStone, "p")] {
            XCTAssertFalse(slow.canUseItem(item, on: id), "\(item)")
            let used = await slow.useItem(item, on: id)
            XCTAssertFalse(used, "\(item)")
            XCTAssertEqual(slow.itemCount(item), 1, "\(item)")
        }
    }

    func test_Given_APlainRattataLv20ByNightAndByDay_When_ItLevelsUp_Then_RaticateAsBefore() async throws {
        let night = try await levelUp(path: [19], planned: [19, 20], form: nil, level: 19, hour: 22)
        XCTAssertEqual(rep(night), 20)
        XCTAssertNotEqual(resolved(party(night, 0)), alola)
        let dayTime = try await levelUp(path: [19], planned: [19, 20], form: nil, level: 19, hour: 10)
        XCTAssertEqual(rep(dayTime), 20)
        XCTAssertEqual(pokemonID(party(dayTime, 0)), 20)
    }

    func test_Given_AnAlolanRattataLv19_When_ItLevelsUpByNightAndByDay_Then_AlolanRaticateOnlyByNight() async throws {
        let night = try await levelUp(path: [19], planned: [19, 20], form: "alola", level: 19, hour: 22)
        XCTAssertEqual(rep(night), 20)
        XCTAssertEqual(pokemonID(party(night, 0)), 10092, "Alolan Raticate")
        let dayTime = try await levelUp(path: [19], planned: [19, 20], form: "alola", level: 19, hour: 10)
        XCTAssertEqual(rep(dayTime), 19, "the Alolan row needs the night")
    }

    // MARK: Data

    func test_Given_TheRegionalTable_When_LookingUpTheIssueRows_Then_ThePokeAPIConditionsAndForms() {
        XCTAssertEqual(edge(37, 38), RegionalEvolution(to: 38, rule: .item(.iceStone), requiredForm: alola, evolvedForm: alola))
        XCTAssertEqual(edge(27, 28), RegionalEvolution(to: 28, rule: .item(.iceStone), requiredForm: alola, evolvedForm: alola))
        XCTAssertEqual(edge(554, 555), RegionalEvolution(to: 555, rule: .item(.iceStone), requiredForm: galar, evolvedForm: galar))
        XCTAssertEqual(edge(79, 80), RegionalEvolution(to: 80, rule: .item(.galaricaCuff), requiredForm: galar, evolvedForm: galar))
        XCTAssertEqual(edge(79, 199), RegionalEvolution(to: 199, rule: .item(.galaricaWreath), requiredForm: galar, evolvedForm: galar))
        XCTAssertEqual(edge(52, 863), RegionalEvolution(to: 863, rule: .level(28), requiredForm: galar))
        XCTAssertEqual(edge(263, 264), RegionalEvolution(to: 264, rule: .level(20), requiredForm: galar, evolvedForm: galar))
        XCTAssertEqual(edge(77, 78), RegionalEvolution(to: 78, rule: .level(40), requiredForm: galar, evolvedForm: galar))
        XCTAssertEqual(edge(264, 862), RegionalEvolution(to: 862, rule: .hidden(HiddenEvolution(to: 862, minLevel: 35, timeOfDay: .night)), requiredForm: galar))
        XCTAssertEqual(edge(222, 864), RegionalEvolution(to: 864, rule: .level(38), requiredForm: galar))
        XCTAssertEqual(edge(122, 866), RegionalEvolution(to: 866, rule: .level(42), requiredForm: galar))
        XCTAssertEqual(edge(194, 980), RegionalEvolution(to: 980, rule: .level(20), requiredForm: paldea))
        XCTAssertEqual(edge(211, 904), RegionalEvolution(to: 904, rule: .hidden(HiddenEvolution(to: 904, minLevel: 28, move: "barb-barrage")), requiredForm: hisui))
        XCTAssertEqual(edge(215, 903), RegionalEvolution(to: 903, rule: .heldLevelUp(.razorClaw, .day), requiredForm: hisui))
        XCTAssertEqual(edge(19, 20), RegionalEvolution(to: 20, rule: .hidden(HiddenEvolution(to: 20, minLevel: 20, timeOfDay: .night)), requiredForm: alola, evolvedForm: alola))
        XCTAssertEqual(edge(52, 53), RegionalEvolution(to: 53, rule: .hidden(HiddenEvolution(to: 53, friendship: true)), requiredForm: alola, evolvedForm: alola))
    }

    func test_Given_TheRegionalTable_When_LookingUpTheOriginRegionAndD24Rows_Then_RegionRowsAndTheHandWrittenSpecials() {
        XCTAssertEqual(edge(25, 26), RegionalEvolution(to: 26, rule: .item(.thunderStone), evolvedForm: alola, region: alola))
        XCTAssertEqual(edge(102, 103), RegionalEvolution(to: 103, rule: .item(.leafStone), evolvedForm: alola, region: alola))
        XCTAssertEqual(edge(83, 865), RegionalEvolution(to: 865, rule: .hidden(HiddenEvolution(to: 865, fullSegments: 3)), requiredForm: galar))
        XCTAssertEqual(edge(562, 867), RegionalEvolution(to: 867, rule: .hidden(HiddenEvolution(to: 867, fullWeeks: 1)), requiredForm: galar))
        XCTAssertEqual(edge(550, 902), RegionalEvolution(to: 902, rule: .hidden(HiddenEvolution(to: 902, partyReleases: 3)), requiredForm: whiteStriped))
    }

    func test_Given_PokeAPIsRegionalRows_When_ComparingToTheTable_Then_EveryNonTradeRegionalRowIsThereOnceByItsForm() {
        let expected: [(Int, Int, PokemonForm)] = [
            (19, 20, alola), (27, 28, alola), (37, 38, alola), (50, 51, alola), (52, 53, alola), (52, 863, galar), (58, 59, hisui),
            (74, 75, alola), (77, 78, galar), (79, 80, galar), (79, 199, galar), (83, 865, galar), (88, 89, alola), (100, 101, hisui),
            (122, 866, galar), (194, 980, paldea), (211, 904, hisui), (215, 903, hisui), (222, 864, galar), (263, 264, galar),
            (264, 862, galar), (550, 902, whiteStriped), (554, 555, galar), (562, 867, galar), (570, 571, hisui),
        ]
        for (from, to, form) in expected {
            let hits = RegionalEvolutions.edges(from: from).filter { $0.to == to && $0.requiredForm == form }
            XCTAssertEqual(hits.count, 1, "\(from)->\(to) \(form.rawValue)")
        }
        let targets = Set(RegionalEvolutions.table.values.flatMap { $0.map(\.to) })
        XCTAssertTrue(Set([862, 863, 864, 865, 866, 867, 902, 903, 904, 980]).isSubset(of: targets), "\(targets.sorted())")
    }

    func test_Given_EveryRegionalRow_When_Scanning_Then_IdsInRangeFormsRegionalAndEveryHiddenRuleIsConsistent() {
        XCTAssertFalse(RegionalEvolutions.table.isEmpty)
        for (from, rows) in RegionalEvolutions.table {
            XCTAssertTrue((1...1025).contains(from), "\(from)")
            XCTAssertFalse(rows.isEmpty, "\(from)")
            for row in rows {
                XCTAssertTrue((1...1025).contains(row.to), "\(from)->\(row.to)")
                XCTAssertTrue(row.requiredForm != nil || row.region != nil, "\(from)->\(row.to) would be a plain row")
                for form in [row.requiredForm, row.evolvedForm, row.region].compactMap({ $0 }) {
                    XCTAssertTrue(form.isRegional || form == whiteStriped || form.rawValue == "male" || form.rawValue == "female", "\(from)->\(row.to) \(form.rawValue)")
                }
                switch row.rule {
                case .level(let n): XCTAssertTrue((2...100).contains(n), "\(from)->\(row.to)")
                case .item(let item): XCTAssertEqual(item.role, .use, "\(from)->\(row.to)")
                case .heldLevelUp(let item, _): XCTAssertEqual(item.role, .heldLevelUp, "\(from)->\(row.to)")
                case .hidden(let h):
                    XCTAssertEqual(h.to, row.to, "\(from)->\(row.to)")
                    for language in AppLanguage.allCases { XCTAssertFalse(h.conditionText(language).isEmpty, "\(from)->\(row.to) \(language)") }
                }
            }
        }
    }
}
