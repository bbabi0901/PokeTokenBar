import XCTest
@testable import PokeTokenBar

/// Branches of #155 the scenarios do not reach.
@MainActor
final class RegionalMoveNameTests: XCTestCase {
    func test_looksOfDarmanitanAndBasculinAreNamedInEveryLanguage() {
        for language in AppLanguage.allCases {
            for (species, form, plain) in [(555, "galar", 554), (550, "white-striped", 58)] {
                let look = PokemonForm(form).regionalName("X", speciesID: species, language: language)
                let bare = PokemonForm(plain == 58 ? "hisui" : "galar").regionalName("X", speciesID: plain, language: language)
                XCTAssertTrue(look.hasPrefix(bare + " ("), "\(language) \(look)")
            }
        }
    }

    func test_everyMoveConditionHasItsOwnNames() {
        let regional = RegionalEvolutions.table.values.joined().compactMap { edge -> String? in
            if case .hidden(let hidden) = edge.rule { hidden.move } else { nil }
        }
        let moves = Set((1...1025).flatMap(HiddenEvolutions.edges(from:)).compactMap(\.move) + regional)
        XCTAssertTrue(regional.contains("barb-barrage"), "the regional rows are really read")
        for move in moves {
            XCTAssertEqual(HiddenEvolutions.moveNames[move].map { Set($0.keys) }, [.ko, .ja, .es, .fr, .de], move)
        }
    }

    func test_languagesTheGamesLackReadTheEnglishMoveName() {
        let row = HiddenEvolution(to: 1, move: "ancient-power")
        XCTAssertTrue(row.conditionText(.pt).contains("Ancient Power"))
        XCTAssertTrue(row.conditionText(.en).contains("Ancient Power"))
    }

    func test_onlyRevealedMoveRowsRequestTheirMoveName() {
        let section = EvolutionSection(rows: [
            EvolutionRow(speciesID: 1, condition: .revealed(HiddenEvolution(to: 1, move: "mimic"))),
            EvolutionRow(speciesID: 2, condition: .revealed(HiddenEvolution(to: 2, friendship: true))),
            EvolutionRow(speciesID: 3, condition: .hidden(.move)),
        ], holdsEverstone: false)
        XCTAssertEqual(EvolutionSectionView.moveNameResources(section), [PokemonNameResource(kind: .move, name: "mimic")])
    }
}
