import AppKit
import Foundation
import Testing
@testable import MenuMines

/// Bugs found in the December 2026 review, each by what the player would have seen.
@Suite("Review regressions", .serialized)
@MainActor
struct ReviewRegressionTests {
    private func clearStats() {
        StatsStore.shared.reset()
        UserDefaults.standard.removeObject(forKey: "statsResetAt")
    }

    private func daily(_ seed: Int64, time: TimeInterval = 60, won: Bool = true) -> GameResult {
        GameResult(won: won, elapsedTime: time, dailySeed: seed, puzzleType: .daily)
    }

    private func seed(daysFromToday days: Double) -> Int64 {
        seedFromDate(Date().addingTimeInterval(days * 86_400))
    }

    @Test("A day finished while the clock was ahead doesn't stop today from being finished")
    func clockSetAhead() {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        let future = seed(daysFromToday: 40)
        defer {
            cleanup()
            UserDefaults.standard.removeObject(forKey: "dailyStats_\(future)")
        }
        markCompleteAndRecordStats(forSeed: future, won: true, elapsedTime: 50, flagCount: 12)
        #expect(!isDailyPuzzleComplete())

        markCompleteAndRecordStats(forSeed: seed(daysFromToday: 0), won: true, elapsedTime: 50, flagCount: 12)
        #expect(isDailyPuzzleComplete())
    }

    @Test("A result from a day that hasn't come doesn't hide the streak")
    func futureResultAndStreak() {
        defer { UserDefaults.standard.removeObject(forKey: "gameResults") }
        let store = StatsStore.forTesting(with: [
            daily(seed(daysFromToday: 0)), daily(seed(daysFromToday: -1)), daily(seed(daysFromToday: 40))
        ])
        #expect(store.currentStreak == 2)
        #expect(store.dailyCompletionRate == 100)
    }

    @Test("A day another Mac finished isn't dealt again when this one wakes on it")
    func rolloverOntoFinishedDay() throws {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        defer { cleanup() }
        let yesterday = seed(daysFromToday: -1), today = seed(daysFromToday: 0)
        let state = GameState(board: Board(dailySeed: yesterday), dailySeed: yesterday)
        state.status = .won
        markCompleteAndRecordStats(forSeed: today, won: true, elapsedTime: 50, flagCount: 12)

        state.adoptSyncedCompletion()

        #expect(state.dailySeed == today)
        #expect(state.status == .won)
        #expect(state.elapsedTime == 50)
    }

    @Test("When both Macs win, this one's board takes the time that counts")
    func agreedTimeReplacesBoards() {
        let cleanup = setupCleanPersistenceState(continuousPlay: false)
        defer { cleanup(); clearStats() }
        let today = seed(daysFromToday: 0)
        let state = GameState(board: Board(dailySeed: today), dailySeed: today)
        winGame(state)

        let board = state.board
        adoptAgreedStats(forSeed: today, won: true, elapsedTime: 45, flagCount: 12)
        state.adoptSyncedCompletion()

        #expect(state.elapsedTime == 45)
        #expect(state.board == board, "Only the time was different")
        // Closing the panel saves the board again, and mustn't bring the old time back.
        state.save()
        #expect(GameState.restored().status == .won)
        #expect(GameState.restored().elapsedTime == 45)
        #expect(GameState.restored().board == board)
    }

    @Test("When the Macs disagree on who won, the first finish is what's shown")
    func agreedResultReplacesBoard() {
        let cleanup = setupCleanPersistenceState(continuousPlay: false)
        defer { cleanup(); clearStats() }
        let today = seed(daysFromToday: 0)
        let state = GameState(board: Board(dailySeed: today), dailySeed: today)
        winGame(state)

        adoptAgreedStats(forSeed: today, won: false, elapsedTime: 45, flagCount: 0)
        state.adoptSyncedCompletion()
        state.save()

        #expect(state.status == .lost)
        #expect(GameState.restored().status == .lost)
    }

    @Test("A damaged result from iCloud is left out, and a wild time can't crash the clock")
    func implausibleResults() {
        defer { UserDefaults.standard.removeObject(forKey: "gameResults") }
        let store = StatsStore.forTesting()
        #expect(!store.merge(dailyResults: [daily(2026_02_30), daily(2026_03_02, time: -5)]))
        #expect(store.merge(dailyResults: [daily(2026_03_02)]))
        #expect(store.dailyGamesPlayed == 1)

        #expect(TimeInterval(1e20).clockString == "5999:59")
        #expect(TimeInterval.infinity.clockString == "00:00")
        #expect(TimeInterval(-5).clockString == "00:00")
        #expect(!TimeInterval(1e20).spokenDuration.isEmpty)
    }

    @Test("A flag put down before a random board's first click stays, and the count agrees")
    func earlyFlagsSurvive() {
        for seed in Int64(1)...30 {
            let state = GameState(board: Board(seed: -seed), dailySeed: -seed, puzzleType: .random)
            for col in 0..<Board.cols where col != 4 { state.toggleFlag(row: 4, col: col) }
            state.reveal(row: 4, col: 4)
            state.pauseTimer()
            #expect(state.board.flagCount == state.flagCount)
            #expect(state.flagCount == 8)
        }
    }

    @Test("The result is recorded by the time the game says it's over, so quitting can't lose it")
    func resultIsRecordedAtOnce() {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        clearStats()
        defer { cleanup(); clearStats() }
        let today = seed(daysFromToday: 0)
        let state = GameState(board: Board(dailySeed: today), dailySeed: today)
        winGame(state)
        #expect(StatsStore.shared.hasDailyResult(forSeed: today))
    }

    @Test("A finished game from an earlier day doesn't mark today as done on the icon")
    func iconAfterCarriedOverDaily() {
        for status in [GameStatus.won, .lost] {
            #expect(menuBarIconState(
                gameStatus: status, isPaused: false, isDailyComplete: false, isCurrentDay: false
            ) == .incomplete)
        }
        #expect(menuBarIconState(
            gameStatus: .playing, isPaused: true, isDailyComplete: false, isCurrentDay: false
        ) == .paused)
    }

    @Test("The icon follows the game again once its indicators are turned back on")
    func iconSurvivesIndicatorsOff() async throws {
        let key = Constants.SettingsKeys.showMenuBarIndicators
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        UserDefaults.standard.set(false, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key); cleanup() }

        let yesterday = seed(daysFromToday: -1)
        let state = GameState(board: Board(dailySeed: yesterday), dailySeed: yesterday, puzzleType: .practice)
        let button = NSStatusBarButton()
        let updater = StatusIconUpdater(gameState: state, button: button)
        try await Task.sleep(for: .milliseconds(50))
        UserDefaults.standard.set(true, forKey: key)
        try await Task.sleep(for: .milliseconds(50))
        let before = button.accessibilityLabel()

        // Neither of these touches user defaults, which would redraw the icon by itself.
        state.status = .playing
        state.isPaused = true
        try await Task.sleep(for: .milliseconds(100))

        #expect(button.accessibilityLabel() != before)
        withExtendedLifetime(updater) {}
    }

    @Test("The selection starts on the day's safe cell")
    func selectionStartsSafe() {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        defer { cleanup() }
        let state = GameState.restored()
        let opening = Board.openingCell(forSeed: seed(daysFromToday: 0))
        #expect(state.selectedRow == opening.row && state.selectedCol == opening.col)
        state.playPastDay(seed: seed(daysFromToday: -3))
        #expect(!state.board.cells[state.selectedRow][state.selectedCol].hasMine)
    }

    @Test("Standard shortcuts are known by what the keyboard types")
    func shortcutsOnOtherLayouts() {
        // ⌘Q on a French keyboard is on the key a US one has A on, and on a Dvorak one, X.
        for code: UInt16 in [0, 7, 12] {
            #expect(GlobalShortcut(keyCode: code, modifierFlags: .command, key: "Q").isStandardShortcut)
        }
        // A Russian layout types Й there, and its ⌘Q is still ⌘Q.
        #expect(GlobalShortcut(keyCode: 12, modifierFlags: .command, key: "Й").isStandardShortcut)
        // The US Q key types an apostrophe on Dvorak, and ⌘' isn't anyone's.
        #expect(!GlobalShortcut(keyCode: 12, modifierFlags: .command, key: "'").isStandardShortcut)
    }
}

@Suite("Game outcome", .serialized)
@MainActor
struct GameOutcomeTests {
    @Test("Says what's notable about a win, and leaves streaks out when they're hidden")
    func highlights() {
        let win = GameOutcome(won: true, isNewBest: true, isFlagless: true, streak: 12)
        #expect(win.highlights(showsStreak: true) == ["New best time", "Solved without a flag", "12 days in a row"])
        #expect(win.highlights(showsStreak: false) == ["New best time", "Solved without a flag"])
        #expect(GameOutcome(won: true, streak: 1).highlights(showsStreak: true).isEmpty)
        #expect(GameOutcome(won: false).highlights(showsStreak: true).isEmpty)
        #expect(GameOutcome(won: false, hadSafeMove: false).highlights(showsStreak: true)
            == ["Unlucky: no move was safe"])
    }

    @Test("Losing on the first move, with the safe cell marked, wasn't bad luck")
    func firstMoveLoss() throws {
        let seed = seedFromDate(Date().addingTimeInterval(-3 * 86_400))
        let state = GameState(board: Board(dailySeed: seed), dailySeed: seed, puzzleType: .practice)
        let mine = try #require(findMineCell(in: state.board))
        state.reveal(row: mine.row, col: mine.col)
        #expect(state.outcome == GameOutcome(won: false, hadSafeMove: true))
        state.reset()
        #expect(state.outcome == nil)
    }

    @Test("A flagless win says so, and one flag spoils it")
    func flagless() throws {
        let seed = seedFromDate(Date().addingTimeInterval(-3 * 86_400))
        for flags in [false, true] {
            let state = GameState(board: Board(dailySeed: seed), dailySeed: seed, puzzleType: .practice)
            if flags {
                let mine = try #require(findMineCell(in: state.board))
                state.toggleFlag(row: mine.row, col: mine.col)
            }
            winGame(state)
            #expect(state.outcome?.isFlagless == !flags)
        }
    }

    @Test("The announcements join their phrases")
    func announcements() {
        #expect(String(localized: "announcement_win_detail \("41 seconds") \("New best time")")
            == "You won in 41 seconds. New best time.")
        #expect(String(localized: "announcement_lose_detail \("Unlucky: no move was safe")")
            == "Game over. You hit a mine. Unlucky: no move was safe.")
        #expect(String(localized: "intent_streak_dialog \(1)") == "You’ve played the daily puzzle 1 day in a row.")
    }
}
