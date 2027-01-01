import SwiftUI

// The wooden table and stone pieces of the board games.

extension GraphicsContext {
    /// Fills a shape with wood: a base color, long grain lines and a few knots.
    func wood(_ shape: Path, _ color: Color, seed: UInt64) {
        var ctx = self
        ctx.clip(to: shape)
        let r = shape.boundingRect
        ctx.fill(shape, with: .linearGradient(Gradient(colors: [color.lighter(0.08), color.darker(0.08)]), startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.maxY)))
        var rng = SeededGenerator(seed: seed)
        var y = r.minY
        while y < r.maxY {
            let sway = Double.random(in: 1...5, using: &rng), phase = Double.random(in: 0...6, using: &rng)
            var line = Path()
            for i in 0...12 {
                let t = Double(i) / 12
                let p = CGPoint(x: r.minX + r.width * t, y: y + sway * sin(t * 5 + phase))
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            ctx.stroke(line, with: .color((Bool.random(using: &rng) ? Color.black : .white).opacity(Double.random(in: 0.03...0.1, using: &rng))), lineWidth: Double.random(in: 0.6...2.4, using: &rng))
            y += Double.random(in: 4...9, using: &rng)
        }
        for _ in 0..<Int.random(in: 0...2, using: &rng) {
            let c = CGPoint(x: Double.random(in: r.minX...r.maxX, using: &rng), y: Double.random(in: r.minY...r.maxY, using: &rng))
            for k in 1...4 {
                let w = Double(k) * 7
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - w, y: c.y - w * 0.4, width: w * 2, height: w * 0.8)), with: .color(.black.opacity(0.07)), lineWidth: 1.5)
            }
        }
    }

    /// A groove cut into wood: dark inside, lit along its lower edge.
    func groove(_ path: Path, width: CGFloat) {
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        stroke(path.offsetBy(dx: 0, dy: width * 0.3), with: .color(.white.opacity(0.28)), style: style)
        stroke(path, with: .color(Color(red: 0.2, green: 0.1, blue: 0.04).opacity(0.82)), style: style)
    }
}

/// The tabletop: planks, oak by day and walnut in dark mode.
struct WoodBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let base = scheme == .dark ? Color(red: 0.2, green: 0.13, blue: 0.09) : Color(red: 0.84, green: 0.68, blue: 0.48)
        Canvas { ctx, size in
            let plank = size.height / 7
            for i in 0..<7 {
                let r = CGRect(x: 0, y: CGFloat(i) * plank, width: size.width, height: plank + 1)
                ctx.wood(Path(r), base.darker(0.05 + 0.05 * abs(inkJitter(3, i))), seed: UInt64(i + 1))
                ctx.fill(Path(CGRect(x: 0, y: r.minY, width: size.width, height: 2)), with: .color(.black.opacity(0.28)))
                ctx.fill(Path(CGRect(x: 0, y: r.minY + 2, width: size.width, height: 1)), with: .color(.white.opacity(0.12)))
            }
        }
        .drawingGroup()
    }
}

/// The slab a wooden board is cut from.
struct WoodSlab: View {
    var color = Color(red: 0.69, green: 0.44, blue: 0.24)
    var radius: CGFloat = 22

    var body: some View {
        Canvas { ctx, size in
            let face = CGRect(x: 0, y: 0, width: size.width, height: size.height - 8)
            ctx.fill(Path(roundedRect: face.offsetBy(dx: 0, dy: 8), cornerRadius: radius), with: .color(color.darker(0.5)))
            let top = Path(roundedRect: face, cornerRadius: radius)
            ctx.wood(top, color, seed: 11)
            ctx.stroke(Path(roundedRect: face.insetBy(dx: 1.5, dy: 1.5), cornerRadius: radius - 1.5), with: .color(.white.opacity(0.25)), lineWidth: 2)
        }
        .padding(.bottom, -8)
        .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
        .accessibilityHidden(true)
    }
}

/// A polished stone. Each player's has its own carving as well as its own
/// color: a ring for Player 1, a cross for Player 2.
struct StonePiece: View {
    let player: Int

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height), c = PlayerColors.of(player: player)
            let r = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s).insetBy(dx: s * 0.05, dy: s * 0.05)
            ctx.fill(Path(ellipseIn: r.offsetBy(dx: 0, dy: s * 0.05)), with: .color(c.darker(0.6)))
            let stone = Path(ellipseIn: CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.96))
            ctx.fill(stone, with: .radialGradient(Gradient(colors: [c.lighter(0.35), c, c.darker(0.3)]), center: CGPoint(x: r.minX + s * 0.3, y: r.minY + s * 0.22), startRadius: 0, endRadius: s * 0.85))
            var carving = Path()
            let mid = CGPoint(x: r.midX, y: r.midY), q = s * 0.17
            if player == 0 {
                carving.addEllipse(in: CGRect(x: mid.x - q, y: mid.y - q, width: q * 2, height: q * 2))
            } else {
                carving.move(to: CGPoint(x: mid.x - q, y: mid.y - q)); carving.addLine(to: CGPoint(x: mid.x + q, y: mid.y + q))
                carving.move(to: CGPoint(x: mid.x + q, y: mid.y - q)); carving.addLine(to: CGPoint(x: mid.x - q, y: mid.y + q))
            }
            let style = StrokeStyle(lineWidth: s * 0.075, lineCap: .round)
            ctx.stroke(carving.offsetBy(dx: 0, dy: s * 0.025), with: .color(.white.opacity(0.45)), style: style)
            ctx.stroke(carving, with: .color(c.darker(0.55)), style: style)
            ctx.fill(Path(ellipseIn: CGRect(x: r.minX + s * 0.18, y: r.minY + s * 0.08, width: s * 0.34, height: s * 0.15)), with: .color(.white.opacity(0.4)))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
