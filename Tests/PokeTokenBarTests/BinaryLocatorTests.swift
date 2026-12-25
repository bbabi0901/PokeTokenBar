import XCTest
@testable import PokeTokenBar

final class BinaryLocatorTests: XCTestCase {
    /// mise shim 이 버전매니저 본체를 찾을 수 있도록 PATH 가 보강되는지 (버그 리포트 시나리오).
    func testAugmentedEnvironmentPrependsToolPaths() {
        let home = NSHomeDirectory()
        let env = BinaryLocator.augmentedEnvironment(
            binaryPath: "\(home)/.local/share/mise/shims/codex",
            base: ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"])
        let paths = env["PATH"]!.split(separator: ":").map(String.init)

        XCTAssertEqual(paths.first, "\(home)/.local/share/mise/shims")   // 바이너리 디렉토리 최우선
        XCTAssertTrue(paths.contains("/opt/homebrew/bin"))               // mise 본체 위치 후보
        XCTAssertTrue(paths.contains("\(home)/.local/bin"))
        XCTAssertTrue(paths.contains("/usr/bin"))                        // 기존 PATH 보존
        XCTAssertEqual(paths.filter { $0 == "\(home)/.local/share/mise/shims" }.count, 1)  // dedup
        XCTAssertEqual(env["LANG"], "en_US.UTF-8")                       // 다른 env 보존
    }

    func testAugmentedEnvironmentWithoutBasePath() {
        let env = BinaryLocator.augmentedEnvironment(
            binaryPath: "/opt/homebrew/bin/codex", base: [:])
        let paths = env["PATH"]!.split(separator: ":").map(String.init)
        XCTAssertEqual(paths.first, "/opt/homebrew/bin")
        XCTAssertTrue(paths.contains("/usr/bin"))   // 기본 PATH 폴백
    }

    func testParsesCleanMarkedPath() {
        XCTAssertEqual(
            BinaryLocator.parseMarkedPath("<<<BIN:/opt/homebrew/bin/ccusage:BIN>>>"),
            "/opt/homebrew/bin/ccusage")
    }

    func testIgnoresProfileNoiseAroundMarker() {
        // 인터랙티브 셸이 neofetch 등 stdout noise 를 찍어도 마커만 추출
        let noisy = """
        ⠀⣴⣶⣷ neofetch art line 1
        OS: macOS / Shell: zsh
        <<<BIN:/Users/x/.local/share/mise/installs/node/22.14.0/bin/ccusage:BIN>>>
        """
        XCTAssertEqual(
            BinaryLocator.parseMarkedPath(noisy),
            "/Users/x/.local/share/mise/installs/node/22.14.0/bin/ccusage")
    }

    func testEmptyPathReturnsNil() {
        // command -v 가 못 찾으면 마커 사이가 비어 있음
        XCTAssertNil(BinaryLocator.parseMarkedPath("noise\n<<<BIN::BIN>>>\n"))
    }

    func testMissingMarkersReturnsNil() {
        XCTAssertNil(BinaryLocator.parseMarkedPath("just some neofetch output, no marker"))
        XCTAssertNil(BinaryLocator.parseMarkedPath("<<<BIN:/path/without/closing"))
    }

    func testTrimsWhitespace() {
        XCTAssertEqual(BinaryLocator.parseMarkedPath("<<<BIN:  /usr/local/bin/codex \n :BIN>>>"),
                       "/usr/local/bin/codex")
    }

    func testCommonPathsIncludeManagersForBinary() {
        let paths = BinaryLocator.commonNodeToolPaths("ccusage")
        XCTAssertTrue(paths.contains("/opt/homebrew/bin/ccusage"))
        XCTAssertTrue(paths.contains { $0.contains("/.local/share/mise/shims/ccusage") })
        XCTAssertTrue(paths.contains { $0.contains("/.asdf/shims/ccusage") })
        XCTAssertTrue(paths.contains { $0.contains("/.volta/bin/ccusage") })
    }

    /// SIGTERM 을 무시하는 셸(인터랙티브 셸 모사)도 기한+유예 안에 반환하고 프로세스가 사라진다.
    func testShellIgnoringSigtermIsKilledAfterGrace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pidFile = dir.appendingPathComponent("pid").path
        let shell = dir.appendingPathComponent("stubborn-sh")
        try "#!/bin/sh\ntrap '' TERM\necho $$ > '\(pidFile)'\nsleep 5\n"
            .write(to: shell, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shell.path)

        let start = DispatchTime.now()
        let out = BinaryLocator.shellMarkedOutput(script: "", arguments: [], label: "test",
                                                  shell: shell.path, timeout: 0.5)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9

        XCTAssertNil(out)
        XCTAssertLessThan(elapsed, 1.5)
        let pid = try XCTUnwrap(Int32(try String(contentsOfFile: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))
        var gone = false
        for _ in 0..<50 where !gone { gone = kill(pid, 0) != 0; if !gone { Thread.sleep(forTimeInterval: 0.02) } }
        XCTAssertTrue(gone, "the SIGTERM-ignoring shell must be SIGKILLed")
    }
}
