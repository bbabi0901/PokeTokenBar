import XCTest
@testable import PokeTokenBar

/// #17: the fork build never checks for updates (D15). Interfaces assumed:
/// - `UpdateChecker.init(..., enabled: Bool = true)` and `checker.isEnabled`
/// - `UpdateChecker.enabledInThisBuild` (static, false in this build)
/// - `UpdateChecker.forThisBuild(currentVersion:clock:defaults:fetchLatest:)`
/// - `UpdateChecker.showsSettingsSection(updateCheckEnabled:) -> Bool`
final class NoUpdateCheckScenarioTests: XCTestCase {
    private static let url = "https://github.com/chattymin/PokeTokenBar/releases/tag/v2.0.0"

    @MainActor
    private func isolatedDefaults() -> UserDefaults {
        let suite = "NoUpdateCheckScenarioTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }

    // AC1
    @MainActor
    func test_GivenDisabledChecker_WhenCheckAndManualCheck_ThenNoFetchAndNothingAvailableAndNoticeIsCurrent() async {
        var fetches = 0
        let checker = UpdateChecker(currentVersion: "1.0.0", defaults: isolatedDefaults(), enabled: false) {
            fetches += 1
            return UpdateChecker.LatestRelease(tag: "v2.0.0", url: Self.url)
        }

        await checker.check()
        await checker.check(minInterval: 0)

        XCTAssertEqual(fetches, 0)
        XCTAssertNil(checker.available)
        XCTAssertNil(checker.skipped)
        XCTAssertEqual(checker.settingsNotice, .current)
    }

    // AC2
    @MainActor
    func test_GivenSkippedVersionStoredAndDisabledChecker_WhenCheckAndApplyUpdate_ThenSkippedUnchangedAndNotUpdating() async {
        let defaults = isolatedDefaults()
        defaults.set("2.0.0", forKey: UpdateChecker.skippedVersionKey)
        let checker = UpdateChecker(currentVersion: "1.0.0", defaults: defaults, enabled: false) {
            UpdateChecker.LatestRelease(tag: "v3.0.0", url: Self.url)
        }

        await checker.check()
        checker.applyUpdate()

        XCTAssertEqual(defaults.string(forKey: UpdateChecker.skippedVersionKey), "2.0.0")
        XCTAssertFalse(checker.isUpdating)
    }

    // AC3
    func test_GivenThisBuild_WhenReadingEnabledFlag_ThenOff() {
        XCTAssertFalse(UpdateChecker.enabledInThisBuild)
    }

    @MainActor
    func test_GivenThisBuild_WhenAppCreatesCheckerTheAppWay_ThenCheckerIsDisabledAndNeverFetches() async {
        var fetches = 0
        let checker = UpdateChecker.forThisBuild(
            currentVersion: "1.5.0", defaults: isolatedDefaults()
        ) {
            fetches += 1
            return UpdateChecker.LatestRelease(tag: "v9.0.0", url: Self.url)
        }

        await checker.check(minInterval: 0)

        XCTAssertFalse(checker.isEnabled)
        XCTAssertEqual(fetches, 0)
        XCTAssertNil(checker.available)
    }

    // AC4
    func test_GivenDisabledValue_WhenSettingsAsksToDrawUpdateSection_ThenNo() {
        XCTAssertFalse(UpdateChecker.showsSettingsSection(updateCheckEnabled: false))
    }

    func test_GivenEnabledValue_WhenSettingsAsksToDrawUpdateSection_ThenYes() {
        XCTAssertTrue(UpdateChecker.showsSettingsSection(updateCheckEnabled: true))
    }

    // AC5 (failure path: enabled checker behaves as before)
    @MainActor
    func test_GivenEnabledChecker_WhenFetchReturnsNewerVersion_ThenOneFetchAndAvailableIsThatVersion() async {
        var fetches = 0
        let checker = UpdateChecker(currentVersion: "1.0.0", defaults: isolatedDefaults(), enabled: true) {
            fetches += 1
            return UpdateChecker.LatestRelease(tag: "v2.0.0", url: Self.url)
        }

        await checker.check()

        XCTAssertEqual(fetches, 1)
        XCTAssertEqual(checker.available?.version, "2.0.0")
    }

    @MainActor
    func test_GivenEnabledCheckerAndFailingFetch_WhenCheckTwice_ThenTwoFetchesAndNothingAvailable() async {
        var fetches = 0
        let checker = UpdateChecker(currentVersion: "1.0.0", defaults: isolatedDefaults(), enabled: true) {
            fetches += 1
            return nil
        }

        await checker.check()
        await checker.check()

        XCTAssertEqual(fetches, 2)
        XCTAssertNil(checker.available)
    }

    // AC5 (#146): the wiring. The flag tests above pass even if the app builds an enabled checker.
    func test_GivenTheSources_WhenCommentsAreLeftOut_ThenTheAppBuildsTheCheckerForThisBuildAndNothingElseBuildsOne() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var app = ""
        var direct: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            if file.lastPathComponent == "PokeTokenBarApp.swift" { app = code }
            if !file.path.hasSuffix("Core/UpdateChecker.swift"),
               code.range(of: #"\bUpdateChecker(\.init)?\s*\("#, options: .regularExpression) != nil {
                direct.append(file.lastPathComponent)
            }
        }
        XCTAssertTrue(app.contains("UpdateChecker.forThisBuild("), "the app builds the checker for this build")
        XCTAssertEqual(direct, [], "a direct init turns the update check on")
    }
}
