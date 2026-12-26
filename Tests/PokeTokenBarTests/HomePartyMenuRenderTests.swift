import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

/// Opt-in PNG export for the #52 PR images (Home party menu). Set `PTB_HOME_MENU_RENDER_DIR`.
/// Sample data on temporary saves (never the real save); sprites come from the shared sprite cache.
@MainActor
final class HomePartyMenuRenderTests: XCTestCase {
    private struct Member {
        var id: String
        var base: Int
        var path: [Int]
        var planned: [Int]
        var rarity = "common"
        var used: Int
        var level: Int
        var shiny = false
        var names: [String: String]
    }

    private struct Provider: PokeProviding, PokemonDetailProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine {
            EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: [EvoNode(speciesID: 2, children: [EvoNode(speciesID: 3, children: [])])]),
                    rarity: .common, names: [2: ["en": "Ivysaur", "de": "Bisaknosp-Wiesenfürst", "ru": "Айвизавр-Лиственный"]])
        }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
        func pokemonDetails(speciesID: Int) async throws -> PokemonDetails {
            let types: [Int: [String]] = [2: ["grass", "poison"], 3: ["grass", "poison"], 5: ["fire"], 20: ["normal"],
                                          16: ["normal", "flying"], 25: ["electric"]]
            return PokemonDetails(speciesID: speciesID, name: "p\(speciesID)", height: 3, weight: 35, baseExperience: 51,
                                  genderRate: 4, types: types[speciesID] ?? ["normal"], baseStats: ["hp": 30], abilities: [])
        }
    }

    private func slotJSON(_ m: Member) -> String {
        let names = m.names.map { #""\#($0.key)":"\#($0.value)""# }.joined(separator: ",")
        let mon = #"{"baseID":\#(m.base),"pathIDs":\#(m.path),"plannedPathIDs":\#(m.planned),"stageIndex":\#(m.path.count - 1),"usedAtStage":\#(m.used),"rarity":"\#(m.rarity)","totalForms":\#(m.planned.count),"isShiny":\#(m.shiny),"nature":"modest","names":{"\#(m.path.last!)":{\#(names)}},"profile":{"instanceID":"\#(m.id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":\#(m.level),"growthTokens":0,"moves":[]}}"#
        return #"{"id":"\#(m.id)","mon":\#(mon)}"#
    }

    private func eggJSON(_ id: String, usage: Int) -> String { #"{"id":"\#(id)","egg":{"usage":\#(usage)}}"# }

    private func store(party: [String], rep: String, language: AppLanguage) async throws -> CompanionStore {
        let json = #"{"saveVersion":2,"language":"\#(language.rawValue)","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-menu-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "home-menu-render-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let provider = Provider()
        let s = CompanionStore(provider: provider, detailProvider: provider, clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                               fileURL: file, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        for id in [2, 3, 5, 16, 20, 25] { await s.loadPokemonDetails(speciesID: id) }
        return s
    }

    private func png<V: View>(_ view: V, dark: Bool, to file: URL) async throws {
        let host = NSHostingView(rootView: view.padding(PopoverMetrics.padding).frame(width: PopoverMetrics.width)
            .background(dark ? Color(white: 0.14) : Color.white).environment(\.colorScheme, dark ? .dark : .light))
        host.frame = NSRect(x: 0, y: 0, width: PopoverMetrics.width, height: 700)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: PopoverMetrics.width, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(2))   // sprites load asynchronously
        host.layoutSubtreeIfNeeded()
        host.frame.size = NSSize(width: PopoverMetrics.width, height: max(60, host.fittingSize.height))
        window.setContentSize(host.frame.size)
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: file)
        XCTAssertGreaterThan(data.count, 1000, file.lastPathComponent)
    }

    private func six(_ names: [[String: String]]) -> [String] {
        [slotJSON(Member(id: "lead", base: 1, path: [1, 2], planned: [1, 2, 3], used: 1_200_000, level: 60, names: names[0])),
         slotJSON(Member(id: "rat", base: 19, path: [19, 20], planned: [19, 20], used: 9_000_000, level: 100, names: names[1])),
         slotJSON(Member(id: "pid", base: 16, path: [16], planned: [16, 17, 18], rarity: "uncommon", used: 3_000_000, level: 35, names: names[2])),
         slotJSON(Member(id: "char", base: 4, path: [4, 5], planned: [4, 5, 6], used: 600_000, level: 42, shiny: true, names: names[3])),
         eggJSON("egg", usage: 1_250_000),
         slotJSON(Member(id: "pika", base: 25, path: [25], planned: [25, 26], used: 100_000, level: 12, names: names[4]))]
    }

    func testExportHomePartyMenuScreens() async throws {
        guard let output = ProcessInfo.processInfo.environment["PTB_HOME_MENU_RENDER_DIR"] else {
            throw XCTSkip("Set PTB_HOME_MENU_RENDER_DIR to export the #52 PR images")
        }
        let dir = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let en: [[String: String]] = [["en": "Ivysaur"], ["en": "Raticate"], ["en": "Pidgey"], ["en": "Charmeleon"], ["en": "Pikachu"]]
        let de: [[String: String]] = [["de": "Bisaknosp-Wiesenfürst"], ["de": "Rattikarl-Donnerschlag"], ["de": "Taubsi-Schwingenmeister"],
                                      ["de": "Glutexo-Flammenkönig"], ["de": "Pikachu-Blitzgewitter"]]
        let ru: [[String: String]] = [["ru": "Айвизавр-Лиственный"], ["ru": "Раттикейт-Громовержец"], ["ru": "Пиджи-Небесный-странник"],
                                      ["ru": "Чармилеон-Огненный-владыка"], ["ru": "Пикачу-Грозовой"]]
        // Manual PR-image export: real sprites are the point, so open the content gate for this run.
        AppEnv.allowLiveFetchForTesting = true
        defer { AppEnv.allowLiveFetchForTesting = false }
        let spriteCache = SpriteStore.shared
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            let s6 = try await store(party: six(en), rep: "lead", language: .en)
            try await png(CompanionHeader(store: s6, spriteStore: spriteCache), dark: dark, to: dir.appendingPathComponent("home-party6-\(tag).png"))
            let sel = try await store(party: six(en), rep: "lead", language: .en)
            let controller = PartyStripController(store: sel)
            controller.select("rat")
            try await png(CompanionHeader(store: sel, spriteStore: spriteCache, partyStrip: controller), dark: dark,
                          to: dir.appendingPathComponent("home-party6-selected-\(tag).png"))
            let one = try await store(party: [six(en)[0]], rep: "lead", language: .en)
            try await png(CompanionHeader(store: one, spriteStore: spriteCache), dark: dark, to: dir.appendingPathComponent("home-party1-\(tag).png"))
            let egg = try await store(party: [eggJSON("egg", usage: 2_500_000), six(en)[1]], rep: "egg", language: .en)
            try await png(CompanionHeader(store: egg, spriteStore: spriteCache), dark: dark, to: dir.appendingPathComponent("home-egg-lead-\(tag).png"))
            let sde = try await store(party: six(de), rep: "lead", language: .de)
            try await png(CompanionHeader(store: sde, spriteStore: spriteCache), dark: dark, to: dir.appendingPathComponent("home-party6-de-\(tag).png"))
            let sru = try await store(party: six(ru), rep: "lead", language: .ru)
            try await png(CompanionHeader(store: sru, spriteStore: spriteCache), dark: dark, to: dir.appendingPathComponent("home-party6-ru-\(tag).png"))
        }
    }
}
