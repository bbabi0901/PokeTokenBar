import AppKit
import SwiftUI
import Vision
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #51 (hide rarity from the UI, sell a single egg; D37).
// Saves are raw JSON literals on purpose so the Given does not drift with the implementation.
//
// Interface these tests build to (new unless noted):
//   UI/CompanionView.swift (internal free functions the Pokédex cell calls for its badge and its tooltip /
//   accessibility label; DexSpeciesCell itself stays private):
//     func dexCellNumberColor(_ species: CompanionStore.DexSpecies) -> Color
//     @MainActor func dexCellTooltip(_ species: CompanionStore.DexSpecies, formCount: Int?, formTotal: Int,
//                                    l: L) -> String
//     @MainActor func dexFooterLine(_ species: CompanionStore.DexSpecies, l: L) -> String
//       (the selected cell's line in DexGridView.footer; the footer calls it instead of building the string inline)
//   Core/Localization.swift: `L.notifPrayerHatchBody(_ name: String, prayers n: Int, shiny: Bool) -> String`
//     (the `rarity:` parameter is removed; CompanionStore's prayer-hatch call site stops passing it)
//   Existing API these tests keep calling (it may lose its rarity wording, not its signature):
//     FreshEgg.shopTiers: [Rarity?]   (== [nil] after the change), FreshEgg.price(guaranteeing:)
//     CompanionStore.shopEntries, canBuyEgg(_:), buyEgg(_:)
//     L.eggName(_:), L.eggDescription(_:)
//     CompanionStore.DexSortOption (case rarityDesc removed), CompanionStore.dexCells(...)
//     CompanionHeader(store:spriteStore:), PokemonDetailView(store:species:onBack:selectedShiny:spriteStore:)
//   The tests never call `rarityLabel`, `sortRarity`, `eggGuaranteeHint` or `rarityColor` (they may be deleted).
//   Dex sort: the choice is a `@State` in CollectionView and is never persisted, so the only seam for an
//   old stored value is `DexSortOption(rawValue:)`; it must not resolve "rarityDesc".

private let hrEpoch = Date(timeIntervalSince1970: 1_700_000_000)

/// Rarity words of all 8 languages, written out here (not read from `L`) so deleting the `L` vars cannot
/// break this file. Order of languages: ko en ja es fr pt de ru.
/// Each entry is a stem every inflected form starts with (gender, number, case: de "Legendäres", es "raras",
/// fr "rares", pt "lendárias", ru "редкий"); where the stem itself changes, the extra stem is listed
/// ("rara", "comunes", "comuns", "incomuns"; "legendar" covers en legendary/legendaries and es legendario/a/os/as).
private let rarityWords: [String] = [
    "일반", "common", "ノーマル", "común", "comunes", "commun", "comum", "comuns", "gewöhnlich", "обычн",
    "고급", "uncommon", "アンコモン", "poco común", "peu commun", "incomum", "incomuns", "ungewöhnlich", "необычн",
    "희귀", "rare", "レア", "raro", "rara", "selten", "редк",
    "전설", "legendar", "伝説", "légendaire", "lendári", "legendär", "легендарн",
].map { $0.lowercased() }

/// Case-insensitive: `rarityWords` is lowercased, so the text is too. Latin-script words match as word prefixes:
/// a left boundary only (Spanish "raro" must not hit "encontraron"), no right boundary, so inflected endings
/// still hit. The cost is false positives such as fr "communauté" — they fail loudly, never pass silently.
/// CJK/Cyrillic words and stems match as substrings.
/// Known overlaps, kept on purpose because they are real rarity words: ko "일반" / ru "обычн" / ja "ノーマル"
/// collide with the "Normal form" label, so a check run over form labels would need an exclusion.
/// The item name "Rare Candy" is out of scope for these checks (it is not a rarity label).
private func mentionsRarity(_ text: String, _ word: String) -> Bool {
    let lower = text.lowercased()
    guard word.unicodeScalars.allSatisfy({ $0.value < 0x250 }) else { return lower.contains(word) }
    let pattern = #"(?<!\p{L})"# + NSRegularExpression.escapedPattern(for: word)
    return lower.range(of: pattern, options: .regularExpression) != nil
}

private func hrNode(_ id: Int) -> EvoNode { EvoNode(speciesID: id, children: []) }

private func hrLine(_ id: Int, _ name: String, rarity: Rarity) -> EvoLine {
    EvoLine(baseID: id, tree: hrNode(id), rarity: rarity, names: [id: ["en": name]])
}

private func hrMon(_ id: String, base: Int, rarity: Rarity) -> String {
    #"{"baseID":\#(base),"pathIDs":[\#(base)],"plannedPathIDs":[\#(base)],"stageIndex":0,"usedAtStage":1000,"rarity":"\#(rarity.rawValue)","totalForms":1,"isShiny":false,"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1000,"moves":[]}}"#
}

private func hrEgg(_ id: String, usage: Int, tier: Rarity?) -> String {
    let t = tier.map { #","tier":"\#($0.rawValue)""# } ?? ""
    return #"{"id":"\#(id)","egg":{"usage":\#(usage)\#(t)}}"#
}

private func hrV2(party: [String], rep: String, balance: Int = 0, language: AppLanguage = .en) -> String {
    #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":\#(balance),"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
}

/// Capture rates split the pool by rarity (common 255 / uncommon 100 / rare 30 / legendary 3). The line's
/// rarity follows the same rule, and the answers depend on the requested id.
private struct HRProvider: PokeProviding {
    static let entries = [BaseSpecies(id: 1, captureRate: 255), BaseSpecies(id: 2, captureRate: 100),
                          BaseSpecies(id: 3, captureRate: 30), BaseSpecies(id: 4, captureRate: 3)]
    func baseSpeciesIndex() async throws -> [BaseSpecies] { Self.entries }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { Self.entries.first { $0.id == id } }
    func line(baseSpeciesID: Int) async throws -> EvoLine {
        guard let e = Self.entries.first(where: { $0.id == baseSpeciesID }) else { throw URLError(.badURL) }
        return EvoLine(baseID: e.id, tree: hrNode(e.id),
                       rarity: Rarity.from(captureRate: e.captureRate, isLegendary: e.id == 4, isMythical: false),
                       names: [e.id: ["en": "M\(e.id)"]])
    }
}

private struct HROffline: PokeProviding {
    func line(baseSpeciesID: Int) async throws -> EvoLine { throw URLError(.notConnectedToInternet) }
    func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
    func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
}

@MainActor
final class HideRarityScenarioTests: XCTestCase {
    // MARK: Fixtures

    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hide-rarity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("companion-state.json")
    }

    private func open(_ json: String, provider: any PokeProviding, seed: UInt64 = 7) throws -> CompanionStore {
        let file = try tempFile()
        try Data(json.utf8).write(to: file)
        let suite = "hide-rarity-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: provider, clock: { hrEpoch }, fileURL: file,
                              rng: SeededRNG(seed: seed), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    /// Dex with a legendary #150 listed first and a common #1 second, so a rarity-ordered list would differ
    /// from the number-ordered one.
    private func dexStore(language: AppLanguage = .en) throws -> CompanionStore {
        var state = CompanionState()
        state.language = language
        state.dex = [
            DexEntry(baseID: 150, finalID: 150, chainOrder: [150], rarity: .legendary, caughtAt: hrEpoch,
                     names: [150: ["en": "Mewtwo"]]),
            DexEntry(baseID: 1, finalID: 1, chainOrder: [1], rarity: .common, caughtAt: hrEpoch,
                     names: [1: ["en": "Bulbasaur"]]),
        ]
        let file = try tempFile()
        try JSONEncoder().encode(state).write(to: file)
        return CompanionStore(provider: HROffline(), clock: { hrEpoch }, fileURL: file, rng: SeededRNG(seed: 1))
    }

    private func species(_ id: Int, _ name: String, rarity: Rarity, shiny: Bool = false) -> CompanionStore.DexSpecies {
        CompanionStore.DexSpecies(id: id, name: name, rarity: rarity, isShiny: shiny, isRaising: false)
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor @escaping () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return condition()
    }

    private func sourceLines(under dir: String) throws -> [(file: String, number: Int, text: String)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(dir)
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var out: [(String, Int, String)] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let l = String(line)
                if l.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }   // non-comment lines only
                out.append((url.lastPathComponent, i + 1, l))
            }
        }
        XCTAssertFalse(out.isEmpty, "the sources under \(dir) must be found")
        return out
    }

    // MARK: Mounted views (OCR)

    private func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSView {
        let sprites = FileManager.default.temporaryDirectory.appendingPathComponent("hide-rarity-sprites-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: sprites, withIntermediateDirectories: true)
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFront(nil)
        addTeardownBlock { @MainActor in
            window.close()
            SpriteLoader.imageCache.removeAllObjects()
            try? FileManager.default.removeItem(at: sprites)
        }
        return host
    }

    private func spriteStore() -> SpriteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hide-rarity-sp-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return SpriteStore(directory: dir)
    }

    private struct Seen {
        let readings: [[String]]
        func containsAny(_ needles: [String]) -> Bool {
            readings.contains { $0.contains { c in
                let s = c.replacingOccurrences(of: " ", with: "").lowercased()
                return needles.contains { s.contains($0) }
            } }
        }
        /// First candidate only, for absence checks (lower candidates are partial misreads).
        func topContainsAny(_ needles: [String]) -> Bool {
            readings.contains { line in
                guard let first = line.first else { return false }
                let s = first.replacingOccurrences(of: " ", with: "").lowercased()
                return needles.contains { s.contains($0) }
            }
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

    /// Polls up to 8s for a name/number to be drawn; returns the last reading.
    private func waitFor(_ anchors: [String], in host: NSView, file: StaticString = #filePath,
                         line: UInt = #line) async throws -> Seen {
        let deadline = ContinuousClock.now + .seconds(8)
        var last = Seen(readings: [])
        while ContinuousClock.now < deadline {
            last = try read(host)
            if last.containsAny(anchors) { return last }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("timed out waiting for \(anchors); last OCR: \(last.readings.compactMap(\.first))", file: file, line: line)
        return last
    }

    private let rarityNeedles = ["legendary", "uncommon", "rare", "common"]

    // MARK: AC1 — Home

    func test_GivenALegendaryRepresentative_WhenTheHomeHeaderRenders_ThenItShowsTheNameAndNoRarityWord() async throws {
        let line = hrLine(150, "Mewtwo", rarity: .legendary)
        let s = try open(hrV2(party: [#"{"id":"mew","mon":\#(hrMon("mew", base: 150, rarity: .legendary))}"#], rep: "mew"),
                         provider: StubProvider(value: line))
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0,
                 burnTier: .idle, limitWarning: false, hasUsageData: true)
        let loaded = await waitUntil { s.currentLine != nil }
        XCTAssertTrue(loaded)
        XCTAssertEqual(s.rarity, .legendary, "the rarity is still known internally")
        let host = mount(CompanionHeader(store: s, spriteStore: spriteStore()), width: PopoverMetrics.contentWidth, height: 700)
        let seen = try await waitFor(["mewtwo", "mewtvo", "mewtw0"], in: host)
        XCTAssertFalse(seen.topContainsAny(rarityNeedles), "no rarity badge next to the name: \(seen.readings.compactMap(\.first))")
    }

    // MARK: AC1 / AC5 — Home with a guaranteed egg

    func test_GivenARareGuaranteedEggIsIncubating_WhenTheHomeHeaderRenders_ThenItShowsAnEggAndNoGuaranteeBadge() async throws {
        let s = try open(hrV2(party: [hrEgg("egg", usage: 1_000_000, tier: .rare)], rep: "egg"), provider: HROffline())
        XCTAssertEqual(s.state.eggTier, .rare, "the guarantee is kept internally")
        let host = mount(CompanionHeader(store: s, spriteStore: spriteStore()), width: PopoverMetrics.contentWidth, height: 700)
        let seen = try await waitFor(["egg", "tohatch", "incubat"], in: host) // any one egg-card text; the small grey "Incubating" alone is misread by OCR
        XCTAssertFalse(seen.topContainsAny(rarityNeedles + ["orbetter", "guarantee"]),
                       "no guarantee badge: \(seen.readings.compactMap(\.first))")
    }

    // MARK: AC1 — Pokédex detail header

    func test_GivenAnOwnedLegendary150_WhenThePokedexDetailRenders_ThenTheHeaderHasNoRarityWord() async throws {
        let s = try dexStore()
        let sp = try XCTUnwrap(s.dexSpecies.first { $0.id == 150 })
        let host = mount(PokemonDetailView(store: s, species: sp, onBack: {}, selectedShiny: false, spriteStore: spriteStore()),
                         width: PopoverMetrics.contentWidth, height: 1000)
        let seen = try await waitFor(["mewtwo", "mewtvo", "mewtw0", "#150"], in: host)
        XCTAssertFalse(seen.topContainsAny(rarityNeedles), "no rarity text: \(seen.readings.compactMap(\.first))")
    }

    // MARK: AC1 — source scan (every UI path, including the picker line and the grid footer)

    func test_GivenTheUISources_WhenSearchingForRarityWordingAndTints_ThenNoNonCommentLineReadsRarity() throws {
        // Any `rarity` identifier (case-sensitive, so the `Rarity` type in ShopView's tier parameter stays legal).
        let banned = try NSRegularExpression(
            pattern: #"\brarity\b|\b(rarityLabel|rarityColor|eggGuaranteeHint|eggGuarantee|sortRarity|rarityCommon|rarityUncommon|rarityRare|rarityLegendary)\b|\.rarity\("#)
        var offenders: [String] = []
        for (file, number, text) in try sourceLines(under: "Sources/PokeTokenBar/UI") {
            if banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                offenders.append("\(file):\(number): \(text.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertEqual(offenders, [], "UI must not read or show rarity (Badge tint, labels, number color, guarantee hint)")
    }

    // MARK: AC1 — Pokédex cell tooltip / accessibility label

    func test_GivenALegendaryAndACommonCell_WhenReadingTheTooltipInEveryLanguage_ThenNoRarityWordAppears() {
        for language in AppLanguage.allCases {
            let l = L(language)
            for (sp, formCount) in [(species(150, "Mewtwo", rarity: .legendary, shiny: true), Optional(2)),
                                    (species(1, "Bulbasaur", rarity: .common), nil),
                                    (species(144, "Articuno", rarity: .rare), nil),
                                    (species(16, "Pidgey", rarity: .uncommon), nil)] {
                let text = dexCellTooltip(sp, formCount: formCount, formTotal: 4, l: l)
                XCTAssertTrue(text.contains("#\(sp.id) \(sp.name)"), "\(language): keeps the number and name: \(text)")
                for word in rarityWords {
                    XCTAssertFalse(mentionsRarity(text, word), "\(language): tooltip of \(sp.name) must not contain '\(word)': \(text)")
                }
            }
        }
    }

    func test_GivenTwoCellsOfDifferentRarityAndTheSameFlags_WhenReadingTheTooltip_ThenTheTextsDifferOnlyByNumberAndName() {
        let l = L(.en)
        let legendary = dexCellTooltip(species(150, "Mewtwo", rarity: .legendary), formCount: nil, formTotal: 1, l: l)
        let common = dexCellTooltip(species(1, "Bulbasaur", rarity: .common), formCount: nil, formTotal: 1, l: l)
        XCTAssertEqual(legendary.replacingOccurrences(of: "#150 Mewtwo", with: ""),
                       common.replacingOccurrences(of: "#1 Bulbasaur", with: ""))
    }

    // MARK: AC2 — number badge color

    func test_GivenCommonUncommonRareAndLegendaryCells_WhenReadingTheNumberBadgeColor_ThenAllAreTheSame() {
        let colors = [species(1, "A", rarity: .common), species(16, "B", rarity: .uncommon),
                      species(144, "C", rarity: .rare), species(150, "D", rarity: .legendary)].map(dexCellNumberColor)
        XCTAssertEqual(Set(colors.map { "\($0)" }).count, 1, "one color regardless of rarity: \(colors)")
        XCTAssertEqual(colors[0], colors[3])
        XCTAssertEqual(colors[1], colors[2])
    }

    // MARK: AC3 — sort

    func test_GivenTheSortOptions_WhenListingThem_ThenThereIsNoRaritySortAndAnOldStoredValueDoesNotResolve() {
        let raws = CompanionStore.DexSortOption.allCases.map(\.rawValue)
        XCTAssertEqual(raws, ["numberAsc", "numberDesc", "nameAsc", "nameDesc"])
        XCTAssertNil(CompanionStore.DexSortOption(rawValue: "rarityDesc"))
        XCTAssertEqual(CompanionStore.DexSortOption(rawValue: "rarityDesc") ?? .numberAsc, .numberAsc,
                       "an old stored rarity sort opens as the default")
    }

    func test_GivenALegendary150ListedBeforeACommon1_WhenOpeningTheGridWithTheDefaultSort_ThenItIsNumberAscending() throws {
        let s = try dexStore()
        let cells = s.dexCells(query: "", ownership: .owned, type: nil, shinyOnly: false, region: nil, sort: .numberAsc)
        XCTAssertEqual(cells.map(\.number), [1, 150])
    }

    func test_GivenTheSortMenuLabels_WhenReadingThemInEveryLanguage_ThenEachOptionHasADistinctLabelWithoutRarityWords() {
        for language in AppLanguage.allCases {
            let l = L(language)
            let labels = CompanionStore.DexSortOption.allCases.map { l.label(for: $0) }
            XCTAssertEqual(Set(labels).count, labels.count, "\(language)")
            for label in labels {
                for word in rarityWords { XCTAssertFalse(mentionsRarity(label, word), "\(language): \(label)") }
            }
        }
    }

    // MARK: AC4 — shop

    func test_GivenTheShop_WhenReadingTheEggOffers_ThenThereIsExactlyOneAndItHasNoGuarantee() throws {
        let s = try open(hrV2(party: [#"{"id":"m","mon":\#(hrMon("m", base: 1, rarity: .common))}"#], rep: "m",
                              balance: 20_000_000_000), provider: HROffline())
        let eggs = s.shopEntries.filter { if case .egg = $0 { return true } else { return false } }
        XCTAssertEqual(eggs, [ShopEntry.egg(nil)])
        XCTAssertEqual(FreshEgg.shopTiers, [nil])
        XCTAssertEqual(s.price(of: .egg(nil)), 500_000_000, "the normal egg's halved price (D56)")
    }

    func test_GivenEveryLanguage_WhenReadingTheOnlyEggsNameAndDescription_ThenNeitherNamesARarity() {
        for language in AppLanguage.allCases {
            let l = L(language)
            for text in [l.eggName(nil), l.eggDescription(nil)] {
                XCTAssertFalse(text.isEmpty)
                for word in rarityWords { XCTAssertFalse(mentionsRarity(text, word), "\(language): '\(text)' contains '\(word)'") }
            }
        }
    }

    func test_GivenAWalletThatCoversEveryOldTier_WhenBuyingTheUncommonOrRareEgg_ThenNothingIsBoughtOrSpent() throws {
        let s = try open(hrV2(party: [#"{"id":"m","mon":\#(hrMon("m", base: 1, rarity: .common))}"#], rep: "m",
                              balance: 20_000_000_000), provider: HROffline())
        for tier in [Rarity.uncommon, .rare, .legendary] {
            XCTAssertFalse(s.canBuyEgg(tier), "\(tier)")
            XCTAssertFalse(s.buyEgg(tier), "\(tier)")
        }
        XCTAssertEqual(s.state.spentTokens, 0)
        XCTAssertEqual(s.state.party.count, 1)
    }

    func test_GivenAWalletForOneEgg_WhenBuyingTheEgg_ThenANewUnguaranteedEggIsAddedAndThePriceIsDebited() throws {
        let s = try open(hrV2(party: [#"{"id":"m","mon":\#(hrMon("m", base: 1, rarity: .common))}"#], rep: "m",
                              balance: 1_000_000_000), provider: HROffline())
        XCTAssertTrue(s.canBuyEgg(nil))
        XCTAssertTrue(s.buyEgg(nil))
        XCTAssertEqual(s.state.spentTokens, FreshEgg.price(guaranteeing: nil))
        XCTAssertEqual(s.state.party.count, 2)
        let egg = try XCTUnwrap(s.state.party.last?.egg)
        XCTAssertEqual(egg, EggState(), "same as a plain egg: no guarantee, no pre-roll, no usage")
        XCTAssertNil(egg.tier)
    }

    // MARK: AC5 (failure path) — a saved guarantee still hatches as guaranteed

    private func hatchedRarities(tier: Rarity?, seeds: ClosedRange<UInt64>) async throws -> [Rarity] {
        var out: [Rarity] = []
        for seed in seeds {
            let json = hrV2(party: [hrEgg("egg", usage: PokemonBalance.eggHatchThreshold, tier: tier)], rep: "egg",
                            balance: 10_000_000)
            let s = try open(json, provider: HRProvider(), seed: seed)
            await s.hatchIfNeeded()
            out.append(try XCTUnwrap(s.state.active, "seed \(seed) must hatch").rarity)
        }
        return out
    }

    func test_GivenASaveWithARareGuaranteedEgg_WhenItHatchesAcrossSeeds_ThenEveryResultIsRareOrLegendary() async throws {
        let rarities = try await hatchedRarities(tier: .rare, seeds: 1...8)
        XCTAssertEqual(rarities.count, 8)
        for r in rarities { XCTAssertGreaterThanOrEqual(r.sortRank, Rarity.rare.sortRank, "\(rarities)") }
    }

    func test_GivenTheSameSeedsAndNoGuarantee_WhenTheEggsHatch_ThenSomeResultIsBelowRare() async throws {
        let rarities = try await hatchedRarities(tier: nil, seeds: 1...8)
        XCTAssertTrue(rarities.contains { $0.sortRank < Rarity.rare.sortRank },
                      "control: the pool does produce lower rarities, so the guarantee test can fail: \(rarities)")
    }

    func test_GivenAnUncommonGuaranteedEggInTheSave_WhenItHatches_ThenItIsUncommonOrBetter() async throws {
        let rarities = try await hatchedRarities(tier: .uncommon, seeds: 1...8)
        for r in rarities { XCTAssertGreaterThanOrEqual(r.sortRank, Rarity.uncommon.sortRank, "\(rarities)") }
    }

    // MARK: AC1 — Pokédex grid footer (selected cell line)

    func test_GivenASelectedLegendaryAndASelectedCommon_WhenReadingTheGridFooterLineInEveryLanguage_ThenItIsExactlyNumberAndName() {
        for language in AppLanguage.allCases {
            let l = L(language)
            for (sp, expected) in [(species(150, "Mewtwo", rarity: .legendary, shiny: true), "#150 Mewtwo"),
                                   (species(1, "Bulbasaur", rarity: .common), "#1 Bulbasaur"),
                                   (species(144, "Articuno", rarity: .rare), "#144 Articuno"),
                                   (species(16, "Pidgey", rarity: .uncommon), "#16 Pidgey")] {
                XCTAssertEqual(dexFooterLine(sp, l: l), expected, "\(language)")
            }
        }
    }

    // MARK: AC1 — prayer texts (floating pet hover line, prayer-hatch notification)

    func test_GivenEveryPrayerCountBucket_WhenReadingTheQuipInEveryLanguage_ThenNoRarityWordAppears() {
        for language in AppLanguage.allCases {
            let l = L(language)
            for bucket in 0..<L.prayerQuipCount {
                let n = bucket * L.prayersPerQuip + 1
                for text in [l.prayerQuip(n), l.prayerHoverLine(n)] {
                    XCTAssertFalse(text.isEmpty, "\(language) bucket \(bucket)")
                    for word in rarityWords {
                        XCTAssertFalse(mentionsRarity(text, word), "\(language) bucket \(bucket): '\(text)' contains '\(word)'")
                    }
                }
            }
            let beyond = l.prayerQuip(10_000)
            for word in rarityWords { XCTAssertFalse(mentionsRarity(beyond, word), "\(language) 10000: '\(beyond)' contains '\(word)'") }
        }
    }

    func test_GivenALegendaryAndACommonHatchWithTheSameShinyFlag_WhenReadingThePrayerHatchBody_ThenTheyDifferOnlyByTheSpeciesName() {
        for language in AppLanguage.allCases {
            let l = L(language)
            for (shiny, n) in [(false, 40), (true, 130)] {
                let legendary = l.notifPrayerHatchBody("Mewtwo", prayers: n, shiny: shiny)
                let common = l.notifPrayerHatchBody("Bulbasaur", prayers: n, shiny: shiny)
                XCTAssertTrue(legendary.contains("Mewtwo") && common.contains("Bulbasaur"), "\(language)")
                XCTAssertEqual(legendary.replacingOccurrences(of: "Mewtwo", with: "<name>"),
                               common.replacingOccurrences(of: "Bulbasaur", with: "<name>"),
                               "\(language) shiny=\(shiny)")
                for word in rarityWords { XCTAssertFalse(mentionsRarity(legendary, word), "\(language): \(legendary)") }
            }
        }
    }

    func test_GivenTheSamePrayerHatchWithAndWithoutShiny_WhenReadingTheBody_ThenShinyStillChangesTheText() {
        for language in AppLanguage.allCases {
            let l = L(language)
            XCTAssertNotEqual(l.notifPrayerHatchBody("Mewtwo", prayers: 77, shiny: true),
                              l.notifPrayerHatchBody("Mewtwo", prayers: 77, shiny: false), "\(language)")
        }
    }
}
