import AppKit
@testable import MenuMines

// Shorthand for tests written when Minesweeper was the only game. It's kept out of the app, where
// shared code has to say which game it means, or one game's results could land in another's.

func isDailyPuzzleComplete() -> Bool {
    DailyRecord(.minesweeper).isTodayComplete
}

func isDailyPuzzleComplete(forSeed seed: Int64) -> Bool {
    DailyRecord(.minesweeper).isComplete(forSeed: seed)
}

func markDailyPuzzleComplete(forSeed seed: Int64) {
    DailyRecord(.minesweeper).markComplete(forSeed: seed)
}

func hasStatsBeenRecorded(forSeed seed: Int64) -> Bool {
    DailyRecord(.minesweeper).hasStats(forSeed: seed)
}

@discardableResult
func recordStats(forSeed seed: Int64, won: Bool, elapsedTime: TimeInterval, flagCount: Int) -> Bool {
    DailyRecord(.minesweeper).recordStats(
        DailyStats(seed: seed, won: won, elapsedTime: elapsedTime, flagCount: flagCount)
    )
}

func getStats(forSeed seed: Int64) -> DailyStats? {
    DailyRecord(.minesweeper).stats(forSeed: seed)
}

func adoptAgreedStats(forSeed seed: Int64, won: Bool, elapsedTime: TimeInterval, flagCount: Int) {
    DailyRecord(.minesweeper).adoptAgreedStats(
        DailyStats(seed: seed, won: won, elapsedTime: elapsedTime, flagCount: flagCount)
    )
}

@discardableResult
func markCompleteAndRecordStats(forSeed seed: Int64, won: Bool, elapsedTime: TimeInterval, flagCount: Int) -> Bool {
    DailyRecord(.minesweeper).complete(
        with: DailyStats(seed: seed, won: won, elapsedTime: elapsedTime, flagCount: flagCount)
    )
}

extension StatsStore {
    static var shared: StatsStore { .of(.minesweeper) }
}

extension DailyHistoryCursor {
    init(todaySeed: Int64, selectedSeed: Int64? = nil) {
        self.init(todaySeed: todaySeed, launchSeed: DailyHistory.launchSeed, selectedSeed: selectedSeed)
    }
}

extension DailyHistory {
    static func isPastPuzzleDay(_ seed: Int64, todaySeed: Int64) -> Bool {
        isPastPuzzleDay(seed, todaySeed: todaySeed, launchSeed: launchSeed)
    }

    static func day(
        forSeed seed: Int64,
        todaySeed: Int64,
        onTheDay: [Int64: GameResult],
        later: [Int64: GameResult],
        inProgress: Set<Int64>,
        carriedOver: Int64? = nil
    ) -> Day {
        day(
            forSeed: seed,
            todaySeed: todaySeed,
            launchSeed: launchSeed,
            onTheDay: onTheDay,
            later: later,
            inProgress: inProgress,
            carriedOver: carriedOver
        )
    }
}

typealias GameState = MinesweeperSession

extension GameLibrary {
    /// A library with only this game, as the app was when these tests were written.
    convenience init(_ session: GameSession) {
        self.init(sessions: [session])
    }
}

extension StatusItemController {
    convenience init(gameState: GameState) {
        self.init(library: GameLibrary(gameState))
    }
}

extension StatusIconUpdater {
    convenience init(gameState: GameState, button: NSStatusBarButton) {
        self.init(library: GameLibrary(gameState), button: button)
    }
}

extension AppWindows {
    static func showStats(gameState: GameState, tab: StatsTab? = nil) {
        showStats(library: GameLibrary(gameState), tab: tab)
    }

    static func showDailyHistory(gameState: GameState) {
        showDailyHistory(library: GameLibrary(gameState))
    }

    static func playPastDay(seed: Int64, gameState: GameState) {
        playPastDay(seed: seed, of: .minesweeper, in: GameLibrary(gameState))
    }
}
