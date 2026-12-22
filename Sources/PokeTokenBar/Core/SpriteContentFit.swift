import CoreGraphics

/// Pure geometry of the shared sprite fit (D49): measure the opaque pixels of a sprite, then aspect-fit that
/// content box (not the padded canvas) into a target box, never above `maxScale` points per pixel.
enum SpriteContentFit {
    /// Alpha at or below this counts as transparent (faint anti-aliasing is not content).
    static let alphaThreshold: UInt8 = 16

    /// Bounds in pixels (top-left origin) of the pixels whose alpha is above the threshold; nil when none.
    /// `alpha(x, y)` reads one pixel; kept a closure so the scan has no image-format dependency.
    static func opaqueBounds(width: Int, height: Int, alpha: (Int, Int) -> UInt8) -> CGRect? {
        guard width > 0, height > 0 else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where alpha(x, y) > alphaThreshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                maxY = y
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// The smallest rect holding both; nil operands are ignored.
    static func union(_ a: CGRect?, _ b: CGRect?) -> CGRect? {
        guard let a else { return b }
        guard let b else { return a }
        return a.union(b)
    }

    /// Points per source pixel: the content fits whole inside `box`, capped at `maxScale`
    /// (1 = a pixel is never drawn bigger than a point). Empty content returns 0 so callers draw nothing, never divide by zero.
    static func scale(content: CGSize, box: CGSize, maxScale: CGFloat) -> CGFloat {
        guard content.width > 0, content.height > 0, box.width > 0, box.height > 0 else { return 0 }
        return min(box.width / content.width, box.height / content.height, maxScale)
    }
}
