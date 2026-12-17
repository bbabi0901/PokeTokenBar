import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #40 (the Pokédex detail shows the Pokédex entry text instead of the move list, D34).
//
// Interface these tests build to (none of it exists yet):
//   Core/PokedexEntryText.swift
//     struct FlavorText: Codable, Sendable, Equatable { let language: String; let text: String
//                                                       init(language: String, text: String) }
//       // one PokéAPI flavor_text_entries row; the API's order is kept (later = more recent version)
//     protocol PokedexEntryProviding: Sendable { func pokedexEntries(speciesID: Int) async throws -> [FlavorText] }
//       // PokeAPIClient conforms (GET pokemon-species/{id}, flavor_text_entries -> language.name + flavor_text)
//     enum PokedexEntryText {
//         static func pick(_ entries: [FlavorText], language: AppLanguage) -> String?   // raw text of the chosen row
//         static func clean(_ raw: String) -> String                                    // one readable line
//         static func rows(fromSpeciesJSON data: Data) throws -> [FlavorText]          // pure map of a pokemon-species
//                                                                                       // response; PokeAPIClient calls it
//     }
//     enum PokedexEntryState: Equatable { case loading, text(String), none, failed }
//   CompanionStore (Core/CompanionStore.swift)
//     init(..., pokedexEntryProvider: (any PokedexEntryProviding)? = nil,
//          pokedexEntryDirectory: URL? = nil)   // nil provider -> `provider as? PokedexEntryProviding`;
//                                               // nil directory -> AppStatePaths.directory()/pokedex-entries-v1
//     func loadPokedexEntry(speciesID: Int) async        // memory -> disk (<dir>/<id>.json, the entries) -> provider;
//                                                         // called by the view's .task AND by the retry button
//     func pokedexEntryText(speciesID: Int) -> String?    // pick(current language) then clean; nil until loaded
//     func pokedexEntryState(speciesID: Int) -> PokedexEntryState
//         // before any load .loading; text .text(cleaned); loaded without usable text (provider [] or no usable
//         // language) .none, not failed, not requested again; provider threw .failed; after a successful retry .text
//   Picker: language codes are compared normalized with PokemonNameLocalization.languageCode (the API sends
//   "ja-Hrkt" / "pt-BR", AppLanguage.apiCodes holds "ja-hrkt" / "pt-br").
//     var failedPokedexEntryIDs: Set<Int>                 // observable; failures are never cached or written to disk
//   Localization (store.l): pokedexEntryTitle  (en "Dex entry"),
//                           pokedexEntryUnavailable (en "Dex entry could not be loaded."), 8 languages each.
//   The view calls `store.loadPokedexEntry` in its .task and shows `pokedexEntryUnavailable` + the existing
//   `retry` button (which calls `loadPokedexEntry` again) when `failedPokedexEntryIDs` has the species.
//   State .none draws no Dex entry section at all (no title, no spinner, no failure text).

private func flavor(_ language: String, _ text: String) -> FlavorText { FlavorText(language: language, text: text) }

/// Records every request; fails the first `failFirst` calls; answers per species (an argument-blind fake
/// could not tell species 1 from species 2).
private actor RecordingEntryProvider: PokeProviding, PokemonDetailProviding, PokedexEntryProviding {
    private(set) var calls: [Int] = []
    private var failuresLeft: Int
    private let entries: [Int: [FlavorText]]
    init(entries: [Int: [FlavorText]], failFirst: Int = 0) { self.entries = entries; failuresLeft = failFirst }

    func pokedexEntries(speciesID: Int) async throws -> [FlavorText] {
        calls.append(speciesID)
        if failuresLeft > 0 { failuresLeft -= 1; throw URLError(.notConnectedToInternet) }
        return entries[speciesID] ?? []
    }
    func callCount() -> Int { calls.count }
    func recordedCalls() -> [Int] { calls }

    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
        PokemonDetails(speciesID: speciesID, name: "pikachu", height: 4, weight: 60, baseExperience: 112,
                       genderRate: 4, types: ["electric"], baseStats: ["hp": 35, "speed": 90],
                       abilities: [PokemonAbilityOption(name: "static", slot: 1, isHidden: false)],
                       moves: [PokemonMoveOption(name: "thunder-shock",
                                                 learnMethods: [PokemonMoveLearnMethod(method: "level-up", level: 1)])])
    }
}

@MainActor
final class DexEntryTextScenarioTests: XCTestCase {
    // MARK: AC1 picker

    func test_GivenKoTextsOfTwoVersionsAndEnglish_WhenPickingKo_ThenTheLastKoVersion() {
        let entries = [flavor("ko", "가"), flavor("ko", "나"), flavor("en", "en")]
        XCTAssertEqual(PokedexEntryText.pick(entries, language: .ko), "나")
    }

    func test_GivenNoRussianText_WhenPickingRu_ThenTheLastEnglishVersion() {
        let entries = [flavor("ko", "나"), flavor("en", "en old"), flavor("en", "en new")]
        XCTAssertEqual(PokedexEntryText.pick(entries, language: .ru), "en new")
    }

    func test_GivenNoTextAtAll_WhenPicking_ThenNil() {
        XCTAssertNil(PokedexEntryText.pick([], language: .ko))
    }

    func test_GivenOnlyOtherLanguagesAndNoEnglish_WhenPickingFr_ThenNil() {
        XCTAssertNil(PokedexEntryText.pick([flavor("de", "de"), flavor("ko", "가")], language: .fr))
    }

    func test_GivenEnglishUiAndNoEnglishText_WhenPickingEn_ThenNilNotAnotherLanguage() {
        XCTAssertNil(PokedexEntryText.pick([flavor("ko", "가")], language: .en))
    }

    /// apiCodes for ja is ["ja-hrkt", "ja"]: the first code with any text wins, even when "ja" is the later row.
    func test_GivenJaHrktAndJaTexts_WhenPickingJa_ThenJaHrktWinsOverALaterJaRow() {
        let entries = [flavor("ja-hrkt", "かな"), flavor("ja", "漢字"), flavor("en", "en")]
        XCTAssertEqual(PokedexEntryText.pick(entries, language: .ja), "かな")
    }

    func test_GivenOnlyJaText_WhenPickingJa_ThenTheJaText() {
        XCTAssertEqual(PokedexEntryText.pick([flavor("ja", "漢字"), flavor("en", "en")], language: .ja), "漢字")
    }

    // Codes exactly as PokéAPI sends them (mixed case); apiCodes are lowercase.
    func test_GivenApiCasedJaHrktJaAndEn_WhenPickingJa_ThenTheJaHrktText() {
        let entries = [flavor("ja-Hrkt", "かな"), flavor("ja", "漢字"), flavor("en", "en")]
        XCTAssertEqual(PokedexEntryText.pick(entries, language: .ja), "かな")
    }

    func test_GivenOnlyApiCasedJaHrktAndEn_WhenPickingJa_ThenTheJaHrktTextNotEnglish() {
        XCTAssertEqual(PokedexEntryText.pick([flavor("ja-Hrkt", "かな"), flavor("en", "en")], language: .ja), "かな")
    }

    /// apiCodes for pt is ["pt-br", "pt"]: the API's "pt-BR" matches the first code.
    func test_GivenApiCasedPtBrAndEn_WhenPickingPt_ThenThePtBrText() {
        XCTAssertEqual(PokedexEntryText.pick([flavor("pt-BR", "texto"), flavor("en", "en")], language: .pt), "texto")
    }

    func test_GivenApiCasedPtBrAndLaterPt_WhenPickingPt_ThenPtBrWins() {
        XCTAssertEqual(PokedexEntryText.pick([flavor("pt-BR", "br"), flavor("pt", "pt"), flavor("en", "en")],
                                             language: .pt), "br")
    }

    func test_GivenApiCasedPtBrOnlyForKo_WhenPickingKoWithEnglishPresent_ThenEnglishNotPtBr() {
        XCTAssertEqual(PokedexEntryText.pick([flavor("pt-BR", "br"), flavor("en", "en")], language: .ko), "en")
    }

    // MARK: AC2 cleaner
    // Pinned rule: a soft hyphen (U+00AD) is an in-word break hint, so it is removed with NO space, and a
    // newline/form feed right after it is part of that break ("elec" + SHY + "\n" + "tricity" -> "electricity").
    // Every other newline or form feed is a space; whitespace runs collapse to one space; the ends are trimmed.

    func test_GivenNewlinesAndFormFeed_WhenCleaning_ThenOneLineWithSingleSpaces() {
        XCTAssertEqual(PokedexEntryText.clean("꽃이\n피면\u{0C}향기가 퍼진다"), "꽃이 피면 향기가 퍼진다")
    }

    func test_GivenSoftHyphenThenNewlineInsideAWord_WhenCleaning_ThenTheWordIsRejoinedWithoutASpace() {
        XCTAssertEqual(PokedexEntryText.clean("It can build elec\u{00AD}\ntricity and\nstore it."),
                       "It can build electricity and store it.")
    }

    func test_GivenSoftHyphenAloneInsideAWord_WhenCleaning_ThenItIsDroppedWithoutASpace() {
        XCTAssertEqual(PokedexEntryText.clean("light\u{00AD}ning"), "lightning")
    }

    func test_GivenSpacesAroundBreaksAndEdgeWhitespace_WhenCleaning_ThenNoDoubleSpacesAndTrimmed() {
        XCTAssertEqual(PokedexEntryText.clean(" a \n b\u{0C} \nc \n"), "a b c")
    }

    func test_GivenAlreadyCleanText_WhenCleaning_ThenUnchanged() {
        XCTAssertEqual(PokedexEntryText.clean("A plain sentence, already clean."), "A plain sentence, already clean.")
    }

    // MARK: AC3 cache

    func test_GivenCountingProvider_WhenSpecies1RequestedTwice_ThenOneProviderCallAndTextPerSpecies() async throws {
        let provider = RecordingEntryProvider(entries: [1: [flavor("en", "Seed\nbulb")], 2: [flavor("en", "Other text")]])
        let (store, _) = try makeStore(provider: provider)
        await store.loadPokedexEntry(speciesID: 1)
        await store.loadPokedexEntry(speciesID: 1)
        let count = await provider.callCount()
        XCTAssertEqual(count, 1)
        XCTAssertEqual(store.pokedexEntryText(speciesID: 1), "Seed bulb")   // cleaned
        XCTAssertNil(store.pokedexEntryText(speciesID: 2))                  // not loaded yet
        await store.loadPokedexEntry(speciesID: 2)
        XCTAssertEqual(store.pokedexEntryText(speciesID: 2), "Other text")
        let calls = await provider.recordedCalls()
        XCTAssertEqual(calls, [1, 2])
    }

    func test_GivenSpecies1CachedOnDisk_WhenANewStoreOnTheSameDirectoryRequestsIt_ThenNoNewProviderCall() async throws {
        let provider = RecordingEntryProvider(entries: [1: [flavor("en", "Seed bulb")]])
        let (first, dir) = try makeStore(provider: provider)
        await first.loadPokedexEntry(speciesID: 1)
        let (second, _) = try makeStore(provider: provider, directory: dir)
        await second.loadPokedexEntry(speciesID: 1)
        let count = await provider.callCount()
        XCTAssertEqual(count, 1)
        XCTAssertEqual(second.pokedexEntryText(speciesID: 1), "Seed bulb")
    }

    // MARK: AC5 failure is not cached (store level)

    func test_GivenFirstRequestFails_WhenRequestedAgainAndThenByANewStore_ThenEachRetryCallsTheProviderAgainAndSuccessIsCached() async throws {
        let provider = RecordingEntryProvider(entries: [1: [flavor("en", "Seed bulb")]], failFirst: 2)
        let (store, dir) = try makeStore(provider: provider)
        await store.loadPokedexEntry(speciesID: 1)
        XCTAssertTrue(store.failedPokedexEntryIDs.contains(1))
        XCTAssertNil(store.pokedexEntryText(speciesID: 1))
        let (fresh, _) = try makeStore(provider: provider, directory: dir)   // nothing was written for the failure
        await fresh.loadPokedexEntry(speciesID: 1)
        XCTAssertTrue(fresh.failedPokedexEntryIDs.contains(1))
        await store.loadPokedexEntry(speciesID: 1)                            // third call succeeds
        XCTAssertFalse(store.failedPokedexEntryIDs.contains(1))
        XCTAssertEqual(store.pokedexEntryText(speciesID: 1), "Seed bulb")
        let count = await provider.callCount()
        XCTAssertEqual(count, 3)
    }

    // MARK: Entry state

    func test_GivenNothingLoadedYet_WhenAskingTheState_ThenLoading() throws {
        let (store, _) = try makeStore(provider: RecordingEntryProvider(entries: [1: [flavor("en", "x")]]))
        XCTAssertEqual(store.pokedexEntryState(speciesID: 1), .loading)
    }

    func test_GivenTextForSpecies1Only_WhenLoadingBoth_ThenTextForOneAndNoneForTwo() async throws {
        let provider = RecordingEntryProvider(entries: [1: [flavor("en", "Seed\nbulb")]])
        let (store, _) = try makeStore(provider: provider)
        await store.loadPokedexEntry(speciesID: 1)
        await store.loadPokedexEntry(speciesID: 2)
        XCTAssertEqual(store.pokedexEntryState(speciesID: 1), .text("Seed bulb"))
        XCTAssertEqual(store.pokedexEntryState(speciesID: 2), .none)
        XCTAssertFalse(store.failedPokedexEntryIDs.contains(2))
    }

    func test_GivenRowsOnlyInAnUnusableLanguage_WhenLoadedAndRequestedAgain_ThenNoneAndOneProviderCall() async throws {
        let provider = RecordingEntryProvider(entries: [3: [flavor("ko", "가"), flavor("de", "de")]])
        let (store, _) = try makeStore(provider: provider)
        await store.loadPokedexEntry(speciesID: 3)
        await store.loadPokedexEntry(speciesID: 3)
        XCTAssertEqual(store.pokedexEntryState(speciesID: 3), .none)
        let count = await provider.callCount()
        XCTAssertEqual(count, 1)
    }

    func test_GivenAnEmptyResultOnDisk_WhenANewStoreLoadsIt_ThenNoneWithoutAProviderCall() async throws {
        let provider = RecordingEntryProvider(entries: [:])
        let (first, dir) = try makeStore(provider: provider)
        await first.loadPokedexEntry(speciesID: 4)
        let (second, _) = try makeStore(provider: provider, directory: dir)
        await second.loadPokedexEntry(speciesID: 4)
        XCTAssertEqual(second.pokedexEntryState(speciesID: 4), .none)
        let count = await provider.callCount()
        XCTAssertEqual(count, 1)
    }

    func test_GivenTheProviderThrows_WhenLoadedThenRetriedSuccessfully_ThenFailedThenText() async throws {
        let provider = RecordingEntryProvider(entries: [5: [flavor("en", "Retry works")]], failFirst: 1)
        let (store, _) = try makeStore(provider: provider)
        await store.loadPokedexEntry(speciesID: 5)
        XCTAssertEqual(store.pokedexEntryState(speciesID: 5), .failed)
        await store.loadPokedexEntry(speciesID: 5)
        XCTAssertEqual(store.pokedexEntryState(speciesID: 5), .text("Retry works"))
    }

    // MARK: Species JSON mapping (the seam PokeAPIClient.pokedexEntries calls)

    func test_GivenARealShapedSpeciesResponse_WhenMappingRows_ThenOrderLanguagesAndRawTextsAreKept() throws {
        let json = #"""
        {"id": 1, "name": "bulbasaur", "flavor_text_entries": [
          {"flavor_text": "A strange seed\fwas\nplanted.", "language": {"name": "en", "url": "https://pokeapi.co/api/v2/language/9/"},
           "version": {"name": "red", "url": "https://pokeapi.co/api/v2/version/1/"}},
          {"flavor_text": "かな­てすと", "language": {"name": "ja-Hrkt", "url": "https://pokeapi.co/api/v2/language/1/"},
           "version": {"name": "x", "url": "https://pokeapi.co/api/v2/version/23/"}},
          {"flavor_text": "씨앗", "language": {"name": "ko", "url": "https://pokeapi.co/api/v2/language/3/"},
           "version": {"name": "y", "url": "https://pokeapi.co/api/v2/version/24/"}}
        ]}
        """#
        let rows = try PokedexEntryText.rows(fromSpeciesJSON: Data(json.utf8))
        XCTAssertEqual(rows, [flavor("en", "A strange seed\u{0C}was\nplanted."),
                              flavor("ja-Hrkt", "かな\u{00AD}てすと"),
                              flavor("ko", "씨앗")])
    }

    func test_GivenASpeciesResponseWithoutTheField_WhenMappingRows_ThenEmpty() throws {
        XCTAssertEqual(try PokedexEntryText.rows(fromSpeciesJSON: Data(#"{"id": 1, "name": "bulbasaur"}"#.utf8)), [])
    }

    func test_GivenMalformedJSON_WhenMappingRows_ThenItThrows() {
        XCTAssertThrowsError(try PokedexEntryText.rows(fromSpeciesJSON: Data("{not json".utf8)))
    }

    // MARK: AC4 / AC5 mounted detail

    func test_GivenOwned25AndAProviderWithTwoVersions_WhenTheDetailRenders_ThenTheLatestEntryShowsAndNoMoveListSection() async throws {
        let provider = RecordingEntryProvider(entries: [25: [flavor("en", "Old version words"),
                                                             flavor("en", "Pika test text")]])
        let (store, _) = try makeStore(provider: provider, ownedSpecies: 25, name: "Pikachu")
        let root = try mountDetail(store)
        // The fake's details carry a move, so a surviving move list would draw its title below the entry.
        try await waitUntil("entry visible, other sections still drawn", in: root) {
            $0.contains("Pikatesttext") && $0.showsOtherSections
        }
        let seen = try read(root)
        XCTAssertFalse(seen.containsTop("Completemovelist"), "the move-list section must be gone")
        XCTAssertFalse(seen.containsTop("Oldversion"), "only the most recent version is shown")
        XCTAssertFalse(seen.contains("couldnotbeloaded"))
    }

    func test_GivenFirstEntryRequestFails_WhenTheDetailRendersAndThenRetryIsCalled_ThenFailureTextWithOtherSectionsThenTheEntry() async throws {
        let provider = RecordingEntryProvider(entries: [25: [flavor("en", "Pika test text")]], failFirst: 1)
        let (store, _) = try makeStore(provider: provider, ownedSpecies: 25, name: "Pikachu")
        let root = try mountDetail(store)
        try await waitUntil("failure text and retry button with the other sections", in: root) {
            $0.contains("Dexentrycouldnot") && $0.contains("Retry") && $0.showsOtherSections
        }
        let failed = try read(root)
        XCTAssertTrue(failed.contains("Retry"), "the retry button is shown in the failure state")
        XCTAssertFalse(failed.containsTop("Pikatesttext"))

        await store.loadPokedexEntry(speciesID: 25)   // what the retry button calls
        try await waitUntil("entry visible, failure gone", in: root) {
            $0.contains("Pikatesttext") && !$0.containsTop("Dexentrycouldnot") && !$0.containsTop("Retry")
        }
    }

    func test_GivenTheProviderReturnsNoRows_WhenTheDetailRenders_ThenNoDexEntrySectionAtAll() async throws {
        let provider = RecordingEntryProvider(entries: [:])
        let (store, _) = try makeStore(provider: provider, ownedSpecies: 25, name: "Pikachu")
        let root = try mountDetail(store)
        for _ in 0..<80 where store.pokedexEntryState(speciesID: 25) == .loading {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(store.pokedexEntryState(speciesID: 25), .none)
        try await waitUntil("other sections drawn", in: root) { $0.showsOtherSections }
        let seen = try read(root)
        XCTAssertFalse(seen.containsTop("Dexentry"), "neither the title nor the failure text is drawn")
        XCTAssertFalse(seen.containsTop("Retry"))
        let count = await provider.callCount()
        XCTAssertEqual(count, 1)
    }

    // MARK: AC4 individual screen (source scan: the section lives in the same UI file as the detail)

    func test_GivenUISources_WhenSearchingForTheMoveListViewsAndStrings_ThenNoneAreFound() throws {
        let ui = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar/UI")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: ui, includingPropertiesForKeys: nil))
        let banned = try NSRegularExpression(pattern: #"\b(completeMoveList|activeMoves|noLevelMoves|movesSection)\b"#)
        var scanned = 0
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let l = String(line)
                if l.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }   // non-comment lines only
                if banned.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)) != nil {
                    offenders.append("\(url.lastPathComponent):\(i + 1): \(l.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 0, "the UI sources must be found")
        XCTAssertEqual(offenders, [])
    }

    // MARK: Fixtures

    /// An isolated state directory per call (never the real save); `directory` reuses one to model a restart.
    private func makeStore(provider: RecordingEntryProvider, directory: URL? = nil,
                           ownedSpecies: Int? = nil, name: String = "Mon") throws -> (CompanionStore, URL) {
        let dir = directory ?? FileManager.default.temporaryDirectory.appendingPathComponent("dex-entry-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if directory == nil { addTeardownBlock { try? FileManager.default.removeItem(at: dir) } }
        var state = CompanionState()
        state.language = .en
        if let id = ownedSpecies {
            state.dex = [DexEntry(baseID: id, finalID: id, chainOrder: [id], rarity: .common,
                                  caughtAt: Date(timeIntervalSince1970: 1_700_000_000), names: [id: ["en": name]])]
        }
        let file = dir.appendingPathComponent("save-\(UUID()).json")
        try JSONEncoder().encode(state).write(to: file)
        let store = CompanionStore(provider: provider, fileURL: file, pokedexEntryProvider: provider,
                                   pokedexEntryDirectory: dir.appendingPathComponent("pokedex-entries-v1"))
        return (store, dir)
    }

    /// Tall enough that every section is drawn, so an absent section is absent rather than scrolled away.
    private func mountDetail(_ store: CompanionStore) throws -> NSView {
        let species = try XCTUnwrap(store.dexSpecies.first)
        let spriteDir = FileManager.default.temporaryDirectory.appendingPathComponent("dex-entry-sprites-\(UUID())")
        try FileManager.default.createDirectory(at: spriteDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: spriteDir) }
        let size = NSSize(width: PopoverMetrics.contentWidth, height: 1600)
        let view = PokemonDetailView(store: store, species: species, onBack: {}, selectedShiny: false,
                                     spriteStore: SpriteStore(directory: spriteDir))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let hosting = NSHostingView(rootView: view)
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
        return hosting
    }

    private struct Seen {
        let readings: [[String]]
        func contains(_ text: String) -> Bool {
            readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").contains(text) } }
        }
        /// "The other sections are still drawn": any one anchor the fixture really draws, case-insensitive.
        /// CI OCR misreads small grey titles ("Species data" -> "species cara"), so no single title is required.
        var showsOtherSections: Bool {
            Self.sectionAnchors.contains { anchor in
                readings.contains { $0.contains { $0.replacingOccurrences(of: " ", with: "").lowercased().contains(anchor) } }
            }
        }
        static let sectionAnchors = ["individual", "speciesdata", "height", "weight"]
        /// First candidate only, for absence checks (lower candidates are partial misreads).
        func containsTop(_ text: String) -> Bool {
            readings.contains { $0.first?.replacingOccurrences(of: " ", with: "").contains(text) == true }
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

    /// Polls up to 8s: SwiftUI renders a state change a run-loop turn or two later.
    private func waitUntil(_ what: String, in host: NSView, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: (Seen) -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(8)
        var last = Seen(readings: [])
        while ContinuousClock.now < deadline {
            last = try read(host)
            if condition(last) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("timed out waiting for: \(what); last OCR: \(last.readings.compactMap(\.first))", file: file, line: line)
    }
}
