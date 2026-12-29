import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #155 (regional form names, move names, the egg's name in the app language).
// Measured through the existing callers, so no new signature is needed. Name fixtures are hand-written, go through
// `PokemonNameClient` with a fake fetch into `PokemonNameDisplayStore.shared`, and are cleared after each test.

private struct NoNames: PokemonNameProviding {
    func names(for resource: PokemonNameResource) async throws -> [String: String] { [:] }
}

private struct LineProvider: PokeProviding {
    let speciesID: Int
    let names: [String: String]
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        EvoLine(baseID: baseSpeciesID, tree: EvoNode(speciesID: speciesID, children: []), rarity: .common,
                names: [speciesID: names])
    }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

private let speciesNames: [Int: [String: String]] = [
    26: ["en": "Raichu", "ko": "라이츄", "es": "Raichu", "de": "Raichu", "fr": "Raichu", "pt-br": "Raichu", "ja": "ライチュウ"],
    58: ["en": "Growlithe", "ko": "가디", "es": "Growlithe"],
    79: ["en": "Slowpoke", "ko": "야돈", "es": "Slowpoke"],
    128: ["en": "Tauros", "ko": "켄타로스", "es": "Tauros"],
    194: ["en": "Wooper", "ko": "우파", "es": "Wooper"],
    555: ["en": "Darmanitan", "ko": "불비달마", "es": "Darmanitan"],
]

private let tauros = ["paldea-combat", "paldea-blaze", "paldea-aqua"]

@MainActor
final class RegionalMoveEggNameScenarioTests: XCTestCase {

    // MARK: helpers

    /// Loads through the real client, so `names` / `form_names` are read the way the app reads them.
    private func load(_ resource: PokemonNameResource, _ names: [String: String]) async {
        let client = PokemonNameClient(directory: nil, fetch: { url in
            guard url.lastPathComponent == resource.name else { throw URLError(.badServerResponse) }
            let entries = names.map { ["language": ["name": $0.key], "name": $0.value] as [String: Any] }
            return try JSONSerialization.data(withJSONObject: ["names": entries, "form_names": []])
        })
        let loaded = await PokemonNameDisplayStore.shared.load(resource, provider: client)
        XCTAssertTrue(loaded)
        addTeardownBlock { _ = await PokemonNameDisplayStore.shared.load(resource, provider: NoNames()) }
    }

    private func loadForm(_ species: Int, _ form: String, _ names: [String: String]) async throws {
        let resource = try XCTUnwrap(PokemonForm.nameResource(speciesID: species, form: PokemonForm(form)))
        await load(resource, names)
    }

    private func mon(_ species: Int, _ form: String, id: String = "m", named: Bool = true) -> MonState {
        // A later-stage regional form hangs on its line's base (Raichu on Pichu), else the save drops the form.
        let base = PokemonForm.regionalLineBaseIDs[species] ?? species
        let path = base == species ? [species] : [base, species]
        var m = MonState(baseID: base, pathIDs: path, plannedPathIDs: path, stageIndex: path.count - 1, usedAtStage: 0,
                         rarity: .common, totalForms: path.count, isShiny: false, form: PokemonForm(form))
        m.profile = PokemonProfile.generate(seed: 5, instanceID: id)
        if named { m.names = speciesNames[species].map { [species: $0] } }
        return m
    }

    private func shown(_ species: Int, _ form: String, _ language: AppLanguage, named: Bool = true) -> String {
        let m = mon(species, form, named: named)
        XCTAssertEqual(m.form, PokemonForm(form), "the fixture really has the form")
        return PartyStrip.displayName(for: PartySlot(id: "m", mon: m), language: language)
    }

    private func store(_ state: CompanionState, lineSpecies: Int = 26) throws -> CompanionStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("names155-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = "names155-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
            defaults.removePersistentDomain(forName: suite)
        }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: LineProvider(speciesID: lineSpecies, names: speciesNames[lineSpecies] ?? [:]),
                              clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                              rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    private func assertNoLatin(_ text: String, _ message: String = "", line: UInt = #line) {
        XCTAssertFalse(text.isEmpty, message, line: line)
        XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), "\(message) \(text)", line: line)
    }

    // MARK: AC1 region + species name

    func test_Given_only_English_form_names_When_four_regional_forms_are_shown_in_Korean_Then_region_then_species() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu"])
        try await loadForm(79, "galar", ["en": "Galarian Slowpoke"])
        try await loadForm(58, "hisui", ["en": "Hisuian Growlithe"])
        try await loadForm(194, "paldea", ["en": "Paldean Wooper"])
        XCTAssertEqual(shown(26, "alola", .ko), "알로라 라이츄")
        XCTAssertEqual(shown(79, "galar", .ko), "가라르 야돈")
        XCTAssertEqual(shown(58, "hisui", .ko), "히스이 가디")
        XCTAssertEqual(shown(194, "paldea", .ko), "팔데아 우파")
    }

    func test_Given_only_English_form_names_When_four_regional_forms_are_shown_in_Spanish_Then_species_de_region() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu"])
        try await loadForm(79, "galar", ["en": "Galarian Slowpoke"])
        try await loadForm(58, "hisui", ["en": "Hisuian Growlithe"])
        try await loadForm(194, "paldea", ["en": "Paldean Wooper"])
        XCTAssertEqual(shown(26, "alola", .es), "Raichu de Alola")
        XCTAssertEqual(shown(79, "galar", .es), "Slowpoke de Galar")
        XCTAssertEqual(shown(58, "hisui", .es), "Growlithe de Hisui")
        XCTAssertEqual(shown(194, "paldea", .es), "Wooper de Paldea")
    }

    func test_Given_only_an_English_form_name_When_shown_in_the_other_languages_Then_each_names_species_and_region() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu"])
        XCTAssertEqual(shown(26, "alola", .en), "Alolan Raichu")
        XCTAssertEqual(shown(26, "alola", .de), "Alola-Raichu")
        XCTAssertEqual(shown(26, "alola", .fr).replacingOccurrences(of: "’", with: "'"), "Raichu d'Alola")
        XCTAssertEqual(shown(26, "alola", .pt), "Raichu de Alola")
        let ja = shown(26, "alola", .ja)
        XCTAssertTrue(ja.contains("アローラ") && ja.contains("ライチュウ"), ja)
        XCTAssertFalse(shown(26, "alola", .ru).isEmpty)
    }

    func test_Given_the_three_Paldean_Tauros_breeds_When_shown_Then_region_and_species_stay_and_no_two_read_the_same() async throws {
        for breed in tauros { try await loadForm(128, breed, ["en": "Paldean Tauros \(breed)"]) }
        let ko = tauros.map { shown(128, $0, .ko) }
        let es = tauros.map { shown(128, $0, .es) }
        for text in ko {
            XCTAssertTrue(text.contains("팔데아") && text.contains("켄타로스"), text)
            assertNoLatin(text)
        }
        for text in es { XCTAssertTrue(text.contains("Tauros") && text.contains("de Paldea"), text) }
        XCTAssertEqual(Set(ko).count, 3, "\(ko)")
        XCTAssertEqual(Set(es).count, 3, "\(es)")
    }

    func test_Given_Galarian_Darmanitan_When_shown_in_Korean_Then_region_and_species_and_not_the_plain_name() async throws {
        try await loadForm(555, "galar", ["en": "Galarian Darmanitan Standard Mode"])
        let text = shown(555, "galar", .ko)
        XCTAssertTrue(text.contains("가라르") && text.contains("불비달마"), text)
        assertNoLatin(text)
    }

    func test_Given_own_names_unlike_the_composed_ones_When_shown_Then_they_are_used_as_is() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu", "ko": "지어낸 알로라전기쥐", "es": "Raichu Alolano Propio"])
        try await loadForm(128, "paldea-blaze", ["en": "Paldean Tauros", "ko": "지어낸 불꽃소"])
        for named in [true, false] {
            XCTAssertEqual(shown(26, "alola", .ko, named: named), "지어낸 알로라전기쥐", "species named: \(named)")
            XCTAssertEqual(shown(26, "alola", .es, named: named), "Raichu Alolano Propio", "species named: \(named)")
            XCTAssertEqual(shown(128, "paldea-blaze", .ko, named: named), "지어낸 불꽃소", "species named: \(named)")
        }
    }

    func test_Given_every_regional_form_with_an_English_name_and_a_Korean_species_name_When_asked_in_Korean_Then_no_Latin_letters() async throws {
        var count = 0
        for species in 1...1025 {
            let forms = PokemonForm.regionalForms(speciesID: species)
            var texts: [String] = []
            for form in forms {
                try await loadForm(species, form.rawValue, ["en": "Invented \(species) \(form.rawValue)"])
                let text = PokemonForm.displayName("가상종", speciesID: species, form: form, language: .ko)
                assertNoLatin(text, "#\(species) \(form.rawValue)")
                XCTAssertTrue(text.contains("가상종"), "#\(species) \(form.rawValue) \(text)")
                texts.append(text)
            }
            XCTAssertEqual(Set(texts).count, forms.count, "#\(species) \(texts)")
            count += forms.count
        }
        XCTAssertGreaterThanOrEqual(count, 57)
    }

    // MARK: AC2 move names

    private var moveRows: [HiddenEvolution] {
        (1...1025).flatMap(HiddenEvolutions.edges(from:)).filter { $0.move != nil }
    }

    private func row(_ species: Int) throws -> HiddenEvolution {
        try XCTUnwrap(HiddenEvolutions.edges(from: species).first { $0.move != nil })
    }

    private func withoutLevel(_ text: String) -> String { text.replacingOccurrences(of: "Lv.", with: "") }

    func test_Given_loaded_move_names_unlike_the_own_table_When_three_rows_are_asked_in_Korean_Then_each_shows_its_loaded_name() async throws {
        // Mimic (438), Stomp (762), Taunt (852).
        for (move, name) in [("mimic", "지어낸흉내"), ("stomp", "지어낸밟기"), ("taunt", "지어낸놀림")] {
            await load(PokemonNameResource(kind: .move, name: move), ["en": move, "ko": name])
        }
        for (species, name) in [(438, "지어낸흉내"), (762, "지어낸밟기"), (852, "지어낸놀림")] {
            let text = try row(species).conditionText(.ko)
            XCTAssertTrue(text.contains(name), text)
            assertNoLatin(withoutLevel(text))
        }
    }

    func test_Given_no_loaded_move_names_When_all_move_rows_are_asked_in_Korean_Then_each_move_has_its_own_Korean_name() throws {
        let rows = moveRows
        XCTAssertEqual(rows.count, 13)
        var byMove: [String: String] = [:]
        for row in rows {
            let text = withoutLevel(row.conditionText(.ko))
            assertNoLatin(text, row.move ?? "")
            byMove[try XCTUnwrap(row.move)] = text.replacingOccurrences(of: "[0-9]", with: "", options: .regularExpression)
        }
        XCTAssertEqual(byMove.count, 10)
        XCTAssertEqual(Set(byMove.values).count, 10, "\(byMove)")
    }

    func test_Given_a_loaded_move_without_a_Korean_name_When_asked_in_Korean_Then_there_is_still_no_Latin_name() async throws {
        await load(PokemonNameResource(kind: .move, name: "mimic"), ["en": "Invented Mimic"])
        assertNoLatin(withoutLevel(try row(438).conditionText(.ko)))
    }

    // MARK: AC3 egg

    private func eggName(_ language: AppLanguage) throws -> String {
        var state = CompanionState()
        state.language = language
        state.party = [PartySlot(id: "e", mon: nil)]
        state.representativeID = "e"
        let s = try store(state)
        XCTAssertTrue(s.isEgg, "the fixture really is an egg")
        return s.displayName
    }

    func test_Given_an_egg_representative_When_its_name_is_asked_in_all_languages_Then_it_is_translated() throws {
        var names: [AppLanguage: String] = [:]
        for language in AppLanguage.allCases {
            names[language] = try eggName(language)
            XCTAssertFalse(names[language]!.isEmpty, "\(language)")
        }
        XCTAssertEqual(names.count, 8)
        XCTAssertEqual(Set([names[.ko]!, names[.en]!, names[.ja]!]).count, 3, "\(names)")
        XCTAssertNotEqual(names[.ko], "Token Egg")
        assertNoLatin(names[.ko]!)
    }

    // MARK: AC4 failure paths

    func test_Given_no_species_name_but_loaded_English_names_When_shown_Then_the_English_name() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu"])
        try await loadForm(79, "galar", ["en": "Galarian Slowpoke"])
        for language in [AppLanguage.ko, .es, .de] {
            XCTAssertEqual(shown(26, "alola", language, named: false), "Alolan Raichu", "\(language)")
            XCTAssertEqual(shown(79, "galar", language, named: false), "Galarian Slowpoke", "\(language)")
        }
    }

    func test_Given_nothing_loaded_and_no_species_name_When_shown_in_Korean_Then_not_empty_and_no_region_plus_number() {
        let text = shown(26, "alola", .ko, named: false)
        XCTAssertFalse(text.isEmpty)
        XCTAssertFalse(text.contains("알로라"), text)
    }

    // MARK: AC5 the same name everywhere

    func test_Given_an_Alolan_Raichu_When_home_box_trade_and_Pokedex_name_it_Then_all_read_the_same() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu"])
        var state = CompanionState()
        state.language = .ko
        state.party = [PartySlot(id: "m", mon: mon(26, "alola"))]
        state.representativeID = "m"
        var box = Box()
        box.mons = [mon(26, "alola", id: "b")]
        state.boxes = [box]
        let s = try store(state)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<100 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(s.currentLine)
        XCTAssertEqual(s.displayName, "알로라 라이츄", "home title")
        XCTAssertEqual(HomePartyMenu.lead(store: s).name, "알로라 라이츄", "home lead")
        XCTAssertEqual(BoxGrid.displayName(for: "b", in: s.state, language: .ko), "알로라 라이츄", "box")
        XCTAssertEqual(shown(26, "alola", .ko), "알로라 라이츄", "trade label (PartyStrip)")
        XCTAssertEqual(s.formDisplayName("라이츄", speciesID: 26, form: PokemonForm("alola")), "알로라 라이츄", "Pokédex")
    }

    /// The page opens on the plain Raichu, so the only place that names the Alolan one is the form picker.
    func test_Given_the_Pokedex_form_picker_in_Korean_When_rendered_Then_it_names_the_regional_form_the_same_way() async throws {
        try await loadForm(26, "alola", ["en": "Alolan Raichu"])
        var state = CompanionState()
        state.language = .ko
        let alolan = mon(26, "alola", id: "a")
        state.party = [PartySlot(id: "p", mon: mon(26, "default", id: "p")), PartySlot(id: "a", mon: alolan)]
        state.representativeID = "p"
        let s = try store(state)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for _ in 0..<100 where s.currentLine == nil { try await Task.sleep(for: .milliseconds(20)) }
        let species = try XCTUnwrap(s.formSpecies(speciesID: 26).first { PokemonForm.isDefault($0.form, speciesID: 26) })
        XCTAssertEqual(s.formSpecies(speciesID: 26).count, 2, "both forms are owned, so both labels are drawn in full")

        let sprites = SpriteStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("names155-sprites-\(UUID().uuidString)", isDirectory: true))
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 560)
        let host = NSHostingView(rootView: PokemonDetailView(store: s, species: species, onBack: {}, spriteStore: sprites, facing: .front)
            .frame(width: size.width, height: size.height).background(Color.white).environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 3), pixelsHigh: Int(size.height * 3),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        request.usesLanguageCorrection = false
        let text = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
            .compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        // Vision reads the small "츄" as "쥬" or "주".
        let squeezed = text.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "라이[쥬주]", with: "라이츄", options: .regularExpression)
        XCTAssertTrue(squeezed.contains("라이츄"), "the page really drew the species: \(text)")
        XCTAssertTrue(squeezed.contains("알로라라이츄"), text)
        XCTAssertFalse(text.contains("Alolan"), text)
    }
}
