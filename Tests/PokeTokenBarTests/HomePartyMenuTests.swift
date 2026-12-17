import XCTest
@testable import PokeTokenBar

/// Unit tests for the branches of `HomePartyMenu` the scenario file does not reach (#52).
@MainActor
final class HomePartyMenuTests: XCTestCase {
    private func mon(_ id: String, shiny: Bool = false, experience: Int = 1_200_000) -> String {
        let slot = #"{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2,3],"stageIndex":1,"usedAtStage":0,"rarity":"common","totalForms":3,"isShiny":\#(shiny),"nature":"modest","profile":{"instanceID":"\#(id)","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":60,"experienceTokens":\#(experience),"moves":[]}}"#
        return #"{"id":"\#(id)","mon":\#(slot)}"#
    }

    private func open(party: [String], rep: String) throws -> CompanionStore {
        let json = #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(party.joined(separator: ","))],"boxes":[{"mons":[],"eggs":[]}],"representativeID":"\#(rep)","dex":[]}"#
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(json.utf8))
        for i in state.party.indices { state.party[i].mon?.names = [2: ["en": "Ivysaur"]] }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-party-menu-unit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        try JSONEncoder().encode(state).write(to: file)
        let suite = "home-party-menu-unit-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return CompanionStore(provider: StubProvider(value: EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [:])), clock: { Date(timeIntervalSince1970: 1_700_000_000) },
                              fileURL: file, rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
    }

    func test_GivenTheLeadsLineIsNotLoadedYet_WhenBuildingTheLeadCard_ThenItShowsTheSavedNameNotTheEggPlaceholder() throws {
        let s = try open(party: [mon("a")], rep: "a")
        XCTAssertNil(s.currentLine)
        XCTAssertEqual(HomePartyMenu.lead(store: s).name, "Ivysaur")
    }

    func test_GivenEggUsageBeyondTheThresholdAndAShinyMember_WhenBuildingTheMenu_ThenTheEggBarClampsAndTheShinyFlagCarries() throws {
        let overshoot = #"{"id":"egg","egg":{"usage":999999999999}}"#
        let s = try open(party: [mon("a"), overshoot, mon("b", shiny: true)], rep: "a")
        let rows = HomePartyMenu.rows(store: s)
        XCTAssertEqual(rows[0].progress, 1)
        XCTAssertEqual([rows[0].isShiny, rows[1].isShiny, HomePartyMenu.lead(store: s).isShiny], [false, true, false])
        XCTAssertEqual(rows[1].speciesID, 2)
    }

    func test_GivenAMemberWhoseExperienceIsPastItsLevel_WhenAskingItsGrowthProgress_ThenItClampsToOne() throws {
        let s = try open(party: [mon("a"), mon("b", experience: 999_999_999_999)], rep: "a")
        let over = try XCTUnwrap(s.state.party.last?.mon)
        XCTAssertEqual(s.growthProgress(of: over), 1)
        XCTAssertEqual(s.progress, s.growthProgress(of: try XCTUnwrap(s.state.active)))
    }

    func test_GivenAMemberSavedWithoutAProfile_WhenBuildingTheMenu_ThenItsLevelIsTheDexDetailDefaultOfFive() throws {
        let bare = #"{"id":"bare","mon":{"baseID":1,"pathIDs":[1],"plannedPathIDs":[1,2],"stageIndex":0,"usedAtStage":0,"rarity":"common","totalForms":2,"isShiny":false}}"#
        let s = try open(party: [mon("a"), bare], rep: "a")
        let row = HomePartyMenu.rows(store: s)[0]
        XCTAssertEqual(row.slotID, "bare")
        XCTAssertEqual(row.level, 5)
    }
}
