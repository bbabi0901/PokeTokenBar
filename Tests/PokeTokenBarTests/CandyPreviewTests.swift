import XCTest
@testable import PokeTokenBar

/// Warning flag of the bag's Rare Candy preview lines (the scenario tests cover the note texts).
final class CandyPreviewTests: XCTestCase {
    private let l = L(.en)

    func test_GivenPlanReachingTheLimitWithDiscardedXP_WhenBuildingLines_ThenOnlyTheDiscardedLineIsAWarning() {
        let plan = CompanionStore.RareCandyUsePlan(count: 3, evolves: true, graduates: true, carryoverXP: 0, discardedXP: 123_000)
        XCTAssertEqual(CandyPreview.lines(for: plan, l: l), [
            .init(text: l.candyReachesLimit, isWarning: false),
            .init(text: l.candyDiscardedXP(TokenFormatter.compact(123_000)), isWarning: true),
        ])
    }

    func test_GivenCarryoverOrPlainPlans_WhenBuildingLines_ThenNoLineIsAWarning() {
        let carries = CompanionStore.RareCandyUsePlan(count: 1, evolves: true, graduates: false, carryoverXP: 45_000, discardedXP: 0)
        let limit = CompanionStore.RareCandyUsePlan(count: 1, evolves: false, graduates: true, carryoverXP: 0, discardedXP: 0)
        let plain = CompanionStore.RareCandyUsePlan(count: 1, evolves: false, graduates: false, carryoverXP: 0, discardedXP: 0)
        XCTAssertEqual(CandyPreview.lines(for: carries, l: l), [.init(text: l.candyCarryoverXP(TokenFormatter.compact(45_000)), isWarning: false)])
        XCTAssertEqual(CandyPreview.lines(for: limit, l: l), [.init(text: l.candyReachesLimit, isWarning: false)])
        XCTAssertEqual(CandyPreview.lines(for: plain, l: l), [])
    }

    func test_GivenAnyPlan_WhenBuildingNotes_ThenTheyAreTheLineTextsInOrder() {
        let plan = CompanionStore.RareCandyUsePlan(count: 3, evolves: true, graduates: true, carryoverXP: 0, discardedXP: 123_000)
        XCTAssertEqual(CandyPreview.notes(for: plan, l: l), CandyPreview.lines(for: plan, l: l).map(\.text))
    }
}
