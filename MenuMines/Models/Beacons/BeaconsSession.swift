import Foundation

/// A game of Beacons: the grid, and what the player does to it.
///
/// Nothing here can lose the game by accident. It ends when it's solved, or when the player asks
/// to see the solution, which counts as a loss. That's also the way out of a puzzle someone
/// can't finish: one under way keeps its place until it's done, so without it the next day's
/// puzzle would never come.
@Observable
final class BeaconsSession: GameSession {
    // Settable so that tests can put a game in any state. Views only read it.
    var board: BeaconsBoard
    /// Earlier grids, latest last, for undo. Kept in memory, for as long as the game is up.
    private var history: [BeaconsBoard] = []
    /// What dragging is putting down, while the player drags.
    private var stroke: BeaconsBoard.Mark?

    init(board: BeaconsBoard, dailySeed: Int64 = seedFromDate(Date()), puzzleType: PuzzleType = .daily) {
        self.board = board
        super.init(game: .beacons, dailySeed: dailySeed, puzzleType: puzzleType)
    }

    /// The game to open the app with.
    static func restored() -> BeaconsSession {
        // The board is only there until the next line puts the right one in.
        let session = BeaconsSession(board: BeaconsBoard(puzzle: .placeholder))
        session.start(at: SavedGames(.beacons).atLaunch())
        return session
    }

    // MARK: - Board in place

    override var boardSize: (rows: Int, cols: Int) { (BeaconsBoard.size, BeaconsBoard.size) }

    override func deal(seed: Int64, type: PuzzleType) {
        board = BeaconsBoard(seed: seed)
        forgetHistory()
    }

    override func makeSnapshot() -> any SessionSnapshot {
        BeaconsSnapshot(
            board: board,
            status: status,
            elapsedTime: elapsedTime,
            selectedRow: selectedRow,
            selectedCol: selectedCol,
            dailySeed: dailySeed,
            puzzleType: puzzleType
        )
    }

    override func restoreBoard(from snapshot: any SessionSnapshot) {
        guard let snapshot = snapshot as? BeaconsSnapshot else { preconditionFailure("Not a saved game of \(game)") }
        board = snapshot.board
        forgetHistory()
    }

    override func finishBoard(from stats: DailyStats) {
        // Solved or shown, a finished board has every beacon in place.
        board.showSolution()
    }

    override var markCount: Int { board.beaconCount }

    // MARK: - Moves

    private var isInPlay: Bool { !status.isFinished }

    /// Places a beacon or takes one off. Rules the cell out instead when `marking` is on.
    override func activate(row: Int, col: Int, marking: Bool) {
        guard BeaconsBoard.contains(row: row, col: col) else { return }
        if marking {
            mark(row: row, col: col)
        } else {
            put(board.mark(row: row, col: col) == .beacon ? .empty : .beacon, row: row, col: col)
        }
    }

    /// Rules a cell out, or takes that back.
    override func mark(row: Int, col: Int) {
        guard BeaconsBoard.contains(row: row, col: col) else { return }
        put(board.mark(row: row, col: col) == .ruledOut ? .empty : .ruledOut, row: row, col: col)
    }

    private func put(_ mark: BeaconsBoard.Mark, row: Int, col: Int) {
        guard isInPlay else { return }
        endDrag()
        remember()
        change(mark, row: row, col: col)
    }

    private func change(_ mark: BeaconsBoard.Mark, row: Int, col: Int) {
        if status == .notStarted {
            begin()
        }
        board.set(mark, row: row, col: col)
        if board.isSolved {
            finishAsSolved()
        } else {
            saveProgress()
        }
    }

    /// A secondary press: rules the cell out, beacon or not, or takes that back. If it's dragged
    /// from there, the cells it goes over get the same, and it's all one step to undo.
    func beginMarking(row: Int, col: Int) {
        guard isInPlay, BeaconsBoard.contains(row: row, col: col) else { return }
        let mark: BeaconsBoard.Mark = board.mark(row: row, col: col) == .ruledOut ? .empty : .ruledOut
        put(mark, row: row, col: col)
        // Taking back a beacon too many can solve the puzzle.
        if isInPlay { stroke = mark }
    }

    /// Rules out cell after cell as the player drags over them, or clears them if the drag began
    /// on one already ruled out. Beacons are left alone: a slip of the hand shouldn't take one.
    /// The whole drag is one step to undo.
    func drag(over row: Int, col: Int) {
        guard isInPlay, BeaconsBoard.contains(row: row, col: col) else { return }
        let current = board.mark(row: row, col: col)
        guard current != .beacon else { return }

        if stroke == nil {
            remember()
        }
        let mark = stroke ?? (current == .ruledOut ? .empty : .ruledOut)
        stroke = mark
        guard current != mark else { return }
        change(mark, row: row, col: col)
    }

    func endDrag() {
        stroke = nil
    }

    /// The panel can close, or the game be switched, with the button still down. That drag is
    /// over, and the next one is a new one to undo.
    override func pauseTimer() {
        endDrag()
        super.pauseTimer()
    }

    private func finishAsSolved() {
        // The same beacons, without the notes that led to them.
        board.showSolution()
        forgetHistory()
        finish(GameOutcome(won: true))
    }

    override var canShowSolution: Bool { status == .playing }

    override func showSolution() {
        guard canShowSolution else { return }
        board.showSolution()
        forgetHistory()
        finish(GameOutcome(won: false))
    }

    // MARK: - Undo

    override var canUndo: Bool { isInPlay && !history.isEmpty }

    override func undo() {
        guard canUndo, let previous = history.popLast() else { return }
        stroke = nil
        board = previous
        saveProgress()
        announcer.announceNow(String(localized: "beacons_announcement_undone"))
    }

    override var canClearBoard: Bool { isInPlay && board.hasMarks }

    /// Takes every mark off, as one step to undo. It isn't a reset: the game goes on, and so
    /// does its clock.
    override func clearBoard() {
        guard canClearBoard else { return }
        endDrag()
        remember()
        board.clear()
        saveProgress()
        announcer.announceNow(String(localized: "beacons_announcement_cleared"))
    }

    private func remember() {
        history.append(board)
    }

    private func forgetHistory() {
        history = []
        stroke = nil
    }

    // MARK: - Words

    override var selectedCellDescription: String {
        board.accessibilityLabel(row: selectedRow, col: selectedCol)
    }

    override func lossAnnouncement(detail: String?) -> String {
        String(localized: "beacons_announcement_solution_shown")
    }

    override func shareText(for date: Date? = nil) -> String? {
        guard status.isFinished else { return nil }
        let time = elapsedTime.clockString
        return [
            shareHeader(for: date ?? puzzleDate),
            status == .won
                ? String(localized: "beacons_share_solved \(time)")
                : String(localized: "beacons_share_shown \(time)")
        ].joined(separator: "\n")
    }

    private func shareHeader(for date: Date) -> String {
        let day = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
        return switch puzzleType {
        case .daily: String(localized: "beacons_share_header \(day)")
        case .pastDaily: String(localized: "beacons_share_header_past_daily \(day)")
        case .practice: String(localized: "beacons_share_header_replay \(day)")
        case .random: String(localized: "beacons_share_header_random")
        }
    }
}

extension BeaconsPuzzle {
    /// Something to hold the place until a real puzzle is dealt.
    static let placeholder = BeaconsPuzzle(
        regions: [Int](repeating: 0, count: cellCount),
        solution: [Int](repeating: 0, count: size)
    )
}

extension BeaconsBoard {
    func accessibilityLabel(row: Int, col: Int) -> String {
        Self.accessibilityLabel(
            row: row,
            col: col,
            region: puzzle.region(row: row, col: col),
            mark: mark(row: row, col: col),
            isRuledOutByBeacon: isClashing(row: row, col: col) || isCovered(row: row, col: col)
        )
    }

    /// A cell in words. The region goes by number, since its colour means nothing to someone who
    /// can't see it.
    static func accessibilityLabel(
        row: Int,
        col: Int,
        region: Int,
        mark: Mark,
        isRuledOutByBeacon: Bool
    ) -> String {
        let state = switch mark {
        case .beacon: String(localized: isRuledOutByBeacon ? "beacons_state_clashing" : "beacons_state_beacon")
        case .ruledOut: String(localized: "beacons_state_ruled_out")
        case .empty: String(localized: isRuledOutByBeacon ? "beacons_state_covered" : "beacons_state_empty")
        }
        return String(localized: "beacons_cell_label \(row + 1) \(col + 1) \(region + 1) \(state)")
    }
}
