import SwiftUI

struct RollingFortView: View {
    typealias Engine = RollingFortEngine

    @State private var game = RollingFortGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let tint = Color(red: 0.85, green: 0.35, blue: 0.15)
    static let rules = "Your fort rolls on by itself through endless zombies. The hero on top and the weapons on the floors fire on their own. Zombies you take down pay coins: buy a floor, then tap it to buy a weapon for it (one of three on offer: rifle, flamer, cannon or rocket), upgrade it or sell it. You can also upgrade the hero or your energy. Energy builds up over time: spend it on a Blast that hits every zombie on screen, or a Repair that patches up the hero and every floor. Every floor has its own health; when it runs out the floor is gone and everything above drops down. Walkers stop the fort and bite the bottom floor. Flyers skip the floors and go straight for the hero. A Brute comes every 250 m, tall enough to hit the bottom two floors at once. With no floors in the way, the hero gets bitten. The run ends when the hero's health runs out. Your score is meters rolled. Harder difficulties start the zombies tougher and toughen them faster."

    static func icon(_ w: Engine.Weapon) -> String {
        switch w {
        case .rifle: "scope"
        case .flamer: "flame.fill"
        case .cannon: "circle.circle.fill"
        case .rocket: "paperplane.fill"
        }
    }

    static func color(_ w: Engine.Weapon?) -> Color {
        switch w {
        case nil: Color(red: 0.45, green: 0.32, blue: 0.22)
        case .rifle: Color(red: 0.35, green: 0.55, blue: 0.75)
        case .flamer: Color(red: 0.88, green: 0.42, blue: 0.18)
        case .cannon: Color(red: 0.42, green: 0.45, blue: 0.48)
        case .rocket: Color(red: 0.62, green: 0.36, blue: 0.75)
        }
    }

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: RollingFortGame.gameID,
                    rules: Self.rules + "\n\n" + bestScoresLine(RollingFortGame.gameID),
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.score) m · \($0.floorCount) floor\($0.floorCount == 1 ? "" : "s")" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Rolling Fort")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine {
                if !engine.isOver && !game.isPaused {
                    Button("Pause", systemImage: "pause.fill") { withAnimation { game.pause() } }
                }
                Button("New Game") {
                    if game.newGameNeedsConfirmation {
                        game.pause()
                        confirmAbandon = true
                    } else {
                        game.abandon()
                    }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        }
        .onAppear {
            game.loadSave()
            game.isOnScreen = scenePhase == .active
        }
        .onDisappear {
            game.isOnScreen = false
            game.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            game.isOnScreen = phase == .active
            if phase != .active { game.pause() }
        }
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 10) {
            header(engine)
            GeometryReader { geo in
                let s = min(geo.size.width / CGFloat(Engine.width), geo.size.height / CGFloat(Engine.height))
                field(engine, scale: s)
                    .frame(width: CGFloat(Engine.width) * s, height: CGFloat(Engine.height) * s)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            controls(engine)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .sensoryFeedback(.impact(weight: .heavy), trigger: game.floorsLost)
        .sensoryFeedback(.impact(weight: .light), trigger: game.booms)
        .sensoryFeedback(.selection, trigger: engine.floorCount)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .overlay {
            if game.isPaused && !engine.isOver {
                pauseCard(engine)
            } else if engine.isOver {
                ScoreCardView(title: "Hero Down", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: "\(engine.kills) zombies · \(engine.brutes) brutes",
                              tint: Self.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            } else if let offer = engine.offer {
                offerCard(offer)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.isOver)
        .animation(.spring(duration: 0.3), value: engine.offer)
    }

    private func header(_ engine: Engine) -> some View {
        HStack(alignment: .bottom) {
            stat("Meters", "\(engine.score)", big: true)
            Spacer()
            stat("Hero", "\(max(0, Int(engine.heroHP.rounded(.up))))/\(Int(engine.heroMaxHP))", icon: "heart.fill", color: .red)
            Spacer()
            stat("Coins", "\(engine.coins)", icon: "dollarsign.circle.fill", color: .yellow)
            Spacer()
            stat("Best · \(engine.difficulty.title)", "\(game.shownBest)")
        }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ label: String, _ value: String, big: Bool = false, icon: String? = nil, color: Color = .primary) -> some View {
        VStack(alignment: big ? .leading : .center) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                if let icon { Image(systemName: icon).foregroundStyle(color) }
                Text(value)
                    .font((big ? Font.title : .title3).bold().monospacedDigit())
                    .contentTransition(.numericText())
            }
        }
    }

    // MARK: - Field

    private func field(_ engine: Engine, scale s: CGFloat) -> some View {
        TimelineView(.animation(paused: game.isPaused || engine.offer != nil)) { timeline in
            Canvas { ctx, size in
                game.fx.advance(to: timeline.date)
                FortPainter(ctx: ctx, s: s, engine: engine, fx: game.fx, selected: game.selectedFloor).paint(size)
            }
        }
        .overlay {
            ForEach(game.popups) { p in
                FortPopup(popup: p).position(x: CGFloat(p.x) * s, y: CGFloat(p.y) * s)
            }
        }
        .overlay(alignment: .top) {
            if let id = game.selectedFloor, let f = engine.floors.first(where: { $0.id == id }) {
                floorCard(engine, f).padding(8).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.25), value: game.selectedFloor)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture { p in
            let x = Double(p.x / s), y = Double(p.y / s)
            if x < Engine.fortRight + 4, y > engine.heroFeetY {
                game.tapFort(y: y)
            } else {
                game.selectedFloor = nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Road, \(engine.zombies.count) zombies in sight")
    }

    private func floorCard(_ engine: Engine, _ f: Engine.Floor) -> some View {
        let name = f.weapon.map { "\($0.name) floor" } ?? "Empty floor"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: f.weapon.map(Self.icon) ?? "square.dashed").foregroundStyle(Self.color(f.weapon))
                Text("\(name) · Lv \(f.level)").font(.headline)
                Spacer()
                Text("HP \(Int(f.hp.rounded(.up)))/\(Int(f.maxHP))").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let price = engine.weaponPrice(floor: f.id) {
                Button { game.buyWeapon(f.id) } label: {
                    Label("Buy a Weapon \(price)", systemImage: "scope").frame(maxWidth: .infinity)
                }
                .font(.subheadline.bold())
                .buttonStyle(.borderedProminent).tint(.blue)
                .disabled(!engine.canBuyWeapon(floor: f.id))
            }
            HStack {
                if let price = engine.upgradePrice(floor: f.id) {
                    Button { game.upgrade(f.id) } label: { Label("Upgrade \(price)", systemImage: "arrow.up.circle.fill") }
                        .buttonStyle(.borderedProminent).tint(Self.tint)
                        .disabled(!engine.canUpgrade(floor: f.id))
                } else {
                    Text("Max level").font(.subheadline.bold()).foregroundStyle(.secondary)
                }
                if let value = engine.sellValue(floor: f.id) {
                    Button { game.sell(f.id) } label: { Label("Sell +\(value)", systemImage: "dollarsign.arrow.circlepath") }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Button("Close", systemImage: "xmark") { game.selectedFloor = nil }.labelStyle(.iconOnly).buttonStyle(.bordered)
            }
            .font(.subheadline.bold())
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Controls

    private func controls(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            Picker("Speed", selection: $game.speed) {
                ForEach(RollingFortGame.speeds, id: \.self) { Text("\($0)×").tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 8) {
                shopButton("Floor", icon: "plus.square.fill", price: engine.nextFloorPrice, enabled: engine.canBuyFloor, action: game.buyFloor)
                shopButton("Hero Lv \(engine.heroLevel)", icon: "figure.stand", price: engine.heroUpgradePrice, enabled: engine.canUpgradeHero, action: game.upgradeHero)
                shopButton(String(format: "Energy %.2g/s", engine.energyRate), icon: "bolt.fill", price: engine.energyUpgradePrice, enabled: engine.canUpgradeEnergy, action: game.upgradeEnergy)
            }
            HStack(spacing: 8) {
                energyBar(engine)
                special("Blast", icon: "burst.fill", cost: Engine.blastCost, enabled: engine.canBlast, action: game.blast)
                special("Repair", icon: "wrench.and.screwdriver.fill", cost: Engine.repairCost, enabled: engine.canRepair, action: game.repair)
            }
        }
        .disabled(game.isPaused || engine.isOver || engine.offer != nil)
    }

    private func shopButton(_ title: String, icon: String, price: Int?, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Label(title, systemImage: icon).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Text(price.map { "\($0)" } ?? "Max").font(.caption2.bold().monospacedDigit())
                    .foregroundStyle(price == nil ? Color.secondary : .yellow)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .tint(Self.tint)
        .disabled(!enabled)
    }

    private func energyBar(_ engine: Engine) -> some View {
        let fraction = engine.energy / Engine.maxEnergy
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.secondary.opacity(0.2))
            GeometryReader { g in
                Capsule().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * fraction)
            }
            Label("\(Int(engine.energy))", systemImage: "bolt.fill")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.white)
                .shadow(radius: 1)
                .padding(.leading, 8)
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel("Energy \(Int(engine.energy)) of \(Int(Engine.maxEnergy))")
    }

    private func special(_ title: String, icon: String, cost: Double, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Label(title, systemImage: icon).font(.caption.bold())
                Text("\(Int(cost))⚡︎").font(.caption2.monospacedDigit())
            }
            .padding(.horizontal, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
        .disabled(!enabled)
    }

    private func offerCard(_ offer: [Engine.Weapon]) -> some View {
        VStack(spacing: 12) {
            Text("Choose a Weapon").font(.title2.bold())
            Text("for floor \((game.engine?.floors.firstIndex { $0.id == game.engine?.offerFloor } ?? 0) + 1)").foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(offer, id: \.self) { w in
                    Button { withAnimation { game.choose(w) } } label: {
                        VStack(spacing: 8) {
                            Image(systemName: Self.icon(w)).font(.system(size: 30)).foregroundStyle(Self.color(w))
                            Text(w.name).font(.headline)
                            Text(w.blurb).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 130)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Self.color(w).opacity(0.15)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Self.color(w), lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .padding()
    }

    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(Self.tint)
                Text("Paused").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · \(engine.score) m · \(engine.floorCount) floor\(engine.floorCount == 1 ? "" : "s")").foregroundStyle(.secondary)
                Button("Resume") { withAnimation { game.resume() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Self.tint)
                    .font(.headline)
                Button("Quit to Library") {
                    game.persist()
                    dismiss()
                }
            }
            .padding(32)
        }
        .transition(.opacity)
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

    func paint(_ size: CGSize) {
        var ctx = ctx
        let shake = fx.shakeOffset
        ctx.translateBy(x: shake.width, y: shake.height)
        let m = engine.meters
        let ground = Engine.groundY
        // Hit flashes, and a puff where a zombie falls.
        fx.track(1, engine.zombies.map {
            GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y, hp: $0.hp,
                           color: Color(red: 0.55, green: 0.7, blue: 0.45), size: $0.kind.radius * 0.6)
        })
        fx.track(2, [GameFX.Tracked(id: 0, x: Engine.heroX, y: engine.heroMidY, hp: engine.heroHP, color: .red, size: 1.5)])

        // Sky, far hills and near ruins, scrolling at different speeds.
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.98, green: 0.72, blue: 0.48), Color(red: 0.62, green: 0.48, blue: 0.62)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        ctx.fill(Path(ellipseIn: rect(66, 18, 16, 16)), with: .color(Color(red: 1, green: 0.9, blue: 0.6).opacity(0.9)))
        var hills = Path()
        hills.move(to: p(0, ground))
        for i in 0...50 {
            let x = Double(i) * 2.2
            let wx = x + m * 0.15
            hills.addLine(to: p(x, ground - 26 - 9 * sin(wx * 0.07) - 5 * sin(wx * 0.19)))
        }
        hills.addLine(to: p(Engine.width + 10, ground))
        ctx.fill(hills, with: .color(Color(red: 0.46, green: 0.36, blue: 0.48)))
        // Ruined buildings.
        let gap = 34.0
        let offset = (m * 0.45).truncatingRemainder(dividingBy: gap)
        for k in -1...4 {
            let x = Double(k) * gap - offset
            let index = Int(((m * 0.45) / gap).rounded(.down)) + k
            let h = 18 + Double((index &* 7919) % 5 + 5) * 3
            let w = 14 + Double((index &* 104_729) % 3) * 3
            var b = Path()
            b.move(to: p(x, ground))
            b.addLine(to: p(x, ground - h))
            b.addLine(to: p(x + w * 0.4, ground - h - 3))
            b.addLine(to: p(x + w * 0.6, ground - h + 1))
            b.addLine(to: p(x + w, ground - h + 2))
            b.addLine(to: p(x + w, ground))
            ctx.fill(b, with: .color(Color(red: 0.33, green: 0.27, blue: 0.36)))
            for wy in stride(from: ground - h + 5, to: ground - 4, by: 6) {
                for wxo in [2.5, w - 5.5] {
                    ctx.fill(Path(rect(x + wxo, wy, 3, 3)), with: .color(Color(red: 0.2, green: 0.16, blue: 0.22)))
                }
            }
        }
        // The road.
        ctx.fill(Path(rect(0, ground, Engine.width, Engine.height - ground)), with: .color(Color(red: 0.36, green: 0.31, blue: 0.29)))
        ctx.fill(Path(rect(0, ground, Engine.width, 1)), with: .color(Color(red: 0.5, green: 0.42, blue: 0.36)))
        let dash = m.truncatingRemainder(dividingBy: 10)
        for k in 0...11 {
            ctx.fill(Path(rect(Double(k) * 10 - dash, ground + 5, 5, 0.8)), with: .color(.white.opacity(0.35)))
        }

        for z in engine.zombies where !z.kind.flies { zombie(z) }
        fort()
        for z in engine.zombies where z.kind.flies { flyer(z) }
        shots()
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
            if let weapon = f.weapon { gun(weapon, y: Engine.floorMidY(i), sinceShot: f.sinceShot, level: f.level) }
            health(f, y: top + 1.2)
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

    private func gun(_ w: Engine.Weapon, y: Double, sinceShot: Double, level: Int) {
        let x = Engine.fortRight - 1
        let recoil = sinceShot < 0.1 ? 0.8 : 0
        let c = FortColor.metal(w)
        switch w {
        case .rifle:
            ctx.fill(Path(roundedRect: rect(x - recoil, y - 1, 7, 2), cornerRadius: s * 0.4), with: .color(c))
            if sinceShot < 0.06 { ctx.fill(starPath(center: p(x + 8, y), outer: 2 * s, inner: 0.8 * s, points: 5), with: .color(.yellow)) }
        case .flamer:
            ctx.fill(Path(roundedRect: rect(x, y - 1.6, 5, 3.2), cornerRadius: s * 0.8), with: .color(c))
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
            ctx.fill(Path(roundedRect: rect(x - recoil, y - 2, 7, 4), cornerRadius: s * 1.6), with: .color(c))
            ctx.fill(Path(ellipseIn: rect(x - 2, y - 2.5, 5, 5)), with: .color(c.darker(0.2)))
            if sinceShot < 0.12 { fx_smoke(x + 8, y) }
        case .rocket:
            var tube = Path(roundedRect: rect(x - recoil, y - 1.8, 7, 3.6), cornerRadius: s * 0.6)
            tube.addRect(rect(x - recoil + 6, y - 2.2, 1.2, 4.4))
            ctx.fill(tube, with: .color(c))
        }
        if level > 1 {
            ctx.draw(Text("\(level)").font(.system(size: 2.6 * s, weight: .heavy)).foregroundStyle(.white), at: p(Engine.fortLeft + 13.5, y + 1.6))
        }
    }

    private func fx_smoke(_ x: Double, _ y: Double) {
        ctx.fill(Path(ellipseIn: rect(x - 2, y - 2, 4, 4)), with: .color(.white.opacity(0.6)))
    }

    private func health(_ f: Engine.Floor, y: Double) {
        guard f.hp < f.maxHP else { return }
        ctx.healthBar(rect(Engine.fortLeft + 2, y, Engine.fortRight - Engine.fortLeft - 4, 1), f.hp / f.maxHP, .green)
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
            case .flamer?:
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
        }
    }

    static func metal(_ w: RollingFortEngine.Weapon) -> Color {
        switch w {
        case .rifle: Color(white: 0.25)
        case .flamer: Color(red: 0.7, green: 0.3, blue: 0.15)
        case .cannon: Color(white: 0.18)
        case .rocket: Color(red: 0.35, green: 0.4, blue: 0.3)
        }
    }
}
