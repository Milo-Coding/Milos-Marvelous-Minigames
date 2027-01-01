import SwiftUI

struct AntArtView: View {
    @State private var game = AntArtGame()

    static let tint = Color(red: 0.80, green: 0.30, blue: 0.26)

    static let rules = """
        Ants carry off a picture, pixel by pixel. Tap the front stack in a lane to send it to an ant hill. Its ants then fetch pixels of its color, one each, until its counter reaches zero and the hill is free again.

        Ants can only reach pixels on the outside of what's left, so peel the picture from the outside in. If every hill is taken and none can reach its color, the level is lost.

        Use as few hills at once as you can: never needing two of them earns three stars, never needing one earns two.

        Every fifth level is a Challenge with only 4 ant hills.

        Every picture you clear goes into your gallery.
        """

    var body: some View {
        LevelScreen(session: game.session, title: "Ant Art", tint: Self.tint, rules: Self.rules,
                    summary: { "\($0.subject) · \($0.pixelsLeft) pixels left" },
                    result: { e in
                        e.isWon ? ("Picture Cleared!", e.stars == 3 ? "It's in your gallery" : "You used \(e.spotsUsed) hills at once. 3 stars takes \(e.waiting.count - 2)")
                            : ("Stuck!", "Every ant hill is taken and none can reach its color.")
                    },
                    isSettled: game.ants.isEmpty, hasColorMarks: true,
                    extra: PathExtra(title: "Gallery", icon: "photo.on.rectangle.angled", opens: .sheet(AnyView(AntArtGallery(progress: game.session.progress)))),
                    backdrop: AnyView(PicnicBackdrop())) { AntArtBoard(game: game, engine: $0) }
    }
}

extension AntArtEngine.RGB {
    var color: Color { Color(red: r, green: g, blue: b) }
}

/// Each color's own texture, so pixels and Stacks match up without relying on
/// hue. Shown in Colorblind Mode only.
enum PixelTexture {
    /// Adds texture number `n` within `r` to a path that is then stroked.
    static func add(_ n: Int, in r: CGRect, to p: inout Path) {
        let b = r.insetBy(dx: r.width * 0.24, dy: r.height * 0.24)
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            p.move(to: CGPoint(x: b.minX + b.width * x1, y: b.minY + b.height * y1))
            p.addLine(to: CGPoint(x: b.minX + b.width * x2, y: b.minY + b.height * y2))
        }
        switch n % 10 {
        case 0: break
        case 1: line(0, 1, 1, 0)
        case 2: line(0, 0.5, 1, 0.5)
        case 3: p.addEllipse(in: b)
        case 4: line(0, 0, 1, 1); line(0, 1, 1, 0)
        case 5: line(0.5, 0, 0.5, 1)
        case 6: line(0, 0, 1, 1)
        case 7: line(0.5, 0, 0.5, 1); line(0, 0.5, 1, 0.5)
        case 8: p.addRect(b)
        default: line(0, 0.15, 1, 0.15); line(0, 0.85, 1, 0.85)
        }
    }
}

/// A Picture as candy tiles. Carried-off pixels leave crumbs.
struct PictureCanvas: View {
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault
    let size: Int
    let target: [Int?]
    let palette: [AntArtEngine.RGB]
    var isGone: (Int) -> Bool = { _ in false }

    var body: some View {
        Canvas { ctx, space in
            let cell = space.width / CGFloat(size)
            // One path per color, so that big Pictures stay quick to draw.
            var tiles = [Path](repeating: Path(), count: palette.count)
            var marks = tiles, crumbs = tiles
            for i in target.indices {
                guard let c = target[i] else { continue }
                let rect = CGRect(x: CGFloat(i % size) * cell, y: CGFloat(i / size) * cell, width: cell, height: cell)
                if isGone(i) {
                    crumbs[c].addEllipse(in: rect.insetBy(dx: cell * 0.36, dy: cell * 0.36))
                } else {
                    tiles[c].addRect(rect.insetBy(dx: -0.2, dy: -0.2))
                    if showsMarks { PixelTexture.add(c, in: rect, to: &marks[c]) }
                }
            }
            for c in palette.indices {
                let color = palette[c].color
                ctx.fill(crumbs[c], with: .color(color.opacity(0.45)))
                ctx.fill(tiles[c], with: .color(color))
                ctx.stroke(marks[c], with: .color(palette[c].isLight ? .black.opacity(0.22) : .white.opacity(0.38)), lineWidth: max(0.7, cell * 0.11))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

extension AntArtEngine.RGB {
    var isLight: Bool { 0.3 * r + 0.59 * g + 0.11 * b > 0.62 }
}

struct AntArtBoard: View {
    let game: AntArtGame
    let engine: AntArtEngine

    @State private var pictureFrame: CGRect = .zero
    @State private var spotFrames: [Int: CGRect] = [:]
    @State private var boardWidth: CGFloat = 0

    private static let space = "antArt"
    /// Stacks shown behind the front one in each Lane.
    private static let shownBehind = 2

    var body: some View {
        let isCleared = engine.isWon && game.ants.isEmpty
        VStack(spacing: 14) {
            hud
            picture(isCleared: isCleared)
            hills
            lanes
        }
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boardWidth = $0 }
        .overlay(alignment: .topLeading) {
            ForEach(game.ants) { ant in
                if let from = spotFrames[ant.take.spot], pictureFrame != .zero {
                    let to = pixelCenter(ant.take.pixel)
                    MarchingAnt(color: engine.palette[ant.take.color].color,
                                from: CGPoint(x: from.midX, y: from.minY + 6),
                                to: to,
                                exit: CGPoint(x: ant.exitsLeft ? -30 : boardWidth + 30, y: to.y),
                                pixel: pictureFrame.width / CGFloat(engine.size))
                }
            }
            .allowsHitTesting(false)
        }
        .task { await game.runClock() }
        .sensoryFeedback(.impact(weight: .light), trigger: engine.taps)
    }

    private var hud: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(engine.pixelsLeft)")
                    .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
                Text("Pixels Left").font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            MoveStars(label: "Hills Used", count: engine.spotsUsed, stars: engine.stars, limits: (engine.waiting.count - 2, engine.waiting.count - 1))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground).opacity(0.88), in: RoundedRectangle(cornerRadius: 18))
    }

    private func pixelCenter(_ p: Int) -> CGPoint {
        let cell = pictureFrame.width / CGFloat(engine.size)
        return CGPoint(x: pictureFrame.minX + (CGFloat(p % engine.size) + 0.5) * cell,
                       y: pictureFrame.minY + (CGFloat(p / engine.size) + 0.5) * cell)
    }

    /// The Picture on its plate. Once cleared, it's back as a framed print.
    private func picture(isCleared: Bool) -> some View {
        PictureCanvas(size: engine.size, target: engine.target, palette: engine.palette) { engine.removed[$0] && !game.claimed.contains($0) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { pictureFrame = $0 }
            .padding(14)
            .background { PlateArt() }
            .overlay {
                if isCleared {
                    FramedPicture(size: engine.size, target: engine.target, palette: engine.palette)
                        .padding(18)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.5, bounce: 0.35), value: isCleared)
            .accessibilityElement()
            .accessibilityLabel("Picture of \(engine.subject), \(engine.pixelsLeft) pixels left")
    }

    private var hills: some View {
        HStack(spacing: 6) {
            ForEach(engine.waiting.indices, id: \.self) { w in
                AntHillArt()
                    .overlay {
                        if let stack = engine.waiting[w] {
                            StackView(rgb: engine.palette[stack.color], texture: stack.color, count: stack.count, big: true)
                                .opacity(engine.canWork(stack.color) ? 1 : 0.55)
                                .frame(height: 44)
                                .padding(.horizontal, 7)
                                .offset(y: 3)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: 90)
                    .frame(height: 60)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { spotFrames[w] = $0 }
            }
        }
        .animation(.spring(duration: 0.3), value: engine.waiting.map { $0?.color })
        .accessibilityElement()
        .accessibilityLabel("Ant hills, \(engine.waiting.count { $0 != nil }) of \(engine.waiting.count) in use")
    }

    private var lanes: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(engine.lanes.indices, id: \.self) { lane(engine.lanes[$0], index: $0) }
        }
        .animation(.spring(duration: 0.3), value: engine.lanes)
    }

    private func lane(_ stacks: [AntArtEngine.Stack], index: Int) -> some View {
        let canTap = engine.canTap(index)
        return Button { withAnimation(.spring(duration: 0.3)) { game.tap(index) } } label: {
            VStack(spacing: 6) {
                if let front = stacks.first {
                    StackView(rgb: engine.palette[front.color], texture: front.color, count: front.count, big: true).frame(height: 54)
                }
                ForEach(Array(stacks.dropFirst().prefix(Self.shownBehind).enumerated()), id: \.offset) { _, s in
                    StackView(rgb: engine.palette[s.color], texture: s.color, count: s.count, big: false)
                        .frame(height: 30)
                        .padding(.horizontal, 8)
                        .opacity(0.8)
                }
                Spacer(minLength: 0)
                if stacks.count > 1 + Self.shownBehind {
                    Text("+\(stacks.count - 1 - Self.shownBehind)").font(.caption.bold().monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .frame(height: 158)
            .background(Color(.systemBackground).opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(LaneStyle())
        .disabled(!canTap)
        .accessibilityLabel(stacks.first.map { "Lane \(index + 1), \($0.count) pixels" } ?? "Lane \(index + 1), empty")
    }
}

private struct LaneStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// A Stack: one color with how many pixels it still has to carry off.
struct StackView: View {
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault
    let rgb: AntArtEngine.RGB
    let texture: Int
    let count: Int
    let big: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: big ? 11 : 7), color = rgb.color
        shape.fill(color.darker(0.3)).offset(y: big ? 4 : 2)
            .overlay { shape.fill(color) }
            .overlay {
                Canvas { ctx, size in
                    guard showsMarks else { return }
                    let cell: CGFloat = big ? 12 : 9
                    var p = Path()
                    for r in 0..<Int(size.height / cell) + 1 { for c in 0..<Int(size.width / cell) + 1 {
                        PixelTexture.add(texture, in: CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell), to: &p)
                    } }
                    ctx.stroke(p, with: .color(rgb.isLight ? .black.opacity(0.22) : .white.opacity(0.38)), lineWidth: 1.3)
                }
                .clipShape(shape)
            }
            .overlay { shape.strokeBorder(.white.opacity(0.4), lineWidth: 1) }
            .overlay {
                Text("\(count)")
                    .font(.system(big ? .headline : .caption, design: .rounded, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, big ? 7 : 5)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .contentTransition(.numericText())
            }
    }
}

/// An Ant walking from its hill to a pixel, then carrying it off screen.
struct MarchingAnt: View {
    let color: Color
    let from: CGPoint
    let to: CGPoint
    let exit: CGPoint
    let pixel: CGFloat

    @State private var stage = 0

    var body: some View {
        HStack(spacing: -1) {
            Text("🐜").font(.system(size: 13)).scaleEffect(x: exit.x > to.x ? -1 : 1)
            Rectangle()
                .fill(color)
                .frame(width: max(pixel, 6), height: max(pixel, 6))
                .overlay(Rectangle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                .opacity(stage == 2 ? 1 : 0)
        }
        .position(stage == 0 ? from : stage == 1 ? to : exit)
        .onAppear {
            withAnimation(.easeOut(duration: AntArtGame.fetchTime)) { stage = 1 }
            Task {
                try? await Task.sleep(for: .seconds(AntArtGame.fetchTime))
                withAnimation(.easeIn(duration: AntArtGame.carryTime)) { stage = 2 }
            }
        }
    }
}

// MARK: - Picnic

private struct PlateArt: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 30)
            .fill(Color(red: 0.99, green: 0.98, blue: 0.94))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color(red: 0.45, green: 0.62, blue: 0.80).opacity(0.55), lineWidth: 2).padding(6) }
            .shadow(color: .black.opacity(0.28), radius: 8, y: 5)
    }
}

private struct AntHillArt: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, soil = Color(red: 0.55, green: 0.37, blue: 0.22)
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: h))
            hill.addCurve(to: CGPoint(x: w / 2, y: h * 0.06), control1: CGPoint(x: w * 0.1, y: h * 0.75), control2: CGPoint(x: w * 0.22, y: h * 0.06))
            hill.addCurve(to: CGPoint(x: w, y: h), control1: CGPoint(x: w * 0.78, y: h * 0.06), control2: CGPoint(x: w * 0.9, y: h * 0.75))
            hill.closeSubpath()
            ctx.fill(hill, with: .linearGradient(Gradient(colors: [soil.lighter(0.25), soil.darker(0.15)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.33, y: h * 0.42, width: w * 0.34, height: h * 0.26)), with: .color(soil.darker(0.65)))
            for (x, y) in [(0.2, 0.85), (0.75, 0.8), (0.5, 0.2), (0.62, 0.9), (0.33, 0.78)] {
                ctx.fill(Path(ellipseIn: CGRect(x: w * x, y: h * y, width: 3, height: 3)), with: .color(soil.lighter(0.45)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A gingham blanket on the grass.
private struct PicnicBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(dark ? Color(red: 0.20, green: 0.10, blue: 0.10) : Color(red: 1, green: 0.97, blue: 0.94)))
            let stripe: CGFloat = 26, check = Color(red: 0.84, green: 0.26, blue: 0.24).opacity(dark ? 0.28 : 0.24)
            for k in 0..<Int(max(size.width, size.height) / stripe / 2) + 1 {
                let at = CGFloat(k) * stripe * 2
                ctx.fill(Path(CGRect(x: at, y: 0, width: stripe, height: size.height)), with: .color(check))
                ctx.fill(Path(CGRect(x: 0, y: at, width: size.width, height: stripe)), with: .color(check))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Gallery

/// A Picture in a wooden frame.
struct FramedPicture: View {
    let size: Int
    let target: [Int?]
    let palette: [AntArtEngine.RGB]

    var body: some View {
        let wood = Color(red: 0.62, green: 0.42, blue: 0.24)
        PictureCanvas(size: size, target: target, palette: palette)
            .padding(10)
            .background(Color(red: 0.99, green: 0.98, blue: 0.94))
            .padding(8)
            .background(LinearGradient(colors: [wood.lighter(0.25), wood.darker(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.35), radius: 5, y: 4)
    }
}

/// Every Picture cleared so far.
struct AntArtGallery: View {
    let progress: LevelProgress
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let levels = progress.stars.filter { $0.value > 0 }.keys.sorted(by: >)
        NavigationStack {
            ScrollView {
                if levels.isEmpty {
                    ContentUnavailableView("No Pictures Yet", systemImage: "photo.artframe", description: Text("Clear a picture and it hangs here."))
                        .padding(.top, 80)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 18)], spacing: 22) {
                    ForEach(levels, id: \.self) { level in
                        VStack(spacing: 6) {
                            GalleryPicture(level: level)
                            Text(LevelCurve.name(level)).font(.system(.subheadline, design: .rounded, weight: .semibold))
                            StarRow(stars: progress.stars[level] ?? 0, size: 14)
                        }
                        .accessibilityElement()
                        .accessibilityLabel("\(AntArtEngine.subject(level)), \(LevelCurve.name(level)), \(progress.stars[level] ?? 0) stars")
                    }
                }
                .padding(20)
            }
            .navigationTitle("Gallery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct GalleryPicture: View {
    let level: Int
    @State private var art: (size: Int, target: [Int?], palette: [AntArtEngine.RGB])?

    var body: some View {
        Group {
            if let art {
                FramedPicture(size: art.size, target: art.target, palette: art.palette)
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary).aspectRatio(1, contentMode: .fit)
            }
        }
        .task {
            let level = level
            art = await Task.detached {
                let c = AntArtEngine.Config.of(level)
                let p = EmojiPixelArt.picture(of: AntArtEngine.subject(level), size: c.size, maxColors: c.colors)
                return (c.size, p.target, p.palette)
            }.value
        }
    }
}

#Preview {
    NavigationStack { AntArtView() }
}
