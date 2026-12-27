import CoreGraphics
import Foundation
import IOKit
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Vision OCR for tests, with a timeout. Vision can block forever inside `TextRecognition` (#29), and a
/// direct `VNImageRequestHandler.perform` has no timeout, so a stuck call hangs the whole test run.
/// A stall never recovers in the process it happens in, while other processes keep working (#133), so after the
/// first in-process timeout every recognition in this process runs in a child `xctest` process instead.
enum TestOCR {
    enum Failure: Error, Equatable, CustomStringConvertible, LocalizedError {
        case timedOut(attempts: Int)

        var description: String {
            switch self {
            case .timedOut(let attempts):
                return "Vision OCR did not finish within the timeout after \(attempts) attempt(s). "
                    + TestOCR.timeoutMessage(screenLocked: TestOCR.isScreenLocked())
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
    fileprivate final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: T
        init(_ value: T) { stored = value }
        func get() -> T { lock.lock(); defer { lock.unlock() }; return stored }
        func set(_ value: T) { lock.lock(); stored = value; lock.unlock() }
    }

    /// Whether an in-process recognition has timed out. Vision's recognizer then stays blocked for the rest of the
    /// process: `cancel()` does not release it and every later request queues behind it.
    final class Stall: @unchecked Sendable {
        private let stuck = Box(false)
        fileprivate let childFailure = Box<Failure?>(nil)   // set once a child timed out too
        var isStuck: Bool { stuck.get() }
        fileprivate func markStuck() { stuck.set(true) }
    }

    static let stall = Stall()

    /// `timeout` bounds the in-process run. `attempts` only matters after a stall: more than one allows a second
    /// child when the first one times out.
    static func perform(_ request: VNRecognizeTextRequest, on image: CGImage,
                        timeout: TimeInterval = 15, attempts: Int = 3, stall: Stall = TestOCR.stall,
                        child: (VNRecognizeTextRequest, CGImage, TimeInterval) throws -> [VNRecognizedTextObservation]
                            = { try TestOCR.recognizeInChild($0, on: $1, timeout: $2) }
    ) throws -> [VNRecognizedTextObservation] {
        let boxed = Box(image)
        let settings = Settings(request)
        let live = Box<VNRecognizeTextRequest?>(nil)
        return try recognize(stall: stall, timeout: timeout, inProcess: {
            let copy = settings.makeRequest()
            live.set(copy)
            return Box(try read(copy, on: boxed.get()))
        }, inChild: {
            live.get()?.cancel()
            func ask() throws -> Box<[VNRecognizedTextObservation]> { Box(try child(request, image, 30)) }
            do { return try ask() } catch Failure.timedOut where attempts > 1 { return try ask() }
        }).get()
    }

    /// Runs `inProcess` once; on a timeout, and on every later call with the same `stall`, asks `inChild`.
    /// A result or a thrown error of `inProcess` passes straight through. After `inChild` has timed out, later
    /// calls throw that at once and ask neither: with the screen locked, each would otherwise wait for its children.
    static func recognize<T: Sendable>(stall: Stall, timeout: TimeInterval,
                                       inProcess: @escaping @Sendable () throws -> T,
                                       inChild: () throws -> T) throws -> T {
        if let failure = stall.childFailure.get() { throw failure }
        if !stall.isStuck {
            do {
                return try withTimeout(timeout, attempts: 1, inProcess)
            } catch Failure.timedOut {
                stall.markStuck()
                FileHandle.standardError.write(Data("TestOCR: stuck in this process, using child processes\n".utf8))
            }
        }
        do {
            return try inChild()
        } catch let failure as Failure {
            stall.childFailure.set(failure)
            throw failure
        }
    }

    // MARK: - Child process

    /// Set only in a child: the directory holding its job. `TestOCRWorkerTests` is skipped without it.
    static let jobVariable = "PTB_OCR_JOB"

    private struct ChildError: Error, CustomStringConvertible, LocalizedError {
        let description: String
        var errorDescription: String? { description }
    }

    /// The request settings the callers use, for a fresh in-process request and for a child's.
    struct Settings: Codable, Equatable, Sendable {
        let level: Int
        let languages: [String]
        let correction: Bool
        let customWords: [String]
        let minimumTextHeight: Float
        let detectsLanguage: Bool
        let regionOfInterest: CGRect
        let revision: Int

        init(_ request: VNRecognizeTextRequest) {
            level = request.recognitionLevel.rawValue
            languages = request.recognitionLanguages
            correction = request.usesLanguageCorrection
            customWords = request.customWords
            minimumTextHeight = request.minimumTextHeight
            detectsLanguage = request.automaticallyDetectsLanguage
            regionOfInterest = request.regionOfInterest
            revision = request.revision
        }

        func makeRequest() -> VNRecognizeTextRequest {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = VNRequestTextRecognitionLevel(rawValue: level) ?? .accurate
            request.recognitionLanguages = languages
            request.usesLanguageCorrection = correction
            request.customWords = customWords
            request.minimumTextHeight = minimumTextHeight
            request.automaticallyDetectsLanguage = detectsLanguage
            request.regionOfInterest = regionOfInterest
            request.revision = revision
            return request
        }
    }

    private static func read(_ request: VNRecognizeTextRequest,
                             on image: CGImage) throws -> [VNRecognizedTextObservation] {
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results ?? []
    }

    /// This process's folder for child jobs: the only place an exchange writes.
    static var jobsDirectory: URL {
        URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ptb-ocr-\(getpid())")
    }

    static func childEnvironment(job: URL, from parent: [String: String]) -> [String: String] {
        var environment = parent
        for name in ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"] {
            environment[name] = nil
        }
        environment["LLVM_PROFILE_FILE"] = "/dev/null"   // leave the parent's coverage profile alone
        environment[jobVariable] = job.path
        return environment
    }

    /// The same recognition in a new `xctest` process running only the worker test. The same tool, so that its
    /// Neural Engine models are already compiled (a new executable waits about 10 s per model).
    static func recognizeInChild(_ request: VNRecognizeTextRequest, on image: CGImage, timeout: TimeInterval,
                                 onLaunch: (pid_t) -> Void = { _ in }) throws -> [VNRecognizedTextObservation] {
        let job = jobsDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: job, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: job)
            rmdir(jobsDirectory.path)   // fails, and stays, while another job is in it
        }

        guard let png = CGImageDestinationCreateWithURL(job.appendingPathComponent("image.png") as CFURL,
                                                        UTType.png.identifier as CFString, 1, nil) else {
            throw ChildError(description: "TestOCR: cannot write the child's image")
        }
        CGImageDestinationAddImage(png, image, nil)
        guard CGImageDestinationFinalize(png) else {
            throw ChildError(description: "TestOCR: cannot write the child's image")
        }
        try JSONEncoder().encode(Settings(request)).write(to: job.appendingPathComponent("request.json"))

        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["-XCTest", "PokeTokenBarTests.TestOCRWorkerTests/test_answerTheParentsJob",
                             Bundle(for: TestOCRWorkerTests.self).bundlePath]
        process.environment = childEnvironment(job: job, from: ProcessInfo.processInfo.environment)
        process.standardOutput = FileHandle.nullDevice   // an unread pipe would fill up and block the child
        process.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)         // not the main run loop: callers block the main actor
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        onLaunch(process.processIdentifier)
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            kill(process.processIdentifier, SIGKILL)
            exited.wait()
            throw Failure.timedOut(attempts: 1)
        }

        if let message = try? String(contentsOf: job.appendingPathComponent("error.txt"), encoding: .utf8) {
            throw ChildError(description: message)
        }
        guard let data = try? Data(contentsOf: job.appendingPathComponent("result.plist")) else {
            let kind = process.terminationReason == .uncaughtSignal ? "signal" : "exit status"
            throw ChildError(description: "TestOCR: the child ended with \(kind) \(process.terminationStatus) "
                             + "and no result")
        }
        return try PropertyListDecoder().decode([Data].self, from: data).map {
            guard let observation = try NSKeyedUnarchiver.unarchivedObject(
                ofClass: VNRecognizedTextObservation.self, from: $0) else {
                throw ChildError(description: "TestOCR: the child's result holds no observation")
            }
            return observation
        }
    }

    /// The child's side: recognizes in this process only, so a child never starts a child.
    static func answer(jobIn job: URL) throws {
        alarm(60)   // a stalled child ends itself even if its parent was killed
        do {
            let settings = try JSONDecoder().decode(
                Settings.self, from: Data(contentsOf: job.appendingPathComponent("request.json")))
            guard let source = CGImageSourceCreateWithURL(
                    job.appendingPathComponent("image.png") as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw ChildError(description: "TestOCR: the child cannot read its image")
            }
            // One by one: an array archived at once fails to decode.
            let observations = try read(settings.makeRequest(), on: image).map {
                try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
            }
            try PropertyListEncoder().encode(observations)
                .write(to: job.appendingPathComponent("result.plist"), options: .atomic)
        } catch {
            try "\(error)".write(to: job.appendingPathComponent("error.txt"), atomically: true, encoding: .utf8)
        }
    }

    static func withTimeout<T: Sendable>(_ timeout: TimeInterval, attempts: Int,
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
        }
        throw Failure.timedOut(attempts: max(attempts, 1))
    }
}
