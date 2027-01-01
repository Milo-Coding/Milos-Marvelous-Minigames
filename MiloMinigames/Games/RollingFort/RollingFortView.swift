import SwiftUI

struct RollingFortView: View {
    typealias Engine = RollingFortEngine

    @State private var game = RollingFortGame()

    static let tint = Color(red: 0.85, green: 0.35, blue: 0.15)
    private static let wood = Color(red: 0.3, green: 0.2, blue: 0.14)
    static let rules = """
        Your fort rolls on by itself through endless zombies. The hero on top and the weapons on the floors fire on their own.

        • Zombies pay coins. Buy a floor, then tap it to arm it with one of three weapons, upgrade it or sell it. Coins also upgrade the hero and your energy.
        • At level 5 a weapon turns to gold and fires faster, and again at level 10.
        • Energy builds up over time. Spend it on a Blast that hits every zombie in sight, or a Repair for the hero and every floor.
        • When a floor runs out of health it's gone, and everything above drops down.

        Walkers stop the fort and bite the bottom floor. Flyers go straight for the hero. Spitters hang back and spit at any floor. A Brute comes every 250 meters, tall enough to hit the bottom two floors at once.

        The run ends when the hero's health runs out. Your score is meters rolled, and every run earns Scrap. Spend it in the Workshop on upgrades that last for good. You can get all of it back at any time.
        """

    static func icon(_ w: Engine.Weapon) -> String {
        switch w {
        case .rifle: "scope"
        case .flamer: "flame.fill"
        case .cannon: "circle.circle.fill"
        case .rocket: "paperplane.fill"
        case .coil: "bolt.horizontal.fill"
        }
    }

    static func color(_ w: Engine.Weapon?) -> Color {
        switch w {
        case nil: Color(red: 0.45, green: 0.32, blue: 0.22)
        case .rifle: Color(red: 0.3, green: 0.52, blue: 0.75)
        case .flamer: Color(red: 0.88, green: 0.42, blue: 0.18)
        case .cannon: Color(red: 0.42, green: 0.45, blue: 0.48)
        case .rocket: Color(red: 0.62, green: 0.36, blue: 0.75)
        case .coil: Color(red: 0.1, green: 0.6, blue: 0.62)
        }
    }

    var body: some View {
        RunScreen(session: game.session, title: "Rolling Fort", tint: Self.tint, rules: Self.rules,
                  summary: { "\(plural($0.score, "meter")) · \(plural($0.floorCount, "floor"))" },
                  result: { ("Hero Down", "\(plural($0.kills, "zombie")) · +\($0.scrap) Scrap") },
                  unit: "meter", backdrop: AnyView(FortBackdrop()), isDarkScene: true, isCompact: true,
                  startButton: (title: "Workshop", icon: "hammer.fill"), onPlay: game.play,
                  options: { Workshop(shop: game.shop, title: "Workshop", currency: "Scrap", icon: "gearshape.2.fill", tint: Self.tint) },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let top = geo.safeAreaInsets.top
                let s = min(geo.size.width / CGFloat(Engine.width), geo.size.height / CGFloat(Engine.height - 12))
                field(engine, scale: s, origin: CGPoint(x: geo.size.width - CGFloat(Engine.width) * s, y: top + geo.size.height - CGFloat(Engine.height) * s))
                    .frame(width: geo.size.width, height: geo.size.height + top)
                    .offset(y: -top)
            }
            controls(engine)
        }
        .overlay(alignment: .top) { top(engine) }
        .overlay { if let offer = engine.offer { offerCard(engine, offer).transition(.opacity) } }
        .sensoryFeedback(.impact(weight: .heavy), trigger: game.floorsLost)
        .sensoryFeedback(.impact(weight: .light), trigger: game.booms)
        .sensoryFeedback(.selection, trigger: engine.floorCount)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .animation(.spring(duration: 0.3), value: engine.offer)
        .animation(.spring(duration: 0.25), value: game.selectedFloor)
    }

    private func top(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            RunHeader(score: engine.score, best: game.session.shownBest, stats: [
                ("Hero", "\(max(0, Int(engine.heroHP.rounded(.up))))"), ("Coins", engine.coins.formatted()),
            ])
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
            .allowsHitTesting(false)
            if let id = game.selectedFloor, let f = engine.floors.first(where: { $0.id == id }) {
                floorCard(engine, f).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16).padding(.top, 4)
    }

    // MARK: - Field

    private func field(_ engine: Engine, scale s: CGFloat, origin: CGPoint) -> some View {
        TimelineView(.animation(paused: game.session.isPaused || engine.offer != nil)) { timeline in
            Canvas { ctx, size in
                game.fx.advance(to: timeline.date)
                FortPainter(ctx: ctx, s: s, engine: engine, fx: game.fx, selected: game.selectedFloor).paint(size, origin: origin)
            }
        }
        .overlay(alignment: .topLeading) {
            ForEach(game.popups) { p in
                FortPopup(popup: p).position(x: origin.x + CGFloat(p.x) * s, y: origin.y + CGFloat(p.y) * s)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { p in
            let x = Double(p.x - origin.x) / Double(s), y = Double(p.y - origin.y) / Double(s)
            if x < Engine.fortRight + 4, y > engine.heroFeetY { game.tapFort(y: y) } else { game.selectedFloor = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Road, \(plural(engine.zombies.count, "zombie")) in sight")
        .accessibilityActions {
            ForEach(Array(engine.floors.enumerated()), id: \.element.id) { i, f in Button("Open floor \(i + 1)") { game.selectedFloor = f.id } }
        }
    }

    private func floorCard(_ engine: Engine, _ f: Engine.Floor) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: f.weapon.map(Self.icon) ?? "square.dashed").font(.headline).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Self.color(f.weapon).gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 0) {
                    Text(f.weapon.map { "\($0.name) Floor" } ?? "Empty Floor").font(.system(.headline, design: .rounded, weight: .heavy))
                    Text("Level \(f.level) · Health \(Int(f.hp.rounded(.up)))/\(Int(engine.maxHP(f)))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close", systemImage: "xmark") { game.selectedFloor = nil }
                    .labelStyle(.iconOnly).font(.headline).foregroundStyle(.secondary).frame(width: 40, height: 40).contentShape(Rectangle())
            }
            HStack(spacing: 8) {
                if let price = engine.weaponPrice(floor: f.id) {
                    key("Weapon", "scope", "\(price)", .blue, engine.canBuyWeapon(floor: f.id)) { game.buyWeapon(f.id) }
                }
                let price = engine.upgradePrice(floor: f.id)
                key("Upgrade", "arrow.up", price.map { "\($0)" } ?? "Max", Self.tint, engine.canUpgrade(floor: f.id)) { game.upgrade(f.id) }
                if let value = engine.sellValue(floor: f.id) { key("Sell", "dollarsign", "+\(value)", .gray, true) { game.sell(f.id) } }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: - Controls

    private func controls(_ engine: Engine) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                key("Floor", "plus.square.fill", price(engine.nextFloorPrice), Self.tint, engine.canBuyFloor, action: game.buyFloor)
                key("Hero \(engine.heroLevel)", "figure.stand", price(engine.heroUpgradePrice), Self.tint, engine.canUpgradeHero, action: game.upgradeHero)
                key("Energy \(engine.energyLevel + 1)", "bolt.fill", price(engine.energyUpgradePrice), Self.tint, engine.canUpgradeEnergy, action: game.upgradeEnergy)
            }
            energyBar(engine)
            HStack(spacing: 8) {
                key("Blast", "burst.fill", "\(Int(Engine.blastCost))", .blue, engine.canBlast, costIcon: "bolt.fill", action: game.blast)
                key("Repair", "wrench.and.screwdriver.fill", "\(Int(Engine.repairCost))", .blue, engine.canRepair, costIcon: "bolt.fill", action: game.repair)
                Button(action: game.cycleSpeed) {
                    Label("\(game.speed)×", systemImage: "forward.fill").font(.system(.headline, design: .rounded, weight: .heavy)).frame(width: 84, height: 50)
                }
                .buttonStyle(KeyButtonStyle(isLit: true, tint: game.speed > 1 ? .orange : Color(red: 0.45, green: 0.36, blue: 0.3)))
                .accessibilityLabel("Speed \(game.speed) times")
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        .background {
            LinearGradient(colors: [Self.wood.lighter(0.08), Self.wood.darker(0.35)], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .top) { Rectangle().fill(Self.wood.lighter(0.3)).frame(height: 3) }
                .ignoresSafeArea()
        }
        .disabled(engine.offer != nil)
    }

    private func price(_ n: Int?) -> String { n.map { "\($0)" } ?? "Max" }

    private func key(_ title: String, _ icon: String, _ price: String, _ tint: Color, _ enabled: Bool, costIcon: String = "dollarsign.circle.fill",
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Label(title, systemImage: icon).font(.system(.subheadline, design: .rounded, weight: .bold))
                HStack(spacing: 3) {
                    if price != "Max" { Image(systemName: costIcon).foregroundStyle(costIcon == "bolt.fill" ? .cyan : .yellow) }
                    Text(verbatim: price).monospacedDigit()
                }
                .font(.system(.footnote, design: .rounded, weight: .heavy))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 4)
        }
        .buttonStyle(KeyButtonStyle(isLit: enabled, tint: tint))
        .disabled(!enabled)
        .accessibilityLabel("\(title), \(price)")
    }

    private func energyBar(_ engine: Engine) -> some View {
        Capsule().fill(.black.opacity(0.35))
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom))
                        .frame(width: max(22, g.size.width * engine.energy / Engine.maxEnergy))
                }
            }
            .overlay(alignment: .leading) {
                Label("\(Int(engine.energy))", systemImage: "bolt.fill").font(.system(.caption, design: .rounded, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white).padding(.leading, 8)
            }
            .frame(height: 22)
            .accessibilityElement()
            .accessibilityLabel("Energy \(Int(engine.energy)) of \(Int(Engine.maxEnergy))")
    }

    private func offerCard(_ engine: Engine, _ offer: [Engine.Weapon]) -> some View {
        VStack(spacing: 12) {
            Text("Choose a Weapon").font(.system(.title2, design: .rounded, weight: .heavy))
            HStack(spacing: 8) {
                ForEach(offer, id: \.self) { w in
                    Button { game.choose(w) } label: {
                        VStack(spacing: 8) {
                            Image(systemName: Self.icon(w)).font(.system(size: 32)).frame(height: 40)
                            Text(w.name).font(.system(.headline, design: .rounded, weight: .heavy))
                            Text(w.blurb).font(.system(.caption, design: .rounded, weight: .medium)).multilineTextAlignment(.center).opacity(0.9)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6).padding(.top, 14)
                        .frame(maxWidth: .infinity, minHeight: 160)
                    }
                    .buttonStyle(KeyButtonStyle(isLit: true, tint: Self.color(w)))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, 14)
        .frame(maxWidth: 460, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background { Color.black.opacity(0.35).ignoresSafeArea() }
    }
}

/// The road with nobody on it, behind the start screen.
private struct FortBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / CGFloat(RollingFortEngine.width)
            FortPainter(ctx: ctx, s: s, engine: RollingFortEngine(seed: 1), fx: GameFX(), selected: nil)
                .paint(size, origin: CGPoint(x: 0, y: size.height - CGFloat(RollingFortEngine.height) * s), isEmpty: true)
        }
    }
}

/// What a stretch of road runs through.
private struct FortLand {
    enum Prop { case ruin, pine, grave, house }
    let skyTop: Color, skyLow: Color, far: Color, near: Color, road: Color
    let prop: Prop
    var isNight = false

    static let all = [
        FortLand(skyTop: Color(red: 0.96, green: 0.6, blue: 0.4), skyLow: Color(red: 0.98, green: 0.8, blue: 0.56), far: Color(red: 0.6, green: 0.42, blue: 0.5),
                 near: Color(red: 0.36, green: 0.27, blue: 0.36), road: Color(red: 0.4, green: 0.33, blue: 0.3), prop: .ruin),
        FortLand(skyTop: Color(red: 0.4, green: 0.7, blue: 0.9), skyLow: Color(red: 0.84, green: 0.93, blue: 0.86), far: Color(red: 0.48, green: 0.67, blue: 0.58),
                 near: Color(red: 0.2, green: 0.42, blue: 0.3), road: Color(red: 0.45, green: 0.37, blue: 0.26), prop: .pine),
        FortLand(skyTop: Color(red: 0.07, green: 0.09, blue: 0.22), skyLow: Color(red: 0.28, green: 0.28, blue: 0.48), far: Color(red: 0.19, green: 0.2, blue: 0.36),
                 near: Color(red: 0.12, green: 0.13, blue: 0.22), road: Color(red: 0.22, green: 0.22, blue: 0.28), prop: .grave, isNight: true),
        FortLand(skyTop: Color(red: 0.5, green: 0.66, blue: 0.88), skyLow: Color(red: 0.93, green: 0.93, blue: 0.97), far: Color(red: 0.76, green: 0.84, blue: 0.93),
                 near: Color(red: 0.42, green: 0.48, blue: 0.6), road: Color(red: 0.8, green: 0.84, blue: 0.9), prop: .house),
    ]

    static func at(_ meters: Double) -> FortLand { all[Int(max(0, meters) / RollingFortEngine.landLength) % all.count] }

    /// The colors at `meters`, blending into the next land's over its last stretch.
    static func blend(_ meters: Double) -> FortLand {
        let now = at(meters), next = at(meters + RollingFortEngine.landLength)
        let t = max(0, (meters.truncatingRemainder(dividingBy: RollingFortEngine.landLength) - (RollingFortEngine.landLength - 40)) / 40)
        guard t > 0 else { return now }
        return FortLand(skyTop: now.skyTop.mix(with: next.skyTop, by: t), skyLow: now.skyLow.mix(with: next.skyLow, by: t), far: now.far.mix(with: next.far, by: t),
                        near: now.near.mix(with: next.near, by: t), road: now.road.mix(with: next.road, by: t), prop: now.prop, isNight: t > 0.5 ? next.isNight : now.isNight)
    }
}

/// A label that floats up and fades.
private struct FortPopup: View {
    let popup: RollingFortGame.Popup
    @State private var risen = false

    var body: some View {
        Text(popup.text)
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(popup.color)
            .shadow(color: .black.opacity(0.7), radius: 1)
            .offset(y: risen ? -24 : 0)
            .opacity(risen ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.9)) { risen = true } }
            .allowsHitTesting(false)
    }
}

/// Draws the road, the fort, the zombies and the shots, side-on.
struct FortPainter {
    typealias Engine = RollingFortEngine
    let ctx: GraphicsContext
    let s: CGFloat
    let engine: Engine
    let fx: GameFX
    let selected: Int?

    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * s, y: CGFloat(y) * s) }
    private func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
        CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: CGFloat(w) * s, height: CGFloat(h) * s)
    }

    func paint(_ size: CGSize, origin: CGPoint, isEmpty: Bool = false) {
        var world = ctx
        let shake = fx.shakeOffset
        world.translateBy(x: origin.x + shake.width, y: origin.y + shake.height)
        let painter = FortPainter(ctx: world, s: s, engine: engine, fx: fx, selected: selected)
        painter.land(left: Double(-origin.x / s) - 4, top: Double(-origin.y / s) - 4,
                     right: Double((size.width - origin.x) / s) + 4, bottom: Double((size.height - origin.y) / s) + 4)
        if !isEmpty { painter.everyone() }
    }

    /// Sky, hills, and things by the roadside, scrolling at different speeds.
    private func land(left: Double, top: Double, right: Double, bottom: Double) {
        let m = engine.meters, ground = Engine.groundY, land = FortLand.blend(m)
        ctx.fill(Path(rect(left, top, right - left, ground - top)),
                 with: .linearGradient(Gradient(colors: [land.skyTop, land.skyLow]), startPoint: p(0, top), endPoint: p(0, ground - 10)))
        if land.isNight {
            for k in 0..<46 {
                let x = left + Double((k * 7919) % 1000) / 1000 * (right - left), y = top + Double((k * 104_729) % 1000) / 1000 * (ground - 30 - top)
                ctx.fill(Path(ellipseIn: rect(x, y, 0.5, 0.5)), with: .color(.white.opacity(0.4 + 0.3 * sin(fx.time * 2 + Double(k)))))
            }
        }
        let sun = land.isNight ? Color(red: 0.93, green: 0.95, blue: 1) : Color(red: 1, green: 0.94, blue: 0.72)
        ctx.fill(Path(ellipseIn: rect(58, 8, 36, 36)), with: .radialGradient(Gradient(colors: [sun.opacity(0.5), sun.opacity(0)]), center: p(76, 26), startRadius: 6 * s, endRadius: 18 * s))
        let disc = Path(ellipseIn: rect(69, 19, 14, 14))
        ctx.fill(land.isNight ? disc.subtracting(Path(ellipseIn: rect(73, 17.5, 12, 12))) : disc, with: .color(sun))
        // Clouds drifting by.
        let span = right - left + 50
        for k in 0..<4 {
            let x = right + 25 - (m * 0.06 + fx.time * 0.6 + Double(k) * span / 4).truncatingRemainder(dividingBy: span), y = 12 + Double((k * 37) % 30)
            for (dx, dy, r) in [(-6.0, 1.0, 4.0), (0.0, -1.0, 5.5), (6.0, 1.0, 4.0)] {
                ctx.fill(Path(ellipseIn: rect(x + dx - r * 1.4, y + dy - r * 0.6, r * 2.8, r * 1.2)), with: .color(.white.opacity(land.isNight ? 0.07 : 0.35)))
            }
        }
        // A little shade up top, so the numbers there stay readable.
        ctx.fill(Path(rect(left, top, right - left, 42)), with: .linearGradient(Gradient(colors: [.black.opacity(0.45), .clear]), startPoint: p(0, top), endPoint: p(0, top + 42)))
        // Two rows of hills.
        for (speed, height, color) in [(0.1, 36.0, land.far.mix(with: land.skyLow, by: 0.45)), (0.2, 24.0, land.far)] {
            var hills = Path()
            hills.move(to: p(left, ground))
            for x in stride(from: left, through: right + 2, by: 2) {
                let wx = x + m * speed + height * 9
                hills.addLine(to: p(x, ground - height - 9 * sin(wx * 0.07) - 5 * sin(wx * 0.17)))
            }
            hills.addLine(to: p(right + 2, ground))
            ctx.fill(hills, with: .color(color))
        }
        let gap = 26.0, scrolled = m * 0.45
        for index in Int(((scrolled + left) / gap).rounded(.down)) - 1...Int(((scrolled + right) / gap).rounded(.up)) {
            // Each belongs to the land it first came into view in, so none changes on screen.
            prop(FortLand.at((Double(index) * gap - 100) / 0.45 + 30), x: Double(index) * gap - scrolled, seed: abs(index))
        }
        // The road.
        ctx.fill(Path(rect(left, ground, right - left, bottom - ground)),
                 with: .linearGradient(Gradient(colors: [land.road, land.road.darker(0.35)]), startPoint: p(0, ground), endPoint: p(0, bottom)))
        ctx.fill(Path(rect(left, ground, right - left, 1.1)), with: .color(land.road.lighter(0.25)))
        for k in Int((m + left) / 10) - 1...Int((m + right) / 10) + 1 {
            let x = Double(k) * 10 - m, r = Double((abs(k) * 7919) % 7)
            ctx.fill(Path(roundedRect: rect(x, ground + 5.2, 5, 0.9), cornerRadius: 0.4 * s), with: .color(.white.opacity(0.3)))
            ctx.fill(Path(ellipseIn: rect(x + r, ground + 2 + r * 0.25, 1.6, 0.8)), with: .color(land.road.darker(0.3)))
        }
    }

    private func prop(_ land: FortLand, x: Double, seed: Int) {
        let ground = Engine.groundY, k = Double((seed &* 7919) % 97) / 97, c = land.near
        func poly(_ points: [(Double, Double)], _ color: Color) {
            var path = Path()
            path.addLines(points.map { p(x + $0.0, ground - $0.1) })
            path.closeSubpath()
            ctx.fill(path, with: .color(color))
        }
        switch land.prop {
        case .ruin:
            let h = 26 + k * 20, w = 13 + k * 6
            poly([(0, 0), (0, h), (w * 0.4, h + 3), (w * 0.6, h - 2), (w, h - 3), (w, 0)], c)
            poly([(w * 0.8, 0), (w * 0.8, h - 2.5), (w, h - 3), (w, 0)], c.darker(0.2))
            for (i, y) in stride(from: 5.0, to: h - 6, by: 6.5).enumerated() {
                for (j, wx) in [2.2, w * 0.5].enumerated() {
                    // Somebody's still home, here and there.
                    let isLit = (seed + i * 3 + j * 5) % 7 == 0
                    ctx.fill(Path(rect(x + wx, ground - y - 3.4, 3, 3.4)), with: .color(isLit ? Color(red: 1, green: 0.8, blue: 0.4) : c.darker(0.4)))
                }
            }
        case .pine, .house where seed % 3 != 0:
            let h = 22 + k * 14, snow = land.prop == .house
            poly([(-1, 0), (-1, 6), (1, 6), (1, 0)], Color(red: 0.35, green: 0.25, blue: 0.18))
            for i in 0..<3 {
                let base = 4 + Double(i) * h * 0.24, half = 7.5 - Double(i) * 1.7
                poly([(-half, base), (0, base + h * 0.42), (half, base)], c.lighter(0.06 * Double(i)))
                if snow { poly([(-half * 0.55, base + h * 0.19), (0, base + h * 0.42), (half * 0.55, base + h * 0.19), (0, base + h * 0.24)], .white) }
            }
        case .house:
            poly([(-8, 0), (-8, 13), (8, 13), (8, 0)], Color(red: 0.45, green: 0.33, blue: 0.27))
            poly([(-10.5, 12), (0, 23), (10.5, 12)], .white)
            poly([(-5, 4), (-5, 9), (-1, 9), (-1, 4)], Color(red: 1, green: 0.8, blue: 0.4))
            poly([(2, 0), (2, 8), (6, 8), (6, 0)], Color(red: 0.28, green: 0.2, blue: 0.18))
        case .grave:
            if seed % 2 == 0 {
                // A bare tree.
                var tree = Path()
                tree.move(to: p(x, ground)); tree.addLine(to: p(x + 1, ground - 20 - k * 8))
                for (y, dx, dy) in [(9.0, -7.0, 8.0), (13.0, 7.0, 9.0), (17.0, -5.0, 7.0)] { tree.move(to: p(x + 0.6, ground - y)); tree.addLine(to: p(x + dx, ground - y - dy)) }
                ctx.stroke(tree, with: .color(c), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))
            } else {
                for (dx, h) in [(-5.0, 8.0), (3.0, 6.0)] {
                    var stone = Path(roundedRect: rect(x + dx, ground - h, 5, h + 2), cornerRadius: 2.4 * s)
                    stone.closeSubpath()
                    ctx.fill(stone, with: .color(c.lighter(0.2)))
                    ctx.fill(Path(rect(x + dx + 2.1, ground - h + 1.6, 0.8, 3)), with: .color(c))
                    ctx.fill(Path(rect(x + dx + 1.3, ground - h + 2.3, 2.4, 0.8)), with: .color(c))
                }
            }
        }
    }

    private func everyone() {
        // Hit flashes, and a puff where a zombie falls.
        fx.track(1, engine.zombies.map {
            GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y, hp: $0.hp,
                           color: Color(red: 0.55, green: 0.7, blue: 0.45), size: $0.kind.radius * 0.6)
        })
        fx.track(2, [GameFX.Tracked(id: 0, x: Engine.heroX, y: engine.heroMidY, hp: engine.heroHP, color: .red, size: 1.5)])
        for z in engine.zombies where !z.kind.flies { zombie(z) }
        fort()
        for z in engine.zombies where z.kind.flies { flyer(z) }
        shots()
        for spit in engine.spits {
            let c = Color(red: 0.6, green: 0.85, blue: 0.25)
            ctx.fill(Path(ellipseIn: rect(spit.x + 1, spit.y - spit.vy * 0.05 - 0.7, 2.4, 1.4)), with: .color(c.opacity(0.5)))
            let r = rect(spit.x - 1.3, spit.y - 1.3, 2.6, 2.6)
            ctx.shaded(Path(ellipseIn: r), in: r, c, outline: c.darker(0.5))
        }
        fx.draw(in: ctx, unit: s, map: p)
    }

    // MARK: - Fort

    private func fort() {
        let left = Engine.fortLeft, w = Engine.fortRight - Engine.fortLeft
        let ink = Color.black.opacity(0.45)
        // Floors, top down so the lower ones' tops sit over them.
        for i in stride(from: engine.floors.count - 1, through: 0, by: -1) {
            let f = engine.floors[i]
            let top = Engine.floorTop(i)
            let r = rect(left + 1, top, w - 2, Engine.floorHeight)
            let c = FortColor.floor(f.weapon)
            let most = engine.maxHP(f)
            ctx.sheen(Path(roundedRect: r, cornerRadius: s * 1.2), in: r, c, outline: ink, lineWidth: 1)
            // Planks and a window slit.
            for k in 1...2 {
                ctx.fill(Path(rect(left + 1.5, top + Double(k) * Engine.floorHeight / 3, w - 3, 0.35)), with: .color(.black.opacity(0.18)))
            }
            ctx.fill(Path(roundedRect: rect(left + 4, top + 4, 5, 4), cornerRadius: s * 0.6), with: .color(Color(red: 0.15, green: 0.12, blue: 0.12)))
            // Crenels on the top Floor.
            if i == engine.floors.count - 1 {
                for k in 0..<4 {
                    ctx.fill(Path(rect(left + 1 + Double(k) * (w - 2) / 3.5, top - 2, 2.6, 2.2)), with: .color(c.darker(0.15)))
                }
            }
            if f.weapon == nil {
                // An empty mount, waiting for a Weapon.
                ctx.stroke(Path(roundedRect: rect(left + 11, top + 3.5, 6, 6), cornerRadius: s), with: .color(.white.opacity(0.7)),
                           style: StrokeStyle(lineWidth: max(1, s * 0.4), dash: [s, s]))
                ctx.draw(Text("+").font(.system(size: 5 * s, weight: .heavy)).foregroundStyle(.white), at: p(left + 14, top + 6.3))
            }
            if let weapon = f.weapon { gun(weapon, f, y: Engine.floorMidY(i)) }
            if f.hp < most * 0.6 { cracks(top, badly: f.hp < most * 0.3) }
            if f.hp < most { ctx.healthBar(rect(left + 2, top + 1.2, w - 4, 1.1), f.hp / most, .green) }
            if selected == f.id {
                ctx.stroke(Path(roundedRect: r.insetBy(dx: -1.5, dy: -1.5), cornerRadius: s * 1.5), with: .color(.yellow), lineWidth: 2.5)
            }
        }
        // The Cart and its wheels.
        let cartTop = Engine.floorTop(-1)
        let cr = rect(left, cartTop, w, Engine.cartHeight - 3)
        ctx.sheen(Path(roundedRect: cr, cornerRadius: s * 1.5), in: cr, FortColor.floor(nil), outline: ink, lineWidth: 1)
        ctx.fill(Path(rect(Engine.fortRight - 1, cartTop + 0.8, 3, 1.6)), with: .color(Color(white: 0.4)))
        let spin = engine.meters / 2.5
        for wx in [left + 4.5, Engine.fortRight - 4.5] {
            let c = p(wx, Engine.groundY - 3)
            let r = 3 * s
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(white: 0.15)))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.55, y: c.y - r * 0.55, width: r * 1.1, height: r * 1.1)), with: .color(Color(white: 0.55)))
            var spokes = Path()
            for k in 0..<3 {
                let a = spin + Double(k) * .pi / 3
                spokes.move(to: CGPoint(x: c.x - cos(a) * r * 0.85, y: c.y - sin(a) * r * 0.85))
                spokes.addLine(to: CGPoint(x: c.x + cos(a) * r * 0.85, y: c.y + sin(a) * r * 0.85))
            }
            ctx.stroke(spokes, with: .color(Color(white: 0.3)), lineWidth: max(1, s * 0.4))
        }
        // The Hero on the roof.
        let hero = Sprites.Person(body: Color(red: 0.2, green: 0.45, blue: 0.3), head: .helmet(Color(red: 0.3, green: 0.4, blue: 0.25)))
        let feet = p(Engine.heroX, engine.heroFeetY - 0.2)
        Sprites.person(ctx, hero, feet: feet, h: 9 * s, pose: .init(step: fx.time * 3, flash: fx.flash(2, 0)), shadow: false)
        ctx.healthBar(rect(Engine.heroX - 6, engine.heroFeetY - 12.5, 12, 1.3), max(0, engine.heroHP / engine.heroMaxHP), .green)
        var rifle = Path()
        rifle.move(to: CGPoint(x: feet.x + 1 * s, y: feet.y - 5 * s))
        rifle.addLine(to: CGPoint(x: feet.x + 5.5 * s, y: feet.y - 5.4 * s))
        ctx.stroke(rifle, with: .color(Color(white: 0.2)), style: StrokeStyle(lineWidth: max(1.5, s * 0.8), lineCap: .round))
    }

    private func gun(_ w: Engine.Weapon, _ f: Engine.Floor, y: Double) {
        let sinceShot = f.sinceShot, level = f.level
        let x = Engine.fortRight - 1
        let recoil = sinceShot < 0.1 ? 0.8 : 0
        let c = f.isGold ? Color(red: 0.93, green: 0.7, blue: 0.2) : FortColor.metal(w)
        func metal(_ r: CGRect, _ corner: CGFloat) {
            ctx.sheen(Path(roundedRect: r, cornerRadius: corner * s), in: r, c, outline: .black.opacity(0.55), lineWidth: max(1, 0.3 * s))
        }
        switch w {
        case .rifle:
            metal(rect(x - recoil, y - 1.1, 7, 2.2), 0.4)
            if sinceShot < 0.06 { ctx.fill(starPath(center: p(x + 8, y), outer: 2 * s, inner: 0.8 * s, points: 5), with: .color(.yellow)) }
        case .flamer:
            metal(rect(x, y - 1.6, 5, 3.2), 0.8)
            if sinceShot < 0.25 {
                let flick = sin(fx.time * 40) * 1.5
                var flame = Path()
                flame.move(to: p(x + 5, y - 1))
                flame.addQuadCurve(to: p(x + 5 + 20 + flick, y), control: p(x + 14, y - 7))
                flame.addQuadCurve(to: p(x + 5, y + 1), control: p(x + 14, y + 7))
                ctx.fill(flame, with: .linearGradient(Gradient(colors: [.yellow, .orange, .red.opacity(0.2)]),
                                                      startPoint: p(x + 5, y), endPoint: p(x + 26, y)))
            }
        case .cannon:
            metal(rect(x - recoil, y - 2, 7, 4), 1.6)
            ctx.fill(Path(ellipseIn: rect(x - 2, y - 2.5, 5, 5)), with: .color(c.darker(0.2)))
            if sinceShot < 0.12 { fx_smoke(x + 8, y) }
        case .rocket:
            metal(rect(x - recoil, y - 1.8, 7, 3.6), 0.6)
            metal(rect(x - recoil + 5.8, y - 2.3, 1.5, 4.6), 0.4)
        case .coil:
            ctx.fill(Path(rect(x, y - 0.6, 5, 1.2)), with: .color(c))
            for k in 0..<3 { ctx.fill(Path(roundedRect: rect(x + 0.6 + Double(k) * 1.5, y - 2, 0.9, 4), cornerRadius: 0.4 * s), with: .color(c.lighter(0.2))) }
            ctx.fill(Path(ellipseIn: rect(x + 4.6, y - 1.5, 3, 3)), with: .color(.cyan.mix(with: .white, by: sinceShot < 0.2 ? 0.8 : 0.2)))
            if sinceShot < 0.18, f.zap.count > 2 {
                var bolt = Path()
                let points = stride(from: 0, to: f.zap.count - 1, by: 2).map { (f.zap[$0], f.zap[$0 + 1]) }
                bolt.move(to: p(points[0].0, points[0].1))
                for (a, b) in zip(points, points.dropFirst()) {
                    for k in 1...5 {
                        let t = Double(k) / 5, wobble = k == 5 ? 0 : sin(fx.time * 90 + Double(k) * 2.4) * 2.2
                        bolt.addLine(to: p(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t + wobble))
                    }
                }
                ctx.stroke(bolt, with: .color(.cyan.opacity(0.5)), style: StrokeStyle(lineWidth: 1.8 * s, lineJoin: .round))
                ctx.stroke(bolt, with: .color(.white), style: StrokeStyle(lineWidth: 0.6 * s, lineJoin: .round))
            }
        }
        if level > 1 {
            ctx.draw(Text("\(level)").font(.system(size: 2.6 * s, weight: .heavy)).foregroundStyle(.white), at: p(Engine.fortLeft + 13.5, y + 1.6))
        }
    }

    private func fx_smoke(_ x: Double, _ y: Double) {
        ctx.fill(Path(ellipseIn: rect(x - 2, y - 2, 4, 4)), with: .color(.white.opacity(0.6)))
    }

    private func cracks(_ top: Double, badly: Bool) {
        var path = Path()
        for (x, y) in badly ? [(7.0, 7.5), (14.0, 9.0), (19.0, 3.5)] : [(17.0, 8.5)] {
            path.move(to: p(Engine.fortLeft + x - 2.5, top + y - 2))
            path.addLines([p(Engine.fortLeft + x - 2.5, top + y - 2), p(Engine.fortLeft + x - 0.5, top + y), p(Engine.fortLeft + x - 1.2, top + y + 1.2), p(Engine.fortLeft + x + 1, top + y + 3)])
        }
        ctx.stroke(path, with: .color(.black.opacity(0.6)), lineWidth: max(1, 0.45 * s))
    }

    // MARK: - Zombies

    private func zombie(_ z: Engine.Zombie) {
        let look: Sprites.Person
        let height = z.kind.height
        switch z.kind {
        case .brute:
            look = Sprites.Person(body: Color(red: 0.45, green: 0.25, blue: 0.25), skin: Color(red: 0.55, green: 0.7, blue: 0.45),
                                  legs: Color(red: 0.25, green: 0.2, blue: 0.2), bulk: 1.3, eyes: .red)
        case .runner:
            look = Sprites.Person(body: Color(red: 0.5, green: 0.5, blue: 0.62), skin: Color(red: 0.62, green: 0.78, blue: 0.55), bulk: 0.8, eyes: .red)
        case .spitter:
            look = Sprites.Person(body: Color(red: 0.48, green: 0.62, blue: 0.2), skin: Color(red: 0.72, green: 0.85, blue: 0.35), head: .hood(Color(red: 0.34, green: 0.45, blue: 0.14)), eyes: .red)
        default:
            look = Sprites.Person(body: Color(red: 0.42, green: 0.48, blue: 0.38), skin: Color(red: 0.6, green: 0.75, blue: 0.5), eyes: .red)
        }
        let feet = p(z.x, Engine.groundY)
        let pose = Sprites.Pose(facing: -1, step: fx.time * (z.kind == .runner ? 14 : 8) + Double(z.id), moving: !z.biting,
                                attack: z.biting ? max(0, 1 - z.biteCooldown * 2) : 0, flash: hitFlash(z))
        Sprites.person(ctx, look, feet: feet, h: height * s, pose: pose)
        if z.hp < z.maxHP {
            ctx.healthBar(rect(z.x - z.kind.radius, Engine.groundY - height - 2.5, z.kind.radius * 2, 0.9), z.hp / z.maxHP, .red)
        }
    }

    private func flyer(_ z: Engine.Zombie) {
        let c = p(z.x, z.y)
        let flap = sin(fx.time * 18 + Double(z.id)) * 0.6
        let r = z.kind.radius * s
        let body = Color(red: 0.42, green: 0.32, blue: 0.48).mix(with: .white, by: 0.7 * hitFlash(z))
        var wings = Path()
        for side in [-1.0, 1.0] {
            wings.move(to: c)
            wings.addQuadCurve(to: CGPoint(x: c.x + side * r * 2.4, y: c.y - r * (0.4 + flap)),
                               control: CGPoint(x: c.x + side * r * 1.2, y: c.y - r * (1.4 + flap)))
            wings.addQuadCurve(to: c, control: CGPoint(x: c.x + side * r * 1.3, y: c.y + r * 0.2))
        }
        ctx.fill(wings, with: .color(body.darker(0.25)))
        ctx.stroke(wings, with: .color(.white.opacity(0.35)), lineWidth: 1)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.8, y: c.y - r * 0.8, width: r * 1.6, height: r * 1.6)), with: .color(body))
        for ex in [-0.3, 0.3] {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x + ex * r - r * 0.15, y: c.y - r * 0.3, width: r * 0.3, height: r * 0.3)), with: .color(.red))
        }
        if z.hp < z.maxHP {
            ctx.healthBar(rect(z.x - 3, z.y - z.kind.radius - 2.5, 6, 0.9), z.hp / z.maxHP, .red)
        }
    }

    private func hitFlash(_ z: Engine.Zombie) -> Double { fx.flash(1, z.id) }

    private func shots() {
        for shot in engine.shots {
            switch shot.weapon {
            case nil, .rifle?:
                let a = atan2(shot.ty - shot.y, shot.tx - shot.x)
                var line = Path()
                line.move(to: p(shot.x - cos(a) * 3, shot.y - sin(a) * 3))
                line.addLine(to: p(shot.x, shot.y))
                ctx.stroke(line, with: .color(.yellow), style: StrokeStyle(lineWidth: max(1, s * 0.5), lineCap: .round))
            case .cannon?:
                ctx.fill(Path(ellipseIn: rect(shot.x - 1.3, shot.y - 1.3, 2.6, 2.6)), with: .color(Color(white: 0.15)))
            case .rocket?:
                let a = atan2(shot.ty - shot.y, shot.tx - shot.x)
                var g = ctx
                g.translateBy(x: CGFloat(shot.x) * s, y: CGFloat(shot.y) * s)
                g.rotate(by: .radians(a))
                g.fill(Path(roundedRect: CGRect(x: -2.5 * s, y: -0.7 * s, width: 3.5 * s, height: 1.4 * s), cornerRadius: 0.5 * s), with: .color(Color(white: 0.85)))
                g.fill(Path(ellipseIn: CGRect(x: -4.5 * s, y: -0.6 * s, width: 2 * s, height: 1.2 * s)), with: .color(.orange))
            case .flamer?, .coil?:
                break
            }
        }
    }
}

enum FortColor {
    static func floor(_ w: RollingFortEngine.Weapon?) -> Color {
        switch w {
        case nil: Color(red: 0.5, green: 0.36, blue: 0.24)
        case .rifle: Color(red: 0.55, green: 0.42, blue: 0.3)
        case .flamer: Color(red: 0.6, green: 0.38, blue: 0.28)
        case .cannon: Color(red: 0.5, green: 0.47, blue: 0.43)
        case .rocket: Color(red: 0.48, green: 0.42, blue: 0.5)
        case .coil: Color(red: 0.36, green: 0.47, blue: 0.47)
        }
    }

    static func metal(_ w: RollingFortEngine.Weapon) -> Color {
        switch w {
        case .rifle: Color(white: 0.25)
        case .flamer: Color(red: 0.7, green: 0.3, blue: 0.15)
        case .cannon: Color(white: 0.18)
        case .rocket: Color(red: 0.35, green: 0.4, blue: 0.3)
        case .coil: Color(red: 0.25, green: 0.42, blue: 0.45)
        }
    }
}
