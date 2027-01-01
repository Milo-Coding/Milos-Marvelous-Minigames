import AVFoundation

/// The shared sound effects, made by `tools/make_sounds.swift`. They obey the
/// silent switch and mix with the player's own music.
enum Sound: String, CaseIterable {
    case tap, whoosh, bump, star, win, lose, buy, pour
    /// The same pop, a step higher each time.
    case pop1, pop2, pop3, pop4, pop5, pop6

    /// A pop for the `n`th success in a row, rising to the sixth.
    static func pop(_ n: Int) -> Sound {
        [.pop1, .pop2, .pop3, .pop4, .pop5, .pop6][min(5, max(0, n - 1))]
    }

    /// The setting's key, for `@AppStorage`. On until the player turns it off.
    static let settingKey = "sound.on"

    @MainActor func play() {
        guard UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true else { return }
        SoundPlayer.shared.play(self)
    }
}

@MainActor
private final class SoundPlayer {
    static let shared = SoundPlayer()
    /// A few players per sound, so quick repeats overlap instead of cutting off.
    private var pools: [Sound: [AVAudioPlayer]] = [:]
    private let voices = 4

    private init() {
        #if os(iOS) // The engine tests run on macOS.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        #endif
    }

    func play(_ sound: Sound) {
        let pool = pools[sound] ?? []
        if let idle = pool.first(where: { !$0.isPlaying }) {
            idle.play()
        } else if pool.count < voices, let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav"),
                  let player = try? AVAudioPlayer(contentsOf: url) {
            pools[sound] = pool + [player]
            player.play()
        }
    }
}
