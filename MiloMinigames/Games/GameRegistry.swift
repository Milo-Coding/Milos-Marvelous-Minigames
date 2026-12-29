import Foundation

/// The single place games are registered. Order here is the order in the
/// library. Puzzles and two-player games are mixed in the order they were added.
@MainActor
enum GameRegistry {
    static let all: [any MinigameDescriptor] = [
        SudokuDescriptor(), MatchThreeDescriptor(), DotsAndBoxesDescriptor(),
        TicTacToeDescriptor(), FourInARowDescriptor(), MillsDescriptor(),
        GrillSortDescriptor(), AntArtDescriptor(), JamBusterDescriptor(),
        PaintSortDescriptor(), GridBlastDescriptor(), StackFallDescriptor(),
        SandFallDescriptor(), WordGuessDescriptor(), GateRushDescriptor(),
        BowRiderDescriptor(), IceSurviveDescriptor(), ArenaDraftDescriptor(),
        RushRescueDescriptor(), CatHatchDescriptor(), RollingFortDescriptor(),
        CoinBounceDescriptor(),
    ]
}
