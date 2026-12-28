import Foundation

/// Application Support state directory for PokeTokenBarV2 files.
/// `PTB_STATE_DIR` overrides the default for development/QA isolation.
enum AppStatePaths {
    /// Per-process test dir, wiped once on first use so a reused pid never reads an old run's caches.
    private static let testDir: URL = {
        let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("PokeTokenBar-tests-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        return url
    }()

    static func defaultFolder(in base: URL) -> URL {
        base.appendingPathComponent(AppIdentity.name, isDirectory: true)
    }

    static var stateDirOverride: String? { ProcessInfo.processInfo.environment["PTB_STATE_DIR"] }

    static func directory() -> URL {
        let override = (stateDirOverride ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let dir: URL
        if !override.isEmpty {
            dir = URL(fileURLWithPath: override, isDirectory: true)
        } else if AppEnv.isTestProcess {
            // swift test must never resolve the user's real folder.
            dir = testDir
        } else {
            dir = defaultFolder(in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
