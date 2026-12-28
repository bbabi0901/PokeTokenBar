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

    private var stored: [String: Any] { UserDefaults.standard.persistentDomain(forName: suite) ?? [:] }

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

    func test_GivenTheAppLaunchSource_WhenRead_ThenTheImportRunsBeforeTheStoresAndTheTokenMacMoveIsGone() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar/PokeTokenBarApp.swift"), encoding: .utf8)
        let code = source.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        XCTAssertFalse(code.contains("migrateLegacyStorageIfNeeded"))
        XCTAssertFalse(code.contains("TokenMac"))
        XCTAssertTrue(code.contains("FirstLaunchImport.isAllowed("))
        XCTAssertTrue(code.contains("officialBundleID"), "settings come from the official app's domain")

        let run = try XCTUnwrap(code.range(of: "FirstLaunchImport.run("), "the app never imports")
        // The call may sit in a helper: then judge where the helper is called.
        var at = run.lowerBound
        if let function = code[..<at].range(of: "func ", options: .backwards) {
            let name = String(code[function.upperBound...].prefix { $0.isLetter || $0.isNumber })
            if !name.hasPrefix("application") {
                at = try XCTUnwrap(code.range(of: name + "()"), "\(name) is never called").lowerBound
            }
        }
        for store in ["UsageStore()", "CompanionStore()"] {
            let made = try XCTUnwrap(code.range(of: store))
            XCTAssertTrue(at < made.lowerBound, "import must run before \(store) creates the V2 folder")
        }
    }
}
