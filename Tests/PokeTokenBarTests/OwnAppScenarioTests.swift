import XCTest
@testable import PokeTokenBar

// Scenario tests for issue #143 (D63): PokeTokenBarV2 is its own app. The build and release scripts
// are read as text or run in a temp copy with stub tools; build-app.sh and e2e.sh are never executed.

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // PokeTokenBarTests
    .deletingLastPathComponent()
    .deletingLastPathComponent()

private func text(_ path: String) throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
}

private func codeLines(_ source: String, comment: String) -> [String] {
    source.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix(comment) }
}

/// The script with its `NAME="value"` assignments substituted into `$NAME` / `${NAME}`.
private func expanded(_ script: String) throws -> String {
    var values: [String: String] = [:]
    let assignment = try NSRegularExpression(pattern: #"^\s*([A-Z_]+)="([^"$]*(\$\{?[A-Z_]+\}?[^"$]*)*)"\s*$"#)
    func substitute(_ s: String) -> String {
        values.keys.sorted { $0.count > $1.count }.reduce(s) {
            $0.replacingOccurrences(of: "${\($1)}", with: values[$1]!)
                .replacingOccurrences(of: "$\($1)", with: values[$1]!)
        }
    }
    let lines = codeLines(script, comment: "#")
    for line in lines {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = assignment.firstMatch(in: line, range: range) else { continue }
        values[String(line[Range(match.range(at: 1), in: line)!])] = substitute(String(line[Range(match.range(at: 2), in: line)!]))
    }
    return lines.map(substitute).joined(separator: "\n")
}

private let officialName = #"PokeTokenBar(?!V2)"#
private func namesOfficial(_ line: String) -> Bool { line.range(of: officialName, options: .regularExpression) != nil }

final class OwnAppScenarioTests: XCTestCase {

    // MARK: identity (AC1, AC2)

    func test_GivenTheAppIdentity_WhenRead_ThenEachValueIsTheV2OneAndTheOfficialOnesAreTheOriginals() {
        XCTAssertEqual(AppIdentity.name, "PokeTokenBarV2")
        XCTAssertEqual(AppIdentity.bundleID, "io.github.bbabi0901.poketokenbarv2")
        XCTAssertEqual(AppIdentity.urlScheme, "poketokenbarv2")
        XCTAssertEqual("\(AppIdentity.repositoryURL)", "https://github.com/bbabi0901/PokeTokenBarV2")
        XCTAssertEqual(AppIdentity.officialName, "PokeTokenBar")
        XCTAssertEqual(AppIdentity.officialBundleID, "io.github.chattymin.poketokenbar")
    }

    func test_GivenASupportBaseFolder_WhenAskingForTheDefaultStateFolder_ThenItIsPokeTokenBarV2InsideIt() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ptb143-base", isDirectory: true)
        let folder = AppStatePaths.defaultFolder(in: base)
        XCTAssertEqual(folder.lastPathComponent, "PokeTokenBarV2")
        XCTAssertEqual(folder.deletingLastPathComponent().standardizedFileURL.path, base.standardizedFileURL.path)
    }

    @MainActor
    func test_GivenTheLogFiles_WhenNamed_ThenTheyCarryTheV2Name() throws {
        XCTAssertEqual(AppLog.logFileURL.lastPathComponent, "PokeTokenBarV2.log")
        for file in ["AppLog", "CrashReporter"] {
            let code = codeLines(try text("Sources/PokeTokenBar/Core/\(file).swift"), comment: "//").joined(separator: "\n")
            XCTAssertTrue(code.contains("AppIdentity.name"), "\(file) names its files from AppIdentity.name")
            XCTAssertNil(code.range(of: #""PokeTokenBar\.|/PokeTokenBar-"#, options: .regularExpression),
                         "\(file) still writes an official file name")
        }
    }

    func test_GivenTheThreeLogFiles_WhenTheirNamesAreRead_ThenEachIsItsOwnV2NameAndNoneIsTheOfficialApps() {
        let names = [AppLog.logFileURL, CrashReporter.markerURL, CrashReporter.crashLogURL].map(\.lastPathComponent)
        XCTAssertEqual(names, ["PokeTokenBarV2.log", "PokeTokenBarV2.running", "PokeTokenBarV2.crash.log"])
        for official in ["PokeTokenBar.log", "PokeTokenBar.running", "PokeTokenBar.crash.log"] {
            XCTAssertFalse(names.contains(official), official)
        }
    }

    func test_GivenAnOfficialSchemeLink_WhenParsed_ThenItIsIgnoredAndTheV2OneIsNot() throws {
        let official = try XCTUnwrap(URL(string: "poketokenbar://agent?state=working"))
        let own = try XCTUnwrap(URL(string: "poketokenbarv2://agent?state=working"))
        XCTAssertNil(AgentActivityEvent(url: official))
        XCTAssertNotNil(AgentActivityEvent(url: own))
        XCTAssertEqual(AgentActivityEvent.scheme, AppIdentity.urlScheme)
    }

    // MARK: build script (AC1, AC5)

    func test_GivenTheBuildScript_WhenItsInfoPlistIsRead_ThenTheValuesEqualAppIdentityAndVersionIs2() throws {
        let script = try expanded(try text("scripts/build-app.sh"))
        let start = try XCTUnwrap(script.range(of: "<?xml"))
        let end = try XCTUnwrap(script.range(of: "</plist>", range: start.upperBound..<script.endIndex))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(
            from: Data(script[start.lowerBound..<end.upperBound].utf8), format: nil) as? [String: Any])

        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, AppIdentity.bundleID)
        XCTAssertEqual(plist["CFBundleExecutable"] as? String, AppIdentity.name)
        XCTAssertEqual(plist["CFBundleName"] as? String, AppIdentity.name)
        XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "2.0.0")
        XCTAssertEqual(plist["CFBundleVersion"] as? String, "2.0.0")
        let types = try XCTUnwrap(plist["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }, [AppIdentity.urlScheme])
        XCTAssertEqual(plist["NSBonjourServices"] as? [String],
                       ["_ptb-trade-nw._tcp", "_ptb-trade._tcp", "_ptb-trade._udp"])
    }

    func test_GivenTheBuildScript_WhenItsCommandsAreRead_ThenOnlyTheV2AppIsStoppedRemovedAndInstalled() throws {
        let raw = try text("scripts/build-app.sh")
        XCTAssertTrue(raw.contains(#"VERSION="2.0.0""#), "release tooling reads this line")
        let script = try expanded(raw)
        let lines = script.components(separatedBy: "\n")

        let destructive = lines.filter {
            $0.range(of: #"(^|[;&|]\s*)\s*(pkill|killall|rm|cp|mv|ditto|launchctl)\s"#, options: .regularExpression) != nil
        }
        XCTAssertEqual(destructive.filter(namesOfficial), [], "the official app must never be touched")
        XCTAssertTrue(destructive.contains { $0.contains(#"pkill -x "PokeTokenBarV2""#) })
        XCTAssertTrue(destructive.contains { $0.contains(#"rm -rf "/Applications/PokeTokenBarV2.app""#) })
        XCTAssertTrue(destructive.contains { $0.contains("cp -R") && $0.contains("/Applications/") })
        XCTAssertNil(script.range(of: #"/Applications/PokeTokenBar(?!V2)"#, options: .regularExpression))

        // Two names: the SwiftPM product keeps its name, the bundle's executable is the V2 one.
        XCTAssertTrue(script.contains(#"--show-bin-path)/PokeTokenBar""#), "copies the SwiftPM product")
        XCTAssertTrue(script.contains("PokeTokenBarV2.app"))
        XCTAssertTrue(script.contains("Contents/MacOS/PokeTokenBarV2"))
        XCTAssertFalse(script.contains("LaunchAgents"), "the legacy LaunchAgent plist belongs to the official app")
        XCTAssertFalse(script.contains("io.github.chattymin"))
    }

    func test_GivenTheE2EAndParityScripts_WhenRead_ThenTheyOnlyNameTheV2AppProcessLogAndFolder() throws {
        for name in ["e2e.sh", "parity-check.sh"] {
            let script = try expanded(try text("scripts/\(name)"))
            XCTAssertEqual(script.components(separatedBy: "\n").filter(namesOfficial), [], name)
            XCTAssertTrue(script.contains("Application Support/" + "PokeTokenBarV2"), name)
        }
        let e2e = try expanded(try text("scripts/e2e.sh"))
        XCTAssertTrue(e2e.contains("/Applications/PokeTokenBarV2.app"))
        XCTAssertTrue(e2e.contains("Library/Logs/PokeTokenBarV2.log"))
        XCTAssertTrue(e2e.contains("pgrep -x PokeTokenBarV2"))
    }

    // MARK: release.sh (failure path)

    func test_GivenReleaseSh_WhenRun_ThenItExitsNonZeroBeforeDoingAnything() throws {
        for arguments in [["9.9.9"], ["--check-only"], []] {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("ptb143-release-\(UUID().uuidString)")
            let scripts = temp.appendingPathComponent("scripts"), stubs = temp.appendingPathComponent("stubs")
            defer { try? FileManager.default.removeItem(at: temp) }
            for dir in [scripts, stubs] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
            try FileManager.default.copyItem(at: repoRoot.appendingPathComponent("scripts/release.sh"),
                                             to: scripts.appendingPathComponent("release.sh"))
            let called = temp.appendingPathComponent("called")
            let stub = "#!/bin/sh\necho \"$0 $*\" >> '\(called.path)'\nexit 97\n"
            var files = ["git", "gh", "swift", "brew", "python3", "security", "curl"].map { stubs.appendingPathComponent($0) }
            files += ["build-app.sh", "test-gate.sh"].map { scripts.appendingPathComponent($0) }
            for file in files {
                let body = file.lastPathComponent == "build-app.sh" ? stub + "VERSION=\"0.0.0\"\n" : stub
                try Data(body.utf8).write(to: file)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            }

            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [scripts.appendingPathComponent("release.sh").path] + arguments
            process.currentDirectoryURL = temp
            process.environment = ["PATH": "\(stubs.path):/usr/bin:/bin", "HOME": temp.path]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = output
            try process.run()
            let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()

            XCTAssertNotEqual(process.terminationStatus, 0, "\(arguments)")
            XCTAssertEqual((try? String(contentsOf: called, encoding: .utf8)) ?? "", "", "\(arguments)")
            XCTAssertFalse(printed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(arguments): says why")
        }
    }

    // MARK: texts (AC6)

    func test_GivenEveryLanguage_WhenReadingTheTexts_ThenTheyNameTheV2App() {
        for language in AppLanguage.allCases {
            let l = L(language)
            XCTAssertTrue(l.launchAtLoginApprovalHint.contains("PokeTokenBarV2"), "\(language)")
            XCTAssertTrue(l.floatingPetAgentActivityHint.contains("poketokenbarv2://"), "\(language)")
            XCTAssertTrue(l.reportAttachHint.contains("GitHub"), "\(language)")
            XCTAssertTrue(l.reportMailSubject("7.7.7").contains("[PokeTokenBarV2]"), "\(language)")
            XCTAssertTrue(l.reportMailSubject("7.7.7").contains("v7.7.7"), "\(language)")
            XCTAssertTrue(l.reportMailBody(version: "7.7.7", os: "OS-X").contains("~/Library/Logs/PokeTokenBarV2.log"), "\(language)")
            XCTAssertTrue(l.reportFallback("ZQXURL").contains("ZQXURL"), "\(language)")
        }
        XCTAssertTrue(L(.ko).reportMailBody(version: "7.7.7", os: "OS-X")
            .contains("로그 파일(개인 정보가 없는지 확인하고 첨부): ~/Library/Logs/PokeTokenBarV2.log"))
    }

    func test_GivenTheSettingsScreen_WhenItsFooterIsRead_ThenItHasTheVersionAndOnlyTheForkRepositoryLink() throws {
        let code = codeLines(try text("Sources/PokeTokenBar/UI/SettingsView.swift"), comment: "//").joined(separator: "\n")
        let start = try XCTUnwrap(code.range(of: "private var footer: some View"))
        let end = try XCTUnwrap(code.range(of: "private func ", range: start.upperBound..<code.endIndex))
        let footer = String(code[start.upperBound..<end.lowerBound])

        XCTAssertTrue(footer.contains(#"Text("v\(Self.appVersion)")"#), "the version stays")
        XCTAssertTrue(footer.contains(#"footerLink("GitHub", AppIdentity.repositoryURL)"#))
        XCTAssertEqual(footer.components(separatedBy: "footerLink(").count - 1, 1, "one link only")
        XCTAssertNil(footer.range(of: #"\bLink\(|https?://"#, options: .regularExpression), "no other link")
        for removed in ["sponsor", "originalAppLink", "originalRepositoryURL"] {
            XCTAssertNil(code.range(of: removed, options: .caseInsensitive), removed)
        }
    }

    func test_GivenTheSettingsScreen_WhenItsSourceIsRead_ThenTheReportSectionStillOpensTheForksIssuesAndHasNoWebsiteOrMail() throws {
        let code = codeLines(try text("Sources/PokeTokenBar/UI/SettingsView.swift"), comment: "//").joined(separator: "\n")
        for expected in ["ProblemReport.issueURL(", "l.reportFallback("] {
            XCTAssertTrue(code.contains(expected), expected)
        }
        XCTAssertFalse(code.contains("chattymin.github.io"), "the website link goes away")
        XCTAssertFalse(code.contains("l.website"))
        XCTAssertFalse(code.contains("SupportMail"))
    }

    // MARK: no links to the original project (#146, D64)

    func test_GivenEverySwiftSource_WhenCommentsAreLeftOut_ThenNoneHoldsAnAddressOfTheOriginalProjectOrTheRemovedTexts() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(
            at: repoRoot.appendingPathComponent("Sources"), includingPropertiesForKeys: nil))
        let banned = ["github.com/chattymin", "github.com/sponsors", "chattymin/PokeTokenBar",
                      "originalAppLink", "originalRepositoryURL", "var sponsor", ".sponsor"]
        var offenders: [String] = []
        var scanned = 0
        for case let url as URL in files where url.pathExtension == "swift" {
            scanned += 1
            let code = codeLines(try String(contentsOf: url, encoding: .utf8), comment: "//").joined(separator: "\n")
            offenders += banned.filter { code.contains($0) }.map { "\(url.lastPathComponent): \($0)" }
        }
        XCTAssertGreaterThan(scanned, 0)
        XCTAssertEqual(offenders.sorted(), [])
    }

    func test_GivenTheDormantUpdateChecker_WhenItsSourceIsRead_ThenItNamesTheForksRepository() throws {
        let code = codeLines(try text("Sources/PokeTokenBar/Core/UpdateChecker.swift"), comment: "//").joined(separator: "\n")
        XCTAssertTrue(code.contains("bbabi0901/PokeTokenBarV2") || code.contains("AppIdentity.repositoryURL"))
    }

    func test_GivenTheRepository_WhenLookingForTheFundingFile_ThenItDoesNotExist() {
        XCTAssertFalse(FileManager.default.fileExists(atPath: repoRoot.appendingPathComponent(".github/FUNDING.yml").path))
    }

    func test_GivenEachReadme_WhenReadingItsContributorsBadge_ThenItNamesTheForkAndNotTheOriginal() throws {
        for file in ["README.md", "README.ko.md", "README.ja.md"] {
            let badges = try text(file).components(separatedBy: "\n").filter { $0.contains("contrib.rocks") }
            XCTAssertEqual(badges.count, 1, file)
            for badge in badges {
                XCTAssertTrue(badge.contains("contrib.rocks/image?repo=bbabi0901/PokeTokenBarV2"), "\(file): \(badge)")
                XCTAssertTrue(badge.contains("(https://github.com/bbabi0901/PokeTokenBarV2/graphs/contributors)"), "\(file): \(badge)")
                XCTAssertFalse(badge.contains("chattymin"), "\(file): \(badge)")
            }
        }
    }

    func test_GivenEachContributingGuide_WhenRead_ThenItPointsToTheProviderGuideAndNotTheOriginalRepository() throws {
        for file in ["CONTRIBUTING.md", "CONTRIBUTING.ko.md", "CONTRIBUTING.ja.md"] {
            let guide = try text(file)
            XCTAssertFalse(guide.contains("github.com/chattymin"), file)
            XCTAssertTrue(guide.contains("docs/reference/provider-extension.md"), file)
        }
    }

    // MARK: problem report (AC6)

    func test_GivenAReportWithPlusAmpersandHashAndKorean_WhenTheIssueURLIsBuilt_ThenItOpensTheForksNewIssueWithExactlyThatText() throws {
        let title = "[PokeTokenBarV2] C++ & #1 문제"
        let body = "a+b=c & d\n# 제목\n100% 재현?"
        let url = try XCTUnwrap(ProblemReport.issueURL(title: title, body: body))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))

        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "github.com")
        XCTAssertEqual(components.path, "/bbabi0901/PokeTokenBarV2/issues/new")
        XCTAssertNil(components.fragment)
        XCTAssertEqual(components.queryItems?.map(\.name).sorted(), ["body", "title"])
        XCTAssertEqual(components.queryItems?.first { $0.name == "title" }?.value, title)
        XCTAssertEqual(components.queryItems?.first { $0.name == "body" }?.value, body)
        let query = try XCTUnwrap(components.percentEncodedQuery)
        XCTAssertFalse(query.contains("+"), "a raw + reads as a space: \(query)")
        XCTAssertTrue(query.contains("%2B"))
    }

    func test_GivenTheSources_WhenScanned_ThenNoMailAddressOrMailtoIsLeft() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(
            at: repoRoot.appendingPathComponent("Sources"), includingPropertiesForKeys: nil))
        var offenders: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            let code = codeLines(try String(contentsOf: url, encoding: .utf8), comment: "//")
            if code.contains(where: {
                $0.contains("mailto") || $0.range(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.(com|net|org|io|dev)\b"#,
                                                  options: .regularExpression) != nil
            }) { offenders.append(url.lastPathComponent) }
        }
        XCTAssertEqual(offenders, [])
    }

    // MARK: README (AC7)

    func test_GivenEachReadme_WhenReadingItsTopAndLicense_ThenItSaysUnofficialForkHowToBuildAndKeepsMIT() throws {
        for (file, unofficial, fork) in [("README.md", "unofficial", "fork"),
                                         ("README.ko.md", "비공식", "포크"),
                                         ("README.ja.md", "非公式", "フォーク")] {
            let readme = try text(file)
            let top = readme.components(separatedBy: "\n").prefix(30).joined(separator: "\n")
            for expected in ["PokeTokenBarV2", unofficial, fork, "https://github.com/chattymin/PokeTokenBar", "scripts/build-app.sh"] {
                XCTAssertNotNil(top.range(of: expected, options: .caseInsensitive), "\(file): \(expected)")
            }
            XCTAssertTrue(readme.contains("**MIT**"), file)
        }
        let license = try text("LICENSE")
        for expected in ["Copyright (c) 2026 chattymin", "Permission is hereby granted, free of charge",
                         "THE SOFTWARE IS PROVIDED"] {
            XCTAssertTrue(license.contains(expected), expected)
        }
    }
}

// MARK: - save from the official app (AC6)

private let officialEpoch = Date(timeIntervalSince1970: 1_700_000_000)
private let officialLine: EvoLine = EvoLine(
    baseID: 1, tree: EvoNode(speciesID: 1, children: [EvoNode(speciesID: 2, children: [])]),
    rarity: .common, names: [1: ["en": "P1"], 2: ["en": "P2"]])

@MainActor
final class OfficialSaveImportScenarioTests: XCTestCase {
    func test_GivenAnOfficialFormatSaveWithTwoPokemon_WhenImportedAndLoaded_ThenV2HoldsThemAndTheFileIsUnchanged() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ptb143-save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = "ptb143-save-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: dir)
        }
        // Raw v1 structure in a schema 2 envelope, as the official app writes it.
        let active = #"{"baseID":1,"pathIDs":[1,2],"plannedPathIDs":[1,2],"stageIndex":1,"usedAtStage":1200000,"rarity":"common","totalForms":2,"isShiny":true,"nature":"modest","profile":{"instanceID":"official-active","seed":42,"ivs":{"hp":1,"attack":2,"defense":3,"specialAttack":4,"specialDefense":5,"speed":6},"abilityIsHidden":false,"level":20,"growthTokens":1200000,"moves":[]}}"#
        let graduated = #"{"id":"official-graduated","baseID":4,"finalID":6,"chainOrder":[4,5,6],"rarity":"common","isShiny":false,"nature":"timid","caughtAt":700000000}"#
        let save = Data(#"{"format":"poketokenbar.save","schema":2,"appVersion":"2.5.7","exportedAt":"2023-11-14T22:13:20Z","sourceDevice":"this-mac","state":{"installBaselineSet":true,"active":\#(active),"dex":[\#(graduated)]}}"#.utf8)
        let official = dir.appendingPathComponent("PokeTokenBar-Save-2023-11-14.json")
        try save.write(to: official)
        let file = dir.appendingPathComponent("companion-state.json")
        func store() -> CompanionStore {
            CompanionStore(provider: StubProvider(value: officialLine), clock: { officialEpoch }, fileURL: file,
                           rng: SeededRNG(seed: 7), dittoDisguiseRollingEnabled: false, defaults: defaults)
        }

        let target = store()
        try target.applySave(try SaveTransfer.decode(try Data(contentsOf: official)),
                             todayTokensByProvider: [:], todayDate: "d1", hasUsageData: false)

        for loaded in [target, store()] {
            XCTAssertEqual(loaded.state.party.map(\.id), ["official-active"])
            XCTAssertEqual(loaded.state.boxes.flatMap(\.mons).compactMap { $0.profile?.instanceID }, ["official-graduated"])
            XCTAssertEqual(loaded.state.party.first?.mon?.currentID, 2)
        }
        XCTAssertEqual(try Data(contentsOf: official), save)
    }
}
