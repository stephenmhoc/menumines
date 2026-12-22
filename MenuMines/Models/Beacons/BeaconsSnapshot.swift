import Foundation

/// A saved game of Beacons.
struct BeaconsSnapshot: SessionSnapshot, Equatable {
    static let game = GameKind.beacons

    var board: BeaconsBoard
    var status: GameStatus
    var elapsedTime: TimeInterval
    var selectedRow: Int
    var selectedCol: Int
    var dailySeed: Int64
    var puzzleType: PuzzleType
}
