import SwiftUI

/// The first screen of a level game: a winding path from level 1 at the
/// bottom, upward without end. Passed levels show their stars.
struct LevelPathView: View {
    let tint: Color
    let progress: LevelProgress
    let rules: String
    /// The level saved partway, and where it stands.
    var saved: (level: Int, summary: String)?
    var canSkip = false
    var extra: PathExtra?
    let onResume: () -> Void
    let onPlay: (Int) -> Void
    let onSkip: () -> Void

    /// The level waiting for a yes to leave the saved one.
    @State private var confirmLevel: Int?
    @State private var showsRules = false
    @State private var showsExtra = false

    private let rowHeight: CGFloat = 92
    /// Locked levels shown past the newest one.
    private let preview = 8

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach((1...progress.newest + preview).reversed(), id: \.self) { level in
                        row(level).frame(height: rowHeight).id(level)
                    }
                }
                .padding(.vertical, 40)
            }
            .defaultScrollAnchor(.bottom)
            .task {
                // Once laid out: before that, the bars' insets aren't counted.
                try? await Task.sleep(for: .milliseconds(30))
                proxy.scrollTo(progress.newest, anchor: .center)
            }
            .onChange(of: progress.newest) { _, newest in withAnimation { proxy.scrollTo(newest, anchor: .center) } }
        }
        .background {
            LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.08)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
        .safeAreaInset(edge: .top) { header }
        .safeAreaInset(edge: .bottom) { footer }
        .alert("Leave \(LevelCurve.name(saved?.level ?? 1))?", isPresented: Binding(get: { confirmLevel != nil }, set: { if !$0 { confirmLevel = nil } }),
               presenting: confirmLevel) { level in
            Button("Play \(LevelCurve.name(level))", role: .destructive) { onPlay(level) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your progress on it will be lost.")
        }
        .sheet(isPresented: $showsRules) { RulesSheet(rules: rules) }
        .sheet(isPresented: $showsExtra) { if case let .sheet(view) = extra?.opens { view } }
    }

    private func tap(_ level: Int) {
        Sound.tap.play()
        if level == saved?.level { onResume() } else if saved != nil { confirmLevel = level } else { onPlay(level) }
    }

    // MARK: - Header and footer

    private var header: some View {
        HStack {
            Label("\(progress.totalStars)", systemImage: "star.fill")
                .foregroundStyle(.yellow)
                .shadow(color: .black.opacity(0.35), radius: 0, y: 1)
                .accessibilityLabel("\(progress.totalStars) stars")
            Spacer()
            if let extra {
                Button {
                    switch extra.opens {
                    case let .level(level): tap(level)
                    case .sheet: Sound.tap.play(); showsExtra = true
                    }
                } label: { Label(extra.title, systemImage: extra.icon) }
                    .tint(.primary)
                Spacer()
            }
            Button { showsRules = true } label: { Label("How to Play", systemImage: "questionmark.circle") }
                .tint(.primary)
        }
        .font(.system(.headline, design: .rounded, weight: .bold))
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let saved {
                Button { onResume() } label: {
                    VStack(spacing: 1) {
                        Label("Resume \(LevelCurve.name(saved.level))", systemImage: "play.fill")
                        Text(saved.summary).font(.caption).opacity(0.9)
                    }
                }
                .buttonStyle(ToyButtonStyle(tint: tint))
            } else {
                Button { onPlay(progress.newest) } label: {
                    Label("Play \(LevelCurve.name(progress.newest))", systemImage: "play.fill")
                }
                .buttonStyle(ToyButtonStyle(tint: tint))
            }
            if canSkip {
                Button("Skip Level \(progress.newest)") { withAnimation { onSkip() } }
                    .buttonStyle(ToyButtonStyle(kind: .plain))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    // MARK: - The path

    /// Where a level sits across the screen, -1...1.
    private func bend(_ level: Int) -> Double { sin(Double(level) * 0.85) }

    private func row(_ level: Int) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let reach = min(w * 0.3, 130)
            let x = { (l: Int) in w / 2 + CGFloat(bend(l)) * reach }
            // Half the way to each neighbor, so rows join up.
            ForEach([1, -1], id: \.self) { step in
                if level + step >= 1 {
                    Path { p in
                        let edge = (x(level) + x(level + step)) / 2
                        p.move(to: CGPoint(x: x(level), y: h / 2))
                        p.addLine(to: CGPoint(x: edge, y: step > 0 ? 0 : h))
                    }
                    .stroke(progress.isOpen(max(level, level + step)) ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary.opacity(0.4)),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round, dash: [1, 17]))
                }
            }
            LevelNode(level: level, tint: tint, stars: progress.stars[level], isNewest: level == progress.newest,
                      isSaved: level == saved?.level) { tap(level) }
                .position(x: x(level), y: h / 2)
        }
    }
}

private struct LevelNode: View {
    let level: Int
    let tint: Color
    let stars: Int?
    let isNewest: Bool
    let isSaved: Bool
    let action: () -> Void

    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isChallenge: Bool { LevelCurve.isChallenge(level) }
    private var isOpen: Bool { stars != nil || isNewest }
    private var color: Color { !isOpen ? Color(.systemGray3) : isChallenge ? .orange : tint }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isNewest {
                    shape(74).fill(color.opacity(0.35)).scaleEffect(pulse ? 1.18 : 0.95)
                }
                shape(62).fill(color.darker(0.35)).offset(y: 5)
                shape(62).fill(LinearGradient(colors: [color.lighter(0.25), color], startPoint: .top, endPoint: .bottom))
                shape(62).stroke(.white.opacity(isOpen ? 0.7 : 0.3), lineWidth: 2)
                VStack(spacing: -1) {
                    if isChallenge { Image(systemName: "flame.fill").font(.system(size: 13)) }
                    Text("\(level)").font(.system(size: isChallenge ? 20 : 24, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 0, y: 1.5)
                if let stars { StarRow(stars: stars, size: 15).offset(y: 35) }
                if isSaved {
                    Image(systemName: "pause.circle.fill").font(.title3).foregroundStyle(.white, color.darker(0.3)).offset(x: 27, y: -24)
                }
            }
            .frame(width: 84, height: 88)
            .contentShape(Rectangle())
        }
        .buttonStyle(NodeStyle())
        .disabled(!isOpen)
        .onAppear {
            guard isNewest, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { pulse = true }
        }
        .accessibilityLabel(LevelCurve.name(level))
        .accessibilityValue(stars.map { $0 == 0 ? "Skipped" : "\($0) star\($0 == 1 ? "" : "s")" } ?? (isNewest ? "Not finished" : "Locked"))
    }

    private func shape(_ side: CGFloat) -> some Shape {
        // A Challenge is a badge, so it stands out by shape too.
        BadgeShape(points: isChallenge ? 14 : 0).size(width: side, height: side).offset(x: (84 - side) / 2, y: (88 - side) / 2)
    }
}

/// Unlike `.plain`, doesn't fade a locked level, so the path stays hidden
/// behind it.
private struct NodeStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// A circle, or a scalloped badge with some points.
private struct BadgeShape: Shape {
    let points: Int

    func path(in rect: CGRect) -> Path {
        guard points > 0 else { return Path(ellipseIn: rect) }
        return starPath(center: CGPoint(x: rect.midX, y: rect.midY), outer: rect.width * 0.56, inner: rect.width * 0.5, points: points)
    }
}

/// Three stars, the first few lit.
struct StarRow: View {
    let stars: Int
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: size * 0.08) {
            ForEach(1...3, id: \.self) { i in
                Image(systemName: "star.fill")
                    .font(.system(size: size, weight: .black))
                    .foregroundStyle(i <= stars ? Color.yellow : Color(.systemGray4))
                    .shadow(color: .black.opacity(0.55), radius: 0.5, y: 1)
                    .offset(y: i == 2 ? size * 0.14 : 0)
            }
        }
    }
}

/// The card at the end of a level: stars landing one by one after a win, or
/// another try after a loss.
struct LevelResultCard: View {
    let tint: Color
    let level: Int
    /// 0 after a loss.
    let stars: Int
    let title: String
    /// Why this many stars, or what went wrong.
    let detail: String
    var canSkip = false
    let onNext: () -> Void
    let onReplay: () -> Void
    let onLevels: () -> Void
    var onSkip: () -> Void = {}

    @State private var landed = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isWin: Bool { stars > 0 }

    var body: some View {
        ToyCard {
            Text(LevelCurve.name(level))
                .font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(.secondary)
            Text(title).font(.system(.largeTitle, design: .rounded, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(1)
            if isWin {
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { i in
                        ZStack {
                            Image(systemName: "star.fill").foregroundStyle(Color(.systemGray4))
                            if i <= landed {
                                Image(systemName: "star.fill")
                                    .foregroundStyle(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom))
                                    .shadow(color: .orange.opacity(0.6), radius: 8)
                                    .transition(reduceMotion ? .opacity : .scale(scale: 2.4).combined(with: .opacity))
                            }
                        }
                        .font(.system(size: i == 2 ? 62 : 48))
                        .offset(y: i == 2 ? -4 : 4)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement()
                .accessibilityLabel("\(stars) of 3 stars")
            }
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom, 4)
            if isWin {
                Button(action: onNext) { Label("Next Level", systemImage: "arrow.up") }.buttonStyle(ToyButtonStyle(tint: tint))
                Button(action: onReplay) { Label("Replay", systemImage: "arrow.counterclockwise") }.buttonStyle(ToyButtonStyle(kind: .plain))
            } else {
                Button(action: onReplay) { Label("Try Again", systemImage: "arrow.counterclockwise") }.buttonStyle(ToyButtonStyle(tint: tint))
                if canSkip {
                    Button(action: onSkip) { Label("Skip Level", systemImage: "forward.fill") }.buttonStyle(ToyButtonStyle(kind: .plain))
                }
            }
            Button(action: onLevels) { Label("Levels", systemImage: "map.fill") }.buttonStyle(ToyButtonStyle(kind: .plain))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.black.opacity(0.35).ignoresSafeArea() }
        .transition(.opacity)
        .task {
            (isWin ? Sound.win : .lose).play()
            guard isWin else { return }
            for i in 1...stars {
                try? await Task.sleep(for: .seconds(i == 1 ? 0.45 : 0.3))
                guard !Task.isCancelled else { return }
                Sound.star.play()
                withAnimation(.spring(duration: 0.35, bounce: 0.45)) { landed = i }
            }
        }
    }
}

#Preview {
    var p = LevelProgress()
    for l in 1...12 { p.win(l, stars: l % 3 + 1) }
    return LevelPathView(tint: .red, progress: p, rules: "", onResume: {}, onPlay: { _ in }, onSkip: {})
}
