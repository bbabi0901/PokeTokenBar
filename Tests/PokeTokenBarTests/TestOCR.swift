import CoreGraphics
import Foundation
import IOKit
import Vision

/// Vision OCR for tests, with a timeout. Vision can block forever inside `TextRecognition` (#29), and a
/// direct `VNImageRequestHandler.perform` has no timeout, so a stuck call hangs the whole test run.
/// Each attempt runs a fresh request on a background queue; a timed-out attempt is cancelled and retried.
enum TestOCR {
    enum Failure: Error, Equatable, CustomStringConvertible, LocalizedError {
        case timedOut(attempts: Int)

        var description: String {
            switch self {
            case .timedOut(let attempts) where attempts > 0:
                return "Vision OCR did not finish within the timeout after \(attempts) attempt(s). "
                    + TestOCR.timeoutMessage(screenLocked: TestOCR.isScreenLocked())
            case .timedOut:
                return "Vision OCR is stuck in this process since an earlier timeout (#29). Rerun the tests."
            }
        }

        var errorDescription: String? { description }
    }

    /// The tail of the timeout message. A locked screen stalls Vision, which is the common cause of a whole run of
    /// OCR failures (#108); a rerun is the fix either way.
    static func timeoutMessage(screenLocked: Bool) -> String {
        screenLocked
            ? "The screen is locked, so this run is invalid (Vision stalls while locked). Rerun with the screen unlocked."
            : "Vision text recognition is stuck in this process (#29). Rerun the tests."
    }

    /// `IOConsoleLocked` on the IORegistry root, true while the login window or lock screen is up.
    static func isScreenLocked() -> Bool {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "IOConsoleLocked" as CFString, kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? Bool) ?? false
    }

    /// Holds a non-Sendable value that only one attempt touches at a time.
    private final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: T
        init(_ value: T) { stored = value }
        func get() -> T { lock.lock(); defer { lock.unlock() }; return stored }
        func set(_ value: T) { lock.lock(); stored = value; lock.unlock() }
    }

    /// Vision's text recognizer stays blocked for the rest of the process once an attempt hangs: `cancel()`
    /// does not release it and every retry queues behind it. After the first `timedOut`, later calls fail
    /// at once instead of each spending `timeout * attempts` seconds.
    private static let wedged = Box(false)

    static func perform(_ request: VNRecognizeTextRequest, on image: CGImage,
                        timeout: TimeInterval = 15, attempts: Int = 3) throws -> [VNRecognizedTextObservation] {
        if wedged.get() { throw Failure.timedOut(attempts: 0) }
        let image = Box(image)
        let template = Box(request)
        let live = Box<[VNRecognizeTextRequest]>([])
        do {
            return try retrying(timeout, attempts: attempts, onTimeout: { _ in live.get().last?.cancel() }) {
                let source = template.get()
                let copy = VNRecognizeTextRequest()
                copy.recognitionLevel = source.recognitionLevel
                copy.recognitionLanguages = source.recognitionLanguages
                copy.usesLanguageCorrection = source.usesLanguageCorrection
                copy.customWords = source.customWords
                copy.minimumTextHeight = source.minimumTextHeight
                copy.automaticallyDetectsLanguage = source.automaticallyDetectsLanguage
                copy.regionOfInterest = source.regionOfInterest
                copy.revision = source.revision
                live.set(live.get() + [copy])
                try VNImageRequestHandler(cgImage: image.get()).perform([copy])
                return Box(copy.results ?? [])
            }.get()
        } catch let failure as Failure {
            wedged.set(true)
            throw failure
        }
    }

    static func withTimeout<T: Sendable>(_ timeout: TimeInterval, attempts: Int,
                                         _ run: @escaping @Sendable () throws -> T) throws -> T {
        try retrying(timeout, attempts: attempts, onTimeout: { _ in }, run)
    }

    private static func retrying<T: Sendable>(_ timeout: TimeInterval, attempts: Int,
                                              onTimeout: (Int) -> Void,
                                              _ run: @escaping @Sendable () throws -> T) throws -> T {
        for attempt in 1...max(attempts, 1) {
            let outcome = Box<Result<T, Error>?>(nil)
            let done = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                outcome.set(Result { try run() })
                done.signal()
            }
            if done.wait(timeout: .now() + timeout) == .success, let result = outcome.get() {
                return try result.get()
            }
            FileHandle.standardError.write(Data("TestOCR: attempt \(attempt) timed out after \(timeout)s\n".utf8))
            onTimeout(attempt)
        }
        throw Failure.timedOut(attempts: max(attempts, 1))
    }
}
