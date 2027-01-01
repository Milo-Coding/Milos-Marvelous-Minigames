// Draws the Library's card picture for every game, for both apps.
// Usage, from the repo root:
//   swiftc -parse-as-library -O tools/make_card_art.swift -o /tmp/card_art && /tmp/card_art
// Pictures are 200×150 units, written at 3 pixels a unit.
import AppKit
import SwiftUI

let W = 200.0, H = 150.0

func c(_ hex: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: a)
}
func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double = 0) -> Path {
    Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
}
func disc(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
func poly(_ pts: [CGPoint]) -> Path { Path { $0.addLines(pts); $0.closeSubpath() } }
func regular(_ x: Double, _ y: Double, _ r: Double, _ n: Int, _ turn: Double = -.pi / 2) -> Path {
    poly((0..<n).map { i in let a = turn + 2 * .pi * Double(i) / Double(n); return p(x + r * cos(a), y + r * sin(a)) })
}
func star(_ x: Double, _ y: Double, _ r: Double, _ inner: Double, _ n: Int = 5) -> Path {
    poly((0..<2 * n).map { i in
        let a = -.pi / 2 + .pi * Double(i) / Double(n), q = i % 2 == 0 ? r : inner
        return p(x + q * cos(a), y + q * sin(a))
    })
}

struct Pen {
    var g: GraphicsContext
    func fill(_ path: Path, _ color: Color) { g.fill(path, with: .color(color)) }
    func stroke(_ path: Path, _ color: Color, _ w: Double) { g.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round)) }
    func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ w: Double) { stroke(Path { $0.move(to: a); $0.addLine(to: b) }, color, w) }
    func grad(_ path: Path, _ colors: [Color], from: CGPoint? = nil, to: CGPoint? = nil) {
        let r = path.boundingRect
        g.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: from ?? p(r.midX, r.minY), endPoint: to ?? p(r.midX, r.maxY)))
    }
    func sky(_ colors: [Color]) { grad(box(0, 0, W, H), colors) }
    func shadow(_ path: Path, _ dy: Double = 4, _ a: Double = 0.25) { fill(path.offsetBy(dx: 0, dy: dy), .black.opacity(a)) }
    /// A glossy toy shape: shadow, shading and a highlight along the top.
    func toy(_ path: Path, _ color: Color, outline: Bool = true) {
        shadow(path, 3.5)
        grad(path, [color.mix(with: .white, by: 0.35), color, color.mix(with: .black, by: 0.25)])
        if outline { stroke(path, color.mix(with: .black, by: 0.4), 1.2) }
        let r = path.boundingRect
        var clipped = g
        clipped.clip(to: path)
        clipped.fill(Path(ellipseIn: CGRect(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.07, width: r.width * 0.76, height: r.height * 0.34)), with: .color(.white.opacity(0.35)))
    }
    func text(_ s: String, _ at: CGPoint, _ size: Double, _ color: Color, _ weight: Font.Weight = .heavy, _ design: Font.Design = .rounded) {
        g.draw(Text(s).font(.system(size: size, weight: weight, design: design)).foregroundStyle(color), at: at)
    }
    func at(_ x: Double, _ y: Double, turn: Double = 0, scale: Double = 1, _ draw: (Pen) -> Void) {
        var q = g
        q.translateBy(x: x, y: y); q.rotate(by: .degrees(turn)); q.scaleBy(x: scale, y: scale)
        draw(Pen(g: q))
    }
    func wood(_ path: Path, _ base: UInt32 = 0xB9793F) {
        grad(path, [c(base).mix(with: .white, by: 0.15), c(base), c(base).mix(with: .black, by: 0.2)])
        var q = g
        q.clip(to: path)
        let r = path.boundingRect
        for i in 0..<9 {
            let y = r.minY + r.height * (Double(i) + 0.5) / 9
            q.stroke(Path { $0.move(to: p(r.minX, y)); $0.addCurve(to: p(r.maxX, y + 3), control1: p(r.minX + r.width * 0.3, y - 5 + Double(i % 3) * 3), control2: p(r.minX + r.width * 0.7, y + 7)) },
                     with: .color(.black.opacity(0.10)), lineWidth: 1.4)
        }
    }
    /// A carved stone: a ring on blue ones, a cross on orange.
    func stone(_ x: Double, _ y: Double, _ r: Double, blue: Bool) {
        let col = blue ? c(0x1E86F5) : c(0xFF9530), dark = col.mix(with: .black, by: 0.55), q = r * 0.36
        toy(disc(x, y, r), col, outline: false)
        if blue { stroke(disc(x, y, q), dark, r * 0.16) } else { line(p(x - q, y - q), p(x + q, y + q), dark, r * 0.16); line(p(x + q, y - q), p(x - q, y + q), dark, r * 0.16) }
    }
    func person(_ x: Double, _ feet: Double, _ s: Double, _ shirt: Color, hat: Color? = nil) {
        fill(Path(ellipseIn: CGRect(x: x - 7 * s, y: feet - 2 * s, width: 14 * s, height: 4 * s)), .black.opacity(0.25))
        fill(box(x - 4 * s, feet - 8 * s, 3.4 * s, 8 * s, 1.5 * s), c(0x33405A)); fill(box(x + 0.6 * s, feet - 8 * s, 3.4 * s, 8 * s, 1.5 * s), c(0x33405A))
        toy(box(x - 6 * s, feet - 21 * s, 12 * s, 15 * s, 5 * s), shirt)
        toy(disc(x, feet - 27 * s, 6.2 * s), c(0xF2C49B))
        if let hat { fill(Path { $0.addArc(center: p(x, feet - 28 * s), radius: 6.8 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false); $0.closeSubpath() }, hat) }
    }
    func paper(_ base: UInt32, rule: Bool) {
        sky([c(base), c(base).mix(with: .black, by: 0.06)])
        if rule { for i in 1..<9 { line(p(0, Double(i) * 17), p(W, Double(i) * 17), c(0x7FA8D9, 0.35), 0.8) } }
    }
    func pencil(_ x: Double, _ y: Double, _ turn: Double) {
        at(x, y, turn: turn) { q in
            q.fill(box(3, -4, 64, 10, 2), .black.opacity(0.18))
            q.grad(box(12, -5, 46, 10), [c(0xFFD65C), c(0xF2A51E)])
            q.fill(box(12, -1.6, 46, 3.2), c(0xFFE591))
            q.fill(poly([p(12, -5), p(0, 0), p(12, 5)]), c(0xF3D3A4)); q.fill(poly([p(4.5, -1.9), p(0, 0), p(4.5, 1.9)]), c(0x333333))
            q.fill(box(58, -5, 5, 10), c(0xB8BFC9)); q.fill(box(63, -5, 8, 10, 3), c(0xF08A9B))
        }
    }
    func sedan(_ x: Double, _ y: Double, _ color: Color, turn: Double, scale: Double = 1) {
        at(x, y, turn: turn, scale: scale) { q in
            for (wx, wy) in [(-17.0, -14.0), (15, -14), (-17, 12), (15, 12)] { q.fill(box(wx - 5, wy - 1, 11, 4, 1.5), c(0x1B1B20)) }
            q.toy(box(-29, -13, 58, 26, 9), color)
            q.fill(box(-15, -10, 31, 20, 6), c(0x22344C)); q.toy(box(-9, -9, 18, 18, 4), color, outline: false)
            q.fill(box(25, -10, 4, 6, 2), c(0xFFF2B0)); q.fill(box(25, 4, 4, 6, 2), c(0xFFF2B0))
            q.stroke(Path { $0.move(to: p(-4, 0)); $0.addLine(to: p(5, 0)); $0.move(to: p(1, -4)); $0.addLine(to: p(5, 0)); $0.addLine(to: p(1, 4)) }, .white, 2.4)
        }
    }
}

let tileColors = [c(0xFF5A5F), c(0x3E8BFF), c(0x35C26B), c(0xFFB020), c(0xA866F0), c(0x25B7C9)]

@MainActor let pictures: [(String, (Pen) -> Void)] = [
    ("sudoku", { d in
        d.paper(0xFBF6E9, rule: false)
        for i in 0...6 { let t = Double(i) * 24; let w = i % 3 == 0 ? 2.4 : 0.9
            d.line(p(28 + t, 4), p(28 + t, 148), c(0x3B4A66), w); d.line(p(28, 4 + t), p(172, 4 + t), c(0x3B4A66), w) }
        d.fill(box(76.5, 52.5, 23, 23), c(0xFFD86B, 0.75))
        for (x, y, n, mine) in [(0, 0, "5", false), (2, 0, "9", false), (3, 1, "2", false), (5, 1, "7", true), (1, 2, "3", true), (2, 2, "4", true), (4, 2, "8", false), (0, 3, "1", false), (3, 3, "6", true), (5, 4, "9", false), (1, 4, "8", false), (4, 5, "3", false), (2, 5, "7", true)] {
            d.text(n, p(40 + Double(x) * 24, 16 + Double(y) * 24), 17, mine ? c(0x2F6BD8) : c(0x27324A), .bold)
        }
        d.pencil(92, 72, 32)
    }),
    ("matchThree", { d in
        d.sky([c(0x4A2A8C), c(0x241050)])
        for r in 0..<4 { for k in 0..<5 {
            let x = 24 + Double(k) * 38, y = 20 + Double(r) * 38
            d.fill(box(x - 17, y - 17, 34, 34, 8), .white.opacity((r + k) % 2 == 0 ? 0.08 : 0.14))
            let kind = r == 2 && (1...3).contains(k) ? 0 : [[1, 2, 3, 4, 5], [3, 5, 1, 2, 4], [2, 0, 0, 0, 1], [4, 1, 5, 3, 2]][r][k]
            if kind == 0 { d.fill(disc(x, y, 20), c(0xFFF3A8, 0.35)) }
            let shape = [star(x, y, 15, 8), disc(x, y, 12.5), regular(x, y, 14, 6), regular(x, y, 15, 4), regular(x, y + 2, 15, 3), box(x - 11, y - 11, 22, 22, 5)][kind]
            d.toy(shape, [c(0xFFC928), c(0xFF4F6D), c(0x37D07A), c(0x3FA2FF), c(0xFF8A2B), c(0xC26BFF)][kind])
        } }
    }),
    ("dotsAndBoxes", { d in
        d.paper(0xFCFAF2, rule: true)
        func q(_ x: Int, _ y: Int) -> CGPoint { p(37 + Double(x) * 42, 12 + Double(y) * 42) }
        d.fill(box(q(1, 1).x, q(1, 1).y, 42, 42), c(0x3E8BFF, 0.3)); d.fill(box(q(0, 1).x, q(0, 1).y, 42, 42), c(0xFF9530, 0.32))
        for i in 1..<6 { let t = Double(i) * 7, a = q(1, 1), b = q(0, 1)
            d.line(p(a.x + t, a.y), p(a.x, a.y + t), c(0x3E8BFF, 0.7), 1.3); d.line(p(a.x + 42, a.y + t), p(a.x + t, a.y + 42), c(0x3E8BFF, 0.7), 1.3)
            d.line(p(b.x + t, b.y), p(b.x, b.y + t), c(0xFF9530, 0.8), 1.3); d.line(p(b.x + 42, b.y + t), p(b.x + t, b.y + 42), c(0xFF9530, 0.8), 1.3)
            d.line(p(b.x + t, b.y), p(b.x + 42, b.y + 42 - t), c(0xFF9530, 0.8), 1.3); d.line(p(b.x, b.y + t), p(b.x + 42 - t, b.y + 42), c(0xFF9530, 0.8), 1.3) }
        for (a, b, blue) in [(q(0, 1), q(1, 1), false), (q(1, 1), q(2, 1), true), (q(1, 1), q(1, 2), true), (q(2, 1), q(2, 2), true), (q(1, 2), q(2, 2), true), (q(0, 1), q(0, 2), false), (q(0, 2), q(1, 2), false), (q(2, 0), q(3, 0), false), (q(3, 0), q(3, 1), true), (q(0, 2), q(0, 3), true), (q(2, 3), q(3, 3), false)] {
            d.line(a, b, blue ? c(0x2F74E0) : c(0xF0861E), 4)
        }
        for x in 0..<4 { for y in 0..<4 { d.fill(disc(q(x, y).x, q(x, y).y, 4.2), c(0x2D3648)) } }
        d.pencil(122, 97, 28)
    }),
    ("ticTacToe", { d in
        d.wood(box(0, 0, W, H), 0xA9662F)
        for i in [1.0, 2.0] { for (o, col) in [(1.4, c(0xFFE0B0, 0.5)), (0, c(0x4E2A10))] {
            d.line(p(35 + i * 43.3 + o, 14 + o), p(35 + i * 43.3 + o, 136 + o), col, 4); d.line(p(39 + o, 10 + i * 43.3 + o), p(161 + o, 10 + i * 43.3 + o), col, 4) } }
        func m(_ k: Int, _ r: Int) -> (Double, Double) { (56.6 + Double(k) * 43.3, 31.6 + Double(r) * 43.3) }
        for (k, r) in [(0, 0), (1, 1), (2, 2), (2, 0)] { let (x, y) = m(k, r)
            for (dy, col) in [(3.0, c(0, 0.3)), (0, c(0x2D73D9)), (-1.2, c(0x6FA8FF))] { let w = dy == -1.2 ? 4.0 : 9.0
                d.line(p(x - 10, y - 10 + dy), p(x + 10, y + 10 + dy), col, w); d.line(p(x + 10, y - 10 + dy), p(x - 10, y + 10 + dy), col, w) } }
        for (k, r) in [(1, 0), (0, 1), (1, 2)] { let (x, y) = m(k, r)
            d.stroke(disc(x, y + 3, 11), c(0, 0.3), 8); d.stroke(disc(x, y, 11), c(0xE87A1C), 8); d.stroke(disc(x, y - 1, 11), c(0xFFB970), 3) }
    }),
    ("fourInARow", { d in
        d.wood(box(0, 0, W, H), 0xD9B483)
        d.shadow(box(18, 12, 164, 150, 14), 4); d.wood(box(18, 12, 164, 150, 14), 0xA9693A)
        for k in 0..<5 { for r in 0..<4 {
            let x = 39 + Double(k) * 30.5, y = 32 + Double(r) * 31
            let who = [[0, 0, 0, 2, 0], [0, 0, 2, 1, 0], [1, 2, 1, 1, 0], [2, 1, 1, 2, 1]][r][k]
            d.fill(disc(x, y, 13), c(0x2B180D))
            if who > 0 { d.stone(x, y, 11.6, blue: who == 2) }
        } }
    }),
    ("mills", { d in
        d.wood(box(0, 0, W, H), 0xA9693A)
        for s in [62.0, 42, 22] { for (o, col) in [(1.3, c(0xFFE0B0, 0.4)), (0, c(0x3A1D0C))] { d.stroke(box(100 - s + o, 75 - s + o, 2 * s, 2 * s), col, 2.6) } }
        for (a, b) in [(p(38, 75), p(78, 75)), (p(122, 75), p(162, 75)), (p(100, 13), p(100, 53)), (p(100, 97), p(100, 137))] { d.line(a, b, c(0x3A1D0C), 2.6) }
        for (x, y, w) in [(38.0, 13.0, true), (100, 13, true), (162, 13, true), (58, 75, false), (122, 53, false), (142, 117, true), (78, 97, false), (38, 137, false), (162, 75, false)] {
            d.stone(x, y, 9.5, blue: w) }
    }),
    ("grillSort", { d in
        d.sky([c(0x2A1B4D), c(0x7A2E3A), c(0xD9632B)])
        for i in 0..<6 { let x = 14 + Double(i) * 34; d.toy(Path(ellipseIn: CGRect(x: x - 9, y: 13 + Double(i % 2) * 5, width: 18, height: 21)), i % 2 == 0 ? c(0xFF4D3D) : c(0xFFC233)) }
        d.stroke(Path { $0.move(to: p(0, 8)); $0.addQuadCurve(to: p(200, 8), control: p(100, 24)) }, c(0x1A1030), 1.5)
        for i in 0..<7 { let x = 34 + Double(i) * 22
            for (h, w, col) in [(30.0, 11.0, c(0xFF7A1A)), (19, 7, c(0xFFD24A))] {
                d.fill(Path { $0.move(to: p(x - w, 108)); $0.addQuadCurve(to: p(x, 108 - h), control: p(x - w, 92)); $0.addQuadCurve(to: p(x + w, 108), control: p(x + w, 92)) }, col) } }
        d.toy(box(16, 102, 168, 34, 12), c(0x3A3E48))
        for i in 0..<12 { d.line(p(26 + Double(i) * 13.5, 84), p(26 + Double(i) * 13.5, 101), c(0x22252C), 2.4) }
        d.line(p(16, 92), p(184, 92), c(0x14161B), 4)
        for (x, col) in [(48.0, c(0xB4512D)), (100, c(0xB4512D)), (152, c(0xB4512D))] {
            d.toy(Path(ellipseIn: CGRect(x: x - 22, y: 66, width: 44, height: 24)), col)
            for k in -1...1 { d.line(p(x + Double(k) * 11 - 4, 72), p(x + Double(k) * 11 + 3, 84), c(0x5C2412), 3) } }
    }),
    ("antArt", { d in
        d.sky([c(0xF6F1E3), c(0xEADFC6)])
        for x in 0..<7 { for y in 0..<5 where (x + y) % 2 == 0 { d.fill(box(Double(x) * 30, Double(y) * 30, 30, 30), c(0xE2544A, 0.28)) } }
        let art = ["....g.....", "...gg.....", ".rrrbrrr..", "rrwrrrrrr.", "rwrrrrrrr.", "rrrrrrrrr.", "rrrrrrr...", ".rrrrr....", "..rr.rr..."]
        d.fill(box(42, 12, 112, 126, 6), .black.opacity(0.2)); d.fill(box(39, 8, 112, 126, 6), c(0xFFFDF7))
        for (r, row) in art.enumerated() { for (k, ch) in row.enumerated() {
            let b = box(46 + Double(k) * 10.3, 16 + Double(r) * 12, 9.6, 11.2, 1.5)
            if let col = ["g": c(0x3FA34D), "r": c(0xE03A3A), "w": c(0xFFC9C0), "b": c(0x7A4A25)][ch] { d.fill(b, col) } else { d.fill(b, c(0, 0.04)) } } }
        for (x, y, t, col) in [(140.0, 99.0, -20.0, c(0xE03A3A)), (162, 112, -35, c(0xE03A3A)), (180, 133, -50, c(0x3FA34D))] {
            d.at(x, y, turn: t + 180) { q in
                for k in [-5.0, 0, 5] { q.line(p(k, -8), p(k * 0.6, 0), c(0x2A1A12), 1.3); q.line(p(k, 8), p(k * 0.6, 0), c(0x2A1A12), 1.3) }
                q.fill(disc(-8, 0, 5.5), c(0x3A241A)); q.fill(disc(0, 0, 3.6), c(0x3A241A)); q.fill(disc(7, 0, 4.2), c(0x3A241A))
                q.toy(box(-4, -14, 10, 10, 1.5), col) } }
    }),
    ("jamBuster", { d in
        d.sky([c(0x565D69), c(0x3C424C)])
        for i in 0..<6 { d.line(p(Double(i) * 40, 0), p(Double(i) * 40, 150), c(0xFFFFFF, 0.16), 1.5); d.line(p(0, Double(i) * 37.5), p(200, Double(i) * 37.5), c(0xFFFFFF, 0.16), 1.5) }
        d.sedan(42, 30, c(0xF5423A), turn: 0, scale: 1.05); d.sedan(126, 44, c(0x2D7FF0), turn: 90, scale: 1.05)
        d.sedan(52, 72, c(0xFFC21F), turn: 180, scale: 1.05); d.sedan(171, 78, c(0x30B85C), turn: -90, scale: 1.05)
        d.sedan(38, 116, c(0xA45DEB), turn: 0, scale: 1.05); d.sedan(120, 120, c(0xFF7B2E), turn: 180, scale: 1.05)
    }),
    ("paintSort", { d in
        d.sky([c(0xFBEFDD), c(0xEBCFA9)])
        for (x, y, r, col) in [(20.0, 24.0, 16.0, c(0xFF5A5F, 0.35)), (182, 20, 20, c(0x3E8BFF, 0.3)), (176, 76, 9, c(0x35C26B, 0.35)), (14, 82, 8, c(0xA866F0, 0.35))] { d.fill(star(x, y, r, r * 0.72, 9), col) }
        d.wood(box(0, 124, 200, 26), 0xA9713E)
        for (i, v) in [[0, 0, 0, 0], [1, 3, 1], [2, 2, 4, 2], [4, 3]].enumerated() {
            let x = 30 + Double(i) * 38, glass = box(x, 26, 27, 100, 13)
            d.fill(Path(ellipseIn: CGRect(x: x - 2, y: 120, width: 31, height: 8)), .black.opacity(0.2))
            d.fill(glass, .white.opacity(0.55))
            var q = d.g; q.clip(to: glass)
            for (k, col) in v.enumerated() { let y = 126 - Double(k + 1) * 21
                Pen(g: q).grad(box(x, y, 27, 21.5), [tileColors[col].mix(with: .white, by: 0.15), tileColors[col]])
                q.fill(Path(ellipseIn: CGRect(x: x, y: y - 3, width: 27, height: 6)), with: .color(tileColors[col].mix(with: .white, by: 0.3))) }
            d.stroke(glass, c(0x6B7F96, 0.8), 2); d.toy(box(x - 3, 22, 33, 8, 4), c(0xDCE6F0)); d.fill(box(x + 5, 40, 4, 62, 2), .white.opacity(0.6)) }
    }),
    ("gridBlast", { d in
        d.sky([c(0x1D2C5E), c(0x101A3C)])
        for r in 0..<5 { for k in 0..<7 { let b = box(10 + Double(k) * 26, 10 + Double(r) * 26, 24, 24, 5)
            let v = [[0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 5, 5, 0, 0], [1, 0, 0, 5, 5, 0, 2], [1, 1, 0, 0, 0, 2, 2], [4, 4, 4, 4, 4, 4, 4]][r][k]
            if v == 0 { d.fill(b, .white.opacity(0.07)) } else { if r == 4 { d.fill(box(7 + Double(k) * 26, 111, 30, 30, 8), c(0xFFF0B0, 0.5)) }; d.toy(b, tileColors[v - 1]) } } }
        for (x, y, r) in [(24.0, 112.0, 7.0), (90, 108, 9), (150, 113, 7), (184, 106, 6)] { d.fill(star(x, y, r, r * 0.25, 4), .white) }
    }),
    ("stackFall", { d in
        d.sky([c(0x3A2A78), c(0x151036)])
        for i in 0..<8 { d.line(p(Double(i) * 25 + 12, 0), p(Double(i) * 25 + 12, 150), .white.opacity(0.05), 1) }
        func b(_ k: Int, _ r: Int, _ v: Int) { d.toy(box(12.5 + Double(k) * 22, 18 + Double(r) * 22, 21, 21, 4), tileColors[v]) }
        for k in 3...4 { d.grad(box(12.5 + Double(k) * 22, 0, 21, 62), [.white.opacity(0), .white.opacity(0.2)]) }
        for (k, r, v) in [(3, 1, 4), (4, 1, 4), (4, 0, 4), (3, 2, 4), (0, 5, 0), (1, 5, 0), (2, 5, 0), (2, 4, 0), (4, 5, 2), (5, 5, 2), (5, 4, 2), (6, 4, 2), (6, 5, 1), (7, 5, 1), (7, 4, 1), (7, 3, 1), (0, 4, 3), (1, 4, 3), (0, 3, 3)] { b(k, r, v) }
    }),
    ("sandFall", { d in
        d.sky([c(0xFFD9A0), c(0xF29B5E)])
        d.toy(disc(158, 34, 17), c(0xFFF1B8), outline: false)
        for (y, a, col) in [(74.0, 14.0, c(0xE2574C)), (94, -12, c(0xF2B134)), (114, 10, c(0x2FA39A)), (132, -7, c(0x6C4BA8))] {
            let dune = Path { $0.move(to: p(0, y)); $0.addCurve(to: p(200, y + a * 0.4), control1: p(60, y - a * 1.8), control2: p(130, y + a * 2)); $0.addLine(to: p(200, 150)); $0.addLine(to: p(0, 150)); $0.closeSubpath() }
            d.grad(dune, [col.mix(with: .white, by: 0.25), col])
            var q = d.g; q.clip(to: dune)
            for i in 0..<130 { q.fill(box(Double(i * 61 % 200), y - 16 + Double(i * 37 % 90), 1.6, 1.6), with: .color(i % 2 == 0 ? .white.opacity(0.35) : .black.opacity(0.15))) } }
        for i in 0..<46 { let y = Double(i) * 1.9; d.fill(box(72 + Double(i * 29 % 11) - Double(i) * 0.05, y, 2.4, 2.4), c(0xE2574C)) }
        for (k, r) in [(0, 0), (1, 0), (2, 0), (1, 1)] { d.toy(box(56 + Double(k) * 14, 4 + Double(r) * 14, 13.5, 13.5, 2), c(0xE2574C)) }
    }),
    ("wordGuess", { d in
        d.paper(0xF7F3EA, rule: true)
        for (r, row) in [("GAMES", "00102"), ("SMILE", "11110"), ("MILOS", "22222")].enumerated() { for (k, ch) in row.0.enumerated() {
            let mark = Array(row.1)[k], col = mark == "2" ? c(0x4BAE5A) : mark == "1" ? c(0xE0B02E) : c(0x8A919E)
            d.at(39 + Double(k) * 30.5, 32 + Double(r) * 42, turn: Double((k * 7 + r * 3) % 5) - 2) { q in
                q.shadow(box(-14, -18, 28, 36, 4), 3); q.grad(box(-14, -18, 28, 36, 4), [col.mix(with: .white, by: 0.15), col]); q.text(String(ch), p(0, 0), 23, .white, .heavy, .serif) } } }
    }),
    ("gateRush", { d in
        d.sky([c(0x8FD3FF), c(0xCDEBFF)])
        d.grad(box(0, 46, 200, 104), [c(0x8CCB6A), c(0x5FA544)])
        d.grad(poly([p(78, 46), p(122, 46), p(188, 150), p(12, 150)]), [c(0x8C93A0), c(0x646B78)])
        for (y, h, w) in [(54.0, 8.0, 2.0), (72, 12, 3), (98, 18, 4)] { d.fill(box(100 - w / 2, y, w, h), .white.opacity(0.7)) }
        for (x, t, col) in [(36.0, "÷2", c(0xE5484D)), (102, "+10", c(0x2FB463))] {
            d.fill(box(x, 42, 5, 44), .white); d.fill(box(x + 57, 42, 5, 44), .white); d.fill(box(x + 4, 46, 54, 32), col.opacity(0.82)); d.text(t, p(x + 31, 62), 22, .white) }
        for (x, y) in [(108.0, 122.0), (132, 120), (156, 123), (120, 136), (145, 138), (98, 142), (166, 143)] { d.person(x, y, 0.85, c(0x2D7FF0), hat: c(0x1D57B5)) }
    }),
    ("bowRider", { d in
        d.sky([c(0xFFE2A8), c(0xF6B26B)])
        d.grad(box(0, 88, 200, 62), [c(0x9CC65B), c(0x6E9C3A)])
        for (x, h) in [(20.0, 26.0), (48, 18), (178, 30)] { d.fill(poly([p(x - 13, 92), p(x, 92 - h), p(x + 13, 92)]), c(0x5E8C4A)) }
        d.toy(box(108, 52, 62, 66, 2), c(0xB9AFA0))
        for i in 0..<4 { d.toy(box(104 + Double(i) * 19, 42, 12, 14, 1), c(0xC9BFB0)) }
        d.fill(Path { $0.move(to: p(128, 118)); $0.addLine(to: p(128, 96)); $0.addArc(center: p(139, 96), radius: 11, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false); $0.addLine(to: p(150, 118)) }, c(0x5B3A20))
        d.line(p(139, 42), p(139, 12), c(0x5B3A20), 3); d.toy(poly([p(140, 12), p(166, 20), p(140, 29)]), c(0x2D6FE0))
        d.stroke(Path { $0.move(to: p(48, 42)); $0.addQuadCurve(to: p(48, 128), control: p(92, 85)) }, c(0x6B3F1B), 7)
        d.stroke(Path { $0.move(to: p(48, 42)); $0.addQuadCurve(to: p(48, 128), control: p(90, 85)) }, c(0xB87436), 3)
        d.stroke(Path { $0.move(to: p(48, 42)); $0.addLine(to: p(30, 85)); $0.addLine(to: p(48, 128)) }, .white, 1.4)
        d.line(p(30, 85), p(90, 85), c(0x7A4A25), 3.4); d.fill(poly([p(102, 85), p(87, 78), p(87, 92)]), c(0xE4E9F0))
        d.fill(poly([p(30, 85), p(20, 78), p(38, 80)]), c(0xE5484D)); d.fill(poly([p(30, 85), p(20, 92), p(38, 90)]), c(0xE5484D))
    }),
    ("iceSurvive", { d in
        d.sky([c(0x0F2147), c(0x2F5F93), c(0x7FB4D6)])
        for i in 0..<40 { d.fill(disc(Double(i * 67 % 200), Double(i * 41 % 130), Double(i % 3) * 0.5 + 0.8), .white.opacity(0.8)) }
        d.stroke(Path { $0.move(to: p(0, 34)); $0.addCurve(to: p(200, 22), control1: p(70, 4), control2: p(120, 54)) }, c(0x6CF0C2, 0.35), 14)
        d.grad(Path { $0.move(to: p(0, 104)); $0.addQuadCurve(to: p(200, 100), control: p(100, 86)); $0.addLine(to: p(200, 150)); $0.addLine(to: p(0, 150)) }, [c(0xF4FAFF), c(0xB7D3EA)])
        for x in [20.0, 46, 184] { for k in 0..<3 { let y = 62 + Double(k) * 15, w = 9 + Double(k) * 5
            d.fill(poly([p(x - w, y + 18), p(x, y - 4), p(x + w, y + 18)]), c(0x1E5B57)); d.fill(poly([p(x - w * 0.45, y + 6), p(x, y - 4), p(x + w * 0.45, y + 6)]), .white) } }
        d.fill(Path(ellipseIn: CGRect(x: 62, y: 104, width: 104, height: 30)), c(0xFFB347, 0.45))
        d.wood(box(80, 72, 62, 42, 2), 0x8A5A32); d.toy(poly([p(70, 76), p(111, 42), p(152, 76)]), c(0xF2F8FF)); d.fill(box(126, 40, 9, 20), c(0x5B4A42))
        d.fill(box(88, 84, 16, 14, 2), c(0xFFD76B)); d.fill(box(114, 84, 17, 30, 2), c(0x4E2F18))
        for (w, h, col) in [(13.0, 30.0, c(0xFF7A1A)), (7, 18, c(0xFFE066))] { d.fill(Path { $0.move(to: p(162 - w, 126)); $0.addQuadCurve(to: p(162, 126 - h), control: p(162 - w, 108)); $0.addQuadCurve(to: p(162 + w, 126), control: p(162 + w, 108)) }, col) }
        d.line(p(148, 130), p(176, 124), c(0x5B3A20), 5); d.line(p(148, 124), p(176, 130), c(0x6E4828), 5)
    }),
    ("arenaDraft", { d in
        d.sky([c(0x5A2230), c(0x2A1020)])
        for i in 0..<9 { d.fill(poly([p(100, 74), p(Double(i) * 50 - 110, -40), p(Double(i) * 50 - 86, -40)]), c(0xFFD27A, 0.09)) }
        d.grad(Path(ellipseIn: CGRect(x: 8, y: 104, width: 184, height: 60)), [c(0xE8C78C), c(0xB98A4E)])
        for s in [-1.0, 1] { d.at(100, 72, turn: s * 42) { q in
            q.toy(poly([p(-5, 20), p(-5, -56), p(0, -66), p(5, -56), p(5, 20)]), c(0xDDE5EF)); q.line(p(0, -54), p(0, 18), c(0x9AA8BA), 1.3)
            q.toy(box(-17, 19, 34, 7, 3), c(0xE5A82E)); q.fill(box(-3.5, 26, 7, 20, 2), c(0x6B3A20)); q.toy(disc(0, 49, 5.5), c(0xE5A82E)) } }
        for (x, col) in [(36.0, c(0x2D7FF0)), (164, c(0xE5484D))] {
            let sh = Path { $0.move(to: p(x - 22, 70)); $0.addLine(to: p(x + 22, 70)); $0.addCurve(to: p(x, 126), control1: p(x + 23, 100), control2: p(x + 12, 116)); $0.addCurve(to: p(x - 22, 70), control1: p(x - 12, 116), control2: p(x - 23, 100)) }
            d.toy(sh, col); d.stroke(sh, c(0xE9C46A), 3); d.fill(star(x, 92, 11, 5), c(0xFFE9A8)) }
    }),
    ("rushRescue", { d in
        d.sky([c(0xBFE6FF), c(0xEAF7FF)])
        for (x, h, w) in [(0.0, 52.0, 30.0), (32, 70, 26), (60, 44, 34), (140, 64, 28), (170, 48, 32)] { d.fill(box(x, 92 - h, w, h), c(0x9FC3DE)); for i in 0..<4 { d.fill(box(x + 5, 98 - h + Double(i) * 11, w - 10, 4), .white.opacity(0.5)) } }
        d.fill(box(0, 90, 200, 14), c(0xD5D9DF)); d.grad(box(0, 104, 200, 46), [c(0x6B727F), c(0x525966)])
        for i in 0..<5 { d.fill(box(8 + Double(i) * 42, 134, 24, 4, 2), .white.opacity(0.75)) }
        for (x, col) in [(16.0, c(0x35C26B)), (36, c(0xFFB020)), (56, c(0xFFB020))] { d.person(x, 102, 0.95, col) }
        d.fill(disc(106, 122, 11), c(0x1B1B20)); d.fill(disc(166, 122, 11), c(0x1B1B20))
        d.toy(box(76, 50, 114, 70, 12), c(0xFFB020)); d.fill(box(76, 94, 114, 5), c(0xD97E0A))
        for i in 0..<3 { d.grad(box(104 + Double(i) * 24, 60, 20, 24, 4), [c(0xBFE8FF), c(0x5FA9D8)]) }
        d.grad(box(178, 60, 12, 30, 4), [c(0xBFE8FF), c(0x5FA9D8)]); d.fill(box(82, 62, 17, 52, 3), c(0x3A4658)); d.fill(disc(186, 104, 4), c(0xFFF6C9))
        for x in [106.0, 166] { d.fill(disc(x, 122, 10), c(0x1B1B20)); d.fill(disc(x, 122, 5), c(0xC8CFD8)) }
        for (x, col) in [(114.0, c(0xF2C49B)), (138, c(0xB97A4E)), (162, c(0xF2C49B))] { d.fill(disc(x, 78, 6), col) }
    }),
    ("catHatch", { d in
        d.wood(box(0, 0, W, H), 0xD9A566)
        d.fill(poly([p(20, 0), p(110, 0), p(170, 150), p(50, 150)]), c(0xFFF3C4, 0.35))
        d.toy(box(40, 56, 120, 82, 20), c(0x9B5DE5)); d.grad(Path(ellipseIn: CGRect(x: 54, y: 84, width: 92, height: 44)), [c(0x2A1245), c(0x4A2378)])
        func cat(_ q: Pen, _ col: Color) {
            for s in [-1.0, 1] { q.toy(poly([p(s * 27, -6), p(s * 23, -36), p(s * 5, -22)]), col); q.fill(poly([p(s * 22, -14), p(s * 20.5, -29), p(s * 11, -20)]), c(0xFFB3C1)) }
            q.toy(Path(ellipseIn: CGRect(x: -30, y: -25, width: 60, height: 50)), col)
            for s in [-1.0, 1] { q.fill(Path(ellipseIn: CGRect(x: s * 12 - 5.5, y: -8, width: 11, height: 13)), c(0x2B1B17)); q.fill(disc(s * 12 + 2, -4, 2.2), .white)
                for k in [-3.0, 3] { q.line(p(s * 19, 8 + k * 0.4), p(s * 37, 6 + k * 1.6), .white.opacity(0.9), 1.2) } }
            q.fill(poly([p(-3.5, 6), p(3.5, 6), p(0, 10)]), c(0xFF7F96)); q.stroke(Path { $0.move(to: p(-6, 13)); $0.addQuadCurve(to: p(0, 11), control: p(-3, 16)); $0.addQuadCurve(to: p(6, 13), control: p(3, 16)) }, c(0x5B2E22), 1.6)
            for k in [-6.0, 0, 6] { q.line(p(k, -23), p(k * 0.8, -15), c(0xB85C12), 2.6) }
        }
        d.at(100, 72) { cat($0, c(0xFF9F45)) }
        for s in [-1.0, 1] { d.toy(Path(ellipseIn: CGRect(x: 100 + s * 24 - 9, y: 88, width: 18, height: 14)), c(0xFFB066)) }
    }),
    ("rollingFort", { d in
        d.sky([c(0x5C3B78), c(0xE8735A), c(0xFFC27A)])
        d.fill(disc(154, 74, 24), c(0xFFE7A8)); d.fill(Path { $0.move(to: p(0, 104)); $0.addQuadCurve(to: p(200, 96), control: p(110, 76)); $0.addLine(to: p(200, 150)); $0.addLine(to: p(0, 150)) }, c(0x6B3E5E))
        d.grad(box(0, 124, 200, 26), [c(0x4A3038), c(0x2E1C26)])
        for (i, col) in [c(0xB98552), c(0xC9945E), c(0xB98552)].enumerated() { let y = 84 - Double(i) * 27
            d.toy(box(36, y, 66, 26, 3), col); d.line(p(38, y + 13), p(100, y + 13), .black.opacity(0.2), 1.5); d.fill(box(46, y + 6, 13, 13, 2), c(0x3A2530)); d.toy(box(84, y + 8, 34, 9, 3), c(0x59616E)) }
        d.toy(box(26, 109, 90, 13, 4), c(0x7A5233))
        for x in [42.0, 70, 98] { d.toy(disc(x, 126, 12), c(0x4A3A34)); d.fill(disc(x, 126, 5), c(0xC9A06A)) }
        d.person(62, 30, 0.9, c(0x2D7FF0)); d.fill(box(66, 11, 20, 4, 2), c(0x3A3E48))
        for (x, s) in [(150.0, 1.1), (174, 0.95), (190, 1.1)] { d.at(x, 130, scale: s) { q in q.fill(box(-5, -12, 4, 12), c(0x38412E)); q.fill(box(1, -12, 4, 12), c(0x38412E)); q.toy(box(-7, -28, 14, 18, 4), c(0x59694A)); q.fill(box(-19, -26, 14, 5, 2), c(0x8FB56A)); q.toy(disc(0, -34, 7.5), c(0x8FB56A)); q.fill(disc(-3, -35, 1.8), c(0xE5484D)) } }
        for r in [13.0, 8] { d.fill(star(130, 97, r, r * 0.5, 8), r == 13 ? c(0xFF8A2B) : c(0xFFF0A0)) }
    }),
    ("coinBounce", { d in
        d.sky([c(0x3B4252), c(0x1E232E)])
        let tub = Path { $0.move(to: p(30, 18)); $0.addLine(to: p(44, 138)); $0.addLine(to: p(156, 138)); $0.addLine(to: p(170, 18)) }
        d.grad(tub, [c(0x59637A), c(0x39415A)]); d.stroke(tub, c(0xB9C4D6), 7); d.stroke(tub, c(0xE8EEF7), 2)
        for (x, y) in [(36.0, 40.0), (40, 74), (44, 108), (164, 40), (160, 74), (156, 108)] { d.fill(disc(x, y, 2.2), c(0x6C778C)) }
        d.toy(box(66, 126, 68, 12, 5), c(0xFFC928)); for i in 0..<5 { d.fill(poly([p(70 + Double(i) * 13, 137), p(76 + Double(i) * 13, 127), p(81 + Double(i) * 13, 127), p(75 + Double(i) * 13, 137)]), c(0x2A2A30)) }
        d.stroke(Path { $0.move(to: p(100, 122)); $0.addQuadCurve(to: p(70, 52), control: p(78, 96)) }, .white.opacity(0.25), 8)
        for (x, y, r, col) in [(68.0, 44.0, 20.0, c(0xFFC233)), (116, 78, 17, c(0xD98250)), (134, 36, 15, c(0x35C98A)), (84, 92, 13, c(0xD98250))] {
            d.toy(disc(x, y, r), col); d.stroke(disc(x, y, r * 0.74), col.mix(with: .black, by: 0.3), 1.6); d.text("$", p(x, y), r * 1.05, col.mix(with: .black, by: 0.45)) }
        d.text("+$3", p(126, 112), 17, c(0x8DF0A8))
    }),
]

@MainActor func draw() throws {
    for (name, paint) in pictures {
        let view = Canvas { g, _ in paint(Pen(g: g)) }.frame(width: W, height: H)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let jpeg = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
        for folder in ["MiloMinigames/CardArt", "web/cards"] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try jpeg.write(to: URL(filePath: "\(folder)/card-\(name).jpg"))
        }
    }
    // With a path given, also a sheet of all of them, to look over.
    if CommandLine.arguments.count > 1 {
        let sheet = Canvas { g, _ in
            for (i, pic) in pictures.enumerated() { var q = g
                q.translateBy(x: Double(i % 5) * 210, y: Double(i / 5) * 160); q.clip(to: box(0, 0, W, H, 12)); pic.1(Pen(g: q)) }
        }.frame(width: 1050, height: 800)
        let r = ImageRenderer(content: sheet); r.scale = 1.5
        try NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
    }
}
@main struct Main { @MainActor static func main() throws { try draw() } }
