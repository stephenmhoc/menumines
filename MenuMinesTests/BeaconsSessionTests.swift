import Foundation
import Testing
@testable import MenuMines

/// Clears what Beacons keeps in user defaults, before a test and after it.
func setupCleanBeaconsState(continuousPlay: Bool = true) -> () -> Void {
    let defaults = UserDefaults.standard
    let setting = Constants.SettingsKeys.continuousPlay
    let before = defaults.object(forKey: setting)
    let clear = {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("beacons.") {
            defaults.removeObject(forKey: key)
        }
        MainActor.assumeIsolated { StatsStore.of(.beacons).reset() }
    }
    clear()
    defaults.set(continuousPlay, forKey: setting)
    return {
        clear()
        defaults.removeObject(forKey: "beacons.statsResetAt")
        if let before {
            defaults.set(before, forKey: setting)
        } else {
            defaults.removeObject(forKey: setting)
        }
    }
}

@Suite("Beacons session", .serialized)
@MainActor
struct BeaconsSessionTests {
    private let today = seedFromDate(Date())

    private func session(seed: Int64? = nil, type: PuzzleType = .daily) -> BeaconsSession {
        BeaconsSession(board: BeaconsBoard(seed: seed ?? today), dailySeed: seed ?? today, puzzleType: type)
    }

    private func solve(_ session: BeaconsSession, leaving left: Int = 0) {
        for (row, col) in session.board.puzzle.solution.enumerated().dropLast(left) {
            session.activate(row: row, col: col, marking: false)
        }
    }

    @Test("A click places a beacon and takes it off; a mark rules out and takes that back")
    func moves() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        let game = session()
        game.activate(row: 0, col: 0, marking: false)
        #expect(game.board.mark(row: 0, col: 0) == .beacon && game.markCount == 1)
        #expect(game.status == .playing, "The first move starts the clock")
        game.activate(row: 0, col: 0, marking: false)
        #expect(game.board.mark(row: 0, col: 0) == .empty)
        game.mark(row: 0, col: 0)
        #expect(game.board.mark(row: 0, col: 0) == .ruledOut)
        game.activate(row: 0, col: 0, marking: true)
        #expect(game.board.mark(row: 0, col: 0) == .empty)
        game.activate(row: 9, col: 0, marking: false)
        game.mark(row: 0, col: -1)
        #expect(game.markCount == 0)
    }

    @Test("Undo takes back one move at a time, and a whole drag at once")
    func undo() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        let game = session()
        #expect(!game.canUndo)
        game.activate(row: 4, col: 4, marking: false)
        for col in 0..<9 { game.drag(over: 4, col: col) }
        game.endDrag()
        #expect(game.board.marks.filter { $0 == .ruledOut }.count == 8)
        #expect(game.board.mark(row: 4, col: 4) == .beacon, "A drag leaves beacons alone")

        // A drag that begins on a ruled-out cell clears them.
        for col in 0..<3 { game.drag(over: 4, col: col) }
        game.endDrag()
        #expect(game.board.marks.filter { $0 == .ruledOut }.count == 5)

        game.undo()
        #expect(game.board.marks.filter { $0 == .ruledOut }.count == 8)
        game.undo()
        #expect(game.board.marks.filter { $0 == .ruledOut }.isEmpty && game.markCount == 1)
        game.undo()
        #expect(game.markCount == 0 && !game.canUndo)
    }

    @Test("Clearing the board takes every mark off in one step to undo, and the game goes on")
    func clearingTheBoard() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        let game = session()
        #expect(!game.canClearBoard, "There's nothing on it yet")
        game.activate(row: 4, col: 4, marking: false)
        game.mark(row: 0, col: 0)
        let marked = game.board
        var said: [String] = []
        game.announcer.post = { said.append($0) }

        game.clearBoard()
        #expect(!game.board.hasMarks && !game.canClearBoard)
        #expect(said == ["Board cleared."])
        #expect(game.status == .playing && !game.canReset, "It isn't a way to start a day's puzzle over")
        let saved = BeaconsSession.restored()
        #expect(saved.status == .playing && !saved.board.hasMarks, "It's saved like any other move")

        game.undo()
        #expect(game.board == marked)
        #expect(said.last == "Undone.")

        game.showSolution()
        #expect(!game.canClearBoard)
        game.clearBoard()
        #expect(game.board.isSolved, "A finished board stays as it is")
    }

    @Test("A drag cut short by the panel closing doesn't run on into the next one")
    func interruptedDrag() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        let game = session()
        game.drag(over: 0, col: 0)
        game.drag(over: 0, col: 1)
        game.pauseTimer()
        game.resumeTimer()
        // Begun on a ruled-out cell, so it clears, as a step of its own.
        game.drag(over: 0, col: 0)
        #expect(game.board.mark(row: 0, col: 0) == .empty)
        game.undo()
        #expect(game.board.mark(row: 0, col: 0) == .ruledOut && game.board.mark(row: 0, col: 1) == .ruledOut)
    }

    @Test("Solving the daily wins it, once, and in Beacons only")
    func solving() {
        let cleanup = setupCleanBeaconsState()
        let minesweeperCleanup = setupCleanPersistenceState(continuousPlay: true)
        defer { minesweeperCleanup(); cleanup() }
        let others = StatsStore.of(.minesweeper).dailyGamesPlayed

        let game = session()
        solve(game, leaving: 1)
        #expect(game.status == .playing)
        solve(game)
        // Going round again takes beacons off, so put them all back.
        solve(game)
        #expect(game.status == .won)
        #expect(game.finishedGameCount == 1)
        #expect(!game.canUndo)
        #expect(StatsStore.of(.beacons).currentStreak == 1)
        #expect(StatsStore.of(.beacons).dailyWins == 1)
        #expect(StatsStore.of(.minesweeper).dailyGamesPlayed == others)
        #expect(DailyRecord(.beacons).isTodayComplete && !DailyRecord(.minesweeper).isTodayComplete)

        // Finished, it stays as it is.
        game.activate(row: 0, col: 0, marking: false)
        game.drag(over: 0, col: 0)
        #expect(game.board.isSolved)
        #expect(BeaconsSession.restored().puzzleType == .random, "Continuous play goes on to a random one")
    }

    @Test("Showing the solution ends the day as a loss")
    func showingTheSolution() {
        let cleanup = setupCleanBeaconsState(continuousPlay: false)
        defer { cleanup() }
        let game = session()
        #expect(!game.canShowSolution, "Not before it's begun")
        game.mark(row: 0, col: 0)
        #expect(!game.canReset, "A day's puzzle can't be started over")
        game.showSolution()
        #expect(game.status == .lost && game.board.isSolved)
        #expect(StatsStore.of(.beacons).dailyGamesPlayed == 1 && StatsStore.of(.beacons).dailyWins == 0)

        let restored = BeaconsSession.restored()
        #expect(restored.status == .lost && restored.board == game.board)
    }

    @Test("A game under way comes back after a relaunch, and with it its marks")
    func relaunch() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        let game = session()
        solve(game, leaving: 5)
        game.mark(row: 8, col: 8)
        game.select(row: 3, col: 7)
        game.save()
        let restored = BeaconsSession.restored()
        #expect(restored.board == game.board)
        #expect(restored.status == .playing && restored.isPaused)
        #expect(restored.selectedRow == 3 && restored.selectedCol == 7)
    }

    @Test("A finished day with no saved board is rebuilt solved")
    func rebuilt() {
        let cleanup = setupCleanBeaconsState(continuousPlay: false)
        defer { cleanup() }
        DailyRecord(.beacons).complete(with: DailyStats(seed: today, won: true, elapsedTime: 61, flagCount: 9))
        let restored = BeaconsSession.restored()
        #expect(restored.status == .won && restored.board.isSolved && restored.elapsedTime == 61)
    }

    @Test("There's nothing to go back to before Beacons came out")
    func launchDay() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        #expect(!session().playPastDay(seed: GameKind.beacons.launchSeed - 1))
    }

    @Test("What's shared says how it went and nothing about where")
    func sharing() {
        let cleanup = setupCleanBeaconsState()
        defer { cleanup() }
        let game = session(seed: 2027_01_05)
        #expect(game.shareText() == nil)
        solve(game)
        game.elapsedTime = 65
        let text = game.shareText() ?? ""
        #expect(text.hasPrefix("MenuMines Beacons · ") && text.hasSuffix("\nSolved in 01:05"))
        #expect(!text.contains("%"))
    }

    @Test("Cells are described in words")
    func descriptions() {
        var board = BeaconsBoard(seed: 7)
        let region = board.puzzle.region(row: 2, col: 3) + 1
        #expect(board.accessibilityLabel(row: 2, col: 3) == "Row 3, Column 4, region \(region), empty")
        board.set(.beacon, row: 2, col: 3)
        #expect(board.accessibilityLabel(row: 2, col: 3).hasSuffix("beacon"))
        #expect(board.accessibilityLabel(row: 2, col: 8).hasSuffix("ruled out by a beacon"))
        board.set(.ruledOut, row: 2, col: 8)
        #expect(board.accessibilityLabel(row: 2, col: 8).hasSuffix("marked as ruled out"))
        board.set(.beacon, row: 2, col: 8)
        #expect(board.accessibilityLabel(row: 2, col: 8).hasSuffix("beacon, breaks a rule"))
    }
}

@Suite("Game library", .serialized)
@MainActor
struct GameLibraryTests {
    @Test("Switching puts one game down as it was and remembers the other")
    func switching() {
        let cleanup = setupCleanBeaconsState()
        let minesweeperCleanup = setupCleanPersistenceState(continuousPlay: true)
        let key = Constants.SettingsKeys.selectedGame
        let before = UserDefaults.standard.object(forKey: key)
        defer {
            UserDefaults.standard.set(before, forKey: key)
            minesweeperCleanup()
            cleanup()
        }
        let today = seedFromDate(Date())
        let mines = MinesweeperSession(board: Board(dailySeed: today))
        let beacons = BeaconsSession(board: BeaconsBoard(seed: today))
        let library = GameLibrary(sessions: [mines, beacons])
        #expect(library.current === mines)

        let opening = Board.openingCell(forSeed: today)
        mines.reveal(row: opening.row, col: opening.col)
        #expect(!mines.isPaused)
        library.select(.beacons)
        #expect(library.current === beacons)
        #expect(mines.isPaused, "Its clock stops")
        #expect(GameSnapshot.loadAnyDay()?.status == .playing)
        #expect(UserDefaults.standard.string(forKey: key) == "beacons")

        library.select(.minesweeper)
        #expect(library.current === mines && mines.status == .playing)
    }

    @Test("A game the library doesn't have can't be switched to")
    func missingGame() {
        let library = GameLibrary(sessions: [BeaconsSession(board: BeaconsBoard(seed: 1))])
        library.select(.minesweeper)
        #expect(library.current.game == .beacons)
        #expect(library.session(for: .minesweeper) == nil)
    }
}
