import Foundation
import Testing
@testable import MiloMinigames

/// Powerups caught in a cascade (a match that forms on its own after gems
/// fall) must fire just like ones caught by the player's own swap.
struct MatchThreeCascadeTests {
    typealias Engine = MatchThreeEngine
    typealias Gem = MatchThreeEngine.Gem

    /// Every clear step: a row/column clearer or bomb that disappeared took
    /// its whole blast area with it (cells that became a new powerup excepted).
    @Test(arguments: 0..<40)
    func clearedPowerupsAlwaysFire(seed: UInt64) throws {
        var engine = Engine(difficulty: .easy, seed: seed, unlimited: true)
        var rng = SeededGenerator(seed: seed &+ 99)
        for _ in 0..<60 {
            let moves = engine.legalMoves()
            guard let move = moves.randomElement(using: &rng) else { break }
            var previous: [Gem?] = engine.board
            let steps = try engine.applyRecordingSteps(move)
            for step in steps {
                defer { previous = step.board }
                guard step.kind == .clear else { continue }
                for i in previous.indices {
                    guard let gem = previous[i], let special = gem.special, step.board[i] == nil else { continue }
                    // Every cleared powerup is reported as a blast for the UI to show.
                    #expect(step.blasts[i] == special, "seed \(seed): \(special) at \(i) cleared without a blast")
                    guard special != .colorClearer else { continue }
                    for hit in Engine.blast(of: special, at: i, in: previous) {
                        let after = step.board[hit]
                        let becamePowerup = after != nil && after?.special != previous[hit]?.special
                        #expect(after == nil || becamePowerup,
                                "seed \(seed) cascade \(step.cascade): \(special) at \(i) left \(hit) standing")
                    }
                }
            }
        }
    }
}

extension MatchThreeCascadeTests {
    /// Guards the property test above against passing vacuously: across these
    /// seeds, powerups really do get caught in cascades.
    @Test func cascadesDoCatchPowerups() throws {
        var cascadeFires = 0
        for seed in UInt64(0)..<40 {
            var engine = Engine(difficulty: .easy, seed: seed, unlimited: true)
            var rng = SeededGenerator(seed: seed &+ 99)
            for _ in 0..<60 {
                guard let move = engine.legalMoves().randomElement(using: &rng) else { break }
                var previous: [Gem?] = engine.board
                for step in try engine.applyRecordingSteps(move) {
                    defer { previous = step.board }
                    guard step.kind == .clear, step.cascade >= 2 else { continue }
                    cascadeFires += step.blasts.count
                }
            }
        }
        print("cascade powerup fires:", cascadeFires)
        #expect(cascadeFires > 0)
    }
}
