import SwiftUI

/// Everything around a level game's board: the path, dealing, Pause, the
/// Save, and the result.
struct LevelScreen<Engine: LevelEngine, Board: View>: View {
    let session: LevelSession<Engine>
    let title: String
    let tint: Color
    let rules: String
    /// Where a level stands, e.g. "3/8 out · 2 hearts".
    let summary: (Engine) -> String
    /// The result card's title and what it says under the stars.
    let result: (Engine) -> (title: String, detail: String)
    /// False while the last move is still playing out.
    var isSettled = true
    /// Real-time games pause when the app is left.
    var pausesWhenLeft = false
    /// Offers Colorblind Mode in the Pause menu.
    var hasColorMarks = false
    /// One more button on the path, for what a game has beside its levels.
    var extra: PathExtra?
    /// The scene behind the board, instead of a wash of the tint.
    var backdrop: AnyView?
    /// The backdrop is dark even in light mode, so the title has to be light.
    var isDarkScene = false
    @ViewBuilder let board: (Engine) -> Board

    @State private var showsResult = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let engine = session.engine {
                playing(engine)
            } else if session.isDealing {
                DealingView(tint: tint)
            } else {
                LevelPathView(tint: tint, progress: session.progress, rules: rules,
                              saved: session.saved.map { ($0.level, summary($0)) }, canSkip: session.canSkip, extra: extra,
                              onResume: session.resumeSave, onPlay: session.play, onSkip: session.skip)
            }
        }
        .navigationTitle(session.engine.map { LevelCurve.name($0.level) } ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.canPause && !session.isPaused { PauseButton(action: session.pause) }
        }
        .toolbarColorScheme(isDarkScene && session.engine != nil && !session.isPaused ? .dark : nil, for: .navigationBar)
        .onAppear { session.load() }
        .onDisappear { session.persist() }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            if pausesWhenLeft { session.pause() }
            session.persist()
        }
    }

    private func playing(_ engine: Engine) -> some View {
        let isOver = engine.isFinished && isSettled
        return board(engine)
            .id(session.boardID)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if let backdrop { backdrop.ignoresSafeArea() } else {
                    LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                }
            }
            .allowsHitTesting(!session.isPaused && !engine.isFinished)
            .accessibilityHidden(session.isPaused || showsResult)
            .overlay {
                if session.isPaused {
                    PauseMenu(tint: tint, summary: summary(engine), rules: rules, onResume: { session.resume() }, onRestart: { session.restart() },
                              restartLosesRun: engine.level == 0, hasColorMarks: hasColorMarks,
                              onLevels: { session.showPath() }, onSkip: session.canSkip ? { session.skip() } : nil)
                } else if showsResult && isOver {
                    card(engine)
                }
            }
            .task(id: isOver) {
                showsResult = false
                guard isOver else { return }
                try? await Task.sleep(for: .seconds(0.55))
                if !Task.isCancelled { withAnimation { showsResult = true } }
            }
    }

    private func card(_ engine: Engine) -> some View {
        let text = result(engine)
        return LevelResultCard(tint: tint, level: engine.level, stars: engine.isWon ? engine.stars : 0, title: text.title, detail: text.detail,
                               canSkip: session.canSkip, onNext: { session.play(engine.level + 1) }, onReplay: session.restart,
                               onLevels: session.showPath, onSkip: session.skip)
    }
}

/// What a game has beside its levels, opened from the path.
struct PathExtra {
    let title: String
    let icon: String
    let opens: Destination

    enum Destination {
        /// A level outside the path, such as Unlimited.
        case level(Int)
        case sheet(AnyView)
    }
}

/// Shown while a board is dealt; the spinner only appears if it takes a while.
private struct DealingView: View {
    let tint: Color
    @State private var isSlow = false

    var body: some View {
        ProgressView()
            .controlSize(.large)
            .opacity(isSlow ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04)], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
            .task {
                try? await Task.sleep(for: .seconds(0.3))
                isSlow = true
            }
    }
}

/// How many moves have been made, and the Stars finishing now would earn.
struct MoveStars: View {
    /// What's counted, e.g. "Moves".
    let label: String
    let count: Int
    let stars: Int
    /// The most that still earn 3 and 2 Stars.
    let limits: (three: Int, two: Int)

    private var limit: Int? { stars == 3 ? limits.three : stars == 2 ? limits.two : nil }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            StarRow(stars: stars, size: 20).animation(.spring, value: stars)
            Text("\(label) \(count)\(limit.map { " of \($0)" } ?? "")")
                .font(.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
        .accessibilityElement()
        .accessibilityLabel("\(label) \(count). \(limit.map { "\(stars) stars up to \($0)" } ?? "1 star")")
    }
}
