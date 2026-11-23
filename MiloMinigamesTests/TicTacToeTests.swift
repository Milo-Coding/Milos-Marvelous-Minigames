import Foundation
import Testing
@testable import MiloMinigames

struct TicTacToeTests {
    typealias Engine = TicTacToeEngine

    @Test func xMovesFirstAndTurnsAlternate() throws {
        var e = Engine()
        #expect(e.currentPlayer == 0)
        try e.apply(4)
        #expect(e.cells[4] == 0)
        #expect(e.currentPlayer == 1)
        #expect(throws: Engine.MoveError.occupied) { try e.apply(4) }
        #expect(throws: Engine.MoveError.outOfRange) { try e.apply(9) }
    }

    @Test func threeInARowWins() throws {
        var e = Engine()
        for m in [0, 3, 1, 4, 2] { try e.apply(m) }
        #expect(e.winner == 0)
        #expect(e.winningLine == [0, 1, 2])
        #expect(e.isFinished)
        #expect(e.legalMoves().isEmpty)
        #expect(throws: Engine.MoveError.gameFinished) { try e.apply(8) }
    }

    @Test func fullBoardWithoutLineIsADraw() throws {
        var e = Engine()
        for m in [0, 1, 2, 4, 3, 5, 7, 6, 8] { try e.apply(m) }
        #expect(e.isFinished)
        #expect(e.winner == nil)
    }

    @Test func mediumTakesWinsAndBlocks() {
        // X at 0,1 and O at 3,4; X to move: wins at 2.
        let win = Engine(cells: [0, 0, nil, 1, 1, nil, nil, nil, nil])
        #expect(TicTacToeAI.move(in: win, level: .medium, seed: 1) == 2)
        // X at 0,1, O at 4; O to move must block at 2.
        let block = Engine(cells: [0, 0, nil, nil, 1, nil, nil, nil, nil])
        #expect(block.currentPlayer == 1)
        #expect(TicTacToeAI.move(in: block, level: .medium, seed: 1) == 2)
    }

    /// Hard never loses, whatever the other side does, moving first or second.
    @Test(arguments: [0, 1])
    func hardNeverLoses(aiSeat: Int) {
        var positions = 0
        func explore(_ e: Engine) {
            if e.isFinished {
                positions += 1
                #expect(e.winner != 1 - aiSeat, "Hard lost: \(e.cells)")
                return
            }
            if e.currentPlayer == aiSeat {
                var next = e
                try! next.apply(TicTacToeAI.move(in: e, level: .hard, seed: UInt64(positions)))
                explore(next)
            } else {
                for m in e.legalMoves() {
                    var next = e
                    try! next.apply(m)
                    explore(next)
                }
            }
        }
        explore(Engine())
        #expect(positions > 0)
    }
}

@MainActor
struct TwoPlayerSessionTests {
    private func tempStore() -> SaveStore {
        SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    private func session(_ store: SaveStore) -> TwoPlayerSession<TicTacToeEngine> {
        TwoPlayerSession(gameID: "ticTacToe", store: store, aiDelay: .zero) { e, level, seed in
            TicTacToeAI.move(in: e, level: level, seed: seed)
        }
    }

    @Test func computerReplies() async {
        let s = session(tempStore())
        s.newGame(TicTacToeEngine(), opponent: .computer(.hard))
        #expect(s.play(4))
        #expect(s.isComputerTurn)
        #expect(!s.play(0))
        await s.waitForComputer()
        #expect(s.engine?.currentPlayer == 0)
        #expect(s.engine?.cells.count { $0 != nil } == 2)
    }

    @Test func computerMovesFirstWhenPlayerOneSitsSecond() async {
        let s = session(tempStore())
        s.newGame(TicTacToeEngine(), opponent: .computer(.easy), firstMove: .second)
        #expect(s.isComputerTurn)
        await s.waitForComputer()
        #expect(s.engine?.cells.count { $0 == 0 } == 1)
        #expect(s.canHumanMove)
        #expect(s.name(ofSeat: 1) == "You")
    }

    @Test func savesAndResumes() async {
        let store = tempStore()
        let s = session(store)
        s.newGame(TicTacToeEngine(), opponent: .friend, firstMove: .random, player1Seat: 1)
        s.play(0)
        let reopened = session(store)
        reopened.loadSave()
        #expect(reopened.pendingSave?.opponent == .friend)
        #expect(reopened.pendingSave?.player1Seat == 1)
        #expect(reopened.pendingSave?.firstMove == .random)
        reopened.resumeSave()
        #expect(reopened.engine?.cells[0] == 0)
        #expect(reopened.newGameNeedsConfirmation)
    }

    @Test func firstMoveChoosesSeats() {
        var rng = SeededGenerator(seed: 7)
        #expect(FirstMove.first.player1Seat(using: &rng) == 0)
        #expect(FirstMove.second.player1Seat(using: &rng) == 1)
        let draws = Set((0..<40).map { _ in FirstMove.random.player1Seat(using: &rng) })
        #expect(draws == [0, 1])
    }

    @Test func finishedGameClearsSave() {
        let store = tempStore()
        let s = session(store)
        s.newGame(TicTacToeEngine(), opponent: .friend)
        for m in [0, 3, 1, 4, 2] { s.play(m) }
        #expect(s.engine?.isFinished == true)
        #expect(!store.hasSave(for: "ticTacToe"))
        #expect(s.resultTitle == "Player 1 Wins!")
    }
}
