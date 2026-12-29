import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #143 (D63): the first launch of PokeTokenBarV2 copies the official app's
// folder and settings without ever touching them. Everything here lives in a temp directory and in
// throwaway UserDefaults suites.

/// Fails in the middle of a copy: a directory gets one of its items and then the copy throws; with
/// item-by-item copies the first file succeeds and the second throws. Records every destination.
private final class HalfCopyFileManager: FileManager {
    var failing = true
    private(set) var failures = 0
    private(set) var destinations: [String] = []
    private var files = 0

    override func copyItem(at src: URL, to dst: URL) throws {
        destinations.append(dst.standardizedFileURL.path)
        guard failing else { return try super.copyItem(at: src, to: dst) }
        var isDirectory: ObjCBool = false
        _ = super.fileExists(atPath: src.path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            try super.createDirectory(at: dst, withIntermediateDirectories: false, attributes: nil)
            if let first = try super.contentsOfDirectory(atPath: src.path).sorted().first {
                try super.copyItem(atPath: src.appendingPathComponent(first).path,
                                   toPath: dst.appendingPathComponent(first).path)
            }
        } else {
            files += 1
            if files == 1 { return try super.copyItem(at: src, to: dst) }
        }
        failures += 1
        throw CocoaError(.fileWriteOutOfSpace)
    }

    override func copyItem(atPath src: String, toPath dst: String) throws {
        try copyItem(at: URL(fileURLWithPath: src), to: URL(fileURLWithPath: dst))
    }
}

private struct Entry: Equatable {
    var data: Data?   // nil for a directory
    var permissions: Int
    var modified: Date?
}

final class FirstLaunchImportScenarioTests: XCTestCase {
    private var base: URL!
    private var official: URL { base.appendingPathComponent("PokeTokenBar", isDirectory: true) }
    private var folder: URL { base.appendingPathComponent("PokeTokenBarV2", isDirectory: true) }
    private var suite = ""
    private var settings: UserDefaults!

    private let officialSettings: [String: Any] = [
        "ptb143.difficulty": 2.5,
        "ptb143.petEnabled": true,
        "ptb143.trainer": "official-trainer",
    ]

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("ptb143-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        suite = "ptb143-\(UUID().uuidString)"
        settings = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDownWithError() throws {
        settings.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: base)
    }

    private func write(_ text: String, _ url: URL, permissions: Int) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    private func makeOfficialFolder() throws {
        try write(#"{"save":"official"}"#, official.appendingPathComponent("companion-state.json"), permissions: 0o644)
        try write(#"{"key":"registered-session-key"}"#, official.appendingPathComponent("session-key.json"), permissions: 0o600)
        try write("sprite-bytes", official.appendingPathComponent("sprites/25.gif"), permissions: 0o640)
        try FileManager.default.setAttributes([.posixPermissions: 0o700],
                                              ofItemAtPath: official.appendingPathComponent("sprites").path)
    }

    private func snapshot(_ root: URL, dates: Bool = false) throws -> [String: Entry] {
        var result: [String: Entry] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) {
            let url = root.appendingPathComponent(path)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let isDirectory = attributes[.type] as? FileAttributeType == .typeDirectory
            result[path] = Entry(data: isDirectory ? nil : try Data(contentsOf: url),
                                 permissions: try XCTUnwrap(attributes[.posixPermissions] as? Int),
                                 modified: dates ? attributes[.modificationDate] as? Date : nil)
        }
        return result
    }

    // Read through the suite's handle: the test target stores suites in a temporary folder, and only a
    // `UserDefaults` made there maps the name (#147).
    private var stored: [String: Any] { settings.persistentDomain(forName: suite) ?? [:] }

    private func run(fileManager: FileManager = .default) -> FirstLaunchImport.Outcome {
        FirstLaunchImport.run(officialFolder: official, folder: folder, officialSettings: officialSettings,
                              settings: settings, fileManager: fileManager)
    }

    private var siblings: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: base.path).sorted() }
    }

    // MARK: AC3

    func test_GivenOfficialFolderAndNoV2Folder_WhenImporting_ThenV2HoldsTheSameFilesAndPermissionsAndTheOfficialFolderIsUnchanged() throws {
        try makeOfficialFolder()
        let before = try snapshot(official, dates: true)

        XCTAssertEqual(run(), .imported)

        XCTAssertEqual(try snapshot(folder), try snapshot(official))
        XCTAssertEqual(try snapshot(folder)["session-key.json"]?.permissions, 0o600)
        XCTAssertEqual(try snapshot(official, dates: true), before)
        XCTAssertEqual(try siblings, ["PokeTokenBar", "PokeTokenBarV2"], "copied, not moved, no temporary left")
    }

    func test_GivenOfficialSettings_WhenImporting_ThenTheyAreCopiedAndAValueV2AlreadyHasIsKept() throws {
        try makeOfficialFolder()
        settings.set("v2-trainer", forKey: "ptb143.trainer")

        XCTAssertEqual(run(), .imported)

        XCTAssertEqual(stored["ptb143.difficulty"] as? Double, 2.5)
        XCTAssertEqual(stored["ptb143.petEnabled"] as? Bool, true)
        XCTAssertEqual(stored["ptb143.trainer"] as? String, "v2-trainer")
    }

    func test_GivenNoOfficialFolder_WhenImporting_ThenNothingToImportAndNothingIsCreated() throws {
        XCTAssertEqual(run(), .nothingToImport)
        XCTAssertEqual(try siblings, [])
        XCTAssertNil(stored["ptb143.difficulty"])
    }

    // MARK: AC4

    func test_GivenANewerOfficialFolderAndAnExistingV2Folder_WhenImporting_ThenAlreadyPresentAndNotOneFileChanges() throws {
        try write(#"{"save":"v2"}"#, folder.appendingPathComponent("companion-state.json"), permissions: 0o644)
        try makeOfficialFolder()   // written after the V2 file, so it is newer
        let v2 = try snapshot(folder, dates: true)
        let before = try snapshot(official, dates: true)

        XCTAssertEqual(run(), .alreadyPresent)

        XCTAssertEqual(try snapshot(folder, dates: true), v2)
        XCTAssertEqual(try snapshot(official, dates: true), before)
        XCTAssertNil(stored["ptb143.difficulty"])
    }

    func test_GivenAnEmptyV2Folder_WhenImporting_ThenItIsNotFilled() throws {
        try makeOfficialFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        XCTAssertEqual(run(), .alreadyPresent)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func test_GivenACopyThatFailsInTheMiddle_WhenImporting_ThenFailedWithNoV2NoTemporaryNoSettingsAndTheNextRunImports() throws {
        try makeOfficialFolder()
        let before = try snapshot(official, dates: true)
        let fileManager = HalfCopyFileManager()

        XCTAssertEqual(run(fileManager: fileManager), .failed)

        XCTAssertGreaterThan(fileManager.failures, 0, "the copy must go through the injected FileManager's copyItem")
        for destination in fileManager.destinations {
            let target = folder.standardizedFileURL.path
            XCTAssertFalse(destination == target || destination.hasPrefix(target + "/"),
                           "copy to a temporary name and rename at the end, not straight into the V2 folder: \(destination)")
        }
        XCTAssertEqual(try siblings, ["PokeTokenBar"])
        XCTAssertNil(stored["ptb143.difficulty"])
        XCTAssertNil(stored["ptb143.trainer"])
        XCTAssertEqual(try snapshot(official, dates: true), before)

        XCTAssertEqual(run(), .imported)
        XCTAssertEqual(try snapshot(folder), try snapshot(official))
        XCTAssertEqual(stored["ptb143.difficulty"] as? Double, 2.5)
    }

    func test_GivenAHalfCopyLeftByAKilledLaunch_WhenImportingAgain_ThenV2HoldsOnlyTheOfficialFiles() throws {
        try makeOfficialFolder()
        // Learn the temporary name from a failed run, then leave junk there as a killed process would.
        let fileManager = HalfCopyFileManager()
        XCTAssertEqual(run(fileManager: fileManager), .failed)
        let first = try XCTUnwrap(fileManager.destinations.first)
        try write("junk", URL(fileURLWithPath: first).appendingPathComponent("junk"), permissions: 0o644)

        XCTAssertEqual(run(), .imported)
        XCTAssertEqual(try snapshot(folder), try snapshot(official))
    }

    func test_GivenTheBundledAppOrNotAndAStateDirOverride_WhenAskingWhetherToImport_ThenOnlyTheBundledAppWithoutOverrideMay() {
        XCTAssertTrue(FirstLaunchImport.isAllowed(isBundledApp: true, stateDirOverride: nil))
        // Blank counts as unset, as in AppStatePaths.
        XCTAssertTrue(FirstLaunchImport.isAllowed(isBundledApp: true, stateDirOverride: "  "))
        XCTAssertFalse(FirstLaunchImport.isAllowed(isBundledApp: true, stateDirOverride: "/tmp/qa-state"))
        XCTAssertFalse(FirstLaunchImport.isAllowed(isBundledApp: false, stateDirOverride: nil))
        XCTAssertFalse(FirstLaunchImport.isAllowed(isBundledApp: false, stateDirOverride: "/tmp/qa-state"))
    }

    // MARK: the launch step

    /// Answers for the official bundle id only; any other id gets different settings.
    private func domain(_ id: String) -> [String: Any]? {
        id == "io.github.chattymin.poketokenbar" ? officialSettings : ["ptb143.difficulty": 9.9, "ptb143.foreign": id]
    }

    private var launchFailures = 0

    private func atLaunch(bundled: Bool = true, stateDir: String? = nil, fileManager: FileManager = .default) -> Bool {
        FirstLaunchImport.atLaunch(isBundledApp: bundled, stateDirOverride: stateDir, supportFolder: base,
                                   settings: settings, settingsOfApp: { self.domain($0) },
                                   fileManager: fileManager, onFailure: { self.launchFailures += 1 })
    }

    func test_GivenAnOfficialFolderAndOfficialSettings_WhenLaunching_ThenBothAreImportedFromTheOfficialNamesAndTheLaunchGoesOn() throws {
        try makeOfficialFolder()

        XCTAssertTrue(atLaunch())

        XCTAssertEqual(try snapshot(folder), try snapshot(official))
        XCTAssertEqual(stored["ptb143.difficulty"] as? Double, 2.5)
        XCTAssertEqual(stored["ptb143.trainer"] as? String, "official-trainer")
        XCTAssertNil(stored["ptb143.foreign"], "settings read from another app's domain")
        XCTAssertEqual(launchFailures, 0)
    }

    func test_GivenAV2FolderWithItsOwnSave_WhenLaunching_ThenTheLaunchGoesOnAndNothingChanges() throws {
        try makeOfficialFolder()
        try write(#"{"save":"already-v2"}"#, folder.appendingPathComponent("companion-state.json"), permissions: 0o644)
        let before = try snapshot(folder, dates: true)

        XCTAssertTrue(atLaunch())

        XCTAssertEqual(try snapshot(folder, dates: true), before)
        XCTAssertNil(stored["ptb143.difficulty"])
        XCTAssertEqual(launchFailures, 0)
    }

    func test_GivenOnlyAnUnrelatedFolder_WhenLaunching_ThenTheLaunchGoesOnAndNothingIsImported() throws {
        try write("old", base.appendingPathComponent("TokenMac/companion-state.json"), permissions: 0o644)

        XCTAssertTrue(atLaunch())

        XCTAssertEqual(try siblings, ["TokenMac"])
        XCTAssertNil(stored["ptb143.difficulty"])
        XCTAssertEqual(launchFailures, 0)
    }

    func test_GivenACopyThatFailsAtLaunch_WhenLaunching_ThenOnFailureRunsOnceTheLaunchStopsAndTheNextLaunchImports() throws {
        try makeOfficialFolder()
        let fileManager = HalfCopyFileManager()

        XCTAssertFalse(atLaunch(fileManager: fileManager), "a failed import must stop the launch")

        XCTAssertGreaterThan(fileManager.failures, 0)
        XCTAssertEqual(launchFailures, 1)
        XCTAssertEqual(try siblings, ["PokeTokenBar"])
        XCTAssertNil(stored["ptb143.difficulty"])

        XCTAssertTrue(atLaunch())
        XCTAssertEqual(launchFailures, 1)
        XCTAssertEqual(try snapshot(folder), try snapshot(official))
    }

    func test_GivenAProcessThatIsNotTheBundledApp_WhenLaunching_ThenTheLaunchGoesOnAndNothingIsCopied() throws {
        try makeOfficialFolder()

        XCTAssertTrue(atLaunch(bundled: false))

        XCTAssertEqual(try siblings, ["PokeTokenBar"])
        XCTAssertNil(stored["ptb143.difficulty"])
        XCTAssertEqual(launchFailures, 0)
    }

    func test_GivenTheBundledAppWithPTBStateDirSet_WhenLaunching_ThenTheLaunchGoesOnAndNothingIsCopied() throws {
        try makeOfficialFolder()

        XCTAssertTrue(atLaunch(stateDir: base.appendingPathComponent("qa-state").path))

        XCTAssertEqual(try siblings, ["PokeTokenBar"])
        XCTAssertNil(stored["ptb143.difficulty"])
        XCTAssertEqual(launchFailures, 0)
    }

    // MARK: the app's call (only the source can show it)

    func test_GivenTheAppLaunchSource_WhenRead_ThenItsSingleAtLaunchCallPassesTheRealValuesStopsOnFailureAndRunsFirst() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar/PokeTokenBarApp.swift"), encoding: .utf8)
        let code = source.components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"(^|\s)//.*$"#, with: "", options: .regularExpression) }
            .joined(separator: "\n")
        XCTAssertFalse(code.contains("migrateLegacyStorageIfNeeded"))
        XCTAssertFalse(code.contains("TokenMac"))
        XCTAssertFalse(code.contains("FirstLaunchImport.run("), "the app imports through atLaunch only")

        let calls = code.components(separatedBy: "FirstLaunchImport.atLaunch(")
        XCTAssertEqual(calls.count, 2, "exactly one atLaunch call")
        let call = try XCTUnwrap(code.range(of: "FirstLaunchImport.atLaunch("), "the app never imports")

        // Split the call into its labelled arguments.
        var depth = 0, current = "", parts: [String] = []
        var end = code.endIndex
        for index in code[call.upperBound...].indices {
            let character = code[index]
            if "([{".contains(character) { depth += 1 }
            if ")]}".contains(character) { depth -= 1 }
            if depth < 0 { end = code.index(after: index); break }
            if character == "," && depth == 0 { parts.append(current); current = "" } else { current.append(character) }
        }
        parts.append(current)
        var arguments: [String: String] = [:]
        for part in parts {
            guard let colon = part.firstIndex(of: ":") else { continue }
            arguments[part[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)] =
                part[part.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        XCTAssertTrue(code[..<call.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("guard"))
        XCTAssertNotNil(code[end...].range(of: #"^\s*else\s*\{\s*return\s*\}"#, options: .regularExpression),
                        "a failed import must leave the launch")
        XCTAssertEqual(arguments["isBundledApp"], "AppEnv.isBundledApp")
        XCTAssertEqual(arguments["stateDirOverride"], "AppStatePaths.stateDirOverride")
        XCTAssertNotNil(arguments["onFailure"]?.range(of: "NSApp.terminate("), "a failed import quits the app")
        XCTAssertTrue([nil, ".default", "FileManager.default"].contains(arguments["fileManager"]))
        XCTAssertTrue([".standard", "UserDefaults.standard"].contains(arguments["settings"] ?? ""))

        let lookup = try XCTUnwrap(arguments["settingsOfApp"])
        let reads = [#"^\{\s*(\w+)\s+in\s+(return\s+)?UserDefaults\.standard\.persistentDomain\(forName:\s*\1\)\s*\}$"#,
                     #"^\{\s*UserDefaults\.standard\.persistentDomain\(forName:\s*\$0\)\s*\}$"#,
                     #"^UserDefaults\.standard\.persistentDomain\(forName:\)$"#]
        XCTAssertTrue(reads.contains { lookup.range(of: $0, options: .regularExpression) != nil },
                      "the settings come from the domain atLaunch asks for: \(lookup)")

        // The real Application Support folder, inline or through one constant.
        var support = try XCTUnwrap(arguments["supportFolder"])
        if let constant = code.range(of: "let \(support) = ") {
            support = String(code[constant.upperBound...].prefix { $0 != "\n" })
        }
        XCTAssertEqual(support, "FileManager.default.urls(for: .application" + "SupportDirectory, in: .userDomainMask)[0]")

        let function = try XCTUnwrap(code[..<call.lowerBound].range(of: "func ", options: .backwards))
        XCTAssertTrue(code[function.upperBound...].hasPrefix("application"), "guard's return must leave the launch itself")
        for later in ["CrashReporter.install(", "UsageStore()", "CompanionStore()"] {
            let found = try XCTUnwrap(code.range(of: later), later)
            XCTAssertTrue(call.lowerBound < found.lowerBound, "import must run before \(later)")
        }
    }
}
