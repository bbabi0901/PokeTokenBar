import XCTest
@testable import PokeTokenBar

// Issue #125 AC3 (every URLSession use sits behind an AppEnv gate) and AC4 (swift test never resolves the
// user's real state folder).
//
// Interface pinned for the implementer:
//   Core/AppEnv.swift       `static var allowsLiveContentFetch: Bool` (see SpriteNetworkGateScenarioTests)
//   Core/AppStatePaths.swift `directory()` with no PTB_STATE_DIR override, inside a test process, returns
//       `<NSTemporaryDirectory()>/PokeTokenBar-tests-<pid>` (created on demand, stable within the process).
//       Detect the test process with a small AppEnv helper (e.g. `NSClassFromString("XCTestCase") != nil`).
//       App and `swift run` behavior is unchanged.
//   Every other `.applicationSupportDirectory` lookup under Sources/ (SpriteStore.init default,
//       SpriteLoader.cacheDir, PokeAPIClient.defaultBaseIndexFile, UsageStore parity snapshot,
//       LocalUsageCache.defaultFileURL) goes through AppStatePaths.directory().

final class NetworkAndStateGateScenarioTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Files under Sources/ that may call URLSession without a content/limits gate, with the reason.
    /// A stale entry (file gone, or no URLSession left) fails the test so the list cannot rot.
    static let allowList: [String: String] = [
        "UpdateChecker.swift": """
            Automatic (launch and popover open) as well as the manual Settings button, but the fork build \
            keeps it off (`enabledInThisBuild = false`, so `check()` returns before any request) and every \
            test injects `fetchLatest`. Revisit if `enabledInThisBuild` ever flips.
            """,
    ]

    /// Non-comment lines only: a commented-out guard must not satisfy the scan.
    static func codeLines(_ source: String) -> [String] {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
    }

    /// Files whose code uses URLSession but never checks an AppEnv gate (and are not allow-listed).
    static func ungated(_ files: [(name: String, source: String)]) -> [String] {
        files.compactMap { file in
            let lines = codeLines(file.source)
            guard lines.contains(where: { $0.contains("URLSession") }) else { return nil }
            if allowList[file.name] != nil { return nil }
            let gated = lines.contains {
                $0.contains("AppEnv.allowsLiveContentFetch") || $0.contains("AppEnv.allowsLiveLimitsFetch")
            }
            return gated ? nil : file.name
        }.sorted()
    }

    private func swiftFiles(under relative: String) throws -> [(name: String, source: String)] {
        let root = Self.repoRoot.appendingPathComponent(relative)
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var out: [(String, String)] = []
        for case let url as URL in walker where url.pathExtension == "swift" {
            out.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        return out
    }

    // MARK: AC3

    func test_Given_Sources_When_scanning_for_URLSession_Then_every_file_that_uses_it_checks_an_AppEnv_gate() throws {
        let files = try swiftFiles(under: "Sources")
        XCTAssertGreaterThan(files.filter { $0.source.contains("URLSession") }.count, 8, "scan found nothing — layout changed?")
        XCTAssertEqual(Self.ungated(files), [], """
            These files send requests with no `AppEnv.allowsLiveContentFetch` (public content) or \
            `AppEnv.allowsLiveLimitsFetch` (credentials) check. Put the guard at the network call, or \
            add the file to `allowList` with a reason.
            """)
    }

    /// The three files named by #125 must use the content gate itself, not just any gate.
    func test_Given_the_sprite_and_PokeAPI_code_When_scanning_Then_each_checks_allowsLiveContentFetch_and_AppEnv_defines_it() throws {
        let files = try swiftFiles(under: "Sources")
        for name in ["SpriteLoader.swift", "PokeAPIClient.swift", "PokemonNameLocalization.swift"] {
            let file = try XCTUnwrap(files.first { $0.name == name }, "\(name) not found")
            XCTAssertTrue(Self.codeLines(file.source).contains { $0.contains("AppEnv.allowsLiveContentFetch") },
                          "\(name) must guard its network calls with AppEnv.allowsLiveContentFetch")
        }
        let env = try XCTUnwrap(files.first { $0.name == "AppEnv.swift" })
        XCTAssertTrue(Self.codeLines(env.source).contains { $0.contains("static var allowsLiveContentFetch") })
    }

    func test_Given_the_allow_list_When_scanning_Then_no_entry_is_stale() throws {
        let files = try swiftFiles(under: "Sources")
        for (name, reason) in Self.allowList {
            let file = try XCTUnwrap(files.first { $0.name == name }, "allow-listed \(name) no longer exists")
            XCTAssertTrue(Self.codeLines(file.source).contains { $0.contains("URLSession") },
                          "\(name) no longer uses URLSession — drop it from the allow list")
            XCTAssertFalse(reason.isEmpty)
        }
    }

    /// Failure injection: the scan itself must reject an ungated call, a guard that only appears in a
    /// comment, and accept a real guard. (Proves the scan is not vacuous.)
    func test_Given_synthetic_sources_When_the_scan_runs_Then_it_flags_exactly_the_ungated_ones() {
        let flagged = Self.ungated([
            ("Bare.swift", "let (d, _) = try await URLSession.shared.data(from: url)"),
            ("CommentOnly.swift", "// guard AppEnv.allowsLiveContentFetch else { return nil }\nURLSession.shared.data(from: u)"),
            ("Gated.swift", "guard AppEnv.allowsLiveContentFetch else { return nil }\nURLSession.shared.data(from: u)"),
            ("LimitsGated.swift", "guard AppEnv.allowsLiveLimitsFetch else { return nil }\nURLSession.shared.data(from: u)"),
            ("NoNetwork.swift", "let x = 1"),
        ])
        XCTAssertEqual(flagged, ["Bare.swift", "CommentOnly.swift"])
    }

    // MARK: AC4

    private var realFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PokeTokenBar").resolvingSymlinksInPath()
    }

    func test_Given_no_PTB_STATE_DIR_When_the_test_process_asks_for_the_state_directory_Then_it_is_a_per_process_temp_dir_not_the_real_folder() {
        let previous = ProcessInfo.processInfo.environment["PTB_STATE_DIR"]
        setenv("PTB_STATE_DIR", "", 1)
        defer { if let previous { setenv("PTB_STATE_DIR", previous, 1) } else { unsetenv("PTB_STATE_DIR") } }

        let dir = AppStatePaths.directory().resolvingSymlinksInPath()
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
        XCTAssertNotEqual(dir.path, realFolder.path, "swift test resolved the user's real state folder")
        XCTAssertFalse(dir.path.hasPrefix(realFolder.path))
        XCTAssertTrue(dir.path.hasPrefix(temp.path), "expected a dir under \(temp.path), got \(dir.path)")
        XCTAssertTrue(dir.lastPathComponent.contains("\(ProcessInfo.processInfo.processIdentifier)"),
                      "the dir should be unique to this test process: \(dir.lastPathComponent)")
        XCTAssertEqual(AppStatePaths.directory().resolvingSymlinksInPath().path, dir.path, "stable within the process")
    }

    func test_Given_PTB_STATE_DIR_is_set_When_asking_for_the_state_directory_Then_the_override_still_wins() {
        let previous = ProcessInfo.processInfo.environment["PTB_STATE_DIR"]
        let custom = FileManager.default.temporaryDirectory.appendingPathComponent("ptb-override-\(UUID().uuidString)")
        setenv("PTB_STATE_DIR", custom.path, 1)
        defer {
            if let previous { setenv("PTB_STATE_DIR", previous, 1) } else { unsetenv("PTB_STATE_DIR") }
            try? FileManager.default.removeItem(at: custom)
        }
        XCTAssertEqual(AppStatePaths.directory().resolvingSymlinksInPath().path,
                       custom.resolvingSymlinksInPath().path)
    }

    /// Sources must reach the app folder through AppStatePaths so the rule above covers every store.
    func test_Given_Sources_When_scanning_for_applicationSupportDirectory_Then_only_AppStatePaths_and_guarded_app_launch_code_use_it() throws {
        let allowed: [String: String] = [
            "AppStatePaths.swift": "the one resolver",
            "PokeTokenBarApp.swift": "one-time TokenMac to PokeTokenBar folder rename at app launch; never runs in tests",
            // UsageStore.writeParitySnapshot is behind `guard AppEnv.isBundledApp`; route it through
            // AppStatePaths anyway if it is touched, but it cannot run under swift test.
            "UsageStore.swift": "parity snapshot, behind guard AppEnv.isBundledApp",
        ]
        var offenders: [String] = []
        for file in try swiftFiles(under: "Sources") where allowed[file.name] == nil {
            if Self.codeLines(file.source).contains(where: { $0.contains(".applicationSupportDirectory") }) {
                offenders.append(file.name)
            }
        }
        XCTAssertEqual(offenders.sorted(), [], "build the path from AppStatePaths.directory() instead")
    }

    /// No test may build the real folder path (reading it counts: see "never test with the real save").
    func test_Given_Tests_When_scanning_for_the_real_state_folder_Then_no_test_file_builds_or_names_it() throws {
        let me = "NetworkAndStateGateScenarioTests.swift"
        var offenders: [String] = []
        for file in try swiftFiles(under: "Tests") where file.name != me {
            let hit = Self.codeLines(file.source).contains {
                $0.contains(".applicationSupportDirectory") || $0.contains("Application Support/PokeTokenBar")
            }
            if hit { offenders.append(file.name) }
        }
        XCTAssertEqual(offenders.sorted(), [], "use AppStatePaths.directory() (a temp dir under swift test) or a temp dir of your own")
    }
}
