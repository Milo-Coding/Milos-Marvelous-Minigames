import SwiftUI

/// Jam Buster's art, drawn in code. The web version (`jamBusterArt.js`) uses
/// the same numbers, so change both together.

/// A Vehicle seen from above, with an arrow on top showing where it will
/// drive: a sedan, sports car or pickup, or a box truck if it's 3 cells long.
struct JamVehicleArt: View {
    enum Style { case sedan, sports, pickup, truck }

    let style: Style
    let color: Color
    let direction: JamBusterEngine.Direction

    init(_ v: JamBusterEngine.Vehicle, color: Color) {
        style = v.length == 3 ? .truck : [.sedan, .sports, .pickup][v.id % 3]
        self.color = color
        direction = v.direction
    }

    var body: some View {
        Canvas { ctx, size in
            let flat = direction == .left || direction == .right
            let along = flat ? size.width : size.height, across = flat ? size.height : size.width
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.rotate(by: .degrees(degrees))
            ctx.scaleBy(x: across / 100, y: across / 100)
            draw(ctx, front: along / across * 50 - 4)
        }
    }

    private var degrees: Double {
        switch direction {
        case .right: 0
        case .down: 90
        case .left: 180
        case .up: -90
        }
    }

    private func dark(_ by: Double) -> Color { color.mix(with: .black, by: by, in: .device) }
    private func light(_ by: Double) -> Color { color.mix(with: .white, by: by, in: .device) }

    /// Draws pointing toward +x, centered on the origin, 100 units across.
    /// `f` is the front bumper; the back one is at `-f`.
    private func draw(_ ctx: GraphicsContext, front f: CGFloat) {
        let h: CGFloat = 37
        func box(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ r: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), cornerRadius: r)
        }
        func fill(_ p: Path, _ c: Color) { ctx.fill(p, with: .color(c)) }
        func both(_ draw: (CGFloat) -> Void) { draw(-1); draw(1) }
        func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ c: Color) {
            ctx.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(c), lineWidth: width)
        }
        // The light always comes from the top left of the screen.
        let lit: CGFloat = direction == .right || direction == .up ? -1 : 1
        func painted(_ p: Path) {
            ctx.fill(p, with: .linearGradient(Gradient(colors: [light(0.35), color, dark(0.25)]),
                                              startPoint: CGPoint(x: 0, y: lit * h), endPoint: CGPoint(x: 0, y: -lit * h)))
            ctx.stroke(p, with: .color(dark(0.5)), lineWidth: 2.5)
        }
        let glass = Color(red: 0.13, green: 0.19, blue: 0.27)
        let truck = style == .truck

        // Shadow, down and to the right on screen.
        let shape = truck ? [box(-f, -h - 1, f - 70, h + 1, 6), box(f - 62, -33, f, 33, 14)] : [box(-f, -h, f, h, 22)]
        let shift = CGPoint(x: 3, y: 6).applying(CGAffineTransform(rotationAngle: -degrees * .pi / 180))
        for p in shape { fill(p.offsetBy(dx: shift.x, dy: shift.y), .black.opacity(0.35)) }

        for x in truck ? [-f + 34, -f + 70, f - 32] : [-f + 36, f - 38] {
            both { k in fill(box(x - 15, k * h - 6, x + 15, k * h + 6, 4), Color(white: 0.09)) }
        }
        // Mirrors.
        let mirror = truck ? f - 26 : style == .pickup ? f - 50 : f - 60
        both { k in fill(box(mirror - 6, k * (h + 3) - 4, mirror + 6, k * (h + 3) + 4, 3), dark(0.3)) }

        var arrow: CGFloat = -16
        switch style {
        case .sedan:
            painted(box(-f, -h, f, h, 24))
            both { k in line(CGPoint(x: f - 44, y: k * 21), CGPoint(x: f - 12, y: k * 15), 2, .black.opacity(0.18)) }
            fill(box(-f + 22, -30, f - 46, 30, 16), glass)
            fill(box(-f + 38, -29, f - 72, 29, 11), light(0.14))
            arrow = -17
        case .sports:
            painted(box(-f, -h, f, h, 31))
            both { k in
                fill(box(f - 44, k * 8 - 4, f - 4, k * 8 + 4, 1), .white.opacity(0.9))
                fill(box(-f + 12, k * 8 - 4, -f + 28, k * 8 + 4, 1), .white.opacity(0.9))
                fill(box(f - 36, k * 23 - 2.5, f - 20, k * 23 + 2.5, 2.5), .black.opacity(0.4))
            }
            fill(box(-f - 1, -h + 1, -f + 11, h - 1, 4), dark(0.5))
            fill(box(-f + 26, -30, f - 44, 30, 21), glass)
            fill(box(-f + 42, -27, f - 74, 27, 14), light(0.14))
            arrow = -16
        case .pickup:
            painted(box(-f, -h, f, h, 15))
            both { k in line(CGPoint(x: f - 34, y: k * 19), CGPoint(x: f - 8, y: k * 19), 2, .black.opacity(0.18)) }
            fill(box(-f + 9, -29, -8, 29, 5), Color(white: 0.17))
            for y in [-20.0, 0, 20] { line(CGPoint(x: -f + 12, y: y), CGPoint(x: -11, y: y), 2, .white.opacity(0.1)) }
            fill(box(0, -31, f - 36, 31, 11), glass)
            fill(box(11, -30, f - 60, 30, 7), light(0.14))
            arrow = (-f + 1) / 2
        case .truck:
            fill(box(f - 74, -15, f - 56, 15, 2), Color(white: 0.15))
            painted(box(f - 62, -33, f, 33, 14))
            fill(box(f - 36, -28, f - 16, 28, 6), glass)
            painted(box(-f, -h - 1, f - 70, h + 1, 6))
            for x in stride(from: -f + 12, to: f - 74, by: 24) {
                line(CGPoint(x: x, y: -h + 2), CGPoint(x: x, y: h - 2), 2, .black.opacity(0.13))
            }
            both { k in line(CGPoint(x: -f + 4, y: k * (h - 6)), CGPoint(x: f - 74, y: k * (h - 6)), 2.5, .white.opacity(0.35)) }
            arrow = -35
        }

        // A glint on the windshield, then the lights.
        let g = truck ? f - 34 : style == .pickup ? f - 57 : style == .sports ? f - 66 : f - 68
        fill(Path { $0.addLines([CGPoint(x: g, y: -20), CGPoint(x: g + 14, y: -13), CGPoint(x: g + 14, y: -3), CGPoint(x: g, y: -10)]) }, .white.opacity(0.3))
        both { k in
            let y = k * (style == .sports ? 20 : 25)
            fill(box(f - 9, y - 6, f - 1, y + 6, 3), Color(red: 1, green: 0.95, blue: 0.65))
            fill(box(-f + 1, y - 6, -f + 7, y + 6, 2), Color(red: 0.8, green: 0.06, blue: 0.06))
        }

        // The arrow, outlined so it reads on every color.
        let a: CGFloat = truck ? 1.25 : 1
        let head = Path {
            $0.move(to: CGPoint(x: arrow - 19 * a, y: 0)); $0.addLine(to: CGPoint(x: arrow + 18 * a, y: 0))
            $0.move(to: CGPoint(x: arrow + 2 * a, y: -16 * a)); $0.addLine(to: CGPoint(x: arrow + 18 * a, y: 0)); $0.addLine(to: CGPoint(x: arrow + 2 * a, y: 16 * a))
        }
        for (c, width) in [(Color.black.opacity(0.4), 16.0), (.white, 9.5)] {
            ctx.stroke(head, with: .color(c), style: StrokeStyle(lineWidth: width * a, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The parking lot: worn asphalt, with a painted cross where cells meet.
struct JamLotArt: View {
    let cells: Int

    var body: some View {
        Canvas { ctx, size in
            let side = size.width, s = side / CGFloat(cells)
            let all = Path(CGRect(origin: .zero, size: size))
            ctx.fill(all, with: .linearGradient(Gradient(colors: [Color(red: 0.34, green: 0.36, blue: 0.4), Color(red: 0.25, green: 0.27, blue: 0.3)]),
                                                startPoint: .zero, endPoint: CGPoint(x: 0, y: side)))
            // The same specks every time.
            var seed = 7
            func next() -> CGFloat { seed = (seed * 1103 + 12345) % 65536; return CGFloat(seed) / 65536 }
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
            for _ in 0..<5 {
                let x = next() * side, y = next() * side, r = side * (0.04 + next() * 0.05)
                ctx.fill(dot(x, y, r), with: .radialGradient(Gradient(colors: [.black.opacity(0.22), .clear]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }
            for i in 0..<240 {
                let x = next() * side, y = next() * side, r = 0.4 + next() * 0.7
                ctx.fill(dot(x, y, r), with: .color(i % 2 == 0 ? .white.opacity(0.13) : .black.opacity(0.2)))
            }
            let arm = s * 0.1
            var marks = Path()
            for r in 1..<cells {
                for c in 1..<cells {
                    let x = CGFloat(c) * s, y = CGFloat(r) * s
                    marks.move(to: CGPoint(x: x - arm, y: y)); marks.addLine(to: CGPoint(x: x + arm, y: y))
                    marks.move(to: CGPoint(x: x, y: y - arm)); marks.addLine(to: CGPoint(x: x, y: y + arm))
                }
            }
            ctx.stroke(marks, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }
}

/// A short-lived effect on the board: a burst where a Bump lands, or the
/// exhaust a Vehicle leaves behind as it drives out.
struct JamEffect: Identifiable {
    enum Kind { case bump, exhaust }
    let id = UUID()
    let kind: Kind
    /// Its middle, in cells.
    let x: CGFloat
    let y: CGFloat
    /// Which way the Vehicle was driving.
    let step: (dr: Int, dc: Int)
}

struct JamEffectView: View {
    let effect: JamEffect
    let cell: CGFloat
    @State private var done = false

    var body: some View {
        Group {
            switch effect.kind {
            case .bump:
                ZStack {
                    JamStar().fill(.orange)
                    JamStar().fill(.yellow).scaleEffect(0.62)
                }
                .frame(width: cell * 0.9, height: cell * 0.9)
                .scaleEffect(done ? 1.15 : 0.2)
                .opacity(done ? 0 : 1)
                .animation(.easeOut(duration: 0.35).delay(JamBusterBoard.lungeTime), value: done)
                // Nothing shows until the hit lands.
                .opacity(done ? 1 : 0)
                .animation(.linear(duration: 0.01).delay(JamBusterBoard.lungeTime), value: done)
            case .exhaust:
                ZStack {
                    ForEach(0..<3) { i in
                        let back = CGFloat(i) * 0.16 + 0.1, side = CGFloat(i - 1) * 0.16
                        Circle().fill(.white.opacity(0.45))
                            .frame(width: cell * 0.3, height: cell * 0.3)
                            .scaleEffect(done ? 1.5 : 0.4)
                            .offset(x: done ? (-CGFloat(effect.step.dc) * back + CGFloat(effect.step.dr) * side) * cell : 0,
                                    y: done ? (-CGFloat(effect.step.dr) * back + CGFloat(effect.step.dc) * side) * cell : 0)
                    }
                }
                .opacity(done ? 0 : 1)
                .animation(.easeOut(duration: 0.5), value: done)
            }
        }
        .position(x: effect.x * cell, y: effect.y * cell)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { done = true }
    }
}

/// An eight-pointed impact star.
struct JamStar: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines((0..<16).map { i in
                let a = Double(i) * .pi / 8, d = r.width / 2 * (i % 2 == 0 ? 1 : 0.5)
                return CGPoint(x: r.midX + cos(a) * d, y: r.midY + sin(a) * d)
            })
            p.closeSubpath()
        }
    }
}
