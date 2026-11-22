import Foundation

/// A turn-based game engine. Pure Swift: no SwiftUI/UIKit/SpriteKit imports.
/// The engine is authoritative: `apply` must reject illegal moves.
protocol TurnBasedEngine: Codable, Equatable, Sendable {
    associatedtype Move: Codable & Hashable & Sendable
    associatedtype PlayerID: Codable & Hashable & Sendable

    var currentPlayer: PlayerID { get }
    var isFinished: Bool { get }

    func legalMoves() -> [Move]
    mutating func apply(_ move: Move) throws
}

/// Source of moves for one seat. Human, AI, and (later) remote players all
/// conform, so engines never know who is playing.
protocol Player: Sendable {
    associatedtype Engine: TurnBasedEngine
    func chooseMove(in engine: Engine) async -> Engine.Move
}
