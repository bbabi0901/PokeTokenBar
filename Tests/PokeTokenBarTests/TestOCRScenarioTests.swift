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
///     /// New for #133: in-process first, a child process after a stall.
///     final class Stall: @unchecked Sendable { init(); var isStuck: Bool { get } }
///     static func recognize<T: Sendable>(stall: Stall, timeout: TimeInterval,
///                                        inProcess: @escaping @Sendable () throws -> T,
///                                        inChild: () throws -> T) throws -> T
///     static func recognizeInChild(_ request: VNRecognizeTextRequest, on image: CGImage, timeout: TimeInterval,
///                                  onLaunch: (pid_t) -> Void = { _ in }) throws -> [VNRecognizedTextObservation]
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

    // MARK: - #133 child fallback: the decision (no real child)

    private struct RecognitionError: Error, Equatable {}

    // #133 AC1
    func test_Given_AnInProcessRunThatNeverReturnsAndAChildThatAnswers_When_RecognizingTwice_Then_BothGetTheChildAnswerAndTheSecondDoesNotWait() throws {
        let gate = makeBlocker()
        let inProcess = Counter()
        let child = Counter()
        let stall = TestOCR.Stall()
        XCTAssertFalse(stall.isStuck)

        let first = try TestOCR.recognize(stall: stall, timeout: 0.3, inProcess: { () -> String in
            _ = inProcess.next()
            gate.wait()
            return "in-process"
        }, inChild: { "child \(child.next())" })
        XCTAssertEqual(first, "child 1")
        XCTAssertTrue(stall.isStuck)

        let clock = SuspendingClock()
        let start = clock.now
        let second = try TestOCR.recognize(stall: stall, timeout: 30, inProcess: { () -> String in
            _ = inProcess.next()
            gate.wait()
            return "in-process"
        }, inChild: { "child \(child.next())" })
        XCTAssertEqual(second, "child 2")
        XCTAssertLessThan(clock.now - start, .seconds(1))
        XCTAssertEqual(inProcess.value, 1)
        XCTAssertEqual(child.value, 2)
    }

    // #133 AC3 (failure path)
    func test_Given_AnInProcessRunThatThrows_When_Recognizing_Then_ThatErrorIsThrownAndNoChildIsAsked() {
        let child = Counter()
        let stall = TestOCR.Stall()
        XCTAssertThrowsError(try TestOCR.recognize(stall: stall, timeout: 5,
                                                   inProcess: { () -> Int in throw RecognitionError() },
                                                   inChild: { child.next() })) { error in
            XCTAssertTrue(error is RecognitionError, "got: \(error)")
        }
        XCTAssertEqual(child.value, 0)
        XCTAssertFalse(stall.isStuck)
    }

    // #133 AC5
    func test_Given_AnInProcessRunThatReturns_When_Recognizing_Then_NoChildIsAskedAndTheStateIsNotStuck() throws {
        let child = Counter()
        let stall = TestOCR.Stall()
        let value = try TestOCR.recognize(stall: stall, timeout: 5, inProcess: { "in-process" },
                                          inChild: { "child \(child.next())" })
        XCTAssertEqual(value, "in-process")
        XCTAssertEqual(child.value, 0)
        XCTAssertFalse(stall.isStuck)
    }

    // #133 AC4 (failure path)
    func test_Given_InProcessAndChildBothTimeOut_When_Recognizing_Then_TimedOutIsThrown() {
        let gate = makeBlocker()
        XCTAssertThrowsError(try TestOCR.recognize(stall: TestOCR.Stall(), timeout: 0.3, inProcess: { () -> Int in
            gate.wait()
            return 0
        }, inChild: { throw TestOCR.Failure.timedOut(attempts: 1) })) { error in
            guard case .timedOut = error as? TestOCR.Failure else { return XCTFail("got: \(error)") }
        }
    }

    // MARK: - #133 real child

    /// Everything the callers read from an observation.
    private struct Reading: Equatable {
        let strings: [String]
        let confidences: [VNConfidence]
        let box: CGRect
    }

    private func readings(_ observations: [VNRecognizedTextObservation]) -> [Reading] {
        observations.map { observation in
            let candidates = observation.topCandidates(10)
            return Reading(strings: candidates.map(\.string), confidences: candidates.map(\.confidence),
                           box: observation.boundingBox)
        }
    }

    private func text(_ readings: [Reading]) -> String {
        readings.compactMap(\.strings.first).joined(separator: "\n")
    }

    /// 320x160 points at 2x: 「남은 칸 63」 in the upper half, "Hello 123" in the lower half.
    private func twoLineImage() throws -> CGImage {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 320, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = NSSize(width: 320, height: 160)
        let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 320, height: 160).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 36, weight: .bold), .foregroundColor: NSColor.black,
        ]
        NSAttributedString(string: "남은 칸 63", attributes: attributes).draw(at: NSPoint(x: 20, y: 100))
        NSAttributedString(string: "Hello 123", attributes: attributes).draw(at: NSPoint(x: 20, y: 20))
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.cgImage)
    }

    private func koreanRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        return request
    }

    /// Job folders still in the per-process jobs directory; a missing directory means none. Listing the whole
    /// temporary directory is too slow to do here.
    private func exchangeLeftovers() throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: TestOCR.jobsDirectory.path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    /// The `expected` "NAME=value" texts found in the environment of a running child. It is stopped meanwhile so
    /// that it cannot exit before `ps` reads it. The `ps` output holds every variable, tokens included, so it must
    /// not leave this function: a failure message would write it to the test log.
    private func environmentEntries(_ expected: [String], of pid: pid_t) throws -> [String] {
        kill(pid, SIGSTOP)
        defer { kill(pid, SIGCONT) }
        let ps = Process()
        let pipe = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["eww", "-p", "\(pid)"]
        ps.standardOutput = pipe
        try ps.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        let commandAndEnvironment = String(decoding: output, as: UTF8.self)
        return expected.filter { commandAndEnvironment.contains($0) }
    }

    // #133 AC2, AC4 (no temporary files)
    func test_Given_AnImageWithKoreanAndEnglishLines_When_ReadInProcessAndInARealChild_Then_StringsCandidatesConfidencesAndBoxesAreEqual() throws {
        let image = try twoLineImage()
        let request = koreanRequest()
        let inProcess = readings(try TestOCR.perform(request, on: image))
        var jobsAtLaunch: [String] = []
        let childOnly = ["LLVM_PROFILE_FILE=/dev/null", "\(TestOCR.jobVariable)=\(TestOCR.jobsDirectory.path)/"]
        var found: [String] = []
        let child = readings(try TestOCR.recognizeInChild(request, on: image, timeout: 60, onLaunch: { pid in
            jobsAtLaunch = (try? self.exchangeLeftovers()) ?? []
            found = (try? self.environmentEntries(childOnly, of: pid)) ?? []
        }))
        // AC5: the child runs with the child environment, not the parent's.
        XCTAssertEqual(found, childOnly)
        XCTAssertEqual(jobsAtLaunch.count, 1, "got: \(jobsAtLaunch)")
        XCTAssertEqual(try exchangeLeftovers(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: TestOCR.jobsDirectory.path),
                       "the jobs directory is still there")
        XCTAssertEqual(child, inProcess)
        XCTAssertTrue(text(child).contains("남은 칸 63"), "got: \(text(child))")
        XCTAssertTrue(text(child).contains("Hello 123"), "got: \(text(child))")
    }

    // #133 AC2
    func test_Given_ARegionOfInterestCoveringOneLine_When_ReadInProcessAndInARealChild_Then_OnlyThatLineIsReadByBoth() throws {
        let image = try twoLineImage()
        let request = koreanRequest()
        request.regionOfInterest = CGRect(x: 0, y: 0, width: 1, height: 0.5)
        let inProcess = readings(try TestOCR.perform(request, on: image))
        let child = readings(try TestOCR.recognizeInChild(request, on: image, timeout: 60))
        XCTAssertEqual(child, inProcess)
        XCTAssertEqual(child.count, 1, "got: \(text(child))")
        XCTAssertTrue(text(child).contains("Hello 123"), "got: \(text(child))")
    }

    // #133 AC2: the fast level with English only misreads the Korean line and scores differently from accurate.
    func test_Given_AFastLevelEnglishOnlyRequest_When_ReadInProcessAndInARealChild_Then_BothGiveTheSameReading() throws {
        let image = try twoLineImage()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.recognitionLanguages = ["en-US"]
        let inProcess = readings(try TestOCR.perform(request, on: image))
        let child = readings(try TestOCR.recognizeInChild(request, on: image, timeout: 60))
        XCTAssertEqual(child, inProcess)
        XCTAssertFalse(text(child).contains("남은"), "got: \(text(child))")
    }

    // #133 AC3 (failure path)
    func test_Given_AnImageWithHello123_When_ReadByARealChild_Then_GoodbyeIsNotFound() throws {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.customWords = ["Goodbye"]
        let read = text(readings(try TestOCR.recognizeInChild(request, on: try helloImage(), timeout: 60)))
        XCTAssertTrue(read.contains("Hello 123"), "got: \(read)")
        XCTAssertFalse(read.lowercased().contains("goodbye"), "got: \(read)")
    }

    // #133 AC4 (failure path)
    func test_Given_ARealChildAndATimeoutTooShortToFinish_When_Recognizing_Then_TimedOutWithin3sAndTheProcessIsGone() throws {
        let image = try helloImage()
        var pid: pid_t = 0
        let clock = SuspendingClock()
        let start = clock.now
        XCTAssertThrowsError(try TestOCR.recognizeInChild(VNRecognizeTextRequest(), on: image, timeout: 0.01,
                                                          onLaunch: { pid = $0 })) { error in
            guard case .timedOut(let attempts) = error as? TestOCR.Failure, attempts > 0 else {
                return XCTFail("expected the timeout with the locked-screen message, got: \(error)")
            }
        }
        XCTAssertLessThan(clock.now - start, .seconds(3))
        XCTAssertGreaterThan(pid, 0)
        if pid > 0 {
            let alive = kill(pid, 0)
            let code = errno
            XCTAssertEqual(alive, -1, "the child is still there")
            XCTAssertEqual(code, ESRCH)
        }
        XCTAssertEqual(try exchangeLeftovers(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: TestOCR.jobsDirectory.path),
                       "the jobs directory is still there")
    }

    // #133 AC4 (failure path): the child dies before it can answer.
    func test_Given_ARealChildThatExitsWithoutAResult_When_Recognizing_Then_TheErrorNamesItsExitStatus() throws {
        let image = try helloImage()
        let clock = SuspendingClock()
        let start = clock.now
        XCTAssertThrowsError(try TestOCR.recognizeInChild(VNRecognizeTextRequest(), on: image, timeout: 60,
                                                          onLaunch: { _ = kill($0, SIGKILL) })) { error in
            XCTAssertNil(error as? TestOCR.Failure, "not a timeout: \(error)")
            let message = String(describing: error)
            XCTAssertTrue(message.contains("\(SIGKILL)"), "no exit status in: \(message)")
        }
        XCTAssertLessThan(clock.now - start, .seconds(10))
        XCTAssertEqual(try exchangeLeftovers(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: TestOCR.jobsDirectory.path),
                       "the jobs directory is still there")
    }

    // MARK: - #133 perform with its own stall and a spy child

    /// A child that records what it was asked and answers with its own observation, or throws the next queued error.
    private final class SpyChild {
        private(set) var asked: [(customWords: [String], imageWidth: Int, timeout: TimeInterval)] = []
        private(set) var answers: [VNRecognizedTextObservation] = []
        private var failures: [Error]
        init(failures: [Error] = []) { self.failures = failures }

        func ask(_ request: VNRecognizeTextRequest, _ image: CGImage,
                 _ timeout: TimeInterval) throws -> [VNRecognizedTextObservation] {
            asked.append((request.customWords, image.width, timeout))
            if !failures.isEmpty { throw failures.removeFirst() }
            let answer = VNRecognizedTextObservation(boundingBox: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
            answers.append(answer)
            return [answer]
        }
    }

    private func spyRequest(_ word: String) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.customWords = [word]
        return request
    }

    // #133 AC1
    func test_Given_APerformThatTimesOutInProcess_When_PerformedTwiceWithTheSameStall_Then_TheChildAnswersBothWithoutWaiting() throws {
        let image = try helloImage()
        let stall = TestOCR.Stall()
        let spy = SpyChild()

        let first = try TestOCR.perform(spyRequest("first"), on: image, timeout: 0.001,
                                        stall: stall, child: spy.ask)
        XCTAssertEqual(spy.asked.map(\.customWords), [["first"]])
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(first.first === spy.answers.first, "not the child's answer")
        XCTAssertTrue(stall.isStuck)

        let second = try TestOCR.perform(spyRequest("second"), on: image, timeout: 60,
                                         stall: stall, child: spy.ask)
        XCTAssertEqual(spy.asked.map(\.customWords), [["first"], ["second"]], "a stuck stall must go to the child")
        XCTAssertTrue(second.first === spy.answers.last, "not the child's answer")
        XCTAssertEqual(spy.asked.map(\.imageWidth), [image.width, image.width])
        XCTAssertTrue(spy.asked.allSatisfy { $0.timeout > 0 })
    }

    // #133 AC5
    func test_Given_APerformThatFinishesInProcess_When_Performed_Then_TheChildIsNeverAskedAndTheTextIsRead() throws {
        let stall = TestOCR.Stall()
        let spy = SpyChild()
        let results = try TestOCR.perform(spyRequest("Hello"), on: try helloImage(), stall: stall, child: spy.ask)
        XCTAssertEqual(spy.asked.count, 0)
        XCTAssertFalse(stall.isStuck)
        let read = results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        XCTAssertTrue(read.contains("Hello 123"), "got: \(read)")
    }

    // #133 AC4
    func test_Given_AChildThatTimesOutOnceThenAnswers_When_Performed_Then_TheSecondChildsAnswerIsReturned() throws {
        let spy = SpyChild(failures: [TestOCR.Failure.timedOut(attempts: 1)])
        let results = try TestOCR.perform(spyRequest("x"), on: try helloImage(), timeout: 0.001,
                                          stall: TestOCR.Stall(), child: spy.ask)
        XCTAssertEqual(spy.asked.count, 2)
        XCTAssertTrue(results.first === spy.answers.first, "not the child's answer")
    }

    // #133 AC4 (failure path)
    func test_Given_AChildThatTimesOutAndOneAttempt_When_Performed_Then_TimedOutAfterOneAsk() throws {
        let spy = SpyChild(failures: [TestOCR.Failure.timedOut(attempts: 1)])
        let image = try helloImage()
        XCTAssertThrowsError(try TestOCR.perform(spyRequest("x"), on: image, timeout: 0.001, attempts: 1,
                                                 stall: TestOCR.Stall(), child: spy.ask)) { error in
            guard case .timedOut = error as? TestOCR.Failure else { return XCTFail("got: \(error)") }
        }
        XCTAssertEqual(spy.asked.count, 1)
    }

    // #133 AC3 (failure path)
    func test_Given_AChildThatThrowsAnotherError_When_Performed_Then_ItIsPassedOnAfterOneAsk() throws {
        let spy = SpyChild(failures: [RecognitionError()])
        let image = try helloImage()
        XCTAssertThrowsError(try TestOCR.perform(spyRequest("x"), on: image, timeout: 0.001,
                                                 stall: TestOCR.Stall(), child: spy.ask)) { error in
            XCTAssertTrue(error is RecognitionError, "got: \(error)")
        }
        XCTAssertEqual(spy.asked.count, 1)
    }

    // #133 AC2
    func test_Given_ARequestWithEverySettingChanged_When_EncodedDecodedAndRebuilt_Then_EachSettingKeepsItsValue() throws {
        let source = VNRecognizeTextRequest()
        source.revision = VNRecognizeTextRequestRevision2
        source.recognitionLevel = .fast
        source.recognitionLanguages = ["ko-KR"]
        source.usesLanguageCorrection = false
        source.customWords = ["Pikachu", "남은 칸"]
        source.minimumTextHeight = 0.25
        source.automaticallyDetectsLanguage = true
        source.regionOfInterest = CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.25)

        let settings = TestOCR.Settings(source)
        let decoded = try JSONDecoder().decode(TestOCR.Settings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded, settings)
        let request = decoded.makeRequest()

        XCTAssertEqual(request.revision, VNRecognizeTextRequestRevision2)
        XCTAssertEqual(request.recognitionLevel, .fast)
        XCTAssertEqual(request.recognitionLanguages, ["ko-KR"])
        XCTAssertFalse(request.usesLanguageCorrection)
        XCTAssertEqual(request.customWords, ["Pikachu", "남은 칸"])
        XCTAssertEqual(request.minimumTextHeight, 0.25)
        XCTAssertTrue(request.automaticallyDetectsLanguage)
        XCTAssertEqual(request.regionOfInterest, CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.25))
    }

    // #133 AC5
    func test_Given_AParentEnvironmentWithCoverageAndXCTestVariables_When_BuildingTheChildEnvironment_Then_OnlyTheRestIsKept() {
        let job = URL(fileURLWithPath: "/tmp/ptb-ocr-job-under-test")
        let environment = TestOCR.childEnvironment(job: job, from: [
            "LLVM_PROFILE_FILE": "/tmp/parent.profraw",
            TestOCR.jobVariable: "/tmp/some-other-job",
            "XCTestConfigurationFilePath": "/tmp/config",
            "XCTestBundlePath": "/tmp/bundle.xctest",
            "XCTestSessionIdentifier": "session",
            "PTB_UNRELATED": "keep me",
        ])
        XCTAssertEqual(environment["LLVM_PROFILE_FILE"], "/dev/null")
        XCTAssertEqual(environment[TestOCR.jobVariable], job.path)
        XCTAssertNil(environment["XCTestConfigurationFilePath"])
        XCTAssertNil(environment["XCTestBundlePath"])
        XCTAssertNil(environment["XCTestSessionIdentifier"])
        XCTAssertEqual(environment["PTB_UNRELATED"], "keep me")
    }

    // #133 AC4 (failure path)
    func test_Given_InProcessAndChildBothTimedOut_When_RecognizingAgain_Then_TimedOutIsThrownWithoutAskingEither() {
        let gate = makeBlocker()
        let inProcess = Counter()
        let child = Counter()
        let stall = TestOCR.Stall()
        let run: @Sendable () throws -> Int = { _ = inProcess.next(); gate.wait(); return 0 }
        XCTAssertThrowsError(try TestOCR.recognize(stall: stall, timeout: 0.3, inProcess: run, inChild: { () -> Int in
            _ = child.next()
            throw TestOCR.Failure.timedOut(attempts: 1)
        }))
        XCTAssertThrowsError(try TestOCR.recognize(stall: stall, timeout: 30, inProcess: run,
                                                   inChild: { child.next() })) { error in
            guard case .timedOut = error as? TestOCR.Failure else { return XCTFail("got: \(error)") }
        }
        XCTAssertEqual(inProcess.value, 1)
        XCTAssertEqual(child.value, 1)
    }

    // #133 AC3 (failure path)
    func test_Given_AChildThatThrewAnotherError_When_RecognizingAgain_Then_TheChildIsAskedAgain() throws {
        let gate = makeBlocker()
        let child = Counter()
        let stall = TestOCR.Stall()
        let run: @Sendable () throws -> Int = { gate.wait(); return 0 }
        XCTAssertThrowsError(try TestOCR.recognize(stall: stall, timeout: 0.3, inProcess: run, inChild: { () -> Int in
            _ = child.next()
            throw RecognitionError()
        })) { error in
            XCTAssertTrue(error is RecognitionError, "got: \(error)")
        }
        let value = try TestOCR.recognize(stall: stall, timeout: 30, inProcess: run, inChild: { child.next() })
        XCTAssertEqual(value, 2)
    }
}
