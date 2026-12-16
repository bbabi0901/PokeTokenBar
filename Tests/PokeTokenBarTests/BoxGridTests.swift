import XCTest
@testable import PokeTokenBar

@MainActor
final class BoxGridTests: XCTestCase {
    func testBoxIndexFindsTheBoxHoldingTheSlotAndNilForOthers() throws {
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(#"{"saveVersion":2,"party":[],"boxes":[{"mons":[],"eggs":[]},{"mons":[],"eggs":[{"id":"e","egg":{"usage":0}}]}],"dex":[]}"#.utf8))
        XCTAssertEqual(BoxGrid.boxIndex(of: "e", in: state), 1)
        XCTAssertNil(BoxGrid.boxIndex(of: "x", in: state))
        state.boxes[1].eggs.removeAll()
        XCTAssertNil(BoxGrid.boxIndex(of: "e", in: state))
    }
}
