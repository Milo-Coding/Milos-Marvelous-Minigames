import Foundation
import Testing
@testable import MiloMinigames

struct DotsAndBoxesEngineTests {
    typealias Engine = DotsAndBoxesEngine

    @Test func lineCountsMatchBoard() {
        let e = Engine(rows: 3, cols: 4)
        #expect(e.lineCount == 4 * 4 + 3 * 5)
        #expect(e.legalMoves().count == e.lineCount)
        for box in 0..<12 {
            for line in e.lines(ofBox: box) { #expect(e.boxes(touching: line).contains(box)) }
        }
    }

    @Test func turnPassesWithoutCapture() throws {
        var e = Engine(rows: 2, cols: 2)
        #expect(try e.draw(0) == 0)
        #expect(e.currentPlayer == 1)
        #expect(throws: Engine.MoveError.alreadyDrawn) { try e.draw(0) }
        #expect(throws: Engine.MoveError.outOfRange) { try e.draw(e.lineCount) }
    }

    @Test func completingABoxScoresAndGoesAgain() throws {
        var e = Engine(rows: 1, cols: 2)
        let box0 = e.lines(ofBox: 0)
        try e.draw(box0[0]) // P0
        try e.draw(box0[1]) // P1
        try e.draw(box0[2]) // P0
        #expect(e.currentPlayer == 1)
        #expect(try e.draw(box0[3]) == 1) // P1 closes box 0 (its right side is shared)
        #expect(e.owners[0] == 1)
        #expect(e.currentPlayer == 1)
        #expect(e.score(of: 1) == 1)
    }

    @Test func oneLineCanCloseTwoBoxes() throws {
        var e = Engine(rows: 1, cols: 2)
        let middle = e.verticalLine(row: 0, col: 1)
        for line in 0..<e.lineCount where line != middle { try e.draw(line) }
        let player = e.currentPlayer
        #expect(try e.draw(middle) == 2)
        #expect(e.isFinished)
        #expect(e.score(of: player) == 2)
        #expect(e.winner == player)
        #expect(throws: Engine.MoveError.gameFinished) { try e.draw(middle) }
    }

    @Test func nonSquareBoardGeometry() throws {
        let e = Engine(rows: 10, cols: 8)
        #expect(e.lineCount == 11 * 8 + 10 * 9)
        for box in 0..<80 {
            #expect(Set(e.lines(ofBox: box)).count == 4)
            for line in e.lines(ofBox: box) { #expect(e.boxes(touching: line).contains(box)) }
        }
    }

    @Test func fullGameEndsWithAllBoxesOwned() throws {
        var e = Engine(rows: 4, cols: 4)
        for line in 0..<e.lineCount where !e.isFinished { try e.draw(line) }
        #expect(e.isFinished)
        #expect(e.score(of: 0) + e.score(of: 1) == 16)
    }
}

struct DotsAndBoxesAITests {
    typealias Engine = DotsAndBoxesEngine

    /// A 2x2 board where box 0 has three sides drawn and it's player 0's turn.
    private func boardWithFreeBox() throws -> (Engine, Int) {
        var e = Engine(rows: 2, cols: 2)
        let sides = e.lines(ofBox: 0)
        try e.draw(sides[0]); try e.draw(sides[1]); try e.draw(sides[2])
        #expect(e.currentPlayer == 1)
        try e.draw(e.lines(ofBox: 3)[1])
        #expect(e.currentPlayer == 0)
        return (e, sides[3])
    }

    @Test(arguments: [DotsAndBoxesAILevel.medium, .hard])
    func takesFreeBox(level: DotsAndBoxesAILevel) throws {
        let (e, closing) = try boardWithFreeBox()
        for seed in 0..<10 {
            #expect(DotsAndBoxesAI(level: level, seed: UInt64(seed)).move(in: e) == closing)
        }
    }

    @Test func mediumAvoidsGivingBoxesWhenItCan() throws {
        var e = Engine(rows: 3, cols: 3)
        let sides = e.lines(ofBox: 4)
        try e.draw(sides[0]); try e.draw(sides[1])
        for seed in 0..<20 {
            let move = DotsAndBoxesAI(level: .medium, seed: UInt64(seed)).move(in: e)
            #expect(!sides.dropFirst(2).contains(move))
        }
    }

    @Test(arguments: [DotsAndBoxesAILevel.easy, .medium, .hard])
    func alwaysPicksALegalMove(level: DotsAndBoxesAILevel) throws {
        var e = Engine(rows: 3, cols: 3)
        var seed: UInt64 = 0
        while !e.isFinished {
            let m = DotsAndBoxesAI(level: level, seed: seed).move(in: e)
            #expect(e.legalMoves().contains(m))
            try e.draw(m)
            seed += 1
        }
    }

    /// The largest board has more lines than fit in one 64-bit mask.
    @Test(arguments: [DotsAndBoxesAILevel.medium, .hard])
    func playsFullGameOnLargestBoard(level: DotsAndBoxesAILevel) throws {
        var e = Engine(rows: Engine.maxRows, cols: Engine.maxCols)
        #expect(e.lineCount > 64)
        var seed: UInt64 = 0
        while !e.isFinished {
            let m = DotsAndBoxesAI(level: level, seed: seed).move(in: e)
            #expect(e.legalMoves().contains(m))
            try e.draw(m)
            seed += 1
        }
        #expect(e.score(of: 0) + e.score(of: 1) == Engine.maxRows * Engine.maxCols)
    }

    /// On a big board the endgame search still finds the box-winning line.
    @Test func hardSearchWorksPastSixtyFourLines() throws {
        var e = Engine(rows: 6, cols: 7)
        // Draw lines in a fixed order until only a few remain, keeping every
        // move legal; then the hard AI must still return an open line.
        var seed: UInt64 = 0
        while e.legalMoves().count > DotsAndBoxesAI.searchThreshold, !e.isFinished {
            try e.draw(DotsAndBoxesAI(level: .medium, seed: seed).move(in: e))
            seed += 1
        }
        while !e.isFinished {
            let m = DotsAndBoxesAI(level: .hard, seed: seed).move(in: e)
            #expect(e.legalMoves().contains(m))
            try e.draw(m)
            seed += 1
        }
    }

    @Test func hardBeatsMediumMostOfTheTime() throws {
        var hardWins = 0
        for game in 0..<10 {
            var e = Engine(rows: 3, cols: 3)
            var n: UInt64 = 0
            while !e.isFinished {
                let level: DotsAndBoxesAILevel = (e.currentPlayer == game % 2) ? .hard : .medium
                try e.draw(DotsAndBoxesAI(level: level, seed: UInt64(game) * 1000 + n).move(in: e))
                n += 1
            }
            if e.winner == game % 2 { hardWins += 1 }
        }
        #expect(hardWins >= 8)
    }
}

@MainActor
struct DotsAndBoxesGameTests {
    private func tempStore() -> SaveStore {
        SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    @Test func computerReplies() async {
        let game = DotsAndBoxesGame(store: tempStore(), aiDelay: .zero)
        game.newGame(rows: 3, cols: 3, opponent: .computer(.medium))
        game.draw(0)
        #expect(game.isComputerTurn)
        #expect(!game.canHumanMove)
        await game.waitForComputer()
        #expect(game.engine?.currentPlayer == 0)
        #expect(game.engine.map { $0.drawnBy.compactMap { $0 }.count } ?? 0 >= 2)
    }

    @Test func friendModeAlternatesHumans() {
        let game = DotsAndBoxesGame(store: tempStore(), aiDelay: .zero)
        game.newGame(rows: 3, cols: 3, opponent: .friend)
        game.draw(0)
        #expect(!game.isComputerTurn)
        #expect(game.canHumanMove)
        #expect(game.engine?.currentPlayer == 1)
        #expect(game.playerName(1) == "Player 2")
    }

    @Test func savesAndResumes() async {
        let store = tempStore()
        let game = DotsAndBoxesGame(store: store, aiDelay: .zero)
        game.newGame(rows: 4, cols: 4, opponent: .computer(.hard))
        #expect(!game.newGameNeedsConfirmation)
        game.draw(5)
        await game.waitForComputer()
        let played = game.engine

        let reopened = DotsAndBoxesGame(store: store, aiDelay: .zero)
        reopened.loadSave()
        #expect(reopened.pendingSave?.engine == played)
        #expect(reopened.pendingSave?.opponent == .computer(.hard))
        #expect(reopened.newGameNeedsConfirmation)
        reopened.resumeSave()
        #expect(reopened.engine == played)

        reopened.abandon()
        #expect(!store.hasSave(for: DotsAndBoxesGame.gameID))
    }
}

@MainActor
struct DotsAndBoxesFirstMoveTests {
    private func tempStore() -> SaveStore {
        SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    @Test func computerDrawsFirstWhenYouGoSecond() async {
        let game = DotsAndBoxesGame(store: tempStore(), aiDelay: .zero)
        game.newGame(rows: 2, cols: 2, opponent: .computer(.easy), firstMove: .second)
        #expect(game.player1Seat == 1)
        #expect(game.playerName(0) == "Computer")
        await game.waitForComputer()
        #expect(game.engine?.drawnBy.contains(0) == true)
        #expect(game.canHumanMove)
    }

    @Test func oldSavesWithoutFirstMoveStillLoad() throws {
        let store = tempStore()
        struct OldSave: Codable { var engine: DotsAndBoxesEngine; var opponent: DotsAndBoxesOpponent }
        var engine = DotsAndBoxesEngine(rows: 2, cols: 2)
        try engine.draw(0)
        store.save(OldSave(engine: engine, opponent: .friend), for: DotsAndBoxesGame.gameID)
        let game = DotsAndBoxesGame(store: store, aiDelay: .zero)
        game.loadSave()
        game.resumeSave()
        #expect(game.engine == engine)
        #expect(game.player1Seat == 0)
        #expect(game.firstMove == .first)
    }
}
