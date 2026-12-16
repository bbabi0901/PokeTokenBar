import XCTest
@testable import PokeTokenBar

final class SpeciesTypeNamesTests: XCTestCase {
    private func name(_ t: PokemonType, _ l: AppLanguage) -> String {
        l.resolveName(SpeciesTypes.typeNames[t] ?? [:]) ?? ""
    }

    func test_bundledTableGivesLocalizedFireNames() {
        XCTAssertEqual(name(.fire, .ko), "불꽃")
        XCTAssertEqual(name(.fire, .en), "Fire")
        XCTAssertEqual(name(.fire, .ja), "ほのお")
        XCTAssertEqual(name(.fire, .de), "Feuer")
    }

    func test_everyTypeHasANameInSixLanguages() {
        for t in PokemonType.allCases {
            for l in [AppLanguage.ko, .en, .ja, .es, .fr, .de] {
                XCTAssertFalse(name(t, l).isEmpty, "\(t) \(l)")
            }
        }
    }

    func test_ptAndRuFallBackToEnglish() {
        for t in PokemonType.allCases {
            XCTAssertEqual(name(t, .pt), name(t, .en))
            XCTAssertEqual(name(t, .ru), name(t, .en))
        }
    }
}
