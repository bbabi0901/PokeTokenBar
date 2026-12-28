import XCTest
@testable import PokeTokenBar

final class FirstLaunchImportTests: XCTestCase {
    /// A copied link would leave both apps writing into the official folder.
    func testLinkedOfficialFolderIsCopiedAsFilesNotAsALink() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ptb143-link-\(UUID().uuidString)")
        let suite = "ptb143-link-\(UUID().uuidString)"
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            settings.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: base)
        }
        let real = base.appendingPathComponent("elsewhere"), official = base.appendingPathComponent("PokeTokenBar")
        let folder = base.appendingPathComponent("PokeTokenBarV2")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try Data("save".utf8).write(to: real.appendingPathComponent("companion-state.json"))
        try FileManager.default.createSymbolicLink(at: official, withDestinationURL: real)

        XCTAssertEqual(FirstLaunchImport.run(officialFolder: official, folder: folder,
                                             officialSettings: [:], settings: settings), .imported)

        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType,
                       .typeDirectory)
        try Data("v2".utf8).write(to: folder.appendingPathComponent("companion-state.json"))
        XCTAssertEqual(try Data(contentsOf: real.appendingPathComponent("companion-state.json")), Data("save".utf8))
    }
}
