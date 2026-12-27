import XCTest

/// The child side of `TestOCR.recognizeInChild` (#133). Skipped unless a parent test process launched this one
/// with a job.
final class TestOCRWorkerTests: XCTestCase {
    func test_answerTheParentsJob() throws {
        guard let path = ProcessInfo.processInfo.environment[TestOCR.jobVariable] else {
            throw XCTSkip("runs only in a child of TestOCR.recognizeInChild")
        }
        try TestOCR.answer(jobIn: URL(fileURLWithPath: path))
    }
}
