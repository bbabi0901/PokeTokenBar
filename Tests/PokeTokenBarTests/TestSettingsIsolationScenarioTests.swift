import XCTest

// Scenario tests for issue #147: settings suites made by tests live in a temporary folder of the test
// process, not in ~/Library/Preferences (every empty plist left there stays for good).

/// Ways for test code to reach a named domain without the support file (`TestUserDefaults.swift`).
private let bypasses = [
    #"Foundation\s*\.\s*UserDefaults\s*(\.\s*init\s*)?\(\s*suiteName"#,
    #"NSUserDefaults\s*(\.\s*init\s*)?\(\s*suiteName"#,
    #"typealias\s+\w+\s*=\s*(Foundation\s*\.\s*|NS)UserDefaults\b"#,
    #"\bstandard\s*[?!]?\s*\.\s*setPersistentDomain\b"#,
    #"\bCFPreferencesSet\w*"#,
    // `.init(suiteName:)` with the type left to inference can be Foundation's: only `UserDefaults.init` is allowed.
    #"(?<!UserDefaults)(?<!UserDefaults )\.\s*init\s*\(\s*suiteName"#,
    #"Foundation\s*\.\s*UserDefaults\s*(\.\s*init\s*)?\(\s*\)\s*\.\s*setPersistentDomain\b"#,
    // `.standard` kept in a variable that later writes a domain.
    #"(?s)\b(\w+)\s*(:\s*[\w.]+[?!]?\s*)?=\s*(Foundation\s*\.\s*)?(UserDefaults\s*)?\.\s*standard\b(?!\s*\.).*\b\1\s*[?!]?\s*\.\s*setPersistentDomain\b"#,
]

private func goesAround(_ source: String) -> Bool {
    let code = source.replacingOccurrences(of: #"(?m)^\s*//.*$"#, with: "", options: .regularExpression)
    return bypasses.contains { code.range(of: $0, options: .regularExpression) != nil }
}

final class TestSettingsIsolationScenarioTests: XCTestCase {
    private let preferences = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences", isDirectory: true)

    /// A suite with a unique name. Teardown removes the domain and exactly the file of that name, so a red run
    /// does not leave its own leftover.
    private func makeSuite() throws -> (String, UserDefaults) {
        let name = "ptb147-isolation-\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        let leftover = preferences.appendingPathComponent("\(name).plist")
        addTeardownBlock {
            let handle = UserDefaults(suiteName: name)
            handle?.removePersistentDomain(forName: name)
            handle?.synchronize()
            try? FileManager.default.removeItem(at: leftover)
        }
        return (name, suite)
    }

    // MARK: AC1

    func test_GivenASuiteMadeInATest_WhenAValueIsStoredAndSynchronized_ThenThePlistIsInTheTemporaryFolderAndNotInPreferences() throws {
        let (name, suite) = try makeSuite()

        suite.set(147, forKey: "ptb147.value")
        suite.synchronize()

        let folder = URL(fileURLWithPath: UserDefaults.suiteDirectory, isDirectory: true).resolvingSymlinksInPath()
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        XCTAssertTrue(folder.path.hasPrefix(temporary.path + "/"), "not a temporary folder: \(folder.path)")
        // cfprefsd writes the file; once it is here, an absent file in Preferences means something.
        let plist = folder.appendingPathComponent("\(name).plist")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: plist.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(NSDictionary(contentsOf: plist)?["ptb147.value"] as? Int, 147, "no plist at \(plist.path)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: preferences.appendingPathComponent("\(name).plist").path))
    }

    func test_GivenADomainWrittenByName_WhenTheSuiteOfThatNameReads_ThenItHasTheValueAndNoFileIsInPreferences() throws {
        let (name, suite) = try makeSuite()
        let leftover = preferences.appendingPathComponent("\(name).plist")
        addTeardownBlock {
            // Only a red run has this file: the write went to the real domain of that name.
            guard FileManager.default.fileExists(atPath: leftover.path) else { return }
            UserDefaults.standard.removePersistentDomain(forName: name)
            UserDefaults.standard.synchronize()
            try? FileManager.default.removeItem(at: leftover)
        }

        UserDefaults().setPersistentDomain(["ptb147.byName": "written"], forName: name)
        suite.synchronize()

        XCTAssertEqual(suite.string(forKey: "ptb147.byName"), "written")
        let plist = URL(fileURLWithPath: UserDefaults.suiteDirectory).appendingPathComponent("\(name).plist")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: plist.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: plist.path), "no plist at \(plist.path)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))
    }

    // MARK: AC2

    func test_GivenASuiteWithAValue_WhenASecondHandleOpensTheSameName_ThenItReadsTheValueAndThePersistentDomain() throws {
        let (name, suite) = try makeSuite()
        suite.set("first", forKey: "ptb147.shared")

        let second = try XCTUnwrap(UserDefaults(suiteName: name))

        XCTAssertEqual(second.string(forKey: "ptb147.shared"), "first")
        XCTAssertEqual(second.persistentDomain(forName: name) as NSDictionary?, ["ptb147.shared": "first"])
        // Product code takes the Foundation type and must see the same domain.
        let asProductSeesIt: Foundation.UserDefaults = second
        XCTAssertEqual(asProductSeesIt.persistentDomain(forName: name)?["ptb147.shared"] as? String, "first")
    }

    func test_GivenASuiteWithAValue_WhenTheDomainIsRemoved_ThenBothHandlesReadNothing() throws {
        let (name, suite) = try makeSuite()
        let second = try XCTUnwrap(UserDefaults(suiteName: name))
        suite.set("gone", forKey: "ptb147.removed")
        XCTAssertEqual(second.string(forKey: "ptb147.removed"), "gone")

        second.removePersistentDomain(forName: name)

        XCTAssertNil(suite.object(forKey: "ptb147.removed"))
        XCTAssertNil(second.object(forKey: "ptb147.removed"))
        XCTAssertNil(suite.persistentDomain(forName: name)?["ptb147.removed"])
    }

    /// The teardown form some tests use: `UserDefaults().removePersistentDomain(forName:)`.
    func test_GivenASuiteWithAValue_WhenAPlainHandleRemovesTheDomainByName_ThenTheSuiteReadsNothing() throws {
        let (name, suite) = try makeSuite()
        suite.set("plain", forKey: "ptb147.plain")

        UserDefaults().removePersistentDomain(forName: name)

        XCTAssertNil(suite.object(forKey: "ptb147.plain"))
    }

    func test_GivenTwoNames_WhenEachStoresItsOwnValue_ThenNeitherReadsTheOthers() throws {
        let (firstName, first) = try makeSuite()
        let (secondName, second) = try makeSuite()

        first.set(1, forKey: "ptb147.first")

        XCTAssertNil(second.object(forKey: "ptb147.first"))
        second.set(2, forKey: "ptb147.second")
        XCTAssertNil(first.object(forKey: "ptb147.second"))
        XCTAssertEqual(first.persistentDomain(forName: firstName) as NSDictionary?, ["ptb147.first": 1])
        XCTAssertEqual(second.persistentDomain(forName: secondName) as NSDictionary?, ["ptb147.second": 2])
    }

    // MARK: AC3

    func test_GivenSourceThatGoesAroundTheSupportFile_WhenScanned_ThenItIsCaughtAndLegitimateUseIsNot() {
        for source in [
            "let d = Foundation.UserDefaults(suiteName: name)",
            "let d = Foundation . UserDefaults .init (\n    suiteName: name)",
            "let d = NSUserDefaults(suiteName: name)",
            "typealias Real = Foundation.UserDefaults",
            "UserDefaults.standard.setPersistentDomain([:], forName: name)",
            "Foundation.UserDefaults.standard\n    .setPersistentDomain([:], forName: name)",
            "CFPreferencesSetAppValue(key, value, name as CFString)",
            "CFPreferencesSetMultiple(values, nil, name, user, host)",
            "take(.init(suiteName: \"zz\")!)",
            "open(file: url, defaults: .init(suiteName: x)!)",
            "let d: Foundation.UserDefaults? = .init(suiteName: \"zz\")",
            "Foundation.UserDefaults().setPersistentDomain([:], forName: name)",
            "let d = UserDefaults.standard\n    d.setPersistentDomain([:], forName: name)",
            "let d: Foundation.UserDefaults = .standard\n    d.setPersistentDomain([:], forName: name)",
        ] {
            XCTAssertTrue(goesAround(source), "not caught: \(source)")
        }
        for source in [
            "let d = UserDefaults(suiteName: name)",
            "let d = UserDefaults.init(suiteName: name)",
            "UserDefaults().setPersistentDomain([:], forName: name)",
            "let d = UserDefaults.standard\n    d.string(forKey: key)",
            "UserDefaults.standard.persistentDomain(forName: suite)",
            "UserDefaults.standard.removePersistentDomain(forName: suite)",
            "let asProduct: Foundation.UserDefaults = d",
            "final class UserDefaults: Foundation.UserDefaults {}",
            "// Foundation.UserDefaults(suiteName: name)",
        ] {
            XCTAssertFalse(goesAround(source), "wrongly caught: \(source)")
        }
    }

    func test_GivenEveryTestSource_WhenScanned_ThenNoneGoesAroundTheSupportFile() throws {
        let this = URL(fileURLWithPath: #filePath)
        let tests = this.deletingLastPathComponent()
        let support = "TestUserDefaults.swift"
        XCTAssertTrue(FileManager.default.fileExists(atPath: tests.appendingPathComponent(support).path),
                      "the support file is missing")

        let sources = try FileManager.default.subpathsOfDirectory(atPath: tests.path).filter {
            $0.hasSuffix(".swift") && $0 != support && $0 != this.lastPathComponent   // this file holds the examples
        }
        XCTAssertGreaterThan(sources.count, 100, "the scan must see the test target")

        let offenders = try sources.filter {
            goesAround(try String(contentsOf: tests.appendingPathComponent($0), encoding: .utf8))
        }
        XCTAssertEqual(offenders, [])
    }

    // MARK: AC5, AC6

    private func repositoryFile(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func test_GivenTheDefectLog_WhenRead_ThenItsEntryFor147NamesTheSupportFileAndTheCause() throws {
        let log = try repositoryFile("docs/reference/defect-log.md")
        // One entry: from its list item up to the next item or heading.
        let entry = try XCTUnwrap(log.components(separatedBy: "\n- ")
            .first { $0.contains("#147") }?.components(separatedBy: "\n## ").first, "no entry for #147")

        XCTAssertTrue(entry.contains("TestUserDefaults.swift"), "the guard is not named")
        XCTAssertTrue(entry.contains("removePersistentDomain"), "the cause is not named")
        XCTAssertTrue(entry.contains("empty plist"), "what the cause leaves behind is not said")
        XCTAssertTrue(entry.contains("Why missed"), "why no test caught it is not said")
    }

    func test_GivenTheProviderExtensionDoc_WhenRead_ThenItDoesNotSendReadersToTheOriginalRepository() throws {
        let doc = try repositoryFile("docs/reference/provider-extension.md")

        XCTAssertFalse(doc.contains("github.com/chattymin"))
        XCTAssertFalse(doc.contains("issues/115"))
    }

    func test_GivenTheUpdateCheckerSource_WhenReadAtEnabledInThisBuild_ThenItsCommentNamesTheOfficialCask() throws {
        let lines = try repositoryFile("Sources/PokeTokenBar/Core/UpdateChecker.swift").components(separatedBy: "\n")
        let index = try XCTUnwrap(lines.firstIndex { $0.contains("static let enabledInThisBuild") })
        let above = lines[..<index].reversed().prefix { $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let trailing = lines[index].range(of: "//").map { String(lines[index][$0.lowerBound...]) } ?? ""

        let comment = (above.reversed() + [trailing]).joined(separator: "\n")

        XCTAssertTrue(comment.contains("poke-token-bar"), "comment at the flag: \(comment)")
    }
}
