import SwiftUI

/// The chunky button every game's menus and cards share: a solid slab that
/// sinks when pressed.
struct ToyButtonStyle: ButtonStyle {
    enum Kind { case main, plain }
    var tint: Color = .accentColor
    var kind: Kind = .main
    var inset: CGFloat = 16
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        let depth: CGFloat = kind == .main ? 5 : 3
        let sunk: CGFloat = configuration.isPressed ? depth - 1 : 0
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .bold))
            .foregroundStyle(kind == .main ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .shadow(color: .black.opacity(kind == .main ? 0.25 : 0), radius: 0, y: 1)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, inset)
            .background {
                if kind == .main {
                    shape.fill(LinearGradient(colors: [tint.lighter(0.12), tint.darker(0.06)], startPoint: .top, endPoint: .bottom))
                } else {
                    shape.fill(Color(.tertiarySystemBackground))
                    shape.strokeBorder(.primary.opacity(0.1))
                }
            }
            .offset(y: sunk)
            .background { shape.fill(kind == .main ? tint.darker(0.35) : Color(.systemGray4)).offset(y: depth) }
            .padding(.bottom, depth)
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(shape)
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { Sound.tap.play() } }
    }
}

/// A chunky key on a control panel: lit in its color when it can be pressed.
struct KeyButtonStyle: ButtonStyle {
    let isLit: Bool
    var tint = Color(red: 0.16, green: 0.5, blue: 0.88)

    func makeBody(configuration: Configuration) -> some View {
        let face = isLit ? tint : Color(red: 0.27, green: 0.29, blue: 0.37)
        let shape = RoundedRectangle(cornerRadius: 14), depth: CGFloat = 4, pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(.white.opacity(isLit ? 1 : 0.65))
            .background { shape.fill(LinearGradient(colors: [face.lighter(0.18), face], startPoint: .top, endPoint: .bottom)) }
            .overlay { shape.strokeBorder(.white.opacity(isLit ? 0.4 : 0.12), lineWidth: 1.5) }
            .offset(y: pressed ? depth : 0)
            .padding(.bottom, depth)
            .background { shape.fill(face.darker(0.5)).padding(.top, depth) }
            .contentShape(Rectangle())
    }
}

/// The card that Pause menus and results sit on.
struct ToyCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 12) { content }
            .padding(24)
            .frame(maxWidth: 340)
            .background {
                // The shadow belongs to the card alone, not to what's on it.
                RoundedRectangle(cornerRadius: 28).fill(Color(.secondarySystemBackground))
                    .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
            }
            .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.primary.opacity(0.08)) }
            .padding(24)
            .accessibilityAddTraits(.isModal)
    }
}

/// The on/off button for every game's sounds.
struct SoundButton: View {
    @AppStorage(Sound.settingKey) private var isOn = true

    var body: some View {
        Button { isOn.toggle(); Sound.tap.play() } label: {
            Label(isOn ? "Sound On" : "Sound Off", systemImage: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

/// The on/off button for Colorblind Mode, in every game that has Marks.
struct ColorblindButton: View {
    @AppStorage(ColorMark.settingKey) private var isOn = ColorMark.isOnByDefault

    var body: some View {
        Button { isOn.toggle(); Sound.tap.play() } label: {
            Label(isOn ? "Colorblind Mode On" : "Colorblind Mode Off", systemImage: isOn ? "eye.fill" : "eye")
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

/// The toolbar button that opens the Pause menu.
struct PauseButton: View {
    let action: () -> Void
    var body: some View {
        Button("Pause", systemImage: "pause.fill") { withAnimation { action() } }
    }
}

/// The Pause menu, the same in every game. It covers the game, so a paused
/// board can't be studied.
struct PauseMenu: View {
    var tint: Color = .accentColor
    /// Where the game stands, e.g. "Level 12 · 3 hearts".
    let summary: String
    let rules: String
    let onResume: () -> Void
    var onRestart: (() -> Void)?
    /// Set when restarting throws away a run rather than replaying a board.
    var restartLosesRun = false
    /// Games that tell things apart by color offer Colorblind Mode.
    var hasColorMarks = false
    /// Level games: back to the level path.
    var onLevels: (() -> Void)?
    /// Level games: past this level, once that's allowed.
    var onSkip: (() -> Void)?

    @State private var showsRules = false
    @State private var confirmsRestart = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.06)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView {
                ToyCard {
                    Text("Paused").font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    Text(summary).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom, 4)
                    Button { withAnimation { onResume() } } label: { Label("Resume", systemImage: "play.fill") }
                        .buttonStyle(ToyButtonStyle(tint: tint))
                    Group {
                        if let onRestart {
                            Button { if restartLosesRun { confirmsRestart = true } else { withAnimation { onRestart() } } } label: {
                                Label("Restart", systemImage: "arrow.counterclockwise")
                            }
                        }
                        if let onLevels {
                            Button { withAnimation { onLevels() } } label: { Label("Levels", systemImage: "map.fill") }
                        }
                        if let onSkip {
                            Button { withAnimation { onSkip() } } label: { Label("Skip Level", systemImage: "forward.fill") }
                        }
                        SoundButton()
                        if hasColorMarks { ColorblindButton() }
                        Button { showsRules = true } label: { Label("How to Play", systemImage: "questionmark.circle") }
                        Button { dismiss() } label: { Label("Quit to Library", systemImage: "square.grid.2x2.fill") }
                    }
                    .buttonStyle(ToyButtonStyle(kind: .plain))
                }
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .transition(.opacity)
        .alert("Restart?", isPresented: $confirmsRestart) {
            Button("Restart", role: .destructive) { withAnimation { onRestart?() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This game's progress will be lost.")
        }
        .sheet(isPresented: $showsRules) { RulesSheet(rules: rules) }
    }
}

extension View {
    /// Adds the Pause button and menu to a turn-based game, which has no clock
    /// to stop.
    func pauseMenu(isPaused: Binding<Bool>, canPause: Bool, tint: Color, summary: String, rules: String,
                   onRestart: @escaping () -> Void, restartLosesRun: Bool = false) -> some View {
        accessibilityHidden(isPaused.wrappedValue && canPause)
            .overlay {
                if isPaused.wrappedValue && canPause {
                    PauseMenu(tint: tint, summary: summary, rules: rules, onResume: { isPaused.wrappedValue = false },
                              onRestart: { isPaused.wrappedValue = false; onRestart() }, restartLosesRun: restartLosesRun)
                }
            }
            .toolbar {
                if canPause && !isPaused.wrappedValue { PauseButton { isPaused.wrappedValue = true } }
            }
    }
}

struct RulesSheet: View {
    let rules: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(rules).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("How to Play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
