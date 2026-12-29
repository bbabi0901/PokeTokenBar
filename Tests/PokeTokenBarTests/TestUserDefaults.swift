import Foundation

/// Hides Foundation's name in every test file (#147). `removePersistentDomain` leaves an empty plist behind,
/// so a suite made by name piles up in `~/Library/Preferences` run after run. A suite name that is an absolute
/// path is stored at that path instead: here, a folder of this test process, removed when it exits
/// (after a crash, macOS temp cleanup gets it).
final class UserDefaults: Foundation.UserDefaults, @unchecked Sendable {
    static let suiteDirectory: String = {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ptb-test-defaults-\(ProcessInfo.processInfo.processIdentifier)").path
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        atexit { try? FileManager.default.removeItem(atPath: UserDefaults.suiteDirectory) }
        return folder
    }()

    private static func path(_ name: String) -> String {
        name.hasPrefix("/") ? name : "\(suiteDirectory)/\(name)"
    }

    override init?(suiteName: String?) { super.init(suiteName: suiteName.map(Self.path)) }

    override func persistentDomain(forName name: String) -> [String: Any]? {
        super.persistentDomain(forName: Self.path(name))
    }

    override func setPersistentDomain(_ domain: [String: Any], forName name: String) {
        super.setPersistentDomain(domain, forName: Self.path(name))
    }

    override func removePersistentDomain(forName name: String) {
        super.removePersistentDomain(forName: Self.path(name))
    }
}
