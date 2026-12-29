import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #153 (D66): one held item per individual, held Mega Stones, one-time Max Soup.
// Shared fixtures (`Held`) live here; the other HeldItem*ScenarioTests files use them.
//
// New interface these tests assume:
//   MonState.megaStone: String?  (PokeAPI item name)  /  MonState.gmaxFed: Bool   (both lenient, absent in old saves)
//   CompanionStore.giveMegaStone(_ stone: MegaStone, to: String) -> Bool
//   CompanionStore.takeBackItem(from: String) -> Bool            // evolution item or Mega Stone
//   CompanionStore.feedMaxSoup(to: String) -> Bool               // 1 soup, sets gmaxFed, switches Gigantamax on
//   CompanionStore.holders(of stone: MegaStone) -> [String]
//   CompanionStore.bagMegaStones also lists a stone that is only held; ownsMegaStone counts it.

let heldEpoch = Date(timeIntervalSince1970: 1_700_000_000)
let heldSoup = "max-soup"
let heldZardX = MegaStone("charizardite-x"), heldZardY = MegaStone("charizardite-y")

private func heldNode(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }

/// Answers by base species; anything else is offline.
struct HeldProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        switch baseSpeciesID {
        case 4: return EvoLine(baseID: 4, tree: heldNode(4, [heldNode(5, [heldNode(6)])]), rarity: .common,
                               names: [4: ["en": "Charmander"], 5: ["en": "Charmeleon"], 6: ["en": "Charizard"]])
        case 66: return EvoLine(baseID: 66, tree: heldNode(66, [heldNode(67, [heldNode(68)])]), rarity: .common,
                                names: [66: ["en": "Machop"], 67: ["en": "Machoke"], 68: ["en": "Machamp"]])
        case 669: return EvoLine(baseID: 669, tree: heldNode(669, [heldNode(670, [heldNode(671)])]), rarity: .common,
                                 names: [669: ["en": "Flabebe"], 670: ["en": "Floette"], 671: ["en": "Florges"]])
        default: throw URLError(.notConnectedToInternet)
        }
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
enum Held {
    static func mon(_ id: String, _ path: [Int], stone: String? = nil, mega: String? = nil, item: EvolutionItem? = nil,
                    fed: Bool = false, gmax: String? = nil, form: String? = nil, gender: PokemonGender? = nil) -> MonState {
        var m = MonState(baseID: path[0], pathIDs: path, plannedPathIDs: path, stageIndex: path.count - 1, usedAtStage: 0,
                         rarity: .common, totalForms: path.count, form: form.map { PokemonForm($0) })
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.profile?.gender = gender
        m.profile?.experienceTokens = 0
        m.megaStone = stone
        m.mega = mega
        m.heldItem = item
        m.gmaxFed = fed
        m.gmax = gmax
        return m
    }

    /// `rep` (a Pikachu "rep" by default) is the representative; `party` follows it unless `repIndex` moves it.
    static func state(rep: MonState? = nil, party: [MonState] = [], repIndex: Int = 0, boxes: [[MonState]] = [[]],
                      inventory: [String: Int] = [:], used: Int = 0, language: AppLanguage = .en) -> CompanionState {
        var s = CompanionState()
        s.language = language
        s.usedSinceInstall = used
        s.inventory = inventory
        let lead = rep ?? mon("rep", [25])
        var mons = party
        mons.insert(lead, at: repIndex)
        s.party = mons.map { PartySlot(id: $0.profile!.instanceID, mon: $0) }
        s.representativeID = lead.profile!.instanceID
        s.boxes = boxes.map { var b = Box(); b.mons = $0; return b }
        return s
    }

    static func files(_ test: XCTestCase) throws -> (URL, UserDefaults) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("held-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = "held-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(1.0, forKey: "growthDifficulty")
        test.addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
            defaults.removePersistentDomain(forName: suite)
        }
        return (dir.appendingPathComponent("companion-state.json"), defaults)
    }

    static func open(_ file: URL, _ defaults: UserDefaults) -> CompanionStore {
        CompanionStore(provider: HeldProvider(), clock: { heldEpoch }, fileURL: file, rng: SeededRNG(seed: 7),
                       dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    static func store(_ test: XCTestCase, _ state: CompanionState) throws -> CompanionStore {
        let (file, defaults) = try files(test)
        try JSONEncoder().encode(state).write(to: file)
        return open(file, defaults)
    }

    /// Every copy of a stone: in the bag plus held by individuals.
    static func total(_ stone: String, _ s: CompanionStore) -> Int {
        (s.state.inventory[stone] ?? 0) + s.state.individuals.filter { $0.mon.megaStone == stone }.count
    }

    static func bag(_ key: String, _ s: CompanionStore) -> Int { s.state.inventory[key] ?? 0 }

    static func mega(_ pokemonID: Int) throws -> MegaEntry { try XCTUnwrap(MegaEvolutions.entry(pokemonID: pokemonID)) }
    static func gmax(_ pokemonID: Int) throws -> GigantamaxEntry { try XCTUnwrap(Gigantamax.entry(pokemonID: pokemonID)) }
}

@MainActor
final class HeldItemScenarioTests: XCTestCase {
    private func zard(_ id: String = "zard", stone: String? = nil, mega: String? = nil, item: EvolutionItem? = nil,
                      fed: Bool = false, gmax: String? = nil) -> MonState {
        Held.mon(id, [4, 5, 6], stone: stone, mega: mega, item: item, fed: fed, gmax: gmax)
    }
    private func mon(_ s: CompanionStore, _ id: String) throws -> MonState { try XCTUnwrap(s.state.individual(id: id)) }

    // MARK: one item per individual

    func test_Given_an_Everstone_holder_When_given_a_stone_then_an_item_then_the_other_stone_Then_each_swap_returns_the_old_one_exactly_once() throws {
        let s = try Held.store(self, Held.state(party: [zard(item: .everstone)],
                                                inventory: ["charizardite-x": 1, "charizardite-y": 1, "razor-claw": 3, "everstone": 2]))
        XCTAssertTrue(s.giveMegaStone(heldZardX, to: "zard"))
        XCTAssertEqual(try mon(s, "zard").megaStone, "charizardite-x")
        XCTAssertNil(try mon(s, "zard").heldItem)
        XCTAssertNil(try mon(s, "zard").mega, "giving does not switch Mega on")
        XCTAssertEqual([Held.bag("everstone", s), Held.bag("charizardite-x", s)], [3, 0])

        XCTAssertTrue(s.megaEvolve("zard", to: try Held.mega(10034)))
        XCTAssertTrue(s.giveItem(.razorClaw, to: "zard"))
        XCTAssertEqual(try mon(s, "zard").heldItem, .razorClaw)
        XCTAssertNil(try mon(s, "zard").megaStone)
        XCTAssertNil(try mon(s, "zard").mega, "losing the stone switches Mega off")
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag("razor-claw", s), Held.bag("everstone", s)], [1, 2, 3])

        XCTAssertTrue(s.giveMegaStone(heldZardX, to: "zard"))
        XCTAssertTrue(s.megaEvolve("zard", to: try Held.mega(10034)))
        XCTAssertTrue(s.giveMegaStone(heldZardY, to: "zard"))
        XCTAssertEqual(try mon(s, "zard").megaStone, "charizardite-y")
        XCTAssertNil(try mon(s, "zard").mega)
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag("charizardite-y", s), Held.bag("razor-claw", s)], [1, 0, 3])
        XCTAssertEqual([Held.total("charizardite-x", s), Held.total("charizardite-y", s)], [1, 1])
    }

    func test_Given_a_Mega_representative_When_the_stone_is_taken_back_Then_Mega_is_off_the_bag_holds_it_once_and_the_sprite_is_plain() throws {
        let s = try Held.store(self, Held.state(rep: zard("rep", stone: "charizardite-x", mega: "mega-x")))
        XCTAssertEqual(s.representativeSubject.form, PokemonForm.megaLook("mega-x"), "the fixture really is mega")
        XCTAssertTrue(s.takeBackItem(from: "rep"))
        XCTAssertNil(try mon(s, "rep").megaStone)
        XCTAssertNil(try mon(s, "rep").mega)
        XCTAssertEqual(Held.bag("charizardite-x", s), 1)
        XCTAssertNil(s.representativeSubject.form)
        XCTAssertFalse(s.takeBackItem(from: "rep"), "nothing left to take back")
        XCTAssertEqual(Held.bag("charizardite-x", s), 1)
    }

    // MARK: who can take a stone (failure path)

    func test_Given_wrong_species_wrong_gender_regional_form_empty_bag_or_unknown_id_When_giving_a_stone_Then_nothing_changes() throws {
        let s = try Held.store(self, Held.state(
            party: [Held.mon("venu", [1, 2, 3], item: .everstone), Held.mon("she", [677, 678], gender: .female),
                    Held.mon("alo", [172, 25, 26], form: "alola"), zard()],
            inventory: ["charizardite-x": 1, "raichunite-y": 1]))
        XCTAssertFalse(s.giveMegaStone(heldZardX, to: "venu"))
        XCTAssertEqual(try mon(s, "venu").heldItem, .everstone)
        XCTAssertFalse(s.giveMegaStone(MegaStone("raichunite-y"), to: "alo"), "a regional form never megas")
        XCTAssertFalse(s.giveMegaStone(MegaStone("meowsticite"), to: "she"), "none in the bag")
        XCTAssertFalse(s.giveMegaStone(heldZardY, to: "zard"), "none in the bag")
        XCTAssertFalse(s.giveMegaStone(heldZardX, to: "nobody"))
        XCTAssertFalse(s.giveMegaStone(heldZardX, to: "rep"))
        XCTAssertNil(try mon(s, "zard").megaStone)
        XCTAssertNil(try mon(s, "alo").megaStone)
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag("raichunite-y", s), Held.bag("everstone", s)], [1, 1, 0])
    }

    func test_Given_no_stone_held_or_no_soup_fed_When_switching_on_Then_nothing_changes() throws {
        let s = try Held.store(self, Held.state(party: [zard()], inventory: ["charizardite-x": 1, heldSoup: 1]))
        XCTAssertFalse(s.canMegaEvolve("zard", to: try Held.mega(10034)), "a stone in the bag is not held")
        XCTAssertFalse(s.megaEvolve("zard", to: try Held.mega(10034)))
        XCTAssertFalse(s.canGigantamax("zard", to: try Held.gmax(10196)), "a soup in the bag is not fed")
        XCTAssertFalse(s.gigantamax("zard", to: try Held.gmax(10196)))
        XCTAssertNil(try mon(s, "zard").mega)
        XCTAssertNil(try mon(s, "zard").gmax)
        XCTAssertFalse(try mon(s, "zard").gmaxFed)
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag(heldSoup, s)], [1, 1])
    }

    // MARK: Max Soup

    func test_Given_3_soups_When_one_is_fed_and_the_switch_is_flipped_often_Then_only_that_one_soup_is_used() throws {
        let s = try Held.store(self, Held.state(party: [zard()], inventory: [heldSoup: 3]))
        XCTAssertTrue(s.feedMaxSoup(to: "zard"))
        XCTAssertTrue(try mon(s, "zard").gmaxFed)
        XCTAssertEqual(try mon(s, "zard").gmaxEntry?.pokemonID, 10196, "feeding switches it on")
        XCTAssertEqual(s.state.gmaxSeen, [10196])
        XCTAssertEqual(s.maxSoupCount, 2)
        for _ in 0..<3 {
            XCTAssertTrue(s.revertGigantamax("zard"))
            XCTAssertNil(try mon(s, "zard").gmax)
            XCTAssertTrue(s.gigantamax("zard", to: try Held.gmax(10196)))
        }
        XCTAssertFalse(s.feedMaxSoup(to: "zard"), "once per individual")
        XCTAssertEqual(s.maxSoupCount, 2)
        XCTAssertTrue(try mon(s, "zard").gmaxFed)
    }

    func test_Given_species_without_gmax_a_regional_form_a_stranger_or_no_soup_When_feeding_Then_nothing_is_used() throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("chomp", [443, 444, 445]), Held.mon("gal", [52], form: "galar")],
                                                inventory: [heldSoup: 2]))
        for id in ["chomp", "gal", "nobody"] { XCTAssertFalse(s.feedMaxSoup(to: id), id) }
        XCTAssertFalse(try mon(s, "chomp").gmaxFed)
        XCTAssertFalse(try mon(s, "gal").gmaxFed)
        XCTAssertEqual(s.maxSoupCount, 2)
        let empty = try Held.store(self, Held.state(party: [zard()]))
        XCTAssertFalse(empty.feedMaxSoup(to: "zard"))
        XCTAssertFalse(try mon(empty, "zard").gmaxFed)
        XCTAssertNil(try mon(empty, "zard").gmax)
    }

    // MARK: exclusivity

    func test_Given_a_fed_Charizard_holding_X_When_switching_Mega_and_Gigantamax_in_turn_Then_one_switches_the_other_off_for_free() throws {
        let s = try Held.store(self, Held.state(party: [zard(stone: "charizardite-x", fed: true)], inventory: [heldSoup: 2], used: 5_000))
        let tokens = s.availableTokens
        XCTAssertTrue(s.megaEvolve("zard", to: try Held.mega(10034)))
        for _ in 0..<2 {
            XCTAssertTrue(s.gigantamax("zard", to: try Held.gmax(10196)))
            XCTAssertNil(try mon(s, "zard").mega)
            XCTAssertEqual(try mon(s, "zard").gmax, "gmax")
            XCTAssertEqual(try mon(s, "zard").megaStone, "charizardite-x", "the stone stays held")
            XCTAssertTrue(s.megaEvolve("zard", to: try Held.mega(10034)))
            XCTAssertNil(try mon(s, "zard").gmax)
            XCTAssertEqual(try mon(s, "zard").mega, "mega-x")
            XCTAssertTrue(try mon(s, "zard").gmaxFed)
        }
        XCTAssertEqual([s.maxSoupCount, s.availableTokens, Held.total("charizardite-x", s)], [2, tokens, 1])
    }

    func test_Given_a_Mega_Charizard_When_it_is_fed_a_soup_Then_Mega_is_off_and_Gigantamax_is_on() throws {
        let s = try Held.store(self, Held.state(party: [zard(stone: "charizardite-y", mega: "mega-y")], inventory: [heldSoup: 1]))
        XCTAssertTrue(s.feedMaxSoup(to: "zard"))
        XCTAssertNil(try mon(s, "zard").mega)
        XCTAssertEqual(try mon(s, "zard").gmax, "gmax")
        XCTAssertEqual(try mon(s, "zard").megaStone, "charizardite-y")
        XCTAssertEqual(s.maxSoupCount, 0)
    }

    func test_Given_a_Rayquaza_without_a_stone_When_switching_Then_Mega_Rayquaza_needs_none() throws {
        let s = try Held.store(self, Held.state(party: [Held.mon("ray", [384], item: .everstone)]))
        XCTAssertTrue(s.megaEvolve("ray", to: try Held.mega(10079)))
        XCTAssertEqual(try mon(s, "ray").mega, "mega")
        XCTAssertNil(try mon(s, "ray").megaStone)
        XCTAssertEqual(try mon(s, "ray").heldItem, .everstone)
        XCTAssertTrue(s.revertMega("ray"))
        XCTAssertNil(try mon(s, "ray").mega)
    }

    // MARK: release, shop, bag

    func test_Given_holders_of_different_things_When_releasing_one_and_then_several_Then_each_returns_exactly_its_own() throws {
        let s = try Held.store(self, Held.state(
            party: [zard(stone: "charizardite-x", mega: "mega-x")],
            boxes: [[Held.mon("venu", [1, 2, 3], stone: "venusaurite"), Held.mon("claw", [25], item: .razorClaw), zard("y", stone: "charizardite-y")]],
            inventory: ["venusaurite": 0]))
        XCTAssertTrue(s.release(slotID: "zard"))
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag("venusaurite", s), Held.bag("razor-claw", s)], [1, 0, 0])
        XCTAssertEqual(s.release(slotIDs: ["venu", "claw"]), 2)
        XCTAssertEqual([Held.bag("charizardite-x", s), Held.bag("venusaurite", s), Held.bag("razor-claw", s), Held.bag("charizardite-y", s)], [1, 1, 1, 0])
        XCTAssertEqual(Held.total("charizardite-y", s), 1, "the one not released keeps its stone")
    }

    func test_Given_a_held_stone_When_reading_shop_and_bag_Then_it_counts_as_owned_and_is_not_sold_again() throws {
        let s = try Held.store(self, Held.state(party: [zard(stone: "charizardite-x")], used: 30_000_000_000))
        XCTAssertTrue(s.ownsMegaStone(heldZardX))
        XCTAssertFalse(s.ownsMegaStone(heldZardY))
        XCTAssertFalse(s.shopMegaStones.contains(heldZardX))
        XCTAssertTrue(s.shopMegaStones.contains(heldZardY))
        XCTAssertFalse(s.canBuy(heldZardX))
        let tokens = s.availableTokens
        XCTAssertFalse(s.buy(heldZardX))
        XCTAssertEqual([s.availableTokens, Held.total("charizardite-x", s)], [tokens, 1])
        XCTAssertEqual(s.bagMegaStones, [heldZardX], "the bag card stays, for Take back")
        XCTAssertEqual(s.holders(of: heldZardX), ["zard"])
        XCTAssertEqual(s.holders(of: heldZardY), [])
    }

    func test_Given_a_Floette_holding_Floettite_When_it_evolves_and_the_save_is_reopened_Then_the_unfitting_stone_is_in_the_bag_once() async throws {
        let (file, defaults) = try Held.files(self)
        try JSONEncoder().encode(Held.state(party: [Held.mon("fl", [669, 670], stone: "floettite")], inventory: ["shiny-stone": 1])).write(to: file)
        let s = Held.open(file, defaults)
        let used = await s.useItem(.shinyStone, on: "fl")
        XCTAssertTrue(used)
        XCTAssertEqual(Held.total("floettite", s), 1)
        let again = Held.open(file, defaults)
        XCTAssertNil(again.state.individual(id: "fl")?.megaStone)
        XCTAssertEqual(Held.bag("floettite", again), 1)
    }

    // MARK: persistence

    func test_Given_a_stone_and_a_fed_state_When_the_save_is_reopened_Then_both_are_still_there() throws {
        let (file, defaults) = try Held.files(self)
        try JSONEncoder().encode(Held.state(party: [zard(), Held.mon("pika", [172, 25])], inventory: ["charizardite-x": 1, heldSoup: 1])).write(to: file)
        let first = Held.open(file, defaults)
        XCTAssertTrue(first.giveMegaStone(heldZardX, to: "zard"))
        XCTAssertTrue(first.feedMaxSoup(to: "pika"))
        XCTAssertTrue(first.revertGigantamax("pika"))
        let again = Held.open(file, defaults)
        XCTAssertEqual(try mon(again, "zard").megaStone, "charizardite-x")
        XCTAssertFalse(try mon(again, "zard").gmaxFed)
        XCTAssertNil(try mon(again, "pika").megaStone)
        XCTAssertTrue(try mon(again, "pika").gmaxFed)
        XCTAssertNil(try mon(again, "pika").gmax)
        XCTAssertEqual([Held.bag("charizardite-x", again), again.maxSoupCount], [0, 0])
    }

    func test_Given_broken_values_for_the_new_keys_When_decoding_Then_the_individual_survives_without_them() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(zard())) as? [String: Any])
        json["megaStone"] = 5
        json["gmaxFed"] = "yes"
        let m = try JSONDecoder().decode(MonState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(m.megaStone)
        XCTAssertFalse(m.gmaxFed)
        XCTAssertEqual(m.currentID, 6)
    }
}
