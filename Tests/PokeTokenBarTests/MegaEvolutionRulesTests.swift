import XCTest
@testable import PokeTokenBar

/// Unit tests for the #86 rules the scenario tests do not pin: Mega Rayquaza, the representative's toggle, the Pokédex mega slot,
/// the pet bubble, the save sanitizing and the sprite look.
@MainActor
final class MegaEvolutionRulesTests: XCTestCase {
    private func mon(_ id: String, base: Int, path: [Int]? = nil, form: String? = nil, mega: String? = nil,
                     stone: String? = nil) -> MonState {
        let path = path ?? [base]
        var m = MonState(baseID: base, pathIDs: path, plannedPathIDs: path, stageIndex: path.count - 1, usedAtStage: 0,
                         rarity: .common, totalForms: path.count, form: form.map { PokemonForm($0) })
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        m.mega = mega
        m.megaStone = stone
        return m
    }

    private func state(rep: MonState, party: [MonState] = [], inventory: [String: Int] = [:], dex: [DexEntry] = []) -> CompanionState {
        var s = CompanionState()
        s.language = .en
        s.inventory = inventory
        s.dex = dex
        s.party = ([rep] + party).map { PartySlot(id: $0.profile!.instanceID, mon: $0) }
        s.representativeID = rep.profile!.instanceID
        s.boxes = [Box()]
        return s
    }

    private func store(_ state: CompanionState) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mega-rules-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "mega-rules-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: Offline(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private struct Offline: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    func test_Given_a_Rayquaza_and_no_stone_When_reading_options_Then_Mega_Rayquaza_is_offered_and_never_sold() throws {
        let s = state(rep: mon("ray", base: 384))
        XCTAssertEqual(s.megaOptions(forIndividual: "ray").map(\.pokemonID), [10079])
        let store = try store(s)
        XCTAssertTrue(store.megaEvolve("ray", to: try XCTUnwrap(MegaEvolutions.entry(pokemonID: 10079))))
        XCTAssertFalse(store.shopMegaStones.contains { $0.itemName.contains("rayquaza") })
        XCTAssertEqual(MegaEvolutions.stones.count, 94)
    }

    func test_Given_the_representative_When_reading_actions_Then_only_the_item_button_shows_and_it_cannot_be_released() throws {
        let owned = state(rep: mon("lead", base: 6, path: [4, 5, 6], stone: "charizardite-y"))
        XCTAssertEqual(PartyStrip.actions(for: "lead", in: owned).map(\.kind), [.heldItem])
        let s = try store(owned)
        let controller = PartyStripController(store: s)
        controller.select("lead")
        controller.requestRelease()
        XCTAssertEqual(controller.stage, .actions, "the lead's row has no [Release], so no confirmation opens")
        controller.confirmRelease()
        XCTAssertNotNil(s.state.individual(id: "lead"), "the lead is never released from the item row")
        controller.perform(.makeRepresentative)
        controller.perform(.sendToBox)
        XCTAssertEqual(s.state.party.count, 1)
    }

    func test_Given_toggles_When_mega_evolving_Then_the_pet_bubble_is_for_the_representative_only_and_the_Pokedex_slot_stays_after_reverting() throws {
        let s = try store(state(rep: mon("lead", base: 6, path: [4, 5, 6]), party: [mon("zard", base: 6, path: [4, 5, 6], stone: "charizardite-x")],
                                inventory: ["charizardite-x": 1]))
        XCTAssertTrue(s.giveMegaStone(MegaStone("charizardite-x"), to: "lead"))
        let x = try XCTUnwrap(MegaEvolutions.entry(pokemonID: 10034))
        XCTAssertTrue(s.megaEvolve("zard", to: x))
        XCTAssertNil(s.latestEvent, "a party member only gets the system notification")
        XCTAssertTrue(s.megaEvolve("lead", to: x))
        XCTAssertNotNil(s.latestEvent, "the representative also speaks on the pet")
        XCTAssertTrue(s.revertMega("lead"))
        XCTAssertEqual(s.state.megaSeen, [10034], "the slot is recorded once and kept")
        XCTAssertFalse(s.megaEvolve("lead", to: try XCTUnwrap(MegaEvolutions.entry(pokemonID: 10035))))
        XCTAssertEqual(s.state.megaSeen, [10034], "a refused toggle records nothing")
    }

    func test_Given_a_mega_representative_When_reading_the_subject_Then_the_sprite_look_is_the_mega_and_reverting_restores_it() throws {
        let s = try store(state(rep: mon("lead", base: 6, path: [4, 5, 6], stone: "charizardite-x")))
        XCTAssertNil(s.representativeSubject.form)
        XCTAssertTrue(s.megaEvolve("lead", to: try XCTUnwrap(MegaEvolutions.entry(pokemonID: 10034))))
        XCTAssertEqual(s.representativeSubject.form, PokemonForm.megaLook("mega-x"))
        XCTAssertEqual(s.representativeSpriteCacheKey(animated: true), "10034-a")
        XCTAssertTrue(s.revertMega("lead"))
        XCTAssertEqual(s.representativeSpriteCacheKey(animated: true), "6-a")
    }

    func test_Given_a_stone_only_the_original_colored_Magearna_reached_When_listing_the_shop_Then_Magearnite_is_for_sale() throws {
        var dexed = state(rep: mon("lead", base: 25))
        dexed.dex = [DexEntry(baseID: 801, finalID: 801, chainOrder: [801], rarity: .legendary, caughtAt: Date(), form: PokemonForm("original"))]
        let s = try store(dexed)
        XCTAssertEqual(s.shopMegaStones, [MegaStone("magearnite")])
    }

    func test_Given_a_hand_edited_save_When_sanitizing_Then_foreign_megas_stone_counts_and_seen_slots_are_cleaned() {
        var s = state(rep: mon("lead", base: 25, mega: "mega-x"), party: [mon("zard", base: 6, path: [4, 5, 6], mega: "mega-x", stone: "charizardite-x")])
        s.inventory = ["charizardite-x": 99, "venusaurite": -3, "charizardite-y": Int.max]
        s.megaSeen = [10034, 424242]
        let clean = SaveTransfer.sanitized(s)
        XCTAssertNil(clean.individual(id: "lead")?.mega, "a Pikachu cannot be Mega Charizard X")
        XCTAssertEqual(clean.individual(id: "zard")?.mega, "mega-x")
        XCTAssertEqual(clean.inventory["charizardite-x"], 99, "traded-back stones add up (D66), none is cut")
        XCTAssertEqual(clean.inventory["charizardite-y"], LegacyItemRefund.maxCount)
        XCTAssertEqual(clean.inventory["venusaurite"], 0)
        XCTAssertEqual(clean.megaSeen, [10034])
    }

    /// Branches the #153 scenarios do not reach: a stone beside an evolution item, a different stone while Mega,
    /// Mega Rayquaza holding an unfitting stone, and a legacy-format snapshot that skips `SaveTransfer.decode`.
    func test_Given_impossible_hands_When_sanitizing_Then_one_thing_is_held_and_nothing_is_lost() {
        var both = mon("both", base: 6, path: [4, 5, 6], stone: "charizardite-x")
        both.heldItem = .everstone
        let other = mon("other", base: 6, path: [4, 5, 6], mega: "mega-x", stone: "charizardite-y")
        let ray = mon("ray", base: 384, mega: "mega", stone: "venusaurite")
        let clean = SaveTransfer.sanitized(state(rep: both, party: [other, ray], inventory: ["charizardite-x": 1]))
        XCTAssertEqual(clean.individual(id: "both")?.megaStone, "charizardite-x")
        XCTAssertNil(clean.individual(id: "both")?.heldItem)
        XCTAssertEqual(clean.inventory["everstone"], 1)
        XCTAssertEqual(clean.individual(id: "other")?.megaStone, "charizardite-y", "its own stone stays")
        XCTAssertNil(clean.individual(id: "other")?.mega)
        XCTAssertEqual(clean.inventory["charizardite-x"], 1, "a holder of another stone takes none out of the bag")
        XCTAssertEqual(clean.individual(id: "ray")?.mega, "mega")
        XCTAssertNil(clean.individual(id: "ray")?.megaStone)
        XCTAssertEqual(clean.inventory["venusaurite"], 1)
    }

    func test_Given_an_old_style_snapshot_file_When_restored_Then_it_is_converted_too() throws {
        let s = try store(state(rep: mon("lead", base: 25)))
        let old = state(rep: mon("zard", base: 6, path: [4, 5, 6], mega: "mega-x"), inventory: ["charizardite-x": 1])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("old-snapshot-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        try JSONEncoder().encode(old).write(to: file)   // a bare state, not an envelope
        try s.applySave(try SaveSnapshotManager.loadEnvelope(from: file), todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)
        XCTAssertEqual(s.state.individual(id: "zard")?.megaStone, "charizardite-x")
        XCTAssertEqual(s.state.inventory["charizardite-x"], 0)
    }

    func test_Given_the_stone_already_in_hand_When_given_again_and_an_egg_window_is_asked_Then_nothing_changes() throws {
        var owned = state(rep: mon("lead", base: 6, path: [4, 5, 6], mega: "mega-x", stone: "charizardite-x"),
                          inventory: ["charizardite-x": 1])
        owned.party.append(PartySlot(id: "egg", mon: nil))
        let s = try store(owned)
        XCTAssertTrue(s.giveMegaStone(MegaStone("charizardite-x"), to: "lead"))
        XCTAssertEqual(s.state.individual(id: "lead")?.mega, "mega-x")
        XCTAssertEqual(s.state.inventory["charizardite-x"], 1)
        let party = PartyStripController(store: s), box = BoxController(store: s)
        party.openItemWindow("egg")
        box.openItemWindow("lead")   // not in the shown box
        XCTAssertNil(party.itemWindowSlotID)
        XCTAssertNil(box.itemWindowSlotID)
    }

    func test_Given_a_pre_held_items_copy_already_there_When_another_old_save_is_converted_Then_the_first_copy_stays() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("held-copy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        let copy = dir.appendingPathComponent("companion-state.pre-held-items-v1.json")
        try Data("first".utf8).write(to: copy)
        try JSONEncoder().encode(state(rep: mon("lead", base: 6, path: [4, 5, 6], mega: "mega-x"), inventory: ["charizardite-x": 1]))
            .write(to: file)
        let suite = "held-copy-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: Offline(), fileURL: file, dittoDisguiseRollingEnabled: false, defaults: defaults)
        XCTAssertEqual(s.state.individual(id: "lead")?.megaStone, "charizardite-x")
        XCTAssertEqual(try Data(contentsOf: copy), Data("first".utf8))
    }

    func test_Given_the_pre_held_items_copy_cannot_be_written_When_saving_Then_the_file_is_kept_until_the_copy_exists() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("held-blocked-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        let copy = dir.appendingPathComponent("companion-state.pre-held-items-v1.json")
        let original = try JSONEncoder().encode(state(rep: mon("lead", base: 6, path: [4, 5, 6], mega: "mega-x"),
                                                      inventory: ["charizardite-x": 1]))
        try original.write(to: file)
        let suite = "held-blocked-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)   // no new file here
        let s = CompanionStore(provider: Offline(), fileURL: file, dittoDisguiseRollingEnabled: false, defaults: defaults)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path), "the fixture really blocked the copy")
        s.setLanguage(.ko)
        XCTAssertEqual(try Data(contentsOf: copy), original)
        XCTAssertNotEqual(try Data(contentsOf: file), original)
    }

    func test_Given_a_lead_without_saved_names_When_its_line_has_loaded_Then_the_window_header_uses_the_line_name() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("held-label-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state(rep: mon("lead", base: 25), party: [mon("zard", base: 6, path: [4, 5, 6])])).write(to: file)
        let suite = "held-label-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: Charizards(), fileURL: file, dittoDisguiseRollingEnabled: false, defaults: defaults)
        XCTAssertTrue(s.setRepresentative(slotID: "zard"))
        XCTAssertTrue(s.individualLabel("zard").hasPrefix("#6 "), "line not loaded, no saved names")
        for _ in 0..<200 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(s.individualLabel("zard").hasPrefix("Charizard "), s.individualLabel("zard"))
    }

    private struct Charizards: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine {
            EvoLine(baseID: 4, tree: EvoNode(speciesID: 4, children: [EvoNode(speciesID: 5, children: [EvoNode(speciesID: 6, children: [])])]),
                    rarity: .common, names: [6: ["en": "Charizard"]])
        }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    func test_Given_Magearna_and_Tatsugiri_When_reading_the_form_catalog_Then_their_looks_are_catalogued_with_PokeAPI_ids() {
        XCTAssertEqual(PokemonForm.forms(speciesID: 978).map(\.rawValue), ["curly", "droopy", "stretchy"])
        XCTAssertEqual(PokemonForm.forms(speciesID: 801).map(\.rawValue), ["normal", "original"])
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 978, form: PokemonForm("droopy")), 10258)
        XCTAssertEqual(PokemonForm.pokemonID(speciesID: 801, form: PokemonForm("original")), 10147)
        XCTAssertEqual(PokemonForm.formID(speciesID: 978, form: PokemonForm("stretchy")), 10428)
    }

    func test_Given_two_options_of_one_species_When_titling_the_buttons_Then_X_and_Y_are_told_apart_and_a_single_one_is_plain() {
        XCTAssertEqual(MegaEvolutions.buttonTitle(pokemonID: 10034, language: .en), "Mega Evolve X")
        XCTAssertEqual(MegaEvolutions.buttonTitle(pokemonID: 10035, language: .en), "Mega Evolve Y")
        XCTAssertEqual(MegaEvolutions.buttonTitle(pokemonID: 10033, language: .en), "Mega Evolve")
        XCTAssertEqual(MegaEvolutions.buttonTitle(pokemonID: 10307, language: .en), "Mega Evolve Z")
    }

    func test_Given_a_mega_look_When_resolving_forms_Then_it_passes_only_for_its_own_species_and_stays_out_of_the_catalog() {
        XCTAssertEqual(PokemonForm.resolved(speciesID: 6, form: .megaLook("mega-x")), .megaLook("mega-x"))
        XCTAssertNil(PokemonForm.resolved(speciesID: 25, form: .megaLook("mega-x")))
        XCTAssertEqual(PokemonForm.assetName(speciesID: 6, form: .megaLook("mega-y")), "10035")
        XCTAssertEqual(PokemonForm.staticAssetName(speciesID: 6, form: .megaLook("mega-y")), "10035")
        XCTAssertEqual(PokemonForm.assetName(speciesID: 6, form: .megaLook("mega-q")), "6")
    }
}
