import SwiftUI

/// Everything around a run game's board: the start screen, Pause, the Save,
/// and the result.
struct RunScreen<Engine: RunEngine, Options: View, Board: View>: View {
    let session: RunSession<Engine>
    let title: String
    let tint: Color
    let rules: String
    /// Where a run stands, e.g. "Score 1,200 · Level 4".
    let summary: (Engine) -> String
    /// The result card's title and what it says under the score.
    let result: (Engine) -> (title: String, detail: String)
    /// The Best to show on the start screen.
    var bestKey = BestScores.run
    /// Offers Colorblind Mode in the Pause menu.
    var hasColorMarks = false
    /// What a score counts, e.g. "wave"; plain points if nil.
    var unit: String?
    /// False while the last move is still playing out.
    var isSettled = true
    /// The scene behind the start screen and the board.
    var backdrop: AnyView?
    /// The backdrop is dark even in light mode, so the title has to be light.
    var isDarkScene = false
    /// A lower picture on the start screen, for one with many choices.
    var isCompact = false
    /// The button that leads from the result back to the start screen.
    var startButton = (title: "Done", icon: "house.fill")
    /// Starts a run with the choices made.
    let onPlay: () -> Void
    /// The choices before a run, if there are any.
    @ViewBuilder let options: Options
    @ViewBuilder let board: (Engine) -> Board

    @State private var showsResult = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let engine = session.engine {
                playing(engine)
            } else {
                RunStartView(gameID: session.gameID, title: title, tint: tint, rules: rules, best: session.best(bestKey), unit: unit,
                             bestText: session.fastest.map { "Best \(clockText($0))" },
                             saved: session.saved.map(summary), isCompact: isCompact, onResume: session.resumeSave, onPlay: onPlay) { options }
                    .background { scene }
            }
        }
        .environment(\.colorScheme, isDarkScene && !session.isPaused ? .dark : systemScheme)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.canPause && !session.isPaused { PauseButton(action: session.pause) }
        }
        .toolbarColorScheme(isDarkScene && !session.isPaused ? .dark : nil, for: .navigationBar)
        .onAppear {
            session.load()
            session.isOnScreen = scenePhase == .active
        }
        .onDisappear {
            session.isOnScreen = false
            session.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            session.isOnScreen = phase == .active
            guard phase != .active else { return }
            // A game with a clock pauses; the others only save.
            if session.onTick != nil { session.pause() }
            session.persist()
        }
    }

    @Environment(\.colorScheme) private var systemScheme

    @ViewBuilder private var scene: some View {
        if let backdrop { backdrop.ignoresSafeArea() } else {
            LinearGradient(colors: [tint.opacity(0.3), tint.opacity(0.06)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
    }

    private func playing(_ engine: Engine) -> some View {
        let isOver = engine.isFinished && isSettled
        return board(engine)
            .id(session.runID)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { scene }
            .allowsHitTesting(!session.isPaused && !engine.isFinished)
            .accessibilityHidden(session.isPaused || showsResult)
            .overlay {
                if session.isPaused {
                    PauseMenu(tint: tint, summary: summary(engine), rules: rules, onResume: session.resume, onRestart: session.restart,
                              restartLosesRun: engine.hasStarted, hasColorMarks: hasColorMarks)
                } else if showsResult && isOver {
                    let text = result(engine)
                    RunResultCard(tint: tint, title: text.title, detail: text.detail, score: engine.score, best: session.shownBest, unit: unit,
                                  time: Engine.isRace ? (engine.seconds, session.fastest ?? engine.seconds) : nil,
                                  isNewBest: session.isNewBest, startButton: startButton, onAgain: session.restart, onStart: session.showStart)
                }
            }
            .task(id: isOver) {
                showsResult = false
                guard isOver else { return }
                try? await Task.sleep(for: .seconds(0.7))
                if !Task.isCancelled { withAnimation { showsResult = true } }
            }
    }
}

extension RunScreen where Options == EmptyView {
    init(session: RunSession<Engine>, title: String, tint: Color, rules: String, summary: @escaping (Engine) -> String,
         result: @escaping (Engine) -> (title: String, detail: String), unit: String? = nil, isSettled: Bool = true,
         backdrop: AnyView? = nil, isDarkScene: Bool = false, onPlay: @escaping () -> Void, @ViewBuilder board: @escaping (Engine) -> Board) {
        self.init(session: session, title: title, tint: tint, rules: rules, summary: summary, result: result, unit: unit, isSettled: isSettled,
                  backdrop: backdrop, isDarkScene: isDarkScene, onPlay: onPlay, options: { EmptyView() }, board: board)
    }
}

/// The first screen of a run game: its picture, the Best, its choices, and
/// Play or Resume.
struct RunStartView<Options: View>: View {
    let gameID: String
    let title: String
    let tint: Color
    let rules: String
    let best: Int
    var unit: String?
    /// The Best in words, for a race.
    var bestText: String?
    /// Where the saved run stands, if there is one.
    var saved: String?
    /// A lower picture, for a screen with many choices.
    var isCompact = false
    let onResume: () -> Void
    let onPlay: () -> Void
    @ViewBuilder let options: Options

    @State private var showsRules = false
    @State private var confirms = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let art = UIImage(named: "card-\(gameID).jpg") {
                    Color.clear.aspectRatio(isCompact ? 2.4 : 4 / 3, contentMode: .fit)
                        .overlay { Image(uiImage: art).resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.35), lineWidth: 3) }
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                        .accessibilityHidden(true)
                }
                BestBadge(best: best, unit: unit, text: bestText)
                options
            }
            .padding(20)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { footer }
        .alert("Leave your saved game?", isPresented: $confirms) {
            Button("New Game", role: .destructive, action: onPlay)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its progress will be lost.")
        }
        .sheet(isPresented: $showsRules) { RulesSheet(rules: rules) }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let saved {
                Button(action: onResume) {
                    VStack(spacing: 1) {
                        Label("Resume", systemImage: "play.fill")
                        Text(saved).font(.caption).opacity(0.9)
                    }
                }
                .buttonStyle(ToyButtonStyle(tint: tint))
            }
            HStack(spacing: 10) {
                Button { showsRules = true } label: { Label("How to Play", systemImage: "questionmark.circle").lineLimit(1).minimumScaleFactor(0.7) }
                    .buttonStyle(ToyButtonStyle(kind: .plain))
                Button { if saved != nil { confirms = true } else { onPlay() } } label: {
                    Label(saved == nil ? "Play" : "New Game", systemImage: saved == nil ? "play.fill" : "plus").lineLimit(1).minimumScaleFactor(0.7)
                }
                .buttonStyle(ToyButtonStyle(tint: tint, kind: saved == nil ? .main : .plain))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }
}

/// The Best, with a crown.
struct BestBadge: View {
    let best: Int
    var unit: String?
    var text: String?

    var body: some View {
        if best > 0 || text != nil {
            Label(text ?? "Best \(unit.map { plural(best, $0) } ?? best.formatted())", systemImage: "crown.fill")
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 0, y: 1)
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(LinearGradient(colors: [Color(red: 1, green: 0.76, blue: 0.2), Color(red: 0.9, green: 0.5, blue: 0.08)], startPoint: .top, endPoint: .bottom), in: Capsule())
        }
    }
}

/// The choices on a start screen sit on a card like this.
struct OptionCard<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(.headline, design: .rounded, weight: .bold))
            content
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}

/// A row of chunky choices, one of them pressed in.
struct ToyPicker<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    let tint: Color
    /// For four or more choices side by side.
    var isTight = false

    var body: some View {
        HStack(spacing: isTight ? 6 : 8) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button { selection = option.value } label: { Text(option.label).lineLimit(1).minimumScaleFactor(0.6) }
                    .buttonStyle(ToyButtonStyle(tint: tint, kind: isOn ? .main : .plain, inset: isTight ? 4 : 10))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// Picks the level a falling game starts on.
struct SpeedPicker: View {
    @Binding var speed: Int
    let tint: Color
    static let range = 1...10

    var body: some View {
        OptionCard(title: "Starting Speed", note: "A faster start earns more for every clear.") {
            HStack(spacing: 14) {
                step(-1, "minus")
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Self.range, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(i <= speed ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.primary.opacity(0.12)))
                            .frame(height: 12 + CGFloat(i) * 2.6)
                            .contentShape(Rectangle())
                            .onTapGesture { speed = i; Sound.tap.play() }
                    }
                }
                Text("\(speed)").font(.system(.title, design: .rounded, weight: .heavy).monospacedDigit()).frame(width: 40)
                step(1, "plus")
            }
            .accessibilityElement()
            .accessibilityLabel("Starting speed")
            .accessibilityValue("\(speed)")
            .accessibilityAdjustableAction { speed = clamp(speed + ($0 == .increment ? 1 : -1)) }
        }
    }

    private func clamp(_ n: Int) -> Int { min(Self.range.upperBound, max(Self.range.lowerBound, n)) }

    private func step(_ by: Int, _ icon: String) -> some View {
        Button { speed = clamp(speed + by); Sound.tap.play() } label: {
            Image(systemName: icon).font(.headline.bold()).frame(width: 40, height: 40).background(.primary.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!Self.range.contains(speed + by))
    }
}

/// The card at the end of a run.
struct RunResultCard: View {
    let tint: Color
    let title: String
    let detail: String
    let score: Int
    let best: Int
    var unit: String?
    /// A race shows its time and the fastest one instead of a score.
    var time: (now: Double, best: Double)?
    let isNewBest: Bool
    var startButton = (title: "Done", icon: "house.fill")
    let onAgain: () -> Void
    let onStart: () -> Void

    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ToyCard {
            Text(title).font(.system(.largeTitle, design: .rounded, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(1)
            if isNewBest {
                Label("New Best!", systemImage: "crown.fill")
                    .font(.system(.headline, design: .rounded, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .background(.orange.gradient, in: Capsule())
            }
            Text(time.map { clockText($0.now) } ?? shown.formatted())
                .font(.system(size: 60, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5).lineLimit(1)
                .foregroundStyle(tint)
                .contentTransition(.numericText(value: Double(shown)))
                .accessibilityLabel(time.map { clockText($0.now) } ?? unit.map { plural(score, $0) } ?? score.formatted())
            if let unit { Text(score == 1 ? unit : unit + "s").font(.system(.headline, design: .rounded)).foregroundStyle(.secondary).padding(.top, -14) }
            Text((isNewBest ? "" : "Best \(time.map { clockText($0.best) } ?? best.formatted()) · ") + detail).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom, 4)
            Button(action: onAgain) { Label("Play Again", systemImage: "arrow.counterclockwise") }.buttonStyle(ToyButtonStyle(tint: tint))
            Button(action: onStart) { Label(startButton.title, systemImage: startButton.icon) }.buttonStyle(ToyButtonStyle(kind: .plain))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.black.opacity(0.35).ignoresSafeArea() }
        .transition(.opacity)
        .task {
            (isNewBest || time != nil ? Sound.win : .lose).play()
            // The score counts up in half a second.
            if !reduceMotion, time == nil {
                for i in 1...12 {
                    withAnimation(.snappy(duration: 0.1)) { shown = score * i / 12 }
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
            shown = score
            if isNewBest { Sound.star.play() }
        }
    }
}

/// The line of numbers above a run's board: the score large, others small,
/// the Best with its crown.
struct RunHeader: View {
    let score: Int
    let best: Int
    var stats: [(label: String, value: String)] = []

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            Text(score.formatted())
                .font(.system(size: 36, weight: .heavy, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(score)))
                .animation(.snappy(duration: 0.2), value: score)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(stats, id: \.label) { stat in
                VStack(spacing: 0) {
                    Text(stat.label).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    Text(stat.value).contentTransition(.numericText()).minimumScaleFactor(0.6)
                }
            }
            if best > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "crown.fill").font(.footnote).foregroundStyle(.orange)
                    Text(best.formatted()).contentTransition(.numericText())
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(.thinMaterial, in: Capsule())
                .fixedSize()
            }
        }
        .lineLimit(1)
        .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Score \(score). " + stats.map { "\($0.label) \($0.value). " }.joined() + "Best \(best)")
    }
}
