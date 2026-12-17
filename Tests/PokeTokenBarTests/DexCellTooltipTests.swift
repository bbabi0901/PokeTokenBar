import XCTest
@testable import PokeTokenBar

@MainActor
final class DexCellTooltipTests: XCTestCase {
    func testRaisingCellTooltipAppendsTheRaisingLabel() {
        let l = L(.en)
        let raising = CompanionStore.DexSpecies(id: 25, name: "Pikachu", rarity: .common, isShiny: false, isRaising: true)
        let idle = CompanionStore.DexSpecies(id: 25, name: "Pikachu", rarity: .common, isShiny: false, isRaising: false)
        XCTAssertEqual(dexCellTooltip(raising, formCount: nil, formTotal: 1, l: l), "#25 Pikachu · \(l.dexRaising)")
        XCTAssertEqual(dexCellTooltip(idle, formCount: nil, formTotal: 1, l: l), "#25 Pikachu")
    }
}
