import AppKit
import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #127 (swipe left/right over the Box tab to change box).
// Chain under test: event deltas -> ScrollPagerAxis.horizontal.delta -> DexScrollPager.step
// -> BoxController.page(by:) -> controller.boxIndex. Saves are temp files, never the real save.
//
// Interface these tests assume (see report):
//   UI/CompanionView.swift  enum ScrollPagerAxis { case vertical, horizontal
//                                                  func delta(dx: CGFloat, dy: CGFloat) -> CGFloat? }
//   Core/BoxGrid.swift      BoxController.page(by step: Int)

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let stubLine = EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common,
                               names: [1: ["en": "P1"]])

private func eggJSON(_ id: String) -> String { #"{"id":"\#(id)","egg":{"usage":0}}"# }
private func boxJSON(eggs: [String]) -> String { #"{"mons":[],"eggs":[\#(eggs.joined(separator: ","))]}"# }
private func saveJSON(boxes: [String]) -> String {
    #"{"saveVersion":2,"language":"en","installBaselineSet":true,"lastDate":"d1","claimedTodayTokensByProvider":{"test":0},"usedSinceInstall":0,"spentTokens":0,"party":[\#(eggJSON("lead"))],"boxes":[\#(boxes.joined(separator: ","))],"representativeID":"lead","dex":[]}"#
}

@MainActor
final class BoxSwipeScenarioTests: XCTestCase {
    private let threshold = DexScrollPager.preciseThreshold

    private func controller(boxes: Int) throws -> BoxController {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("box-swipe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("companion-state.json")
        let boxList = (0..<boxes).map { boxJSON(eggs: [eggJSON("egg\($0)")]) }
        try Data(saveJSON(boxes: boxList).utf8).write(to: file)
        let suite = "box-swipe-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CompanionStore(provider: StubProvider(value: stubLine), clock: { epoch }, fileURL: file,
                                   rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        XCTAssertEqual(store.state.boxes.count, boxes, "Given: the save has exactly \(boxes) boxes")
        return BoxController(store: store)
    }

    /// One scroll event through the whole chain, as the view's monitor would feed it.
    @discardableResult
    private func feed(_ pager: inout DexScrollPager, _ c: BoxController, dx: CGFloat, dy: CGFloat = 0,
                      precise: Bool = true, phase: NSEvent.Phase = .changed,
                      momentum: NSEvent.Phase = []) -> Bool {
        let r = pager.step(dx: dx, dy: dy, axis: .horizontal, precise: precise, phase: phase, momentumPhase: momentum)
        c.page(by: r.step)
        return r.consumed
    }

    // MARK: latch reset / consumed (view-wiring defect)

    func test_Given3BoxesAndFirstGestureMovedToBox2AndEndedWithZeroDelta_When_SecondGestureStartsWithZeroDeltaBeganThenAccumulatesThreshold_Then_Box3() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold, phase: .began)
        XCTAssertEqual(c.boxIndex, 1)
        feed(&pager, c, dx: 0, phase: .ended)
        feed(&pager, c, dx: 0, phase: .began)
        XCTAssertEqual(c.boxIndex, 1)
        feed(&pager, c, dx: -threshold / 2)
        XCTAssertEqual(c.boxIndex, 1)
        feed(&pager, c, dx: -threshold / 2)
        XCTAssertEqual(c.boxIndex, 2)
    }

    func test_Given3BoxesAndFirstGestureMovedToBox2AndEndedWithZeroDelta_When_SecondGestureStartsWithZeroDeltaMayBeginThenAccumulatesThreshold_Then_Box3() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold, phase: .began)
        feed(&pager, c, dx: 0, phase: .ended)
        feed(&pager, c, dx: 0, phase: .mayBegin)
        feed(&pager, c, dx: -threshold / 2)
        XCTAssertEqual(c.boxIndex, 1)
        feed(&pager, c, dx: -threshold / 2)
        XCTAssertEqual(c.boxIndex, 2)
    }

    func test_GivenMostlyVerticalEvent_When_Fed_Then_NotConsumed_AndNoBoxMoves() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        XCTAssertFalse(feed(&pager, c, dx: -threshold * 2, dy: -threshold * 5, phase: .began))
        XCTAssertEqual(c.boxIndex, 0)
    }

    func test_GivenHorizontalEventBelowThreshold_When_Fed_Then_Consumed_AndNoBoxMoves() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        XCTAssertTrue(feed(&pager, c, dx: -threshold / 4, dy: 1, phase: .began))
        XCTAssertEqual(c.boxIndex, 0)
    }

    // MARK: AC1

    func test_Given3BoxesOnBox1_When_PreciseGestureAccumulatesNegativeThreshold_Then_Box2_AndRestOfGestureAndMomentumChangeNothing_AndNewGestureGoesToBox3() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        XCTAssertEqual(c.boxIndex, 0)
        feed(&pager, c, dx: -threshold / 2 - 1, phase: .began)
        XCTAssertEqual(c.boxIndex, 0)
        feed(&pager, c, dx: -threshold / 2 - 1)
        XCTAssertEqual(c.boxIndex, 1)
        for _ in 0..<4 { feed(&pager, c, dx: -threshold * 2) }
        XCTAssertEqual(c.boxIndex, 1, "more dx in the same gesture")
        feed(&pager, c, dx: 0, phase: .ended)
        for _ in 0..<4 { feed(&pager, c, dx: -threshold * 2, phase: [], momentum: .changed) }
        XCTAssertEqual(c.boxIndex, 1, "momentum tail")
        feed(&pager, c, dx: -threshold, phase: .began)
        XCTAssertEqual(c.boxIndex, 2, "a new gesture")
    }

    func test_Given3BoxesOnBox3_When_PositiveDxGesture_Then_PreviousBox2() throws {
        let c = try controller(boxes: 3)
        c.page(by: 1); c.page(by: 1)
        XCTAssertEqual(c.boxIndex, 2)
        var pager = DexScrollPager()
        feed(&pager, c, dx: threshold + 7, phase: .began)
        XCTAssertEqual(c.boxIndex, 1)
    }

    func test_Given4BoxesOnBox1_When_WheelNotchesNegativeNegativePositive_Then_OneBoxPerNotch() throws {
        let c = try controller(boxes: 4)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -1, precise: false, phase: [])
        XCTAssertEqual(c.boxIndex, 1)
        feed(&pager, c, dx: -2, precise: false, phase: [])
        XCTAssertEqual(c.boxIndex, 2)
        feed(&pager, c, dx: 3, precise: false, phase: [])
        XCTAssertEqual(c.boxIndex, 1)
    }

    // MARK: AC2 (failure paths)

    func test_Given3BoxesOnBox3_When_NextGesture_Then_StaysOnBox3() throws {
        let c = try controller(boxes: 3)
        c.page(by: 1); c.page(by: 1)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold * 2, phase: .began)
        XCTAssertEqual(c.boxIndex, 2)
        feed(&pager, c, dx: -1, precise: false, phase: [])
        XCTAssertEqual(c.boxIndex, 2)
    }

    func test_Given3BoxesOnBox1_When_PreviousGesture_Then_StaysOnBox1() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        feed(&pager, c, dx: threshold * 2, phase: .began)
        XCTAssertEqual(c.boxIndex, 0)
    }

    func test_GivenSingleBox_When_GesturesBothWays_Then_NothingHappens() throws {
        let c = try controller(boxes: 1)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold * 2, phase: .began)
        feed(&pager, c, dx: 0, phase: .ended)
        feed(&pager, c, dx: threshold * 2, phase: .began)
        XCTAssertEqual(c.boxIndex, 0)
    }

    // MARK: AC3 (failure paths)

    func test_GivenGestureWithDx10Dy40PerEvent_When_Fed_Then_NoBoxMoves_AndAxisHelperReportsNotMine() throws {
        XCTAssertNil(ScrollPagerAxis.horizontal.delta(dx: -10, dy: -40))
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -10, dy: -40, phase: .began)
        for _ in 0..<10 { feed(&pager, c, dx: -10, dy: -40) }
        XCTAssertEqual(c.boxIndex, 0)
    }

    func test_GivenEqualMagnitudeDxDy_When_AxisHelper_Then_NotMine_AndStrictlyHorizontalIsMine() {
        XCTAssertNil(ScrollPagerAxis.horizontal.delta(dx: 30, dy: 30))
        XCTAssertNil(ScrollPagerAxis.horizontal.delta(dx: -30, dy: 30))
        XCTAssertEqual(ScrollPagerAxis.horizontal.delta(dx: -31, dy: 30), -31)
        XCTAssertEqual(ScrollPagerAxis.horizontal.delta(dx: 12, dy: -3), 12)
    }

    func test_GivenVerticalAxis_When_Delta_Then_ReturnsDyWhateverDx() {
        XCTAssertEqual(ScrollPagerAxis.vertical.delta(dx: 50, dy: -7), -7)
        XCTAssertEqual(ScrollPagerAxis.vertical.delta(dx: 0, dy: 9), 9)
    }

    func test_GivenMostlyHorizontalGestureShortOfThreshold_When_Fed_Then_NoBoxMoves() throws {
        let c = try controller(boxes: 3)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold / 4, dy: 1, phase: .began)
        feed(&pager, c, dx: -threshold / 4, dy: 1)
        XCTAssertEqual(c.boxIndex, 0)
    }

    // MARK: page(by:)

    func test_Given3BoxesOnBox2_When_PageByZero_Then_NothingMoves_AndSelectionKept() throws {
        let c = try controller(boxes: 3)
        c.page(by: 1)
        c.select("egg1")
        c.page(by: 0)
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertEqual(c.selectedSlotID, "egg1")
    }

    // MARK: AC4

    func test_GivenSelectedCellWithReleaseConfirmationOpen_When_GestureMovesToBox2_Then_NothingSelected_AndStageActions() throws {
        let c = try controller(boxes: 2)
        c.select("egg0")
        c.requestRelease()
        XCTAssertEqual(c.selectedSlotID, "egg0")
        XCTAssertEqual(c.stage, .confirmingRelease)
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold, phase: .began)
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenSelectedCellInBox3WithReleaseConfirmationOpen_When_PositiveDxGestureMovesToBox2_Then_NothingSelected_AndStageActions() throws {
        let c = try controller(boxes: 3)
        c.page(by: 1); c.page(by: 1)
        c.select("egg2")
        c.requestRelease()
        XCTAssertEqual(c.boxIndex, 2)
        XCTAssertEqual(c.selectedSlotID, "egg2")
        XCTAssertEqual(c.stage, .confirmingRelease)
        var pager = DexScrollPager()
        feed(&pager, c, dx: threshold, phase: .began)
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertNil(c.selectedSlotID)
        XCTAssertEqual(c.stage, .actions)
    }

    func test_GivenSelectedCellInLastBox_When_NextGestureAtTheEnd_Then_SelectionKept() throws {
        let c = try controller(boxes: 2)
        c.page(by: 1)
        c.select("egg1")
        var pager = DexScrollPager()
        feed(&pager, c, dx: -threshold * 2, phase: .began)
        XCTAssertEqual(c.boxIndex, 1)
        XCTAssertEqual(c.selectedSlotID, "egg1")
    }
}
