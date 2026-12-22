import XCTest
@testable import PokeTokenBar

final class SpriteContentFitTests: XCTestCase {
    func test_opaqueBounds_trimsTransparentPadding_andIgnoresFaintPixels() {
        // 10x8 canvas: a 3x2 block at (4,3), plus a faint pixel at (0,0) that must not count.
        let r = SpriteContentFit.opaqueBounds(width: 10, height: 8) { x, y in
            if (4..<7).contains(x), (3..<5).contains(y) { return 255 }
            return (x, y) == (0, 0) ? SpriteContentFit.alphaThreshold : 0
        }
        XCTAssertEqual(r, CGRect(x: 4, y: 3, width: 3, height: 2))
    }

    func test_opaqueBounds_nilForTransparentOrEmptyCanvas() {
        XCTAssertNil(SpriteContentFit.opaqueBounds(width: 4, height: 4) { _, _ in 0 })
        XCTAssertNil(SpriteContentFit.opaqueBounds(width: 0, height: 4) { _, _ in 255 })
    }

    func test_union_ignoresNilAndCoversBoth() {
        let a = CGRect(x: 0, y: 0, width: 2, height: 2), b = CGRect(x: 5, y: 6, width: 1, height: 1)
        XCTAssertEqual(SpriteContentFit.union(a, b), CGRect(x: 0, y: 0, width: 6, height: 7))
        XCTAssertEqual(SpriteContentFit.union(nil, b), b)
        XCTAssertEqual(SpriteContentFit.union(a, nil), a)
        XCTAssertNil(SpriteContentFit.union(nil, nil))
    }

    func test_scale_fitsWholeShrinksAndCapsAtMax() {
        let box = CGSize(width: 54, height: 54)
        XCTAssertEqual(SpriteContentFit.scale(content: CGSize(width: 247, height: 144), box: box, maxScale: 1), 54.0 / 247, accuracy: 1e-9)
        XCTAssertEqual(SpriteContentFit.scale(content: CGSize(width: 40, height: 100), box: box, maxScale: 1), 0.54, accuracy: 1e-9)
        XCTAssertEqual(SpriteContentFit.scale(content: CGSize(width: 10, height: 10), box: box, maxScale: 1), 1)
        XCTAssertEqual(SpriteContentFit.scale(content: CGSize(width: 10, height: 10), box: box, maxScale: .infinity), 5.4, accuracy: 1e-9)
    }

    func test_scale_zeroForEmptyContentOrBox() {
        XCTAssertEqual(SpriteContentFit.scale(content: .zero, box: CGSize(width: 54, height: 54), maxScale: 1), 0)
        XCTAssertEqual(SpriteContentFit.scale(content: CGSize(width: 5, height: 5), box: .zero, maxScale: 1), 0)
    }
}
