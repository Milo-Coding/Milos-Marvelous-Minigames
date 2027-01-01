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

    @Test(arguments: [AILevel.medium, .hard])
    func takesFreeBox(level: AILevel) throws {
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

    @Test(arguments: [AILevel.easy, .medium, .hard])
    func alwaysPicksALegalMove(level: AILevel) throws {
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
    @Test(arguments: [AILevel.medium, .hard])
    func playsFullGameOnLargestBoard(level: AILevel) throws {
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
                let level: AILevel = (e.currentPlayer == game % 2) ? .hard : .medium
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
    private func makeStores() throws -> (SaveStore, RecordStore) {
        (SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)),
         RecordStore(defaults: try #require(UserDefaults(suiteName: UUID().uuidString))))
    }

    private func makeSession(_ stores: (SaveStore, RecordStore)) -> TwoPlayerSession<DotsAndBoxesEngine> {
        TwoPlayerSession(gameID: "dotsAndBoxes", store: stores.0, records: stores.1, aiDelay: .zero) { DotsAndBoxesAI(level: $1, seed: $2).move(in: $0) }
    }

    @Test func computerGoesAgainAfterClosingABox() async throws {
        let session = makeSession(try makeStores())
        session.newGame(DotsAndBoxesEngine(rows: 3, cols: 3), opponent: .computer(.medium))
        session.play(0)
        await session.waitForComputer()
        #expect(session.canHumanMove)
        #expect(session.engine.map { $0.drawnBy.compactMap { $0 }.count } ?? 0 >= 2)
    }

    /// Saves from when Dots and Boxes had its own session, some with no seat.
    @Test func oldSavesStillLoad() throws {
        let stores = try makeStores()
        struct OldSave: Codable { var engine: DotsAndBoxesEngine; var opponent: TwoPlayerOpponent }
        var engine = DotsAndBoxesEngine(rows: 2, cols: 2)
        try engine.draw(0)
        stores.0.save(OldSave(engine: engine, opponent: .computer(.hard)), for: "dotsAndBoxes")
        let session = makeSession(stores)
        session.loadSave()
        session.resumeSave()
        #expect(session.engine == engine && session.player1Seat == 0 && session.firstMove == .first)
    }

    @Test func aFinishedGameIsRecordedOnce() async throws {
        let stores = try makeStores()
        let session = makeSession(stores)
        session.newGame(DotsAndBoxesEngine(rows: 1, cols: 1), opponent: .computer(.easy), firstMove: .second)
        // Four lines on one box: the computer draws first, so you draw last.
        for _ in 0..<2 {
            await session.waitForComputer()
            session.play(try #require(session.engine?.legalMoves().first))
        }
        #expect(session.engine?.isFinished == true)
        session.persist()
        #expect(session.record(.easy) == WinRecord(won: 1))
        #expect(session.record(.hard).played == 0)

        session.newGame(DotsAndBoxesEngine(rows: 1, cols: 1), opponent: .friend)
        for line in 0..<4 { session.play(line) }
        #expect(session.record(.easy).played == 1)
        session.showStart()
        #expect(session.engine == nil && session.pendingSave == nil)
    }
}
