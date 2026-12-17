import XCTest
@testable import PokeTokenBar

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

final class PetSubjectPickerTests: XCTestCase {
    private typealias Slot = PetSubjectPicker.Slot
    private let party = [Slot(id: "a", isEgg: false), Slot(id: "b", isEgg: false), Slot(id: "c", isEgg: false)]

    func test_GivenTheShownSlotLeftTheParty_WhenPicking_ThenItRepicksAtNowWithoutWaitingForThePeriod() {
        let last = PetSubjectPicker.Shown(slotID: "gone", switchedAt: t0)
        let shown = PetSubjectPicker.pick(mode: .randomParty, party: party, representativeID: "a", lastShown: last,
                                          now: t0.addingTimeInterval(1), random: { _ in 2 })
        XCTAssertEqual(shown, PetSubjectPicker.Shown(slotID: "c", switchedAt: t0.addingTimeInterval(1)))
    }

    func test_GivenRepresentativeMode_WhenPicking_ThenTheRandomSourceIsNotUsed() {
        _ = PetSubjectPicker.pick(mode: .representative, party: party, representativeID: "a", lastShown: nil,
                                  now: t0, random: { _ in XCTFail("random must not be called"); return 0 })
    }
}
