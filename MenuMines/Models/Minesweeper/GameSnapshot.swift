import Foundation

/// Snapshot of game state for persistence.
/// Includes all data needed to restore an in-progress or completed game.
struct GameSnapshot: SessionSnapshot {
    static let game = GameKind.minesweeper

    let board: Board
    let status: GameStatus
    var elapsedTime: TimeInterval
    let flagCount: Int
    let selectedRow: Int
    let selectedCol: Int
    let dailySeed: Int64
    let puzzleType: PuzzleType
    let markedMinesAtWin: Int
    let clickCount: Int
    let chordCount: Int
    let largestOpening: Int
    let playLog: [PlayStep]

    /// Coding keys for backward-compatible decoding.
    private enum CodingKeys: String, CodingKey {
        case board, status, elapsedTime, flagCount, selectedRow, selectedCol, dailySeed, puzzleType
        case markedMinesAtWin, clickCount, chordCount, largestOpening, playLog
    }

    /// Custom decoder to provide backward compatibility for existing snapshots written
    /// before `puzzleType` and `markedMinesAtWin` were stored.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        board = try container.decode(Board.self, forKey: .board)
        status = try container.decode(GameStatus.self, forKey: .status)
        elapsedTime = try container.decode(TimeInterval.self, forKey: .elapsedTime)
        flagCount = try container.decode(Int.self, forKey: .flagCount)
        selectedRow = try container.decode(Int.self, forKey: .selectedRow)
        selectedCol = try container.decode(Int.self, forKey: .selectedCol)
        dailySeed = try container.decode(Int64.self, forKey: .dailySeed)
        puzzleType = try container.decodeIfPresent(PuzzleType.self, forKey: .puzzleType) ?? .daily
        markedMinesAtWin = try container.decodeIfPresent(Int.self, forKey: .markedMinesAtWin) ?? 0
        clickCount = try container.decodeIfPresent(Int.self, forKey: .clickCount) ?? 0
        chordCount = try container.decodeIfPresent(Int.self, forKey: .chordCount) ?? 0
        largestOpening = try container.decodeIfPresent(Int.self, forKey: .largestOpening) ?? 0
        playLog = try container.decodeIfPresent([PlayStep].self, forKey: .playLog) ?? []
    }

    init(board: Board, status: GameStatus, elapsedTime: TimeInterval, flagCount: Int,
         selectedRow: Int, selectedCol: Int, dailySeed: Int64, puzzleType: PuzzleType = .daily,
         markedMinesAtWin: Int = 0, clickCount: Int = 0, chordCount: Int = 0, largestOpening: Int = 0,
         playLog: [PlayStep] = []) {
        self.board = board
        self.status = status
        self.elapsedTime = elapsedTime
        self.flagCount = flagCount
        self.selectedRow = selectedRow
        self.selectedCol = selectedCol
        self.dailySeed = dailySeed
        self.puzzleType = puzzleType
        self.markedMinesAtWin = markedMinesAtWin
        self.clickCount = clickCount
        self.chordCount = chordCount
        self.largestOpening = largestOpening
        self.playLog = playLog
    }
}
