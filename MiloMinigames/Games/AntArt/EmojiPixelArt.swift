import CoreText
import Foundation

/// Turns an emoji into a pixel Picture with a few readable colors.
enum EmojiPixelArt {
    /// Emoji that read well as pixel art.
    static let subjects = ["🍎", "🐸", "🍄", "🐞", "🍉", "🐥", "🌻", "🐳", "🍓", "🦊", "🌵", "🐙", "🍒", "🐢", "🚀", "🐝",
                           "🐟", "🦋", "🌈", "🐧", "🍩", "🐷", "🎈", "🐨", "🍍", "🦉", "🎃", "🐬", "🍕", "🦁", "🌷", "🐘",
                           "🧁", "🐼", "⛵️", "🦜", "🍔", "🐰", "🎁", "🐠", "🍭", "🦄", "🏰", "🐊", "🌮", "🐵", "🚂", "🦖",
                           "🍦", "🐻", "🎡", "🦀", "🍇", "🐯", "🛸", "🦚", "🎂", "🐲", "🏝️", "🤖"]

    /// Bright, distinct colors the Picture is snapped to.
    static let basePalette: [AntArtEngine.RGB] = [
        .init(r: 0.90, g: 0.20, b: 0.20), .init(r: 0.98, g: 0.55, b: 0.10), .init(r: 0.98, g: 0.85, b: 0.15),
        .init(r: 0.30, g: 0.75, b: 0.25), .init(r: 0.10, g: 0.45, b: 0.20), .init(r: 0.25, g: 0.60, b: 0.95),
        .init(r: 0.15, g: 0.25, b: 0.65), .init(r: 0.60, g: 0.35, b: 0.85), .init(r: 0.95, g: 0.55, b: 0.75),
        .init(r: 0.55, g: 0.35, b: 0.20), .init(r: 0.15, g: 0.15, b: 0.15), .init(r: 0.92, g: 0.92, b: 0.92),
        .init(r: 0.60, g: 0.60, b: 0.62),
    ]

    /// The Picture: each pixel's palette index (nil = background), and the
    /// palette, with at most `maxColors` colors.
    static func picture(of emoji: String, size: Int, maxColors: Int) -> (target: [Int?], palette: [AntArtEngine.RGB]) {
        let scale = 8
        let px = size * scale
        var data = [UInt8](repeating: 0, count: px * px * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        data.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            let font = CTFontCreateWithName("AppleColorEmoji" as CFString, CGFloat(px) * 0.82, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.init(kCTFontAttributeName as String): font]))
            let box = CTLineGetImageBounds(line, ctx)
            ctx.textPosition = CGPoint(x: (CGFloat(px) - box.width) / 2 - box.minX, y: (CGFloat(px) - box.height) / 2 - box.minY)
            CTLineDraw(line, ctx)
        }

        // Crop to the glyph's visible square so the Picture is centered and
        // fills the grid.
        var minX = px, maxX = 0, minY = px, maxY = 0
        for y in 0..<px {
            for x in 0..<px where data[(y * px + x) * 4 + 3] > 30 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        if minX > maxX { minX = 0; maxX = px - 1; minY = 0; maxY = px - 1 }
        let side = max(maxX - minX, maxY - minY) + 1
        let originX = (minX + maxX + 1 - side) / 2, originY = (minY + maxY + 1 - side) / 2

        // Average each block of pixels; mostly-clear blocks are background.
        var nearest: [Int?] = []
        for row in 0..<size {
            for col in 0..<size {
                var r = 0.0, g = 0.0, b = 0.0, a = 0.0, n = 0.0
                let y0 = originY + row * side / size, y1 = originY + (row + 1) * side / size
                let x0 = originX + col * side / size, x1 = originX + (col + 1) * side / size
                for y in max(0, y0)..<min(px, max(y1, y0 + 1)) {
                    for x in max(0, x0)..<min(px, max(x1, x0 + 1)) {
                        let i = (y * px + x) * 4
                        r += Double(data[i]); g += Double(data[i + 1]); b += Double(data[i + 2]); a += Double(data[i + 3])
                        n += 1
                    }
                }
                guard n > 0, a / n > 120 else { nearest.append(nil); continue }
                // Un-premultiply.
                let color = AntArtEngine.RGB(r: r / a, g: g / a, b: b / a)
                nearest.append(closest(color, in: basePalette.indices.map { $0 }))
            }
        }

        // Keep the most common colors; snap the rest to the nearest kept one.
        let counts = Dictionary(nearest.compactMap { $0 }.map { ($0, 1) }, uniquingKeysWith: +)
        let kept = counts.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }.prefix(maxColors).map(\.key)
        let target: [Int?] = nearest.map { c in
            c.map { kept.firstIndex(of: closest(basePalette[$0], in: kept))! }
        }
        return (target, kept.map { basePalette[$0] })
    }

    private static func closest(_ c: AntArtEngine.RGB, in candidates: [Int]) -> Int {
        candidates.min { d(c, basePalette[$0]) < d(c, basePalette[$1]) }!
    }

    private static func d(_ a: AntArtEngine.RGB, _ b: AntArtEngine.RGB) -> Double {
        // Weighted for how eyes see color differences.
        let dr = a.r - b.r, dg = a.g - b.g, db = a.b - b.b
        return 2 * dr * dr + 4 * dg * dg + 3 * db * db
    }
}

extension AntArtEngine: LevelEngine {
    /// What a level's Picture shows. Every subject comes up once before any
    /// comes back, bigger and in more colors.
    static func subject(_ level: Int) -> String { EmojiPixelArt.subjects[(level - 1) % EmojiPixelArt.subjects.count] }

    init(level: Int) {
        let c = Config.of(level)
        let subject = Self.subject(level)
        let pic = EmojiPixelArt.picture(of: subject, size: c.size, maxColors: c.colors)
        self.init(level: level, config: c, subject: subject, palette: pic.palette, target: pic.target,
                  seed: LevelCurve.seed(level, gameID: "antArt"))
    }
}
