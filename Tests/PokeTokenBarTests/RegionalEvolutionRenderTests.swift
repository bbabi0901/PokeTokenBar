import AppKit
import SwiftUI
import XCTest
@testable import PokeTokenBar

private let speciesNames: [Int: String] = [
    37: "Vulpix", 38: "Ninetales", 52: "Meowth", 53: "Persian", 863: "Perrserker", 172: "Pichu", 25: "Pikachu", 26: "Raichu",
    83: "Farfetch’d", 865: "Sirfetch’d", 562: "Yamask", 563: "Cofagrigus", 867: "Runerigus", 79: "Slowpoke", 80: "Slowbro", 199: "Slowking",
]

/// Opt-in PNG export for the #84 PR images. **Skipped unless `PTB_RENDER84_DIR` names a directory.**
/// Sample data on temporary saves; sprites and form names come from the network (a throwaway sprite cache).
@MainActor
final class RegionalEvolutionRenderTests: XCTestCase {
    private struct Provider: PokeProviding {
        func line(baseSpeciesID: Int) async throws -> EvoLine {
            func node(_ id: Int, _ children: [EvoNode] = []) -> EvoNode { EvoNode(speciesID: id, children: children) }
            let trees: [Int: EvoNode] = [
                37: node(37, [node(38)]), 52: node(52, [node(53), node(863)]), 172: node(172, [node(25, [node(26)])]),
                83: node(83, [node(865)]), 562: node(562, [node(563), node(867)]), 79: node(79, [node(80), node(199)]),
            ]
            guard let tree = trees[baseSpeciesID] else { throw URLError(.fileDoesNotExist) }
            func ids(_ n: EvoNode) -> [Int] { [n.speciesID] + n.children.flatMap(ids) }
            let names = Dictionary(uniqueKeysWithValues: ids(tree).map { ($0, ["en": speciesNames[$0] ?? "#\($0)"]) })
            return EvoLine(baseID: baseSpeciesID, tree: tree, rarity: .common, names: names)
        }
        func baseSpeciesIndex() async throws -> [BaseSpecies] { [] }
        func baseSpecies(id: Int) async throws -> BaseSpecies? { nil }
    }

    private func mon(_ id: String, path: [Int], form: String?, extra: String = "") -> String {
        let formField = form.map { #","form":"\#($0)""# } ?? ""
        return #"{"id":"\#(id)","mon":{"baseID":\#(path[0]),"pathIDs":\#(path),"stageIndex":\#(path.count - 1),"usedAtStage":0,"rarity":"common","totalForms":\#(path.count)\#(formField)\#(extra),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":24,"growthTokens":0,"moves":[]}}}"#
    }

    private func store() async throws -> CompanionStore {
        let party = [mon("av", path: [37], form: "alola"), mon("pv", path: [37], form: nil), mon("gm", path: [52], form: "galar"),
                     mon("op", path: [172, 25], form: "alola"), mon("gf", path: [83], form: "galar", extra: #","fullSegments":2"#),
                     mon("gy", path: [562], form: "galar"), mon("gs", path: [79], form: "galar"), mon("ps", path: [79], form: nil)]
        let dex = #"{"baseID":83,"finalID":865,"chainOrder":[83,865],"rarity":"common","caughtAt":1700000000,"isShiny":false,"nature":"brave","form":"galar"}"#
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":3000000000,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"av","dex":[\#(dex)],"inventory":{"ice-stone":1,"fire-stone":1,"galarica-cuff":1,"galarica-wreath":1}}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("render84-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try Data(json.utf8).write(to: file)
        let suite = "render84-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let s = CompanionStore(provider: Provider(), clock: { Date(timeIntervalSince1970: 1_700_000_000) }, fileURL: file,
                               rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        s.update(todayTokensByProvider: ["test": 0], todayDate: "d1", monthTotal: 0, burnTier: .idle, limitWarning: false, hasUsageData: true)
        await s.loadFormNames([PokemonForm.nameResource(speciesID: 38, form: PokemonForm("alola")),
                               PokemonForm.nameResource(speciesID: 80, form: PokemonForm("galar")),
                               PokemonForm.nameResource(speciesID: 199, form: PokemonForm("galar")),
                               PokemonForm.nameResource(speciesID: 26, form: PokemonForm("alola"))].compactMap { $0 })
        return s
    }

    private func png<V: View>(_ view: V, height: CGFloat, to file: URL) async throws {
        let width = PopoverMetrics.contentWidth
        let host = NSHostingView(rootView: AnyView(view.frame(width: width, height: height)
            .background(Color.white).environment(\.colorScheme, .light)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .seconds(4))   // sprites and names load asynchronously
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: file)
        XCTAssertGreaterThan(data.count, 1000, file.lastPathComponent)
    }

    func test_GivenRenderDirIsSet_WhenRenderingRegionalEvolutions_ThenSectionShopAndBagPngsAreWritten() async throws {
        guard let path = ProcessInfo.processInfo.environment["PTB_RENDER84_DIR"], !path.isEmpty else {
            throw XCTSkip("set PTB_RENDER84_DIR to write the #84 PR images")
        }
        let out = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let sprites = SpriteStore(directory: out.appendingPathComponent("sprites", isDirectory: true))
        addTeardownBlock { @MainActor in SpriteLoader.imageCache.removeAllObjects() }
        let s = try await store()
        let sections: [(id: String, base: Int, file: String)] = [
            ("av", 37, "evo-alolan-vulpix"), ("pv", 37, "evo-plain-vulpix"), ("gm", 52, "evo-galarian-meowth"),
            ("op", 172, "evo-alolan-origin-pikachu"), ("gf", 83, "evo-galarian-farfetchd-progress"),
            ("gy", 562, "evo-galarian-yamask-hidden"), ("gs", 79, "evo-galarian-slowpoke"), ("ps", 79, "evo-plain-slowpoke"),
        ]
        for entry in sections {
            let section = try XCTUnwrap(s.evolutionSection(for: entry.id), entry.file)
            try await png(EvolutionSectionView(store: s, section: section, instanceID: entry.id, baseID: entry.base, spriteStore: sprites),
                          height: CGFloat(60 + 46 * section.rows.count), to: out.appendingPathComponent(entry.file + ".png"))
        }
        try await png(ScrollView { VStack(alignment: .leading) { ShopEvolutionList(store: s, initialExpanded: .galaricaCuff) }.padding(8) },
                      height: 2300, to: out.appendingPathComponent("shop-galarica-full.png"))
        try await png(ScrollView { VStack(alignment: .leading) { BagEvolutionList(store: s, initialChoosing: .galaricaCuff) }.padding(8) },
                      height: 620, to: out.appendingPathComponent("bag-galarica.png"))
    }
}
