import XCTest
@testable import PokeTokenBar

private struct OfflineProvider: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

/// Interface these tests fix (implemented in `Sources/PokeTokenBar/Core/DexCells.swift`):
///   enum DexCell: Equatable { case owned(id: Int, collectionID: String, isShiny: Bool); case missing(number: Int)
///                             var number: Int; var collectionID: String? (nil for missing); var isOwned: Bool }
///   enum DexCells { static func page(containing collectionID: String?, in cells: [DexCell], pageSize: Int) -> Int }
///   CompanionStore.dexCells(query:rarity:shinyOnly:region:sort:) -> [DexCell]
@MainActor
final class PokedexAllNumbersScenarioTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func entry(_ id: Int, _ name: String, rarity: Rarity, shiny: Bool = false, form: PokemonForm? = nil) -> DexEntry {
        DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: rarity, caughtAt: now,
                 isShiny: shiny, names: [id: ["en": name]], form: form)
    }

    private func makeStore(_ dex: [DexEntry]) -> CompanionStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dex-all-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        var state = CompanionState()
        state.dex = dex
        state.language = .en
        try? JSONEncoder().encode(state).write(to: url)
        return CompanionStore(provider: OfflineProvider(), clock: { self.now }, fileURL: url, rng: SeededRNG(seed: 42))
    }

    /// #1 Bulbasaur (common), #25 Pikachu (rare, shiny), #152 Chikorita (uncommon).
    private func baseStore(extra: [DexEntry] = []) -> CompanionStore {
        makeStore([entry(1, "Bulbasaur", rarity: .common),
                   entry(25, "Pikachu", rarity: .rare, shiny: true),
                   entry(152, "Chikorita", rarity: .uncommon)] + extra)
    }

    private var unownForms: [DexEntry] {
        [entry(201, "Unown", rarity: .legendary, form: .b), entry(201, "Unown", rarity: .legendary, form: .q)]
    }

    private func numbers(_ cells: [DexCell]) -> [Int] { cells.map(\.number) }
    private func ownedNumbers(_ cells: [DexCell]) -> [Int] { cells.filter(\.isOwned).map(\.number) }

    // MARK: AC1

    func test_GivenOwned1And25ShinyAnd152_WhenNoFilter_ThenAll649CellsInOrderWithOwnedAndMissingMarked() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells.count, 649)
        XCTAssertEqual(numbers(cells), Array(1...649))
        XCTAssertEqual(cells[0], .owned(id: 1, collectionID: "1", isShiny: false))
        XCTAssertEqual(cells[1], .missing(number: 2))
        XCTAssertEqual(cells[24], .owned(id: 25, collectionID: "25", isShiny: true))
        XCTAssertEqual(cells[151], .owned(id: 152, collectionID: "152", isShiny: false))
        XCTAssertEqual(cells[648], .missing(number: 649))
        XCTAssertEqual(ownedNumbers(cells), [1, 25, 152])
    }

    // MARK: AC2

    func test_GivenSameOwnedPlusTwoUnownForms_WhenReadingHeaderCount_ThenOwned4OfTotal649() {
        let progress = baseStore(extra: unownForms).nationalDexProgress
        XCTAssertEqual(progress.owned, 4)
        XCTAssertEqual(progress.total, 649)
    }

    // MARK: AC3

    func test_GivenSameOwned_WhenJohtoChosen_Then100CellsFrom152To251OwnedThenMissing153() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: .johto, sort: .numberAsc)
        XCTAssertEqual(numbers(cells), Array(152...251))
        XCTAssertEqual(cells[0], .owned(id: 152, collectionID: "152", isShiny: false))
        XCTAssertEqual(cells[1], .missing(number: 153))
        XCTAssertEqual(ownedNumbers(cells), [152])
    }

    func test_GivenSameOwned_WhenKantoChosen_ThenCells1To151WithBoundary152Excluded() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: .kanto, sort: .numberAsc)
        XCTAssertEqual(numbers(cells), Array(1...151))
        XCTAssertEqual(ownedNumbers(cells), [1, 25])
    }

    func test_GivenOwned251And252_WhenJohtoChosen_Then251InAnd252Out() {
        let store = makeStore([entry(251, "Celebi", rarity: .legendary), entry(252, "Treecko", rarity: .common)])
        let cells = store.dexCells(query: "", rarity: nil, shinyOnly: false, region: .johto, sort: .numberAsc)
        XCTAssertEqual(cells.last, .owned(id: 251, collectionID: "251", isShiny: false))
        XCTAssertEqual(cells.count, 100)
    }

    // MARK: AC4

    func test_GivenSameOwned_WhenSearching2_ThenEveryNumberContaining2AppearsOwnedOrMissing() {
        // Current rule (DexSearchMatcher): number == 2, or "#n" contains the query text.
        let cells = baseStore().dexCells(query: "2", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        let expected = (1...649).filter { String($0).contains("2") }
        XCTAssertEqual(numbers(cells), expected)
        XCTAssertTrue(cells.contains(.missing(number: 2)))
        XCTAssertEqual(ownedNumbers(cells), [25, 152])
    }

    func test_GivenSameOwned_WhenSearchingHash2_ThenMissing2Shown() {
        let cells = baseStore().dexCells(query: "#2", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertTrue(cells.contains(.missing(number: 2)))
    }

    func test_GivenSameOwned_WhenSearchingPika_ThenOnlyOwned25() {
        let cells = baseStore().dexCells(query: "pika", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells, [.owned(id: 25, collectionID: "25", isShiny: true)])
    }

    func test_GivenSameOwned_WhenSearchingNameOfUnownedSpecies_ThenNothing() {
        let cells = baseStore().dexCells(query: "eevee", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertTrue(cells.isEmpty)
    }

    func test_GivenSameOwned_WhenShinyOnly_ThenOnlyOwned25() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: true, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells, [.owned(id: 25, collectionID: "25", isShiny: true)])
    }

    func test_GivenSameOwned_WhenRarityFilterIsThatOfNo1_ThenOnlyOwnedOfThatRarityAndNoMissing() {
        let cells = baseStore().dexCells(query: "", rarity: .common, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells, [.owned(id: 1, collectionID: "1", isShiny: false)])
        let uncommon = baseStore().dexCells(query: "", rarity: .uncommon, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(uncommon, [.owned(id: 152, collectionID: "152", isShiny: false)])
    }

    // MARK: AC5

    func test_GivenSameOwned_WhenNumberDescending_ThenMissing649FirstAndOwned1Last() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberDesc)
        XCTAssertEqual(numbers(cells), Array((1...649).reversed()))
        XCTAssertEqual(cells.first, .missing(number: 649))
        XCTAssertEqual(cells.last, .owned(id: 1, collectionID: "1", isShiny: false))
    }

    func test_GivenSameOwned_WhenNameAscending_ThenOwnedByNameThenMissingByNumber() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .nameAsc)
        XCTAssertEqual(cells.count, 649)
        XCTAssertEqual(numbers(Array(cells.prefix(3))), [1, 152, 25])   // Bulbasaur, Chikorita, Pikachu
        XCTAssertEqual(cells[3], .missing(number: 2))
        XCTAssertEqual(numbers(Array(cells.dropFirst(3))), (1...649).filter { ![1, 25, 152].contains($0) })
    }

    func test_GivenSameOwned_WhenNameDescending_ThenOwnedReverseNameThenMissingByNumber() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .nameDesc)
        XCTAssertEqual(numbers(Array(cells.prefix(3))), [25, 152, 1])
        XCTAssertEqual(cells[3], .missing(number: 2))
    }

    func test_GivenOwnedOfDistinctRarities_WhenRaritySort_ThenOwnedByRarityDescThenMissingByNumber() {
        let cells = baseStore(extra: unownForms).dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .rarityDesc)
        XCTAssertEqual(numbers(Array(cells.prefix(4))), [201, 25, 152, 1])   // legendary, rare, uncommon, common
        XCTAssertEqual(cells[4], .missing(number: 2))
        XCTAssertEqual(numbers(Array(cells.dropFirst(4))), (1...649).filter { ![1, 25, 152, 201].contains($0) })
    }

    // MARK: AC6

    func test_GivenSameOwned_WhenLookingUpMissing2_ThenNoLinkTargetAndMissingCellHasNoCollectionID() {
        let store = baseStore()
        XCTAssertNil(store.dexLinkTargets[2], "Home sprite links never target a species that is not owned")
        let cells = store.dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertNil(cells[1].collectionID, "a missing cell has nothing to open")
        XCTAssertEqual(cells[0].collectionID, "1")
        XCTAssertNil(PopoverNavigation().dexDetailCollectionID, "no detail is open unless a collectionID was given")
    }

    func test_GivenFullCellList_WhenAskingPageOf152_ThenZeroBasedPage9() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(DexCells.page(containing: "152", in: cells, pageSize: 16), 9)
        XCTAssertEqual(DexCells.page(containing: "25", in: cells, pageSize: 16), 1)
        XCTAssertEqual(DexCells.page(containing: "1", in: cells, pageSize: 16), 0)
        XCTAssertEqual(DexCells.page(containing: nil, in: cells, pageSize: 16), 0)
    }

    func test_GivenJohtoFilter_WhenAskingPageOf152_ThenPage0BecauseItIsTheFirstCell() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: .johto, sort: .numberAsc)
        XCTAssertEqual(DexCells.page(containing: "152", in: cells, pageSize: 16), 0)
    }

    func test_GivenCellListWithout25_WhenAskingPageOf25_ThenPage0() {
        let cells = baseStore().dexCells(query: "", rarity: nil, shinyOnly: false, region: .johto, sort: .numberAsc)
        XCTAssertEqual(DexCells.page(containing: "25", in: cells, pageSize: 16), 0)
    }

    // MARK: AC7 (failure path)

    func test_GivenOwned1AndOutOfRange862AndTwoUnownForms_WhenNoFilter_Then650CellsOneUnownCellAnd862Last() {
        let store = makeStore([entry(1, "Bulbasaur", rarity: .common),
                               entry(862, "Obstagoon", rarity: .rare)] + unownForms)
        let cells = store.dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells.count, 650)
        XCTAssertEqual(cells.filter { $0.number == 201 }.count, 1)
        XCTAssertEqual(cells.last, .owned(id: 862, collectionID: "862", isShiny: false))
        XCTAssertEqual(Set(numbers(cells)).count, 650, "one cell per number")
        XCTAssertEqual(numbers(Array(cells.dropLast())), Array(1...649))
    }

    func test_GivenOwned862_WhenNumberDescending_ThenItIsFirstFollowedBy649() {
        let store = makeStore([entry(862, "Obstagoon", rarity: .rare)])
        let cells = store.dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberDesc)
        XCTAssertEqual(numbers(Array(cells.prefix(2))), [862, 649])
        XCTAssertEqual(cells.count, 650)
    }

    func test_GivenOwned862_WhenRegionChosenOrSearchedByItsNumber_ThenHiddenByRegionAndFoundBySearch() {
        let store = makeStore([entry(862, "Obstagoon", rarity: .rare)])
        for region in PokedexRegion.allCases {
            let cells = store.dexCells(query: "", rarity: nil, shinyOnly: false, region: region, sort: .numberAsc)
            XCTAssertFalse(numbers(cells).contains(862), "\(region) range is 1...649 only")
        }
        let found = store.dexCells(query: "862", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(found, [.owned(id: 862, collectionID: "862", isShiny: false)])
    }

    func test_GivenNothingOwned_WhenNoFilter_ThenAll649CellsAreMissing() {
        let cells = makeStore([]).dexCells(query: "", rarity: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells.count, 649)
        XCTAssertTrue(cells.allSatisfy { !$0.isOwned })
    }
}
