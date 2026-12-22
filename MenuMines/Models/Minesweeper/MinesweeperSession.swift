import Foundation

/// A game of Minesweeper: the board, and what the player does to it.
@Observable
final class MinesweeperSession: GameSession {
    // Settable so that tests can put a game in any state. Views only read these.
    var board: Board
    var flagCount: Int = 0
    /// Count of correctly marked mines at the time of winning (before auto-flagging).
    /// Used for share text to show player's actual skill.
    /// Persisted, because winning auto-flags every mine — recomputing it from a restored
    /// board would always report a perfect 12/12 regardless of how the player actually did.
    var markedMinesAtWin: Int = 0
    /// Cells the player opened themselves, excluding everything a cascade opened for free.
    var clickCount: Int = 0
    /// Chord reveals the player performed.
    var chordCount: Int = 0
    /// Most cells opened by a single action, cascade included.
    var largestOpening: Int = 0
    /// What the player did, in order, for sharing.
    var playLog: [PlayStep] = []

    init(board: Board, dailySeed: Int64 = seedFromDate(Date()), puzzleType: PuzzleType = .daily) {
        self.board = board
        super.init(game: .minesweeper, dailySeed: dailySeed, puzzleType: puzzleType)
    }

    /// The game to open the app with.
    static func restored() -> MinesweeperSession {
        // The board is only there until the next line puts the right one in.
        let session = MinesweeperSession(board: Board(seed: 0))
        session.start(at: SavedGames(.minesweeper).atLaunch())
        return session
    }

    // MARK: - Board in place

    override var boardSize: (rows: Int, cols: Int) { (Board.rows, Board.cols) }

    override func deal(seed: Int64, type: PuzzleType) {
        board = type.usesDailyBoard ? Board(dailySeed: seed) : Board(seed: seed)
        flagCount = 0
        markedMinesAtWin = 0
        clickCount = 0
        chordCount = 0
        largestOpening = 0
        playLog = []
    }

    override func restoreBoard(from snapshot: any SessionSnapshot) {
        guard let snapshot = snapshot as? GameSnapshot else { preconditionFailure("Not a saved game of \(game)") }
        board = snapshot.board
        // The board is the source of truth for its flags.
        flagCount = snapshot.board.flagCount
        if snapshot.flagCount != flagCount {
            Telemetry.warn("Flag count mismatch in snapshot", area: "persistence")
        }
        markedMinesAtWin = snapshot.markedMinesAtWin
        clickCount = snapshot.clickCount
        chordCount = snapshot.chordCount
        largestOpening = snapshot.largestOpening
        playLog = snapshot.playLog
    }

    override func finishBoard(from stats: DailyStats) {
        // A fresh board has no flags, so the stored count is the one to go by.
        flagCount = stats.flagCount
        markedMinesAtWin = stats.won ? stats.flagCount : 0
        if stats.won {
            board.revealAllSafeCells()
            board.flagAllMines()
        } else {
            board.revealAllMines()
        }
    }

    override func makeSnapshot() -> any SessionSnapshot {
        GameSnapshot(
            board: board,
            status: status,
            elapsedTime: elapsedTime,
            flagCount: flagCount,
            selectedRow: selectedRow,
            selectedCol: selectedCol,
            dailySeed: dailySeed,
            puzzleType: puzzleType,
            markedMinesAtWin: markedMinesAtWin,
            clickCount: clickCount,
            chordCount: chordCount,
            largestOpening: largestOpening,
            playLog: playLog
        )
    }

    override var markCount: Int { flagCount }

    /// A day's marked safe cell, so that the first key press can't be a mine. A random board is
    /// safe wherever the player starts.
    override var startingCell: (row: Int, col: Int) {
        puzzleType.usesDailyBoard ? Board.openingCell(forSeed: dailySeed) : (row: 0, col: 0)
    }

    /// The day's safe opening cell, marked for the player until they make their first reveal.
    ///
    /// Daily, past daily and replay boards start fully covered, so this is how a player knows
    /// where to begin without the board being moved for them. Random puzzles have no marked
    /// cell: their first click is made safe instead.
    var startHint: (row: Int, col: Int)? {
        guard puzzleType.usesDailyBoard, status == .notStarted else { return nil }
        let opening = Board.openingCell(forSeed: dailySeed)
        guard case .hidden = board.cells[opening.row][opening.col].state else { return nil }
        return opening
    }

    // MARK: - Sharing

    /// Generates a Wordle-style share text for the completed game.
    /// - Parameter date: The date to use for the header (defaults to the puzzle's own date).
    /// - Returns: The formatted share text, or nil if the game is not complete.
    override func shareText(for date: Date? = nil) -> String? {
        ShareTextGenerator.generate(
            status: status,
            elapsedTime: elapsedTime,
            markedMinesCount: countCorrectlyMarkedMines(),
            play: PlaySummary(
                clickCount: clickCount,
                chordCount: chordCount,
                largestOpening: largestOpening,
                steps: playLog
            ),
            puzzleType: puzzleType,
            date: date ?? puzzleDate
        )
    }

    /// Counts the number of flags placed on actual mines.
    /// For won games, returns the count captured before auto-flagging to reflect player skill.
    private func countCorrectlyMarkedMines() -> Int {
        if status == .won {
            return markedMinesAtWin
        }
        return countFlaggedMines()
    }

    // MARK: - Moves

    /// Reveals a cell. In flag mode it flags one that isn't open yet, and still opens the cells
    /// round a number.
    override func activate(row: Int, col: Int, marking: Bool) {
        guard row >= 0, row < Board.rows, col >= 0, col < Board.cols else { return }
        if marking, !board.cells[row][col].isRevealed {
            toggleFlag(row: row, col: col)
        } else {
            reveal(row: row, col: col)
        }
    }

    override func mark(row: Int, col: Int) {
        toggleFlag(row: row, col: col)
    }

    /// Reveals the cell at the given position.
    /// If the cell is already revealed with a number, performs a chord reveal instead.
    func reveal(row: Int, col: Int) {
        guard status == .notStarted || status == .playing else { return }
        guard row >= 0, row < Board.rows, col >= 0, col < Board.cols else { return }

        if case .revealed(let adjacentMines) = board.cells[row][col].state, adjacentMines > 0 {
            chordReveal(row: row, col: col)
            return
        }

        guard case .hidden = board.cells[row][col].state else { return }

        let position = board
        let isFirstClick = (status == .notStarted)
        if isFirstClick {
            // Daily boards already ship with a safe, marked opening, and must not be
            // touched: clearing an area around the player's click is what made two people
            // playing the same day play different boards. Random puzzles are not compared
            // to anyone, so their first click is always safe and they never need a guess.
            if !puzzleType.usesDailyBoard {
                board.dealForOpening(row: row, col: col, seed: dailySeed)
            }
            begin()
        }

        clickCount += 1
        switch board.reveal(row: row, col: col) {
        case .mine:
            logStep(.open)
            // Before the first reveal the marked cell was there to open.
            finishAsLost(hadSafeMove: isFirstClick ? true : BoardSolver.hasSafeMove(in: position))
        case .safe(let revealed):
            largestOpening = max(largestOpening, revealed)
            logStep(revealed > 1 ? .cascade : .open)
            finishIfWon()
        }

        saveProgress()
    }

    /// Counts the number of flags currently placed on mines.
    private func countFlaggedMines() -> Int {
        var count = 0
        for row in board.cells {
            for cell in row {
                if case .flagged = cell.state, cell.hasMine {
                    count += 1
                }
            }
        }
        return count
    }

    /// Toggles the flag on the cell at the given position.
    /// Flags can go down before the first reveal. They don't start the clock, which only
    /// starts on a reveal.
    func toggleFlag(row: Int, col: Int) {
        guard status == .notStarted || status == .playing else { return }
        guard row >= 0, row < Board.rows, col >= 0, col < Board.cols else { return }

        let previousState = board.cells[row][col].state
        board.toggleFlag(row: row, col: col)
        let newState = board.cells[row][col].state

        // Update flag count
        if case .flagged = newState {
            flagCount += 1
            logStep(.flag)
        } else if case .flagged = previousState {
            if flagCount > 0 {
                flagCount -= 1
            } else {
                // This should never happen in normal operation.
                Telemetry.warn("Attempted to decrement flagCount below zero", area: "game_state")
            }
        }
        saveProgress()
    }

    private func logStep(_ step: PlayStep) {
        guard playLog.count < PlayStep.maximumRecorded else { return }
        playLog.append(step)
    }

    // MARK: - Selected cell

    override var selectedCellDescription: String {
        let state = board.cells[selectedRow][selectedCol]
            .accessibilityStateDescription(isGameLost: status == .lost)
        return String(localized: "announcement_selection_changed \(selectedRow + 1) \(selectedCol + 1) \(state)")
    }

    override func lossAnnouncement(detail: String?) -> String {
        detail.map { String(localized: "announcement_lose_detail \($0)") } ?? String(localized: "announcement_lose")
    }

    /// Reveals the currently selected cell.
    func revealSelected() {
        reveal(row: selectedRow, col: selectedCol)
    }

    /// Toggles the flag on the currently selected cell.
    func toggleFlagSelected() {
        toggleFlag(row: selectedRow, col: selectedCol)
    }

    /// Performs a chord reveal on the cell at the given position.
    func chordReveal(row: Int, col: Int) {
        guard status == .playing else { return }
        guard row >= 0, row < Board.rows, col >= 0, col < Board.cols else { return }

        let position = board
        switch board.chordReveal(row: row, col: col) {
        case .mine:
            chordCount += 1
            logStep(.chord)
            finishAsLost(hadSafeMove: BoardSolver.hasSafeMove(in: position))
        case .safe(let revealed):
            if revealed > 0 {
                chordCount += 1
                largestOpening = max(largestOpening, revealed)
                logStep(.chord)
            }
            finishIfWon()
        }
        saveProgress()
    }

    // MARK: - Finishing

    private func finishAsLost(hadSafeMove: Bool?) {
        board.revealAllMines()
        finish(GameOutcome(won: false, hadSafeMove: hadSafeMove))
    }

    /// Ends the game as a win once every safe cell is open.
    private func finishIfWon() {
        guard checkWinCondition() else { return }
        markedMinesAtWin = countFlaggedMines()
        // The log only holds so many steps, so a full one can't say that there was no flag.
        let isFlagless = !playLog.contains(.flag) && playLog.count < PlayStep.maximumRecorded
        board.flagAllMines()
        flagCount = Board.mineCount
        finish(GameOutcome(won: true, isFlagless: isFlagless))
    }

    private func checkWinCondition() -> Bool {
        for row in board.cells {
            for cell in row where !cell.hasMine {
                guard case .revealed = cell.state else {
                    return false
                }
            }
        }
        return true
    }
}
