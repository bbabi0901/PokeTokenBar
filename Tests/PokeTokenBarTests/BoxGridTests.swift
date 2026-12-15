import XCTest
@testable import PokeTokenBar

@MainActor
final class BoxGridTests: XCTestCase {
    func testSwitchingFromBoxToDexViaTheBooleanDropsTheDetailPage() {
        let nav = PopoverNavigation()
        nav.collectionSection = .box
        nav.dexDetailCollectionID = "25"
        nav.showingCollectionLog = false
        XCTAssertEqual(nav.collectionSection, .dex)
        XCTAssertNil(nav.dexDetailCollectionID)
    }

    func testSettingTheLogBooleanTrueTwiceKeepsTheDetailPage() {
        let nav = PopoverNavigation()
        nav.showingCollectionLog = true
        nav.dexDetailCollectionID = "25"
        nav.showingCollectionLog = true
        XCTAssertEqual(nav.dexDetailCollectionID, "25")
    }

    func testBoxIndexFindsTheBoxHoldingTheSlotAndNilForOthers() throws {
        var state = try JSONDecoder().decode(CompanionState.self, from: Data(#"{"saveVersion":2,"party":[],"boxes":[{"mons":[],"eggs":[]},{"mons":[],"eggs":[{"id":"e","egg":{"usage":0}}]}],"dex":[]}"#.utf8))
        XCTAssertEqual(BoxGrid.boxIndex(of: "e", in: state), 1)
        XCTAssertNil(BoxGrid.boxIndex(of: "x", in: state))
        state.boxes[1].eggs.removeAll()
        XCTAssertNil(BoxGrid.boxIndex(of: "e", in: state))
    }
}
