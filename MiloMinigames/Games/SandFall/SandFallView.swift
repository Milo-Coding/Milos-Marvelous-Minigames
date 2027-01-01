import SwiftUI

struct SandFallView: View {
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault
    typealias Engine = SandFallEngine

    @State private var game = SandFallGame()
    @AppStorage("sandFall.colors") private var colors = 4
    @AppStorage("sandFall.speed") private var speed = 1

    static let tint = Color(red: 0.87, green: 0.49, blue: 0.13)

    static let rules = """
        Pieces of colored sand fall into the hourglass and crumble when they land.

        • When one color's sand reaches from the left wall to the right wall, all of it clears.
        • Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once.
        • Clear more bands with the same piece and their points multiply.
        • Every 5 bands the pieces fall a level faster, and every clear pays more.
        • The game ends when a new piece has no room.

        Pick 3, 4 or 5 colors before you start. They stay the same all game, and each has its own Best. You can also start at a higher speed.
        """

    var body: some View {
        RunScreen(session: game.session, title: "Sand Fall", tint: Self.tint, rules: Self.rules,
                  summary: { "\($0.colors) colors · Score \($0.score.formatted()) · Level \($0.level)" },
                  result: { ("Filled Up!", "\($0.colors) colors · Level \($0.level) · \(plural($0.bands, "band"))") },
                  bestKey: "\(colors)", hasColorMarks: true, isSettled: game.flash == nil, backdrop: AnyView(DesertBackdrop()),
                  onPlay: { game.session.play(Engine(colors: colors, startLevel: speed)) },
                  options: {
                      OptionCard(title: "Sand Colors", note: "More colors are harder. Each has its own Best.") {
                          ToyPicker(options: Engine.colorChoices.map { ($0, "\($0)") }, selection: $colors, tint: Self.tint)
                      }
                      SpeedPicker(speed: $speed, tint: Self.tint)
                  },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            RunHeader(score: engine.score, best: game.session.shownBest, stats: [("Level", "\(engine.level)"), ("Bands", "\(engine.bands)")])
            GeometryReader { geo in
                let side: CGFloat = 76
                let cell = floor(min((geo.size.width - side - 32) / CGFloat(Engine.columns),
                                     (geo.size.height - 44) / CGFloat(Engine.rows)))
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        BrassCap(isTop: true)
                        well(engine, cell: cell)
                            .background(LinearGradient(colors: [Color(red: 0.16, green: 0.11, blue: 0.16), Color(red: 0.25, green: 0.16, blue: 0.16)], startPoint: .top, endPoint: .bottom))
                            .overlay(alignment: .leading) {
                                // Light on the glass.
                                LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .leading, endPoint: .trailing).frame(width: cell * 2).allowsHitTesting(false)
                            }
                            .padding(.horizontal, 4)
                            .background(.white.opacity(0.55))
                        BrassCap(isTop: false)
                    }
                    .fixedSize()
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 6)
                    nextPanel(engine, width: side)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .padding()
        .saturation(engine.isOver ? 0.25 : 1)
        .animation(.easeOut(duration: 0.6), value: engine.isOver)
        .sensoryFeedback(.impact(weight: .light), trigger: engine.locked)
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.bands)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
    }

    // MARK: - Well

    private func well(_ engine: Engine, cell: CGFloat) -> some View {
        let width = cell * CGFloat(Engine.columns), height = cell * CGFloat(Engine.rows)
        let grain = cell / CGFloat(Engine.grainsPerCell)
        return ZStack(alignment: .topLeading) {
            if let image = SandImage.make(engine, showsMarks: showsMarks) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: width, height: height)
            }
            if !engine.isOver {
                // A light outline marks the piece that's still falling.
                Canvas { ctx, _ in
                    for b in engine.active.blocks {
                        let rect = CGRect(x: CGFloat(b.col) * cell, y: CGFloat(b.y) * grain, width: cell, height: cell)
                        ctx.stroke(Path(rect.insetBy(dx: 0.75, dy: 0.75)), with: .color(.white.opacity(0.55)), lineWidth: 1.5)
                    }
                }
                .frame(width: width, height: height)
                .allowsHitTesting(false)
            }
            if let flash = game.flash {
                ZStack {
                    BandFlash(grains: flash.grains, grain: grain)
                    PopupText(text: flash.chain > 1 ? "+\(flash.points)  ×\(flash.chain)" : "+\(flash.points)")
                }
                .frame(width: width, height: height)
                .id(flash.id)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { game.swipeChanged($0.translation, cell: cell) }
                .onEnded { game.swipeEnded($0.translation, velocity: $0.velocity) }
        )
        .accessibilityElement()
        .accessibilityLabel("Well")
        .accessibilityHint("Drag sideways to move, tap to turn, flick down to drop")
        .accessibilityAction(named: "Move left") { game.move(by: -1) }
        .accessibilityAction(named: "Move right") { game.move(by: 1) }
        .accessibilityAction(named: "Turn") { game.rotate() }
        .accessibilityAction(named: "Drop") { game.hardDrop() }
    }

    // MARK: - Next

    private func nextPanel(_ engine: Engine, width: CGFloat) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                Text("Next").font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(.secondary)
                ForEach(Array(engine.next.enumerated()), id: \.offset) { i, next in
                    SandPiecePreview(next: next, cell: i == 0 ? 13 : 10)
                        .frame(width: width - 12, height: i == 0 ? 36 : 28)
                }
            }
            .padding(.vertical, 8)
            .frame(width: width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Next: " + engine.next.map { "\(SandImage.colorName($0.color)) \($0.kind)" }.joined(separator: ", "))
            Spacer(minLength: 0)
        }
    }
}

/// Draws the sand, one pixel a grain, for scaling up without smoothing.
/// In Colorblind Mode each color also has its own texture, so colors can be
/// told apart without relying on hue alone.
enum SandImage {
    /// RGB for sand colors 1…5: red, yellow, blue, green, purple.
    static let rgb: [(Double, Double, Double)] = [
        (0.93, 0.33, 0.35), (0.98, 0.80, 0.22), (0.28, 0.56, 0.96),
        (0.40, 0.78, 0.32), (0.68, 0.43, 0.93),
    ]

    static func colorName(_ color: UInt8) -> String {
        ["red", "yellow", "blue", "green", "purple"][Int(color) - 1]
    }

    static func color(_ color: UInt8) -> Color {
        let c = rgb[Int(color) - 1]
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    /// Whether the color's texture darkens this grain: red is plain, yellow
    /// dotted, blue diagonal, green striped, purple checked.
    static func textured(_ color: UInt8, x: Int, y: Int) -> Bool {
        switch color {
        case 2: x % 3 == 1 && y % 3 == 1
        case 3: (x + y) % 4 == 0
        case 4: y % 3 == 0
        case 5: (x / 2 + y / 2) % 2 == 0
        default: false
        }
    }

    /// One grain's RGBA bytes.
    static func pixel(color: UInt8, shade: UInt8, x: Int, y: Int, showsMarks: Bool) -> (UInt8, UInt8, UInt8) {
        let c = rgb[Int(color) - 1]
        var f = 0.84 + 0.06 * Double(shade)
        if showsMarks, textured(color, x: x, y: y) { f *= 0.74 }
        return (UInt8(min(255, c.0 * f * 255)), UInt8(min(255, c.1 * f * 255)), UInt8(min(255, c.2 * f * 255)))
    }

    static func make(_ engine: SandFallEngine, showsMarks: Bool) -> CGImage? {
        let w = SandFallEngine.width, h = SandFallEngine.height, n = SandFallEngine.grainsPerCell
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        func put(_ x: Int, _ y: Int, _ color: UInt8, _ shade: UInt8) {
            let (r, g, b) = pixel(color: color, shade: shade, x: x, y: y, showsMarks: showsMarks)
            let i = (y * w + x) * 4
            bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b; bytes[i + 3] = 255
        }
        for (i, grain) in engine.grains.enumerated() where grain != 0 {
            put(i % w, i / w, SandFallEngine.color(of: grain), SandFallEngine.shade(of: grain))
        }
        if !engine.isOver {
            for block in engine.active.blocks {
                for y in max(0, block.y)..<max(0, block.y + n) {
                    for x in (block.col * n)..<(block.col * n + n) {
                        put(x, y, engine.active.color, UInt8((x &* 7 &+ y &* 13) & 3))
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// A waiting piece drawn small, in its sand color and texture.
struct SandPiecePreview: View {
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault
    let next: SandFallEngine.Next
    let cell: CGFloat

    var body: some View {
        let cells = next.kind.spawnCells
        let minR = cells.map(\.row).min()!, minC = cells.map(\.col).min()!
        let w = CGFloat(cells.map(\.col).max()! - minC + 1), h = CGFloat(cells.map(\.row).max()! - minR + 1)
        Canvas { ctx, _ in
            for c in cells {
                let rect = CGRect(x: CGFloat(c.col - minC) * cell, y: CGFloat(c.row - minR) * cell, width: cell, height: cell)
                    .insetBy(dx: 0.5, dy: 0.5)
                ctx.fill(Path(rect), with: .color(SandImage.color(next.color)))
                // A few texture grains so the preview matches the sand.
                let g = cell / 4
                for gy in 0..<4 {
                    for gx in 0..<4 where showsMarks && SandImage.textured(next.color, x: gx, y: gy) {
                        ctx.fill(Path(CGRect(x: rect.minX + CGFloat(gx) * g, y: rect.minY + CGFloat(gy) * g, width: g, height: g)),
                                 with: .color(.black.opacity(0.22)))
                    }
                }
            }
        }
        .frame(width: w * cell, height: h * cell)
    }
}

/// Cleared sand flashing white, then gone.
struct BandFlash: View {
    let grains: [Int]
    let grain: CGFloat
    @State private var gone = false

    var body: some View {
        Canvas { ctx, _ in
            var path = Path()
            for i in grains {
                let x = i % SandFallEngine.width, y = i / SandFallEngine.width
                path.addRect(CGRect(x: CGFloat(x) * grain, y: CGFloat(y) * grain, width: grain + 0.5, height: grain + 0.5))
            }
            ctx.fill(path, with: .color(.white))
        }
        .shadow(color: .white, radius: 6)
        .opacity(gone ? 0 : 0.95)
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { gone = true } }
        .allowsHitTesting(false)
    }
}

/// The turned brass at either end of the hourglass.
private struct BrassCap: View {
    let isTop: Bool

    var body: some View {
        let brass = LinearGradient(colors: [Color(red: 0.55, green: 0.33, blue: 0.1), Color(red: 1, green: 0.83, blue: 0.45), Color(red: 0.62, green: 0.38, blue: 0.12)], startPoint: .leading, endPoint: .trailing)
        VStack(spacing: 0) {
            Capsule().fill(brass).frame(height: 10).padding(.horizontal, isTop ? 0 : 8)
            Capsule().fill(brass).frame(height: 10).padding(.horizontal, isTop ? 8 : 0)
        }
        .overlay { Capsule().fill(.black.opacity(0.25)).frame(height: 1) }
        .padding(.horizontal, -8)
        .zIndex(1)
        .accessibilityHidden(true)
    }
}

/// Dunes under a hot sky, or under the moon in dark mode.
private struct DesertBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas { ctx, size in
            let all = Path(CGRect(origin: .zero, size: size)), w = size.width, h = size.height
            let sky: [Color] = dark ? [Color(red: 0.06, green: 0.06, blue: 0.18), Color(red: 0.24, green: 0.13, blue: 0.24)]
                : [Color(red: 0.62, green: 0.84, blue: 0.95), Color(red: 1, green: 0.91, blue: 0.74)]
            ctx.fill(all, with: .linearGradient(Gradient(colors: sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.7)))
            let sun = CGRect(x: w * 0.74, y: h * 0.09, width: 64, height: 64)
            ctx.fill(Path(ellipseIn: sun.insetBy(dx: -22, dy: -22)), with: .color((dark ? Color.white : .yellow).opacity(0.16)))
            ctx.fill(Path(ellipseIn: sun), with: .color(dark ? Color(white: 0.9) : Color(red: 1, green: 0.88, blue: 0.5)))
            let dunes: [(y: Double, swell: Double, shift: Double, color: Color)] = [
                (0.52, 0.05, 0.4, Color(red: 0.96, green: 0.77, blue: 0.5)), (0.64, 0.06, 2.6, Color(red: 0.92, green: 0.67, blue: 0.38)), (0.8, 0.05, 4.4, Color(red: 0.86, green: 0.57, blue: 0.29)),
            ]
            for d in dunes {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                for i in 0...40 {
                    let x = Double(i) / 40
                    // A dune has a long side and a steep one.
                    let wave = sin(x * 5 + d.shift + 0.5 * sin(x * 5 + d.shift))
                    p.addLine(to: CGPoint(x: w * x, y: h * (d.y + d.swell * wave)))
                }
                p.addLine(to: CGPoint(x: w, y: h))
                let c = dark ? d.color.darker(0.68) : d.color
                ctx.fill(p, with: .linearGradient(Gradient(colors: [c.lighter(0.12), c.darker(0.1)]), startPoint: CGPoint(x: 0, y: h * (d.y - d.swell)), endPoint: CGPoint(x: 0, y: h * (d.y + 0.25))))
            }
        }
    }
}

#Preview {
    NavigationStack { SandFallView() }
}
