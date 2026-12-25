import XCTest
@testable import PokeTokenBar

// #108 AC4. Interface pinned (implemented in BinaryLocator.swift; today `shellMarkedOutput` is `private static`
// with a hard-coded 8 s deadline and `$SHELL`):
//   static func shellMarkedOutput(script: String, arguments: [String], label: String,
//                                 shell: String? = nil,            // nil = $SHELL ?? /bin/zsh, as today
//                                 timeout: TimeInterval = 8) -> String?   // internal, not private
// The shell is run as `<shell> -ilc <script> sh <arguments...>`, so `/bin/sh` works as the fake child.
// The sleep part (deadline measured on a clock that does not count system sleep) cannot be simulated; it is verified by review.
final class BinaryLocatorTimeoutScenarioTests: XCTestCase {
    func test_Given_AChildThatPrintsNothingAndOutlivesTheDeadline_When_ReadingItsOutput_Then_ItReturnsNilWithinTheDeadlineAndTheProcessSurvives() {
        // `; :` keeps the shell from exec'ing sleep, so a grandchild keeps the pipe's write end open past the shell's death.
        let clock = SuspendingClock()
        let start = clock.now
        let out = BinaryLocator.shellMarkedOutput(script: "sleep 4; :", arguments: [], label: "timeout-scenario",
                                                  shell: "/bin/sh", timeout: 0.5)
        let elapsed = clock.now - start
        XCTAssertNil(out, "no output was produced")
        XCTAssertLessThan(elapsed, .seconds(2), "returned at the deadline (0.5 s) + margin, not when the child exits (4 s)")
        XCTAssertGreaterThanOrEqual(elapsed, .milliseconds(450), "waited for the deadline, did not give up early")
    }

    func test_Given_AChildThatPrintsAfterAShortDelay_When_ReadingWithinTheDeadline_Then_ItsOutputIsReturned() {
        let out = BinaryLocator.shellMarkedOutput(script: "sleep 0.2; printf '%s' \"$1\"", arguments: ["hello"], label: "timeout-scenario",
                                                  shell: "/bin/sh", timeout: 5)
        XCTAssertEqual(out, "hello")
    }

    func test_Given_AChildThatTimesOutTwiceInARow_When_ReadingAgain_Then_BothReturnNilAndNoCrash() {
        for _ in 0..<2 {
            XCTAssertNil(BinaryLocator.shellMarkedOutput(script: "sleep 3; :", arguments: [], label: "timeout-scenario",
                                                         shell: "/bin/sh", timeout: 0.3))
        }
    }
}
