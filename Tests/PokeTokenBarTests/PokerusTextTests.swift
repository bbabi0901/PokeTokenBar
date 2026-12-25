import XCTest
@testable import PokeTokenBar

final class PokerusTextTests: XCTestCase {
    func test_detailBySlotID_isNilWithoutIDOrIndividualOrStatus() {
        let state = CompanionState()
        XCTAssertNil(PokerusText.detail(slotID: nil, in: state, l: L(.en)))
        XCTAssertNil(PokerusText.detail(slotID: "missing", in: state, l: L(.en)))
    }

    func test_notifications_skipANameNotInTheMap() {
        let l = L(.en)
        XCTAssertEqual(PokerusText.notifications(for: [.onset(slotID: "gone")], names: [:], l: l), [])
        let n = PokerusText.notifications(for: [.spread(from: "s", to: "gone"), .spread(from: "s", to: "x")], names: ["x": "Gastly"], l: l)
        XCTAssertEqual(n.map(\.body), [l.pokerusSpreadBody("Gastly")])
    }
}
