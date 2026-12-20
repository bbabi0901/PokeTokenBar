import AppKit
import XCTest
@testable import PokeTokenBar

@MainActor
final class BackSpriteTests: XCTestCase {
    private let base = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon"

    func testBackURLs() {
        let gif = "\(base)/versions/generation-v/black-white/animated"
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: true, shiny: false, back: true).absoluteString,
                       "\(gif)/back/25.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: true, shiny: true, back: true).absoluteString,
                       "\(gif)/back/shiny/25.gif")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: false, shiny: false, back: true).absoluteString,
                       "\(base)/back/25.png")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: false, shiny: true, back: true).absoluteString,
                       "\(base)/back/shiny/25.png")
        XCTAssertEqual(SpriteStore.spriteURL(speciesID: 25, animated: true, shiny: false).absoluteString,
                       "\(gif)/25.gif")   // front is unchanged
    }

    func testBackCacheKeyDiffersFromFrontAndFrontKeyIsUnchanged() {
        for animated in [false, true] {
            for shiny in [false, true] {
                XCTAssertNotEqual(SpriteStore.cacheKey(speciesID: 25, animated: animated, shiny: shiny, back: true),
                                  SpriteStore.cacheKey(speciesID: 25, animated: animated, shiny: shiny))
            }
        }
        XCTAssertEqual(SpriteStore.cacheKey(speciesID: 25, animated: false, shiny: false), "25-s")
        XCTAssertEqual(SpriteStore.cacheKey(speciesID: 25, animated: true, shiny: true, back: true), "25-back-sha")
    }

    func testViewIdentityKeysIncludeBack() {
        XCTAssertNotEqual(SpriteView.frameTaskID(speciesID: 25, shiny: false, floor: 0, back: true),
                          SpriteView.frameTaskID(speciesID: 25, shiny: false, floor: 0))
        XCTAssertNotEqual(AppDelegate.menuSpriteKey(id: 25, shiny: false, floor: 0.4, back: true),
                          AppDelegate.menuSpriteKey(id: 25, shiny: false, floor: 0.4))
        XCTAssertTrue(SpriteView.needsReload(loadedID: 25, loadedShiny: false, id: 25, shiny: false,
                                             loadedBack: false, back: true))
    }

    private func pngData(_ color: NSColor) -> Data {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }

    func testMissingBackFallsBackToFrontAndBackWinsWhenCached() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("back-sprites-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        SpriteLoader.imageCache.removeAllObjects()

        try pngData(.red).write(to: dir.appendingPathComponent("25-s.png"))
        let fallback = SpriteLoader.cachedImage(speciesID: 25, directory: dir, back: true)
        XCTAssertNotNil(fallback, "no back sprite cached: the front sprite must show instead of nothing")
        XCTAssertNotNil(SpriteLoader.cachedImage(speciesID: 25, shiny: true, directory: dir, back: true),
                        "shiny + back miss falls through plain back to the plain front")

        try pngData(.blue).write(to: dir.appendingPathComponent("25-back-s.png"))
        let back = SpriteLoader.cachedImage(speciesID: 25, directory: dir, back: true)
        XCTAssertNotNil(back)
        XCTAssertNotEqual(back?.tiffRepresentation, fallback?.tiffRepresentation)
        XCTAssertNil(SpriteLoader.cachedImage(speciesID: 26, directory: dir, back: true))
    }
}
