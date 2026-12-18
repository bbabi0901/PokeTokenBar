import XCTest
@testable import PokeTokenBar

@MainActor
final class MovesRemovalBackupTests: XCTestCase {
    private func open(_ json: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("moves-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try Data(json.utf8).write(to: dir.appendingPathComponent("companion-state.json"))
        return try reopen(dir)
    }

    private func reopen(_ dir: URL) throws -> URL {
        let file = dir.appendingPathComponent("companion-state.json")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "moves-backup-\(UUID().uuidString)"))
        _ = CompanionStore(provider: StubProvider(value: EvoLine(baseID: 1, tree: EvoNode(speciesID: 1, children: []), rarity: .common, names: [:])),
                           fileURL: file, defaults: defaults)
        return dir.appendingPathComponent("companion-state.pre-moves-removal-v1.json")
    }

    func test_GivenSaveWithMovesKey_WhenOpened_ThenOneBackupWithTheOriginalBytesExists() throws {
        let json = #"{"saveVersion":2,"usedSinceInstall":5,"party":[],"boxes":[],"dex":[],"inventory":{},"moves":[]}"#
        let backup = try open(json)
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), json)
    }

    func test_GivenSaveWithoutMovesKey_WhenOpened_ThenNoBackupIsMade() throws {
        let backup = try open(#"{"saveVersion":2,"usedSinceInstall":5,"party":[],"boxes":[],"dex":[],"inventory":{}}"#)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
    }

    func test_GivenExistingBackup_WhenSaveWithMovesOpenedAgain_ThenBackupIsNotOverwritten() throws {
        let json = #"{"saveVersion":2,"usedSinceInstall":5,"party":[],"boxes":[],"dex":[],"inventory":{},"moves":[]}"#
        let backup = try open(json)
        let marker = Data("keep-me".utf8)
        try marker.write(to: backup)
        _ = try reopen(backup.deletingLastPathComponent())
        XCTAssertEqual(try Data(contentsOf: backup), marker)
    }
}
