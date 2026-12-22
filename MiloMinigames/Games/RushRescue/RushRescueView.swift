import SwiftUI

struct RushRescueView: View {
    @State private var game = RushRescueGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let paints: [Color] = [
        Color(red: 0.90, green: 0.22, blue: 0.21),
        Color(red: 0.16, green: 0.45, blue: 0.90),
        Color(red: 0.20, green: 0.70, blue: 0.32),
        Color(red: 0.98, green: 0.76, blue: 0.10),
        Color(red: 0.60, green: 0.30, blue: 0.85),
    ]

    static func paint(_ color: Int) -> Color { paints[color % paints.count] }

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else if game.isDealing {
                ProgressView("Parking the cars…")
            } else {
                PuzzleSetupView(
                    gameID: RushRescueGame.gameID,
                    rules: "Every vehicle points one way. Tap one with a clear path to drive it off the board and into the next free bay. If something's in its way it bumps and you lose a heart. The passenger at the front of the line boards a parked vehicle of their color, and a vehicle leaves once it's full, freeing its bay. Rescue everyone. If every bay is full and none fits the front passenger, or you lose all 3 hearts, the game is over.",
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.rescued)/\($0.totalPassengers) rescued · \($0.hearts) hearts" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Rush Rescue")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if game.engine != nil {
                if game.canPause && !game.isPaused {
                    Button("Pause", systemImage: "pause.fill") { withAnimation { game.pause() } }
                }
                Button("New Game") {
                    if game.newGameNeedsConfirmation { confirmAbandon = true } else { game.abandon() }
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
            if phase != .active {
                game.pause()
                game.persist()
            }
        }
    }

    private func playing(_ engine: RushRescueEngine) -> some View {
        RushRescueBoard(game: game, engine: engine)
            .opacity(game.isPaused ? 0 : 1)
            .allowsHitTesting(!game.isPaused)
            .accessibilityHidden(game.isPaused)
            .overlay {
                if game.isPaused && !engine.isFinished {
                    pauseCard(engine)
                } else if engine.isFinished && game.riders.isEmpty {
                    endCard(engine).transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.5, bounce: 0.4), value: engine.isFinished && game.riders.isEmpty)
    }

    /// Covers the board so a paused game can't be studied.
    private func pauseCard(_ engine: RushRescueEngine) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(.orange)
            Text("Paused").font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(engine.rescued)/\(engine.totalPassengers) rescued · \(engine.hearts) hearts")
                .foregroundStyle(.secondary)
            Button("Resume") { withAnimation { game.resume() } }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .font(.headline)
            Button("Restart") { withAnimation { game.restart() } }
                .buttonStyle(.bordered)
                .tint(.orange)
            Button("Quit to Library") {
                game.persist()
                dismiss()
            }
        }
        .padding(32)
        .transition(.opacity)
    }

    private func endCard(_ engine: RushRescueEngine) -> some View {
        VStack(spacing: 12) {
            if engine.isWon {
                Image(systemName: "bus.fill").font(.system(size: 56)).foregroundStyle(.orange)
                Text("Everyone's Safe!").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · \(engine.totalPassengers) rescued · \(engine.hearts) hearts left")
                    .foregroundStyle(.secondary)
            } else {
                Text(engine.hearts <= 0 ? "Out of Hearts" : "No Room!").font(.largeTitle.bold())
                Text(engine.hearts <= 0
                     ? "Three bumps and the rescue is off."
                     : "Every bay is full and none fits the passenger at the front.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Text("\(engine.rescued)/\(engine.totalPassengers) rescued").font(.headline.monospacedDigit())
                Button("Try This Board Again") { withAnimation { game.restart() } }
                    .buttonStyle(.bordered)
                    .tint(.orange)
            }
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .padding()
    }
}

struct RushRescueBoard: View {
    let game: RushRescueGame
    let engine: RushRescueEngine

    @State private var lineFront: CGRect = .zero
    @State private var bayFrames: [Int: CGRect] = [:]

    private static let space = "rushRescue"
    /// Passengers shown in the line.
    private static let shownInLine = 12

    var body: some View {
        VStack(spacing: 12) {
            header
            passengerLine
            bayRow
            RushRescueGrid(game: game, engine: engine)
            Spacer(minLength: 0)
        }
        .padding()
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) {
            ForEach(game.riders) { rider in
                if let bay = bayFrames[rider.bay], lineFront != .zero {
                    WalkingPassenger(color: RushRescueView.paint(rider.color),
                                     from: CGPoint(x: lineFront.midX, y: lineFront.midY),
                                     to: CGPoint(x: bay.midX, y: bay.midY),
                                     size: lineFront.height)
                }
            }
            .allowsHitTesting(false)
        }
        .sensoryFeedback(.error, trigger: game.lastBump)
        .sensoryFeedback(.warning, trigger: game.lastWiggle)
        .sensoryFeedback(.impact(weight: .light), trigger: engine.vehiclesCleared)
        .sensoryFeedback(.selection, trigger: engine.rescued)
    }

    private var header: some View {
        HStack {
            HStack(spacing: 4) {
                ForEach(0..<RushRescueEngine.startingHearts, id: \.self) { i in
                    Image(systemName: i < engine.hearts ? "heart.fill" : "heart")
                        .foregroundStyle(.red)
                        .symbolEffect(.bounce, value: engine.hearts)
                }
            }
            .font(.title2)
            .accessibilityElement()
            .accessibilityLabel("\(engine.hearts) hearts left")
            Spacer()
            Label {
                Text("\(engine.rescued)/\(engine.totalPassengers)")
                    .contentTransition(.numericText())
            } icon: {
                Image(systemName: "figure.wave")
            }
            .font(.title2.bold().monospacedDigit())
            .accessibilityElement()
            .accessibilityLabel("\(engine.rescued) of \(engine.totalPassengers) passengers rescued")
        }
    }

    /// The next Passengers, front first, with the front one marked.
    private var passengerLine: some View {
        let shown = Array(engine.line.prefix(Self.shownInLine).enumerated())
        return HStack(spacing: 2) {
            ForEach(shown, id: \.offset) { i, color in
                PassengerFigure(color: RushRescueView.paint(color))
                    .frame(width: 24, height: 34)
                    .id(engine.rescued + i)
                    .scaleEffect(i == 0 ? 1.15 : 1, anchor: .bottom)
                    .background(alignment: .bottom) {
                        if i == 0 {
                            Capsule().fill(.orange.opacity(0.35)).frame(width: 26, height: 6).offset(y: 3)
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                        if i == 0 { lineFront = $0 }
                    }
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .scale(scale: 0.3).combined(with: .opacity)))
            }
            Spacer(minLength: 0)
            if engine.line.count > Self.shownInLine {
                Text("+\(engine.line.count - Self.shownInLine)")
                    .font(.callout.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
        }
        .frame(height: 38)
        .animation(.spring(duration: 0.35), value: engine.rescued)
        .accessibilityElement()
        .accessibilityLabel(engine.line.first.map { "\(engine.line.count) passengers waiting, \(RushRescueEngine.colorNames[$0]) at the front" } ?? "Everyone has boarded")
    }

    private var bayRow: some View {
        HStack(spacing: 6) {
            ForEach(engine.bays.indices, id: \.self) { b in
                bay(b)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.28)))
        .animation(.spring(duration: 0.5, bounce: 0.25), value: engine.bays.map { $0?.vehicle.id })
    }

    private func bay(_ b: Int) -> some View {
        let parked = engine.bays[b]
        let stuck = parked != nil && engine.isStuck
        return ZStack {
            // Painted parking lines.
            HStack {
                Rectangle().fill(.white.opacity(0.6)).frame(width: 2)
                Spacer()
                Rectangle().fill(.white.opacity(0.6)).frame(width: 2)
            }
            if let parked {
                let length = CGFloat(parked.vehicle.length)
                let unit = min(34, 104 / length)
                VehicleArt(length: parked.vehicle.length, color: RushRescueView.paint(parked.vehicle.color),
                           direction: .up, aboard: parked.aboard)
                    .frame(width: unit, height: unit * length)
                    .id(parked.vehicle.id)
                    // Slides up from the board into the Bay; drives off forward, full, when it leaves.
                    .transition(.asymmetric(insertion: .offset(y: 160).combined(with: .opacity),
                                            removal: .offset(y: -44).combined(with: .scale(scale: 0.7)).combined(with: .opacity)))
                    .accessibilityElement()
                    .accessibilityLabel("\(RushRescueEngine.colorNames[parked.vehicle.color]) \(parked.vehicle.kind), \(parked.aboard) of \(parked.vehicle.seats) seats taken")
            } else {
                Image(systemName: "p.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.3))
                    .accessibilityLabel("Empty bay")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 112)
        .background(RoundedRectangle(cornerRadius: 8).fill(stuck ? Color.red.opacity(0.25) : .clear))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { bayFrames[b] = $0 }
    }
}

/// The square board of Vehicles.
struct RushRescueGrid: View {
    let game: RushRescueGame
    let engine: RushRescueEngine
    /// Vehicles on their way out: off the engine's board but still in view.
    @State private var leaving: [RushRescueEngine.Vehicle] = []

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / CGFloat(engine.size)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.22, green: 0.24, blue: 0.27).gradient)
                Canvas { ctx, size in
                    // Faint dots where cells meet, like a painted lot.
                    for r in 1..<engine.size {
                        for c in 1..<engine.size {
                            let p = CGPoint(x: CGFloat(c) * s, y: CGFloat(r) * s)
                            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(.white.opacity(0.18)))
                        }
                    }
                }
                ForEach(leaving) { LeavingRushVehicle(vehicle: $0, cell: s, side: side) }
                ForEach(engine.vehicles) { v in
                    let shake = shakeCount(v)
                    let horizontal = v.direction == .left || v.direction == .right
                    VehicleArt(length: v.length, color: RushRescueView.paint(v.color), direction: v.direction, aboard: nil)
                        .padding(s * 0.05)
                        .frame(width: horizontal ? CGFloat(v.length) * s : s, height: horizontal ? s : CGFloat(v.length) * s)
                        .modifier(Shake(distance: s * 0.12, horizontal: horizontal, animatableData: CGFloat(shake)))
                        .animation(.linear(duration: 0.3), value: shake)
                        .contentShape(Rectangle())
                        .offset(x: CGFloat(min(v.col, v.front.col)) * s, y: CGFloat(min(v.row, v.front.row)) * s)
                        .onTapGesture { tap(v) }
                        .transition(.identity)
                        .accessibilityElement()
                        .accessibilityLabel("\(RushRescueEngine.colorNames[v.color]) \(v.kind) facing \(v.direction.rawValue)")
                        .accessibilityAddTraits(.isButton)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func tap(_ v: RushRescueEngine.Vehicle) {
        withAnimation(.easeIn(duration: 0.35)) { game.tap(v.id) }
        guard let now = game.engine, !now.vehicles.contains(where: { $0.id == v.id }) else { return }
        leaving.append(v)
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            leaving.removeAll { $0.id == v.id }
        }
    }

    /// Goes up each time this Vehicle is in a Bump or wiggles for want of a Bay.
    private func shakeCount(_ v: RushRescueEngine.Vehicle) -> Int {
        var n = 0
        if let b = game.lastBump, b.vehicle == v.id || b.blocker == v.id { n = max(n, b.count) }
        if let w = game.lastWiggle, w.vehicle == v.id { n = max(n, w.count) }
        return n
    }
}

/// A Vehicle that's clear to go, driving off the board. It runs its own
/// animation because a removal transition gets dropped here.
struct LeavingRushVehicle: View {
    let vehicle: RushRescueEngine.Vehicle
    let cell: CGFloat
    let side: CGFloat
    @State private var gone = false

    var body: some View {
        let v = vehicle, d = v.direction.step, long = CGFloat(v.length) * cell
        let horizontal = v.direction == .left || v.direction == .right
        VehicleArt(length: v.length, color: RushRescueView.paint(v.color), direction: v.direction, aboard: nil)
            .padding(cell * 0.05)
            .frame(width: horizontal ? long : cell, height: horizontal ? cell : long)
            .offset(x: CGFloat(min(v.col, v.front.col)) * cell + (gone ? CGFloat(d.dc) * side : 0),
                    y: CGFloat(min(v.row, v.front.row)) * cell + (gone ? CGFloat(d.dr) * side : 0))
            .animation(.easeIn(duration: 0.4), value: gone)
            .transition(.identity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { gone = true }
    }
}

/// A Vehicle seen from above, drawn in code: wheels, a painted body,
/// windows, lights and an arrow on the roof. In a Bay (`aboard` set) the roof
/// is open to show its seats filling up.
struct VehicleArt: View {
    let length: Int
    let color: Color
    let direction: RushRescueEngine.Direction
    let aboard: Int?

    var body: some View {
        Canvas { ctx, size in
            let horizontal = direction == .left || direction == .right
            let along = horizontal ? size.width : size.height
            let across = horizontal ? size.height : size.width
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.rotate(by: angle)
            draw(&ctx, along: along, across: across)
        }
    }

    private var angle: Angle {
        switch direction {
        case .right: .zero
        case .down: .degrees(90)
        case .left: .degrees(180)
        case .up: .degrees(-90)
        }
    }

    /// Draws pointing toward +x, centered on the origin.
    private func draw(_ ctx: inout GraphicsContext, along: CGFloat, across: CGFloat) {
        let u = across
        let rear = -along / 2 + u * 0.04, front = along / 2 - u * 0.04
        let half = u * 0.36
        let body = CGRect(x: rear, y: -half, width: front - rear, height: half * 2)
        let corner = u * (length == 4 ? 0.14 : 0.24)

        // Wheels.
        let wheelXs: [CGFloat] = length == 4
            ? [rear + u * 0.5, rear + u * 1.1, front - u * 0.55]
            : [rear + u * 0.42, front - u * 0.45]
        for x in wheelXs {
            for side in [-1.0, 1.0] {
                let w = CGRect(x: x - u * 0.15, y: side * half - u * 0.07 + (side > 0 ? -u * 0.02 : u * 0.02), width: u * 0.3, height: u * 0.14)
                ctx.fill(Path(roundedRect: w, cornerRadius: u * 0.05), with: .color(Color(white: 0.1)))
            }
        }

        // Shadow and body.
        let bodyPath = Path(roundedRect: body, cornerRadius: corner)
        ctx.fill(bodyPath.offsetBy(dx: u * 0.03, dy: u * 0.05), with: .color(.black.opacity(0.3)))
        ctx.fill(bodyPath, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.25), color, color.mix(with: .black, by: 0.2)]),
                                                  startPoint: CGPoint(x: 0, y: -half), endPoint: CGPoint(x: 0, y: half)))
        ctx.stroke(bodyPath, with: .color(.black.opacity(0.25)), lineWidth: max(u * 0.025, 0.8))

        // Lights.
        for side in [-1.0, 1.0] {
            let head = CGRect(x: front - u * 0.1, y: side * half * 0.7 - u * 0.06, width: u * 0.08, height: u * 0.12)
            ctx.fill(Path(roundedRect: head, cornerRadius: u * 0.03), with: .color(Color(red: 1, green: 0.95, blue: 0.6)))
            let tail = CGRect(x: rear + u * 0.02, y: side * half * 0.7 - u * 0.05, width: u * 0.06, height: u * 0.1)
            ctx.fill(Path(roundedRect: tail, cornerRadius: u * 0.02), with: .color(Color(red: 0.75, green: 0.05, blue: 0.05)))
        }

        let glass = GraphicsContext.Shading.color(Color(red: 0.78, green: 0.9, blue: 1).opacity(0.9))
        // Windshield, slightly wider at the bottom.
        let wsBack = front - u * (length == 4 ? 0.3 : 0.62), wsFront = front - u * (length == 4 ? 0.12 : 0.38)
        var ws = Path()
        ws.move(to: CGPoint(x: wsBack, y: -half * 0.78))
        ws.addLine(to: CGPoint(x: wsFront, y: -half * 0.9))
        ws.addLine(to: CGPoint(x: wsFront, y: half * 0.9))
        ws.addLine(to: CGPoint(x: wsBack, y: half * 0.78))
        ws.closeSubpath()
        ctx.fill(ws, with: glass)

        if let aboard {
            // Open roof: two rows of seats, filled seats show a Passenger.
            let roof = CGRect(x: rear + u * 0.14, y: -half * 0.72, width: wsBack - rear - u * 0.2, height: half * 1.44)
            ctx.fill(Path(roundedRect: roof, cornerRadius: u * 0.08), with: .color(.black.opacity(0.35)))
            let perRow = length
            let step = roof.width / CGFloat(perRow)
            let r = min(step, roof.height / 2) * 0.36
            for i in 0..<(perRow * 2) {
                let col = CGFloat(i / 2), row = i % 2
                let c = CGPoint(x: roof.maxX - (col + 0.5) * step, y: roof.minY + (CGFloat(row) + 0.5) * roof.height / 2)
                let seat = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                if i < aboard {
                    ctx.fill(seat, with: .color(Color(red: 1, green: 0.85, blue: 0.7)))
                    ctx.stroke(seat, with: .color(color.mix(with: .black, by: 0.35)), lineWidth: max(r * 0.45, 1))
                } else {
                    ctx.stroke(seat, with: .color(.white.opacity(0.35)), lineWidth: max(r * 0.2, 0.6))
                }
            }
            return
        }

        // Roof, side windows and rear window.
        if length == 2 {
            let rw = CGRect(x: rear + u * 0.16, y: -half * 0.7, width: u * 0.16, height: half * 1.4)
            ctx.fill(Path(roundedRect: rw, cornerRadius: u * 0.05), with: glass)
            let roof = CGRect(x: rw.maxX + u * 0.04, y: -half * 0.74, width: wsBack - rw.maxX - u * 0.08, height: half * 1.48)
            ctx.fill(Path(roundedRect: roof, cornerRadius: u * 0.1), with: .color(color.mix(with: .black, by: 0.12)))
        } else {
            // Side windows along both edges.
            let start = rear + u * 0.18, end = wsBack - u * 0.08
            let count = length == 4 ? 7 : 3
            let gap = u * 0.06
            let w = (end - start - gap * CGFloat(count - 1)) / CGFloat(count)
            for i in 0..<count {
                let x = start + CGFloat(i) * (w + gap)
                for side in [-1.0, 1.0] {
                    let r = CGRect(x: x, y: side > 0 ? half * 0.58 : -half * 0.88, width: w, height: half * 0.3)
                    ctx.fill(Path(roundedRect: r, cornerRadius: u * 0.03), with: glass)
                }
            }
            let roof = CGRect(x: start, y: -half * 0.5, width: end - start, height: half)
            ctx.fill(Path(roundedRect: roof, cornerRadius: u * 0.08), with: .color(.white.opacity(length == 4 ? 0.25 : 0.12)))
        }

        // Arrow on the roof.
        let mid = (rear + wsBack) / 2 + u * 0.04
        var arrow = Path()
        arrow.move(to: CGPoint(x: mid - u * 0.1, y: -u * 0.13))
        arrow.addLine(to: CGPoint(x: mid + u * 0.08, y: 0))
        arrow.addLine(to: CGPoint(x: mid - u * 0.1, y: u * 0.13))
        ctx.stroke(arrow, with: .color(.white.opacity(0.95)), style: StrokeStyle(lineWidth: u * 0.07, lineCap: .round, lineJoin: .round))
    }
}

/// A Passenger: a round head over shoulders in their color.
struct PassengerFigure: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let headR = min(w, h) * 0.22
            var torso = Path()
            torso.move(to: CGPoint(x: w * 0.12, y: h))
            torso.addCurve(to: CGPoint(x: w * 0.88, y: h),
                           control1: CGPoint(x: w * 0.12, y: h * 0.42),
                           control2: CGPoint(x: w * 0.88, y: h * 0.42))
            torso.closeSubpath()
            ctx.fill(torso, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.2), color.mix(with: .black, by: 0.15)]),
                                                   startPoint: CGPoint(x: 0, y: h * 0.5), endPoint: CGPoint(x: 0, y: h)))
            let head = Path(ellipseIn: CGRect(x: w / 2 - headR, y: h * 0.42 - headR * 2, width: headR * 2, height: headR * 2))
            ctx.fill(head, with: .color(Color(red: 1, green: 0.85, blue: 0.7)))
            ctx.stroke(head, with: .color(.black.opacity(0.25)), lineWidth: 0.8)
        }
    }
}

/// A Passenger walking from the front of the line to its Bay.
struct WalkingPassenger: View {
    let color: Color
    let from: CGPoint
    let to: CGPoint
    let size: CGFloat

    @State private var arrived = false

    var body: some View {
        PassengerFigure(color: color)
            .frame(width: size * 0.7, height: size)
            .scaleEffect(arrived ? 0.5 : 1.1)
            .opacity(arrived ? 0 : 1)
            .position(arrived ? to : from)
            .onAppear {
                withAnimation(.easeIn(duration: RushRescueGame.walkTime)) { arrived = true }
            }
    }
}

#Preview {
    NavigationStack { RushRescueView() }
}
