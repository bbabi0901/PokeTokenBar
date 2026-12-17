import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

private struct OfflineProvider: PokeProviding, PokemonDetailProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails { throw URLError(.notConnectedToInternet) }
}

/// Answers per (type, language): "<lang>:<type>". Records every request.
private final class RecordingNames: PokemonNameProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [PokemonNameResource] = []
    var requested: [PokemonNameResource] { lock.withLock { seen } }
    func names(for resource: PokemonNameResource) async throws -> [String: String] {
        lock.withLock { seen.append(resource) }
        return Dictionary(uniqueKeysWithValues: AppLanguage.allCases.map { lang in
            (lang.apiCodes[0], "\(lang.rawValue):\(resource.name)")
        })
    }
}

/// Interface these tests fix (implemented in Core/ — a data-only table file plus CompanionStore):
///   enum SpeciesTypes {
///       static let table: [Int: [PokemonType]]                       // #1...1025, 1-2 types each, API order (first, second)
///       static func types(of number: Int) -> [PokemonType]           // [] when the number is not in the table
///   }
///   CompanionStore.dexCells(query:ownership:type:shinyOnly:region:sort:typeTable:) -> [DexCell]
///       // type: PokemonType? (nil = all types); typeTable defaults to SpeciesTypes.table (injectable for failure paths)
///       // a number missing from the table never matches a non-nil type; type == nil ignores the table
///   PopoverNavigation.dexType: PokemonType?                          // default nil, read/write
///   PopoverNavigation.resetDexFilters()                              // also dexType = nil
///   PopoverNavigation: dexType = nil when tab leaves .collection, showSettings / showingRecap becomes true, reset()
///   CollectionView passes navigation.dexType to dexCells (the toolbar menu lists PokemonType.allCases).
/// Expected values below were counted from PokeAPI type/1..18 for the #1...649 base forms (not read at test time); #650...1025 are covered in SpeciesRange1025ScenarioTests.
/// The Gen 1-5 expectations below therefore look only at numbers <= 649 (`gen1to5`).
@MainActor
final class PokedexTypeFilterScenarioTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func entry(_ id: Int, _ name: String, shiny: Bool = false) -> DexEntry {
        DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common, caughtAt: now,
                 isShiny: shiny, names: [id: ["en": name]], form: nil)
    }

    private func makeStore(_ dex: [DexEntry]) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dex-type-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        var state = CompanionState()
        state.dex = dex
        state.language = .en
        try? JSONEncoder().encode(state).write(to: url)
        return CompanionStore(provider: OfflineProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 42))
    }

    /// #4 Charmander (fire) and #7 Squirtle (water).
    private func fireAndWater() -> CompanionStore { makeStore([entry(4, "Charmander"), entry(7, "Squirtle")]) }

    private func cells(_ store: CompanionStore, query: String = "", ownership: DexOwnership = .all, type: PokemonType?,
                       shinyOnly: Bool = false, region: PokedexRegion? = nil,
                       sort: CompanionStore.DexSortOption = .numberAsc,
                       table: [Int: [PokemonType]]? = nil) -> [DexCell] {
        if let table {
            return store.dexCells(query: query, ownership: ownership, type: type, shinyOnly: shinyOnly,
                                  region: region, sort: sort, typeTable: table)
        }
        return store.dexCells(query: query, ownership: ownership, type: type, shinyOnly: shinyOnly,
                              region: region, sort: sort)
    }

    private func numbers(_ cells: [DexCell]) -> [Int] { cells.map(\.number) }
    /// Numbers of #1...649 only: the expected lists below were counted for Gen 1-5.
    private func gen1to5(_ cells: [DexCell]) -> [Int] { cells.map(\.number).filter { $0 <= 649 } }

    private let fire: [Int] = [4, 5, 6, 37, 38, 58, 59, 77, 78, 126, 136, 146, 155, 156, 157, 218, 219, 228, 229, 240,
                               244, 250, 255, 256, 257, 322, 323, 324, 390, 391, 392, 467, 485, 494, 498, 499, 500,
                               513, 514, 554, 555, 607, 608, 609, 631, 636, 637, 643]

    // MARK: AC1

    func test_GivenTypeTable_WhenReadingSampleSpecies_ThenTheirTypesMatchInApiOrder() {
        let samples: [(Int, [PokemonType])] = [
            (1, [.grass, .poison]), (2, [.grass, .poison]), (4, [.fire]), (6, [.fire, .flying]), (7, [.water]),
            (25, [.electric]), (35, [.fairy]), (39, [.normal, .fairy]), (151, [.psychic]), (152, [.grass]),
            (251, [.psychic, .grass]), (252, [.grass]), (493, [.normal]), (494, [.psychic, .fire]),
            (649, [.bug, .steel]),
        ]
        for (number, types) in samples {
            XCTAssertEqual(SpeciesTypes.types(of: number), types, "#\(number)")
        }
    }

    func test_GivenTypeTable_WhenReadingAll1025_ThenEachHasOneOrTwoDistinctKnownTypes() {
        for number in 1...1025 {
            let types = SpeciesTypes.types(of: number)
            XCTAssertTrue((1...2).contains(types.count), "#\(number) has \(types.count) types")
            XCTAssertEqual(Set(types).count, types.count, "#\(number) repeats a type")
            XCTAssertTrue(types.allSatisfy { PokemonType.allCases.contains($0) })
        }
        XCTAssertEqual(SpeciesTypes.table.count, 1025)
        XCTAssertEqual((1...649).filter { SpeciesTypes.types(of: $0).count == 1 }.count, 340)
        XCTAssertEqual((1...649).reduce(0) { $0 + SpeciesTypes.types(of: $1).count }, 958)
    }

    func test_GivenTypeTable_WhenReadingNumbersOutsideTheTable_ThenEmpty() {
        for number in [0, -1, 1026, 2000] { XCTAssertEqual(SpeciesTypes.types(of: number), [], "#\(number)") }
    }

    // MARK: AC2

    func test_GivenOwned4And7_WhenTypeFire_ThenOwned4ThenMissing5And6AndNo7AndCountIs48() {
        let result = cells(fireAndWater(), type: .fire)
        XCTAssertEqual(result.first, .owned(id: 4, collectionID: "4", isShiny: false))
        XCTAssertEqual(Array(result.dropFirst().prefix(2)), [.missing(number: 5), .missing(number: 6)])
        XCTAssertEqual(gen1to5(result), fire)
        XCTAssertFalse(numbers(result).contains(7))
    }

    func test_GivenNothingOwned_WhenEachTypeIsPicked_ThenMissingCellCountEqualsSpeciesCountOfThatType() {
        let expected: [PokemonType: Int] = [
            .normal: 89, .fire: 48, .water: 109, .electric: 39, .grass: 75, .ice: 29, .fighting: 40, .poison: 57,
            .ground: 58, .flying: 82, .psychic: 68, .bug: 63, .rock: 47, .ghost: 27, .dragon: 29, .dark: 39,
            .steel: 37, .fairy: 22,
        ]
        let store = makeStore([])
        for type in PokemonType.allCases {
            let result = cells(store, type: type)
            XCTAssertEqual(gen1to5(result).count, expected[type], "\(type)")
            XCTAssertTrue(result.allSatisfy { !$0.isOwned })
        }
    }

    func test_GivenOwned6FireFlying_WhenTypeFlying_ThenOwned6IsThereViaItsSecondType() {
        let result = cells(makeStore([entry(6, "Charizard")]), type: .flying, region: .kanto)
        XCTAssertEqual(result.first, .owned(id: 6, collectionID: "6", isShiny: false))
        XCTAssertEqual(result.count, 19)
        let missingFlying = cells(fireAndWater(), type: .flying)
        XCTAssertTrue(missingFlying.contains(.missing(number: 6)))
    }

    func test_GivenOwned228DarkFire_WhenTypeFireAndTypeDark_ThenBothFindItAsFirstOrSecondType() {
        let store = makeStore([entry(228, "Houndoom")])
        XCTAssertTrue(cells(store, type: .fire).contains(.owned(id: 228, collectionID: "228", isShiny: false)))
        XCTAssertTrue(cells(store, type: .dark).contains(.owned(id: 228, collectionID: "228", isShiny: false)))
        XCTAssertFalse(numbers(cells(store, type: .water)).contains(228))
    }

    func test_GivenOwned25SingleTypeElectric_WhenTypeElectricAndFlying_ThenIn25OnlyForElectric() {
        let store = makeStore([entry(25, "Pikachu")])
        XCTAssertTrue(cells(store, type: .electric).contains(.owned(id: 25, collectionID: "25", isShiny: false)))
        XCTAssertFalse(numbers(cells(store, type: .flying)).contains(25))
    }

    func test_GivenOwned4And7_WhenTypeNil_ThenSameAsAll1025Cells() {
        let store = fireAndWater()
        let result = cells(store, type: nil)
        XCTAssertEqual(numbers(result), Array(1...1025))
        XCTAssertEqual(result.filter(\.isOwned).map(\.number), [4, 7])
    }

    // MARK: AC3

    func test_GivenOwned4And7_WhenFireAndKanto_ThenOnlyKantoFireSpecies() {
        XCTAssertEqual(numbers(cells(fireAndWater(), type: .fire, region: .kanto)),
                       [4, 5, 6, 37, 38, 58, 59, 77, 78, 126, 136, 146])
        XCTAssertEqual(numbers(cells(fireAndWater(), type: .fire, region: .johto)),
                       [155, 156, 157, 218, 219, 228, 229, 240, 244, 250])
    }

    func test_GivenOwned4And7_WhenFireAndOwned_ThenOnly4() {
        XCTAssertEqual(cells(fireAndWater(), ownership: .owned, type: .fire),
                       [.owned(id: 4, collectionID: "4", isShiny: false)])
    }

    func test_GivenOwned4And7_WhenFireAndMissing_ThenNo4And47Cells() {
        let result = cells(fireAndWater(), ownership: .missing, type: .fire)
        XCTAssertEqual(gen1to5(result), fire.filter { $0 != 4 })
        XCTAssertTrue(result.allSatisfy { !$0.isOwned })
    }

    func test_GivenOwned4And7_WhenFireAndSearchHash5_ThenOnlyFireSpeciesWhoseNumberContains5() {
        XCTAssertEqual(gen1to5(cells(fireAndWater(), query: "#5", type: .fire)), [5, 58, 59, 500, 513, 514, 554, 555])
    }

    func test_GivenOwned4And7_WhenFireAndNameSearchCharm_ThenOnlyOwned4() {
        XCTAssertEqual(cells(fireAndWater(), query: "charm", type: .fire),
                       [.owned(id: 4, collectionID: "4", isShiny: false)])
    }

    func test_GivenOwned4And7NoneShiny_WhenFireAndShinyOnly_ThenNoCells() {
        XCTAssertTrue(cells(fireAndWater(), type: .fire, shinyOnly: true).isEmpty)
    }

    func test_GivenOwned4ShinyAnd7Plain_WhenFireAndShinyOnly_ThenOnlyShiny4() {
        let store = makeStore([entry(4, "Charmander", shiny: true), entry(7, "Squirtle")])
        XCTAssertEqual(cells(store, type: .fire, shinyOnly: true), [.owned(id: 4, collectionID: "4", isShiny: true)])
    }

    func test_GivenOwned4And7_WhenFireAndNumberDescending_ThenGen1to5PartEndsAt643AndLastIsOwned4() {
        let result = cells(fireAndWater(), type: .fire, sort: .numberDesc)
        XCTAssertEqual(gen1to5(result), fire.reversed())
        XCTAssertEqual(result.last, .owned(id: 4, collectionID: "4", isShiny: false))
    }

    // MARK: AC4 (out of table)

    func test_GivenOwned4And1026_WhenAnyTypePicked_Then1026IsNotThere() {
        let store = makeStore([entry(4, "Charmander"), entry(1026, "Obstagoon")])
        for type in PokemonType.allCases {
            XCTAssertFalse(numbers(cells(store, type: type)).contains(1026), "\(type)")
            XCTAssertFalse(numbers(cells(store, ownership: .owned, type: type)).contains(1026), "\(type)")
        }
    }

    func test_GivenOwned4And1026_WhenTypeNil_Then1026IsLastCell() {
        let result = cells(makeStore([entry(4, "Charmander"), entry(1026, "Obstagoon")]), type: nil)
        XCTAssertEqual(result.count, 1026)
        XCTAssertEqual(result.last, .owned(id: 1026, collectionID: "1026", isShiny: false))
    }

    // MARK: AC5 (lifetime on PopoverNavigation)

    func test_GivenNewNavigation_WhenReadingType_ThenNil() {
        XCTAssertNil(PopoverNavigation().dexType)
    }

    func test_GivenTypeFire_WhenResetDexFilters_ThenNilAndOtherFiltersAlsoReset() {
        let navigation = PopoverNavigation()
        navigation.dexType = .fire
        navigation.dexOwnership = .missing
        navigation.dexRegion = .johto
        navigation.resetDexFilters()
        XCTAssertNil(navigation.dexType)
        XCTAssertEqual(navigation.dexOwnership, .all)
        XCTAssertNil(navigation.dexRegion)
    }

    func test_GivenTypeFire_WhenTabChangesToHome_ThenNil() {
        let navigation = PopoverNavigation()
        navigation.tab = .collection
        navigation.dexType = .fire
        navigation.tab = .home
        XCTAssertNil(navigation.dexType)
    }

    func test_GivenTypeWater_WhenSettingsOpened_ThenNil() {
        let navigation = PopoverNavigation()
        navigation.dexType = .water
        navigation.showSettings = true
        XCTAssertNil(navigation.dexType)
    }

    func test_GivenTypeGhost_WhenRecapOpened_ThenNil() {
        let navigation = PopoverNavigation()
        navigation.dexType = .ghost
        navigation.showingRecap = true
        XCTAssertNil(navigation.dexType)
    }

    func test_GivenTypeFairy_WhenNavigationReset_ThenNil() {
        let navigation = PopoverNavigation()
        navigation.dexType = .fairy
        navigation.reset()
        XCTAssertNil(navigation.dexType)
    }

    func test_GivenTypeFire_WhenGoingToTheBoxTabAndBack_ThenNil() {
        let navigation = PopoverNavigation()
        navigation.tab = .collection
        navigation.dexType = .fire
        navigation.tab = .box
        XCTAssertNil(navigation.dexType)
        navigation.tab = .collection
        XCTAssertNil(navigation.dexType)
    }

    func test_GivenTypeSteel_WhenDetailOpenedAndClosed_ThenStillSteel() {
        let navigation = PopoverNavigation()
        navigation.tab = .collection
        navigation.dexType = .steel
        navigation.dexDetailCollectionID = "4"
        navigation.dexDetailCollectionID = nil
        XCTAssertEqual(navigation.dexType, .steel)
    }

    // MARK: AC6 (menu list and names)

    func test_GivenPokemonTypeCases_WhenListingMenuEntries_ThenEighteenInBadgeOrder() {
        XCTAssertEqual(PokemonType.allCases.map(\.rawValue),
                       ["normal", "fire", "water", "electric", "grass", "ice", "fighting", "poison", "ground",
                        "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel", "fairy"])
    }

    /// The badge name is network data (PokeAPI `type/<name>` via `PokemonNameLabel(.type, name, language:)`), not a
    /// static table. The menu must resolve each entry the same way, so this checks the shared resolution per language.
    func test_GivenEightLanguages_WhenResolvingEachTypeNameLikeABadge_ThenEighteenDistinctNonEmptyNamesPerLanguage() async {
        let provider = RecordingNames()
        let store = PokemonNameDisplayStore()
        for type in PokemonType.allCases {
            _ = await store.load(.init(kind: .type, name: type.rawValue), provider: provider)
        }
        XCTAssertEqual(Set(provider.requested.map(\.name)), Set(PokemonType.allCases.map(\.rawValue)))
        for language in AppLanguage.allCases {
            let names = PokemonType.allCases.map { type -> String in
                let item = PokemonNameItem(resource: .init(kind: .type, name: type.rawValue))
                return PokemonNameText(items: [item], language: language, names: store.names).text
            }
            XCTAssertEqual(names.count, 18)
            XCTAssertTrue(names.allSatisfy { !$0.isEmpty }, "\(language)")
            XCTAssertEqual(Set(names).count, 18, "\(language)")
            XCTAssertEqual(names[1], "\(language.rawValue):fire", "\(language)")
        }
    }

    // MARK: AC6 (type menu names)
    // Interface fixed here: SpeciesTypes.menuName(of: PokemonType, language: AppLanguage) -> String
    // (what the menu resolves: the bundled table for the app language, English when it has none).

    /// Literal expectations (ko, en, ja, es, fr, de); pt and ru have no bundled names.
    private static let menuTable: [PokemonType: [AppLanguage: String]] = {
        let rows: [(PokemonType, [String])] = [
            (.normal, ["노말", "Normal", "ノーマル", "Normal", "Normal", "Normal"]),
            (.fire, ["불꽃", "Fire", "ほのお", "Fuego", "Feu", "Feuer"]),
            (.water, ["물", "Water", "みず", "Agua", "Eau", "Wasser"]),
            (.electric, ["전기", "Electric", "でんき", "Eléctrico", "Électrik", "Elektro"]),
            (.grass, ["풀", "Grass", "くさ", "Planta", "Plante", "Pflanze"]),
            (.ice, ["얼음", "Ice", "こおり", "Hielo", "Glace", "Eis"]),
            (.fighting, ["격투", "Fighting", "かくとう", "Lucha", "Combat", "Kampf"]),
            (.poison, ["독", "Poison", "どく", "Veneno", "Poison", "Gift"]),
            (.ground, ["땅", "Ground", "じめん", "Tierra", "Sol", "Boden"]),
            (.flying, ["비행", "Flying", "ひこう", "Volador", "Vol", "Flug"]),
            (.psychic, ["에스퍼", "Psychic", "エスパー", "Psíquico", "Psy", "Psycho"]),
            (.bug, ["벌레", "Bug", "むし", "Bicho", "Insecte", "Käfer"]),
            (.rock, ["바위", "Rock", "いわ", "Roca", "Roche", "Gestein"]),
            (.ghost, ["고스트", "Ghost", "ゴースト", "Fantasma", "Spectre", "Geist"]),
            (.dragon, ["드래곤", "Dragon", "ドラゴン", "Dragón", "Dragon", "Drache"]),
            (.dark, ["악", "Dark", "あく", "Siniestro", "Ténèbres", "Unlicht"]),
            (.steel, ["강철", "Steel", "はがね", "Acero", "Acier", "Stahl"]),
            (.fairy, ["페어리", "Fairy", "フェアリー", "Hada", "Fée", "Fee"]),
        ]
        let langs: [AppLanguage] = [.ko, .en, .ja, .es, .fr, .de]
        return Dictionary(uniqueKeysWithValues: rows.map { type, names in
            (type, Dictionary(uniqueKeysWithValues: zip(langs, names).map { ($0, $1) }))
        })
    }()

    func test_GivenEighteenTypesAndSixBundledLanguages_WhenNamingMenuItems_ThenEachMatchesTheLiteralTable() {
        XCTAssertEqual(Self.menuTable.count, 18)
        for type in PokemonType.allCases {
            for (language, expected) in Self.menuTable[type] ?? [:] {
                XCTAssertEqual(SpeciesTypes.menuName(of: type, language: language), expected, "\(type) \(language)")
            }
        }
    }

    func test_GivenKoreanAndJapanese_WhenNamingWaterAndFire_ThenKoreanWaterIsMulAndJapaneseIsKana() {
        XCTAssertEqual(SpeciesTypes.menuName(of: .water, language: .ko), "물")
        XCTAssertEqual(SpeciesTypes.menuName(of: .fire, language: .ko), "불꽃")
        XCTAssertEqual(SpeciesTypes.menuName(of: .water, language: .ja), "みず")
        XCTAssertEqual(SpeciesTypes.menuName(of: .psychic, language: .ja), "エスパー")
    }

    func test_GivenPortugueseOrRussianWithoutBundledNames_WhenNamingMenuItems_ThenEnglishLikeTheBadge() {
        for type in PokemonType.allCases {
            for language in [AppLanguage.pt, .ru] {
                XCTAssertEqual(SpeciesTypes.menuName(of: type, language: language), Self.menuTable[type]?[.en], "\(type) \(language)")
            }
        }
    }

    // MARK: AC7 (failure path: injected tables)

    func test_GivenEmptyTable_WhenFirePicked_ThenNoCells() {
        XCTAssertTrue(cells(fireAndWater(), type: .fire, table: [:]).isEmpty)
        XCTAssertTrue(cells(fireAndWater(), ownership: .owned, type: .fire, table: [:]).isEmpty)
    }

    func test_GivenEmptyTable_WhenTypeNil_Then1025CellsAsUsual() {
        let result = cells(fireAndWater(), type: nil, table: [:])
        XCTAssertEqual(numbers(result), Array(1...1025))
        XCTAssertEqual(result.filter(\.isOwned).map(\.number), [4, 7])
    }

    func test_GivenTableWithOnly4_WhenFireAndOwned4_ThenOneOwnedCell() {
        XCTAssertEqual(cells(fireAndWater(), type: .fire, table: [4: [.fire]]),
                       [.owned(id: 4, collectionID: "4", isShiny: false)])
    }

    func test_GivenTableWithOnly4_WhenFireAndNothingOwned_ThenOneMissingCell() {
        XCTAssertEqual(cells(makeStore([]), type: .fire, table: [4: [.fire]]), [.missing(number: 4)])
    }

    func test_GivenTableWithOnly4_WhenWaterPicked_ThenNo7EvenThoughOwnedAndNoCrash() {
        XCTAssertTrue(cells(fireAndWater(), type: .water, table: [4: [.fire]]).isEmpty)
    }

    func test_GivenTableWithEmptyTypeListFor4_WhenFirePicked_ThenNo4() {
        XCTAssertTrue(cells(fireAndWater(), type: .fire, table: [4: []]).isEmpty)
    }

    // MARK: Rendered collection (the view uses the verdict)

    func test_GivenOwned4And7_WhenRenderedThenTypeFireThenNil_ThenCharmanderStaysSquirtleGoesAndComesBack() async throws {
        let (root, navigation) = try mount(dex: [entry(4, "Charmander"), entry(7, "Squirtle")])
        try await waitUntil("unfiltered: Charmander and Squirtle", in: root) {
            $0.shows("Charmander") && $0.shows("Squirtle")
        }

        navigation.dexType = .fire
        try await waitUntil("fire: Charmander and #37 on page 1, no Squirtle", in: root) {
            $0.shows("Charmander") && $0.showsTop("#37") && !$0.contains("Squirtle")
        }

        navigation.dexType = nil
        try await waitUntil("all types: both names again, no #37 on page 1", in: root) {
            $0.shows("Charmander") && $0.shows("Squirtle") && !$0.showsTop("#37")
        }
    }

    // MARK: Hosting and OCR

    private func mount(dex: [DexEntry]) throws -> (NSView, PopoverNavigation) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dex-type-view-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        var state = CompanionState()
        state.language = .en
        state.dex = dex
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: OfflineProvider(), fileURL: file)
        let spriteDir = FileManager.default.temporaryDirectory.appendingPathComponent("dex-type-sprites-\(UUID())")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: spriteDir) }
        for number in Array(1...40) + [58, 59, 77, 78, 126, 136, 146, 155, 156, 157, 218] {
            try Data("not a png".utf8).write(to: spriteDir.appendingPathComponent(
                SpriteStore.cacheKey(speciesID: number, animated: false, shiny: false) + ".png"))
        }
        let navigation = PopoverNavigation()
        navigation.tab = .collection

        let size = NSSize(width: PopoverMetrics.contentWidth, height: 520)
        let hosting = NSHostingView(rootView: CollectionView(store: store, navigation: navigation, spriteStore: SpriteStore(directory: spriteDir))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .environment(\.colorScheme, .light))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.orderFront(nil)
        addTeardownBlock { @MainActor in
            window.close()
            SpriteLoader.imageCache.removeAllObjects()
        }
        return (hosting, navigation)
    }

    private struct Seen {
        let readings: [[String]]
        func contains(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").contains(text) } }
        }
        func shows(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "") == text } }
        }
        /// Only each observation's first candidate: lower candidates are partial misreads, so absence checks of
        /// short numbers must not look at them.
        func showsTop(_ text: String) -> Bool {
            readings.contains { $0.first?.replacingOccurrences(of: " ", with: "") == text }
        }
    }

    private func read(_ host: NSView) throws -> Seen {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: XCTUnwrap(bitmap.cgImage))
        return Seen(readings: results.map { $0.topCandidates(10).map(\.string) })
    }

    private func waitUntil(_ what: String, in host: NSView, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: (Seen) -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        var seen = Seen(readings: [])
        repeat {
            seen = try read(host)
            if condition(seen) { return }
            try await Task.sleep(for: .milliseconds(50))
        } while ContinuousClock.now < deadline
        XCTFail("Timed out waiting for: \(what). Seen: \(seen.readings)", file: file, line: line)
    }
}
