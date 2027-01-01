import SwiftUI

struct JamBusterView: View {
    @State private var game = JamBusterGame()
    @State private var isPaused = false
    /// The result waits for the last car to drive off.
    @State private var showsResult = false
    @Environment(\.scenePhase) private var scenePhase

    static let paints: [Color] = [.red, .blue, .green, .orange, .purple, .teal, .pink, .yellow]
    static let tint = Color(red: 0.90, green: 0.30, blue: 0.24)
    static let rules = """
        Every vehicle points one way. Tap one to drive it straight off the board. If something is in its way, it bumps and you lose a heart.

        Clear every vehicle before your hearts run out. Three hearts left earns three stars, two earns two, and one earns one.

        Every fifth level is a Challenge: you get a single heart, so look before you tap. Clear it for all three stars.
        """

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                LevelPathView(tint: Self.tint, progress: game.progress, rules: Self.rules,
                              saved: game.pendingSave.map { ($0.level, Self.summary($0)) },
                              onResume: game.resumeSave, onPlay: play, onSkip: game.skip)
            }
        }
        .navigationTitle(game.engine.map { LevelCurve.isChallenge($0.level) ? "Challenge \($0.level)" : "Level \($0.level)" } ?? "Jam Buster")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine, !engine.isFinished, !isPaused {
                PauseButton { isPaused = true }
            }
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.persist() }
        }
    }

    private func play(_ level: Int) {
        showsResult = false
        isPaused = false
        game.play(level)
    }

    private func showLevels() {
        showsResult = false
        isPaused = false
        game.showLevels()
    }

    private static func summary(_ e: JamBusterEngine) -> String {
        "\(e.cleared)/\(e.total) out · \(e.hearts) heart\(e.hearts == 1 ? "" : "s")"
    }

    private func playing(_ engine: JamBusterEngine) -> some View {
        VStack(spacing: 20) {
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    ForEach(0..<engine.startingHearts, id: \.self) { i in
                        Image(systemName: i < engine.hearts ? "heart.fill" : "heart")
                            .foregroundStyle(.red)
                            .symbolEffect(.bounce, value: engine.hearts)
                    }
                }
                .font(.title2)
                .accessibilityElement()
                .accessibilityLabel("\(engine.hearts) hearts left")
                ProgressView(value: Double(engine.cleared), total: Double(engine.total))
                    .tint(Self.tint)
                    .scaleEffect(y: 2.5)
                    .animation(.spring, value: engine.cleared)
                Text("\(engine.cleared)/\(engine.total)")
                    .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
                    .accessibilityLabel("\(engine.cleared) of \(engine.total) out")
            }
            Spacer(minLength: 0)
            JamBusterBoard(game: game, engine: engine)
                // A new board, or a replay, never animates from the old one.
                .id(game.boardID)
            Spacer(minLength: 0)
        }
        .padding()
        .background { LinearGradient(colors: [Self.tint.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
        .sensoryFeedback(.error, trigger: game.lastBump)
        .sensoryFeedback(.impact(weight: .light), trigger: engine.cleared)
        .overlay {
            if isPaused && !engine.isFinished {
                PauseMenu(tint: Self.tint, summary: Self.summary(engine), rules: Self.rules,
                          onResume: { isPaused = false }, onRestart: { play(engine.level) }, onLevels: showLevels)
            } else if showsResult && engine.isFinished {
                result(engine)
            }
        }
        .task(id: engine.isFinished) {
            guard engine.isFinished else { showsResult = false; return }
            try? await Task.sleep(for: .seconds(0.55))
            if !Task.isCancelled { withAnimation { showsResult = true } }
        }
    }

    private func result(_ engine: JamBusterEngine) -> some View {
        let bumps = engine.startingHearts - engine.hearts
        let detail = engine.isLost ? "\(engine.vehicles.count) still stuck" : bumps == 0 ? "Not a single bump!" : "\(bumps) bump\(bumps == 1 ? "" : "s")"
        return LevelResultCard(
            tint: Self.tint, level: engine.level, stars: engine.stars, title: engine.isWon ? "Jam Busted!" : "Out of Hearts", detail: detail,
            canSkip: game.progress.canSkip && engine.level == game.progress.newest,
            onNext: { play(engine.level + 1) }, onReplay: { play(engine.level) }, onLevels: showLevels,
            onSkip: { game.skip(); play(engine.level + 1) })
    }
}

struct JamBusterBoard: View {
    /// How long a blocked Vehicle takes to reach what it hits.
    static let lungeTime = 0.13

    let game: JamBusterGame
    let engine: JamBusterEngine
    @State private var effects: [JamEffect] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / CGFloat(engine.size)
            ZStack(alignment: .topLeading) {
                JamLotArt(cells: engine.size)
                ForEach(engine.vehicles) { v in
                    VehicleView(vehicle: v, cell: s, gap: gap(ahead: v), bump: game.lastBump)
                        .offset(x: CGFloat(min(v.col, v.front.col)) * s, y: CGFloat(min(v.row, v.front.row)) * s)
                        .onTapGesture { tap(v) }
                        .transition(.asymmetric(insertion: .identity, removal: exit(v, side: side)))
                        // Without this, a leaving Vehicle goes behind the lot and is hidden.
                        .zIndex(1)
                }
                ForEach(effects) { JamEffectView(effect: $0, cell: s).zIndex(2) }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func tap(_ v: JamBusterEngine.Vehicle) {
        guard !engine.isFinished else { return }
        let d = v.direction.step
        if engine.blocker(of: v) != nil {
            show(.bump, at: v.front, cellsAhead: CGFloat(gap(ahead: v)) + 0.5, d)
        } else {
            show(.exhaust, at: (v.row, v.col), cellsAhead: -0.4, d)
        }
        withAnimation(.easeIn(duration: 0.35)) { game.tap(v.id) }
        if engine.blocker(of: v) != nil {
            Task {
                try? await Task.sleep(for: .seconds(Self.lungeTime))
                Sound.bump.play()
            }
        } else {
            Sound.whoosh.play()
            Sound.pop(game.run).play()
        }
    }

    /// Shows an effect some way ahead of a cell's middle, then clears it away.
    private func show(_ kind: JamEffect.Kind, at c: (row: Int, col: Int), cellsAhead n: CGFloat, _ d: (dr: Int, dc: Int)) {
        guard !reduceMotion else { return }
        let effect = JamEffect(kind: kind, x: CGFloat(c.col) + 0.5 + CGFloat(d.dc) * n, y: CGFloat(c.row) + 0.5 + CGFloat(d.dr) * n, step: d)
        effects.append(effect)
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            effects.removeAll { $0.id == effect.id }
        }
    }

    /// Empty cells between a Vehicle and whatever blocks it.
    private func gap(ahead v: JamBusterEngine.Vehicle) -> Int {
        guard let b = engine.blocker(of: v) else { return 0 }
        return b.cells.map { abs($0.row - v.front.row) + abs($0.col - v.front.col) }.min()! - 1
    }

    /// Drives off the board in the Vehicle's direction.
    private func exit(_ v: JamBusterEngine.Vehicle, side: CGFloat) -> AnyTransition {
        let d = v.direction.step
        return .offset(x: CGFloat(d.dc) * side, y: CGFloat(d.dr) * side)
    }
}

/// A Vehicle on the board. In a Bump the tapped one drives into its blocker
/// and rolls back, and the blocker shakes.
struct VehicleView: View {
    let vehicle: JamBusterEngine.Vehicle
    let cell: CGFloat
    /// Empty cells ahead before it hits something.
    let gap: Int
    let bump: JamBusterGame.Bump?
    @State private var lunges = 0
    @State private var hits = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var horizontal: Bool { vehicle.direction == .left || vehicle.direction == .right }

    var body: some View {
        let long = CGFloat(vehicle.length) * cell, d = vehicle.direction.step
        let reach = (CGFloat(gap) + 0.1) * cell
        JamVehicleArt(vehicle, color: JamBusterView.paints[vehicle.paint % JamBusterView.paints.count])
            .padding(cell * 0.05)
            .frame(width: horizontal ? long : cell, height: horizontal ? cell : long)
            .modifier(Shake(distance: reduceMotion ? 0 : cell * 0.08, horizontal: horizontal, animatableData: CGFloat(hits)))
            .animation(.linear(duration: 0.3).delay(JamBusterBoard.lungeTime), value: hits)
            .keyframeAnimator(initialValue: 0.0, trigger: lunges) { view, t in
                view.offset(x: CGFloat(d.dc) * reach * t, y: CGFloat(d.dr) * reach * t)
            } keyframes: { _ in
                CubicKeyframe(1, duration: JamBusterBoard.lungeTime)
                CubicKeyframe(0, duration: 0.35)
            }
            .onChange(of: bump) { _, bump in
                if bump?.vehicle == vehicle.id { lunges += 1 } else if bump?.blocker == vehicle.id { hits += 1 }
            }
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("\(vehicle.length == 3 ? "Truck" : "Car") facing \(vehicle.direction.rawValue)")
            .accessibilityAddTraits(.isButton)
    }
}

/// Wobbles back and forth once each time `animatableData` goes up by 1.
struct Shake: GeometryEffect {
    var distance: CGFloat
    var horizontal: Bool
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = distance * sin(animatableData * .pi * 4)
        return ProjectionTransform(CGAffineTransform(translationX: horizontal ? x : 0, y: horizontal ? 0 : x))
    }
}

#Preview {
    NavigationStack { JamBusterView() }
}
