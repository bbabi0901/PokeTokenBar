import XCTest
@testable import PokeTokenBar

/// Internal checks of the rule that picks an individual's evolution rows (#84). The AC scenarios are in `RegionalEvolutionScenarioTests`.
final class RegionalEvolutionRulesTests: XCTestCase {
    private let alola = PokemonForm("alola"), galar = PokemonForm("galar")

    func test_GivenAnAlolanOriginCubone_WhenReadingItsRules_ThenTheNightRowReplacesThePlainLevelRow() {
        let origin = RegionalEvolutions.rules(speciesID: 104, form: alola)
        XCTAssertTrue(origin.levels.isEmpty)
        XCTAssertEqual(origin.hidden, [HiddenEvolution(to: 105, minLevel: 28, timeOfDay: .night)])
        let plain = RegionalEvolutions.rules(speciesID: 104, form: nil)
        XCTAssertEqual(plain.levels, [LevelEvolution(to: 105, minLevel: 28)])
        XCTAssertTrue(plain.hidden.isEmpty)
    }

    func test_GivenAnAlolanGraveler_WhenReadingItsRules_ThenOnlyItsOwnTradeRowAndAPlainGravelerKeepsThePlainOne() {
        XCTAssertEqual(RegionalEvolutions.rules(speciesID: 75, form: alola).trades, [76])
        XCTAssertEqual(RegionalEvolutions.rules(speciesID: 75, form: nil).trades, [76])
        XCTAssertEqual(RegionalEvolutions.rules(speciesID: 75, form: galar).trades, [76], "a form Graveler does not have counts as plain")
    }

    func test_GivenAGalarianSlowpoke_WhenReadingItsRules_ThenNoPlainRowAndTheGalaricaItemsOnly() {
        let rules = RegionalEvolutions.rules(speciesID: 79, form: galar)
        XCTAssertTrue(rules.levels.isEmpty)
        XCTAssertTrue(rules.trades.isEmpty)
        XCTAssertEqual(rules.items.map(\.item), [.galaricaCuff, .galaricaWreath])
    }

    func test_GivenARegionalFormWithNoRowToAnyChild_WhenAskingWhatItCanTake_ThenEveryChildStaysSoItsPlanIsNotWrecked() {
        XCTAssertEqual(RegionalEvolutions.takeable([999], from: 77, form: PokemonForm("hisui")), [999], "Ponyta has no Hisuian form: plain")
        XCTAssertEqual(RegionalEvolutions.takeable([999], from: 222, form: galar), [999], "Galarian Corsola reaches only Cursola")
        XCTAssertEqual(RegionalEvolutions.takeable([864, 999], from: 222, form: galar), [864])
        XCTAssertEqual(RegionalEvolutions.takeable([53, 863], from: 52, form: nil), [53])
        XCTAssertEqual(RegionalEvolutions.takeable([53, 863], from: 52, form: galar), [863])
    }

    func test_GivenAWhiteStripedBasculinOfEitherGender_WhenItEvolves_ThenItTakesTheFormOfItsGenderAndOthersKeepTheirForm() throws {
        func basculin(_ form: PokemonForm?, _ gender: PokemonGender) -> MonState {
            var mon = MonState(baseID: 550, pathIDs: [550], stageIndex: 0, usedAtStage: 0, rarity: .common, totalForms: 2, form: form)
            mon.profile = PokemonProfile.generate(seed: 1)
            mon.profile?.gender = gender
            return mon
        }
        var female = basculin(PokemonForm("white-striped"), .female)
        female.adoptFormOfEvolution(to: 902)
        XCTAssertEqual(female.form, PokemonForm("female"))
        var male = basculin(PokemonForm("white-striped"), .male)
        male.adoptFormOfEvolution(to: 902)
        XCTAssertEqual(male.form, PokemonForm("male"))
        var red = basculin(PokemonForm("red-striped"), .female)
        red.adoptFormOfEvolution(to: 902)
        XCTAssertEqual(red.form, PokemonForm("red-striped"))
    }
}
