import AppKit
import Vision
import XCTest

/// Interface under test (implemented in `TestOCR.swift`):
///   enum TestOCR {
///     enum Failure: Error, Equatable { case timedOut(attempts: Int) }
///     static func perform(_ request: VNRecognizeTextRequest, on image: CGImage,
///                         timeout: TimeInterval = 15, attempts: Int = 3) throws -> [VNRecognizedTextObservation]
///     static func withTimeout<T: Sendable>(_ timeout: TimeInterval, attempts: Int,
///                                          _ run: @escaping @Sendable () throws -> T) throws -> T
///     /// New for #108 AC5: pure, the lock state is injected. The timeout failure's description is built from it
///     /// with the live lock state at the moment of the timeout.
///     static func timeoutMessage(screenLocked: Bool) -> String
///   }
final class TestOCRScenarioTests: XCTestCase {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
    }

    /// A run that never returns until released (released at teardown so no thread leaks).
    private func makeBlocker() -> DispatchSemaphore {
        let gate = DispatchSemaphore(value: 0)
        addTeardownBlock { for _ in 0..<8 { gate.signal() } }
        return gate
    }

    private func helloImage() throws -> CGImage {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 120, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 400, height: 120).fill()
        NSAttributedString(string: "Hello 123", attributes: [
            .font: NSFont.systemFont(ofSize: 56, weight: .bold),
            .foregroundColor: NSColor.black,
        ]).draw(at: NSPoint(x: 20, y: 28))
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.cgImage)
    }

    func test_GivenTestSources_WhenSearchingForTheDirectVisionHandler_ThenOnlyTheSharedHelperUsesIt() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let needle = "VNImage" + "RequestHandler"   // split so this file does not match itself
        let files = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            if url.lastPathComponent == "TestOCR.swift" { continue }
            if try String(contentsOf: url, encoding: .utf8).contains(needle) { offenders.append(url.lastPathComponent) }
        }
        XCTAssertEqual(offenders.sorted(), [], "call TestOCR.perform instead of the Vision handler")
    }

    func test_GivenImageWithHello123_WhenRecognizedThroughTheHelper_ThenTextContainsHelloAnd123() throws {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        let results = try TestOCR.perform(request, on: try helloImage())
        let text = results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").lowercased()
        XCTAssertTrue(text.contains("hello"), "got: \(text)")
        XCTAssertTrue(text.contains("123"), "got: \(text)")
    }

    func test_GivenARunThatNeverReturns_WhenWaitingWith0_3sTimeoutAndTwoAttempts_ThenFailsWithin2sAfterTwoAttempts() {
        let gate = makeBlocker()
        let counter = Counter()
        let clock = SuspendingClock()   // ContinuousClock counts system sleep, the helper's DispatchTime does not
        let start = clock.now
        XCTAssertThrowsError(try TestOCR.withTimeout(0.3, attempts: 2) { () -> Int in
            _ = counter.next()
            gate.wait()
            return 0
        }) { error in
            XCTAssertEqual(error as? TestOCR.Failure, .timedOut(attempts: 2))
        }
        XCTAssertLessThan(clock.now - start, .seconds(2))
        XCTAssertEqual(counter.value, 2)
    }

    func test_GivenOnlyTheFirstAttemptHangs_WhenWaitingWithTwoAttempts_ThenTheSecondSucceedsAfterTwoAttempts() throws {
        let gate = makeBlocker()
        let counter = Counter()
        let value = try TestOCR.withTimeout(0.3, attempts: 2) { () -> String in
            if counter.next() == 1 { gate.wait() }
            return "ok"
        }
        XCTAssertEqual(value, "ok")
        XCTAssertEqual(counter.value, 2)
    }

    // #108 AC5 (failure path)
    func test_Given_TheScreenWasLockedAtTheTimeout_When_BuildingTheTimeoutMessage_Then_ItSaysTheRunIsInvalidBecauseTheScreenIsLocked() {
        let locked = TestOCR.timeoutMessage(screenLocked: true).lowercased()
        XCTAssertTrue(locked.contains("screen is locked"), locked)
        XCTAssertTrue(locked.contains("invalid"), locked)
    }

    func test_Given_TheScreenWasNotLockedAtTheTimeout_When_BuildingTheTimeoutMessage_Then_ItDiffersFromTheLockedOneAndDoesNotBlameTheLock() {
        let locked = TestOCR.timeoutMessage(screenLocked: true)
        let unlocked = TestOCR.timeoutMessage(screenLocked: false)
        XCTAssertNotEqual(unlocked, locked)
        XCTAssertFalse(unlocked.lowercased().contains("locked"), unlocked)
        XCTAssertFalse(unlocked.isEmpty)
    }
}
