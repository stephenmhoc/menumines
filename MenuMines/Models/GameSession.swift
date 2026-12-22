import Foundation

/// The current status of the game.
enum GameStatus: String, Equatable, Codable {
    case notStarted
    case playing
    case won
    case lost

    var isFinished: Bool { self == .won || self == .lost }
}

/// Direction for keyboard navigation.
enum Direction {
    case up, down, left, right
}

/// A game being played: everything the games share, whichever is on the board.
///
/// This holds the rules for daily puzzles, past days, replays and random boards, the clock, the
/// reset lock, saving, and recording results. A subclass adds a board and what the player can do
/// to it, by overriding what's under "What a game supplies".
@Observable
class GameSession {
    let game: GameKind

    // Settable so that a subclass, or a test, can put a game in any state. Views only read these.
    var status: GameStatus = .notStarted
    var elapsedTime: TimeInterval = 0
    var selectedRow: Int = 0
    var selectedCol: Int = 0
    var dailySeed: Int64
    var puzzleType: PuzzleType
    var isPaused: Bool = false
    /// The current puzzle day, so that anything showing it updates when the day changes.
    private(set) var currentDaySeed: Int64 = seedFromDate(Date())
    /// Goes up when a game ends in play. A status can't say this: it also changes when the
    /// player goes back to a game that finished hours ago, and a loss on the first move goes
    /// from not started straight to lost.
    private(set) var finishedGameCount = 0
    /// What there is to say about the game that last ended here. Nil until one has, and for a
    /// board that was already finished when it was put in place.
    private(set) var outcome: GameOutcome?
    /// Goes up when a past daily's saved progress changes. That lives in UserDefaults, which
    /// views can't observe, so they read it through this.
    private var pastDailyProgressRevision = 0
    /// A random game the player was in the middle of when they went to a past day, so that
    /// Back to Today returns to it. Kept in memory only, like every random game.
    private var parkedRandomGame: (any SessionSnapshot)?

    /// Which days are finished on this Mac.
    let record: DailyRecord
    /// Timer for tracking elapsed game time.
    private let gameTimer = GameTimer()
    /// Handles VoiceOver announcements with debouncing.
    private let announcer = AccessibilityAnnouncer()

    private var savedGames: any SessionSnapshot.Type { game.snapshotType }

    init(game: GameKind, dailySeed: Int64, puzzleType: PuzzleType) {
        self.game = game
        self.dailySeed = dailySeed
        self.puzzleType = puzzleType
        record = DailyRecord(game)
        gameTimer.onTick = { [weak self] elapsed in
            self?.elapsedTime = elapsed
        }
    }

    // MARK: - What a game supplies

    // What has no sensible answer here stops the app if a game forgets it, which its first test
    // finds. A silent default would be saved in someone's results.

    /// The size of the board, for moving round it.
    var boardSize: (rows: Int, cols: Int) {
        fatalError("\(Self.self) must override boardSize")
    }

    /// Puts a new, untouched board in place and clears anything counted about the last one.
    func deal(seed: Int64, type: PuzzleType) {
        fatalError("\(Self.self) must override deal(seed:type:)")
    }

    /// The game on the board, to be saved.
    func makeSnapshot() -> any SessionSnapshot {
        fatalError("\(Self.self) must override makeSnapshot()")
    }

    /// Puts a saved game's board in place. The rest of it (status, clock, day, selection) is done
    /// already. The snapshot is always this game's own `GameKind.snapshotType`.
    func restoreBoard(from snapshot: any SessionSnapshot) {
        fatalError("\(Self.self) must override restoreBoard(from:)")
    }

    /// Makes a freshly dealt board look the way a finished one did, as near as a result can say.
    func finishBoard(from stats: DailyStats) {
        fatalError("\(Self.self) must override finishBoard(from:)")
    }

    /// Marks the player has on the board: flags, or beacons.
    var markCount: Int {
        fatalError("\(Self.self) must override markCount")
    }

    /// Where the keyboard's selection starts on a new board.
    var startingCell: (row: Int, col: Int) { (0, 0) }

    /// What VoiceOver says about the selected cell.
    var selectedCellDescription: String {
        fatalError("\(Self.self) must override selectedCellDescription")
    }

    /// Does what a click on a cell does, or Space or Return on the selected one.
    /// - Parameter marking: Whether the footer's marking mode is on, so that a click marks.
    func activate(row: Int, col: Int, marking: Bool) {
        fatalError("\(Self.self) must override activate(row:col:marking:)")
    }

    /// Puts the player's mark on a cell or takes it off, as a right-click or F does: a flag, or
    /// a note that a cell is ruled out.
    func mark(row: Int, col: Int) {
        fatalError("\(Self.self) must override mark(row:col:)")
    }

    /// Whether there's a move to take back. Not every game lets one be.
    var canUndo: Bool { false }
    func undo() {}

    /// Whether the player can give up and see the solution, in a game that offers it.
    var canShowSolution: Bool { false }
    func showSolution() {}

    /// Text for sharing a finished game, or nil if it isn't finished.
    func shareText(for date: Date? = nil) -> String? {
        fatalError("\(Self.self) must override shareText(for:)")
    }

    /// What VoiceOver says when a game is lost.
    /// - Parameter detail: What the banner says about it, if it says anything.
    func lossAnnouncement(detail: String?) -> String {
        fatalError("\(Self.self) must override lossAnnouncement(detail:)")
    }

    /// The date of the puzzle on the board. A random puzzle's seed isn't a date.
    var puzzleDate: Date {
        puzzleType == .random ? Date() : dateFromSeed(dailySeed) ?? Date()
    }

    // MARK: - Reset lock

    /// Whether continuous play mode is enabled.
    private var isContinuousPlayEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.SettingsKeys.continuousPlay)
    }

    /// Whether reset is allowed.
    /// A daily can't be reset once it's started, whichever day it's from, and once today's is
    /// completed, reset only moves on to a random puzzle if continuous play is enabled.
    var canReset: Bool {
        // The lock exists to stop today's result being rerolled. A replay has no result to
        // protect, so it stays restartable even once today's puzzle is settled.
        if puzzleType == .practice { return true }
        // A past daily is recorded, so once it's started it has to be played out: restarting
        // would be a free retry at a board the player has now seen. Before the first reveal
        // there's nothing to protect, and afterwards a reset replays it unrecorded.
        if puzzleType == .pastDaily { return status != .playing }
        // The board never changes, so restarting the clock on it would let anyone learn the
        // mines and then post a fast time. A daily carried over from an earlier day is locked
        // too: it still counts on its day, and dropping it would leave the day unplayed, free
        // to start again as a recorded past daily on a board the player has now seen.
        if puzzleType == .daily, status == .playing {
            return false
        }
        if record.isTodayComplete {
            return isContinuousPlayEnabled
        }
        return true
    }

    /// What `reset()` would do, whether or not it's allowed right now. Mirrors `reset()`.
    var resetAction: ResetAction {
        switch puzzleType {
        case .practice:
            return .restartReplay
        case .pastDaily:
            return status == .notStarted ? .restartPastDaily : .replayPastDaily
        case .daily, .random:
            if isContinuousPlayEnabled && record.isTodayComplete {
                return .newGame
            }
            // Only today's own board is restarted. Anything else, a random board or a daily
            // carried over from an earlier day and finished since, moves on to today's.
            let isTodaysBoard = puzzleType == .daily && dailySeed == seedFromDate(Date())
            return isTodaysBoard ? .restartToday : .startToday
        }
    }

    /// Whether the board holds a daily started on an earlier day and still under way.
    var isCarriedOverDaily: Bool {
        puzzleType == .daily && status == .playing && dailySeed < currentDaySeed
    }

    // MARK: - Past days

    /// Starts an unrecorded replay of an earlier day's board.
    ///
    /// Nothing about the result is recorded, so a day's result can't be improved by playing
    /// it again. `playPastDay` is what the app calls: it only gets here for a day that
    /// already has a result.
    /// - Parameter seed: The daily seed to replay, in `YYYYMMDD` form.
    func startPractice(seed: Int64) {
        leaveCurrentGame()
        startFresh(seed: seed, type: .practice)
    }

    /// Puts an earlier day's board in the panel, from launch day through yesterday.
    ///
    /// A day with no result is played as a past daily: recorded once, apart from streaks and
    /// on-the-day stats, and picked up where it was left if it was started before. A day that
    /// already has a result, from its own day or from later, is an unrecorded replay.
    ///
    /// Whatever was on the board is saved first, so today's game is there to come back to.
    /// - Parameter seed: The day to play, in `YYYYMMDD` form.
    /// - Returns: Whether that day's board is now in place. False for today, the future and
    ///   anything before launch.
    @discardableResult
    func playPastDay(seed: Int64) -> Bool {
        guard DailyHistory.isPastPuzzleDay(seed, todaySeed: seedFromDate(Date()), launchSeed: game.launchSeed) else { return false }

        let isFinished = status == .won || status == .lost
        if dailySeed == seed {
            // That day's game is already here to be played: a past daily, or a daily carried
            // over from its own day. Starting it again would be a way around the reset lock.
            let isRecordedGame = puzzleType == .pastDaily || puzzleType == .daily
            if isRecordedGame, !isFinished, puzzleType == .pastDaily || status == .playing {
                return true
            }
        }
        // A game finished on this board counts whether or not its result was new to the store.
        let justFinishedThatDay = dailySeed == seed && isFinished && puzzleType != .practice && puzzleType != .random

        leaveCurrentGame()

        if let carriedOver = savedGames.carriedOverDaily(todaySeed: seedFromDate(Date())),
           carriedOver.dailySeed == seed {
            // The player started this day's daily on the day and hasn't finished it. That game
            // is the day's only attempt, so it comes back rather than a fresh past daily that
            // could be used to learn the board. Anything saved under the day's own key is a
            // second attempt that should never have existed, and goes.
            clearPastDailyProgress(seed: seed)
            start(at: .saved(carriedOver))
        } else if justFinishedThatDay || StatsStore.of(game).hasDailyResult(forSeed: seed) {
            // Progress saved here is from before another Mac finished the day.
            clearPastDailyProgress(seed: seed)
            startFresh(seed: seed, type: .practice)
        } else if let saved = savedGames.loadPastDaily(seed: seed) {
            start(at: .saved(saved), as: .pastDaily)
        } else {
            startFresh(seed: seed, type: .pastDaily)
        }
        return true
    }

    /// Leaves a past day and goes back to today's puzzle, exactly as it was left. A past
    /// daily that's under way is kept for the next time its day is picked.
    ///
    /// A random game the player left to visit a past day comes back instead, as long as it
    /// still makes sense: continuous play is on, today's puzzle is done and no daily is under
    /// way. Otherwise today's puzzle comes back as usual.
    func returnToToday() {
        guard puzzleType == .practice || puzzleType == .pastDaily else { return }
        leaveCurrentGame()

        let parked = parkedRandomGame
        parkedRandomGame = nil
        let todaySeed = seedFromDate(Date())
        if let parked, isContinuousPlayEnabled, record.isComplete(forSeed: todaySeed),
           savedGames.carriedOverDaily(todaySeed: todaySeed) == nil {
            start(at: .saved(parked))
        } else {
            start(at: SavedGames(game).today())
        }
    }

    /// Stops the clock and saves the game on the board, before another takes its place. The
    /// player is only visiting the next board, so this one has to be there when they come
    /// back, with its time.
    ///
    /// A random game is never saved to disk, so one under way is held in memory for Back to
    /// Today instead.
    private func leaveCurrentGame() {
        stopTimer()
        announcer.cancelPendingAnnouncement()
        if puzzleType == .random, status == .playing {
            parkedRandomGame = makeSnapshot()
        }
        save()
        // A daily saved here may be one carried over from its day, which the calendar shows.
        pastDailyProgressRevision += 1
    }

    /// The days that picking resumes a game already under way: past dailies started and not
    /// yet finished, and a daily carried over from its own day.
    var pastDailySeedsInProgress: Set<Int64> {
        _ = pastDailyProgressRevision
        var seeds = savedGames.pastDailySeedsInProgress()
        if puzzleType == .pastDaily, status == .playing {
            seeds.insert(dailySeed)
        }
        if let carriedOver = carriedOverDailySeed {
            seeds.insert(carriedOver)
        }
        return seeds
    }

    /// The day of a daily started on that day and still under way, if there is one: on the
    /// board, or waiting in the saved game while the player visits a past day.
    ///
    /// That day isn't missed and isn't unplayed. Picking it puts this game back, and finishing
    /// it counts on its day.
    var carriedOverDailySeed: Int64? {
        _ = pastDailyProgressRevision
        if puzzleType == .daily, status == .playing {
            // A daily on the board is the saved game, so there's nothing else to look at.
            return dailySeed < currentDaySeed ? dailySeed : nil
        }
        return savedGames.carriedOverDaily(todaySeed: currentDaySeed)?.dailySeed
    }

    private func clearPastDailyProgress(seed: Int64) {
        savedGames.clearPastDaily(seed: seed)
        pastDailyProgressRevision += 1
    }

    // MARK: - Reset

    /// Resets the game to a fresh state.
    /// If continuous play is enabled and daily puzzle is complete, starts a random puzzle.
    /// Otherwise resets to today's daily puzzle.
    /// Does nothing if reset is locked.
    func reset() {
        guard canReset else { return }
        stopTimer()
        announcer.cancelPendingAnnouncement()

        // Restarting a replay should restart that board, not drop the player somewhere else.
        if puzzleType == .practice {
            startPractice(seed: dailySeed)
            return
        }

        if puzzleType == .pastDaily {
            if status == .notStarted {
                // It isn't under way, so this only takes the player's marks off.
                startFresh(seed: dailySeed, type: .pastDaily)
            } else {
                // The day has its result. Playing its board again is a replay.
                startPractice(seed: dailySeed)
            }
            return
        }

        if isContinuousPlayEnabled && record.isTodayComplete {
            startFresh(seed: Self.randomPuzzleSeed(), type: .random)
        } else {
            startFresh(seed: seedFromDate(Date()), type: .daily)
        }
        // A fresh board has nothing to restore, and random puzzles are never persisted.
        savedGames.clear()
    }

    /// A seed for a random puzzle. Negative, so it can never be mistaken for a daily seed
    /// (`YYYYMMDD`).
    static func randomPuzzleSeed() -> Int64 {
        -Int64.random(in: 1...Int64.max)
    }

    // MARK: - Putting a board in place

    /// Puts a new, untouched board in place.
    private func startFresh(seed: Int64, type: PuzzleType) {
        dailySeed = seed
        puzzleType = type
        status = .notStarted
        elapsedTime = 0
        outcome = nil
        deal(seed: seed, type: type)
        select(row: startingCell.row, col: startingCell.col)
    }

    /// Puts a game in place: a saved one, a finished day's, or a new one. Nothing times it until
    /// the panel opens.
    /// - Parameter type: The kind of puzzle a saved game is, where that's not up to the snapshot.
    func start(at point: StartingPoint, as type: PuzzleType? = nil) {
        // Or a clock still running would go on to time the board that takes this one's place.
        gameTimer.stop()
        switch point {
        case .fresh(let seed, let type):
            startFresh(seed: seed, type: type)
        case .saved(let snapshot):
            dailySeed = snapshot.dailySeed
            puzzleType = type ?? snapshot.puzzleType
            status = snapshot.status
            elapsedTime = snapshot.elapsedTime
            outcome = nil
            // Through `select`, which turns down a cell that isn't on the board.
            select(row: 0, col: 0)
            select(row: snapshot.selectedRow, col: snapshot.selectedCol)
            restoreBoard(from: snapshot)
        case .finished(let stats):
            startFresh(seed: stats.seed, type: .daily)
            status = stats.won ? .won : .lost
            elapsedTime = stats.elapsedTime
            finishBoard(from: stats)
        }
        isPaused = status == .playing
    }

    // MARK: - Persistence

    /// Saves the current game state to persistent storage.
    /// Saves in-progress and completed daily games so state persists across app restarts,
    /// and a past daily that's under way under its own day's key.
    /// Does not save if game hasn't started yet, or if it's a random puzzle or a replay.
    func save() {
        guard status != .notStarted else { return }

        switch puzzleType {
        case .daily:
            makeSnapshot().save()
        case .pastDaily:
            // Kept only while it's under way. A finished one lives on as its result.
            guard status == .playing else { return }
            makeSnapshot().saveAsPastDaily()
            pastDailyProgressRevision += 1
        case .random, .practice:
            // Random puzzles and replays are discarded when the player moves on.
            return
        }
    }

    /// Saves a game that will be recorded, after every move while it's under way.
    ///
    /// A daily (today's, or one carried over from its day) or a past daily can't be started
    /// over once it's begun, so what's on disk must keep up with the board. If it only caught
    /// up when the panel closed, a crash or a force quit would roll the game back to an older
    /// position with an older clock, or for a daily that had just begun, to a fresh board.
    /// A snapshot is one small JSON value, so this is cheap.
    func saveProgress() {
        guard status == .playing, puzzleType == .daily || puzzleType == .pastDaily else { return }
        // The clock only updates `elapsedTime` once a second, so take it exactly.
        captureElapsedTime()
        save()
    }

    // MARK: - Clock and day

    /// Pauses the timer (e.g., when popover closes).
    func pauseTimer() {
        captureElapsedTime()
        gameTimer.stop()
        if status == .playing {
            isPaused = true
        }
    }

    /// Resumes the timer (e.g., when popover reopens).
    ///
    /// Harmless when the clock is already running: a second call, such as the panel appearing
    /// just after a past day was put on the board, leaves it alone rather than restarting it
    /// from the last displayed second.
    func resumeTimer() {
        guard status == .playing else { return }
        if !gameTimer.isRunning {
            gameTimer.start(from: elapsedTime)
        }
        isPaused = false
    }

    /// Reacts to the puzzle day possibly having changed.
    func dayMayHaveChanged() {
        currentDaySeed = seedFromDate(Date())
        checkForDailyRollover()
    }

    /// Shows a result from another Mac, if today's board hasn't been started here.
    ///
    /// A game already under way carries on, because taking it away mid-move would be worse.
    /// Its result can't change anything: the first result for a day stands, and it isn't
    /// submitted to the leaderboard a second time.
    func adoptSyncedCompletion() {
        // The result can arrive before this Mac has noticed the day it's for.
        dayMayHaveChanged()
        let todaySeed = seedFromDate(Date())
        guard puzzleType == .daily, dailySeed == todaySeed, status != .playing,
              record.isComplete(forSeed: todaySeed) else { return }

        // A game finished here gives way too, if the other Mac finished first. Left on the
        // board, it would be saved again and come back after a relaunch.
        if status != .notStarted, let agreed = record.stats(forSeed: todaySeed),
           agreed.won == (status == .won), agreed.elapsedTime == elapsedTime {
            return
        }
        start(at: SavedGames(game).today())
    }

    /// Checks if we should roll over to today's puzzle and performs the rollover if needed.
    /// Called when the popover appears and when the day changes.
    ///
    /// Rollover happens when:
    /// - The current game is a daily puzzle (not random)
    /// - The current game's seed is from a previous day
    /// - AND the game is not in progress (status != .playing)
    ///
    /// If game is in progress, it continues until completion.
    /// Random puzzles are not date-bound, but should yield to a new daily puzzle
    /// once today's daily is available and incomplete.
    /// A replay or past daily stays until the player leaves it, which is what
    /// `returnToToday` is for.
    func checkForDailyRollover() {
        let todaySeed = seedFromDate(Date())

        switch puzzleType {
        case .practice, .pastDaily:
            return
        case .random:
            guard !record.isComplete(forSeed: todaySeed) else { return }
        case .daily:
            guard dailySeed != todaySeed else { return }
        }

        // A game in progress is left to finish.
        guard status != .playing else { return }

        rolloverToNewDay(seed: todaySeed)
    }

    /// Performs a rollover to a new day's puzzle.
    ///
    /// A daily carried over from its day is never thrown away here. If one is waiting in the
    /// saved game, it's what comes back, because clearing it would make its day playable again
    /// as a fresh, recorded past daily.
    private func rolloverToNewDay(seed: Int64) {
        stopTimer()
        announcer.cancelPendingAnnouncement()
        if let carriedOver = savedGames.carriedOverDaily(todaySeed: seed) {
            start(at: .saved(carriedOver))
            return
        }
        if record.isComplete(forSeed: seed) {
            // Another Mac has already finished it. Dealing it here would be a second go at a
            // day that has its result.
            start(at: SavedGames(game).today())
            return
        }
        startFresh(seed: seed, type: .daily)
        savedGames.clear()
        // Clear daily namespace too since we're starting a new day
        savedGames.withStorageKey(savedGames.dailyNamespace) { savedGames.clear() }
    }

    /// Checks if continuous play was disabled while on a random puzzle.
    /// If so, restores the completed daily puzzle state.
    ///
    /// This handles the scenario where:
    /// 1. User completes daily puzzle with continuous play enabled
    /// 2. User plays random puzzles
    /// 3. User disables continuous play
    /// 4. User should now see their completed daily puzzle (locked)
    func checkContinuousPlaySetting() {
        // Only applies when on a random puzzle with continuous play disabled
        guard puzzleType == .random, !isContinuousPlayEnabled else { return }

        // If daily is complete, restore that state using the coordinator
        guard record.isTodayComplete else { return }

        stopTimer()
        start(at: SavedGames(game).atLaunch())
    }

    // MARK: - Selection

    /// Moves the keyboard selection in the given direction.
    func moveSelection(_ direction: Direction) {
        let oldRow = selectedRow
        let oldCol = selectedCol

        switch direction {
        case .up:
            selectedRow = max(0, selectedRow - 1)
        case .down:
            selectedRow = min(boardSize.rows - 1, selectedRow + 1)
        case .left:
            selectedCol = max(0, selectedCol - 1)
        case .right:
            selectedCol = min(boardSize.cols - 1, selectedCol + 1)
        }

        if selectedRow != oldRow || selectedCol != oldCol {
            announceSelectedCell()
        }
    }

    /// Puts the selection on a cell the player pointed at or moved VoiceOver to, so the
    /// keyboard carries on from where they are.
    func select(row: Int, col: Int) {
        guard row >= 0, row < boardSize.rows, col >= 0, col < boardSize.cols else { return }
        selectedRow = row
        selectedCol = col
    }

    /// Announces the currently selected cell for VoiceOver users.
    /// Debounced to prevent overlapping announcements during rapid navigation.
    func announceSelectedCell() {
        announcer.announceWhenSettled(selectedCellDescription)
    }

    // MARK: - Finishing

    /// Starts the clock and the game, on the player's first move that counts.
    func begin() {
        guard status == .notStarted else { return }
        gameTimer.start(from: elapsedTime)
        status = .playing
    }

    private func stopTimer() {
        captureElapsedTime()
        gameTimer.stop()
        isPaused = false
    }

    /// Takes the exact time, since `elapsedTime` otherwise only moves with the display.
    private func captureElapsedTime() {
        if gameTimer.isRunning {
            elapsedTime = gameTimer.elapsed
        }
    }

    /// Records the result, and submits a daily time if this is the day's first result. If
    /// another Mac already finished today, this game doesn't count and has nothing to submit.
    /// A past daily is recorded apart from on-the-day results, and never submitted.
    ///
    /// Done at once, not on a later turn: the day is already marked as finished, so quitting
    /// in between would lose the result for good, and the streak with it.
    private func recordGameResult(won: Bool) {
        let result = GameResult(
            won: won,
            elapsedTime: elapsedTime,
            dailySeed: dailySeed,
            puzzleType: puzzleType
        )
        // The app only ever plays on the main thread. Tests of the rules alone may not.
        if Thread.isMainThread {
            MainActor.assumeIsolated { recordInStore(result) }
        } else {
            Task { @MainActor in self.recordInStore(result) }
        }
    }

    @MainActor
    private func recordInStore(_ result: GameResult) {
        let store = StatsStore.of(game)
        let previousBest: TimeInterval? = switch result.puzzleType {
        case .daily: store.dailyBestTime
        case .random: store.bestTime
        case .practice, .pastDaily: nil
        }
        guard store.record(result) else { return }

        if result.won, let previousBest {
            // In the seconds the clock shows, so it never claims to beat what looks the same.
            outcome?.isNewBest = result.elapsedTime.wholeSeconds < previousBest.wholeSeconds
        }
        guard result.puzzleType.isRanked else { return }

        // A daily carried over from its day counts on that day, which isn't today's streak.
        if result.dailySeed == seedFromDate(Date()) {
            outcome?.streak = store.currentStreak
        }
        Leaderboard.submitDailyTime(
            game: game,
            elapsedTime: result.elapsedTime,
            puzzleType: result.puzzleType,
            won: result.won,
            seed: result.dailySeed
        )
    }

    /// Handles game completion (win or loss).
    /// For daily puzzles: marks complete, records stats, saves state, and saves to daily namespace.
    /// For random puzzles: records stats only (no daily tracking).
    /// For past dailies: records the day's past-daily result and drops its saved progress.
    /// Today's completion and daily stats are left alone.
    /// Replays record nothing.
    ///
    /// The board should be as it will be left, except that `outcome` is filled in here with how
    /// the win compares with earlier ones.
    func finish(_ outcome: GameOutcome) {
        // Once only, or the result would be recorded again.
        guard !status.isFinished else { return }
        let won = outcome.won
        status = won ? .won : .lost
        self.outcome = outcome
        stopTimer()

        if puzzleType == .pastDaily {
            clearPastDailyProgress(seed: dailySeed)
        }

        if puzzleType == .daily {
            // Only mark daily completion and record daily stats for daily puzzles
            record.complete(with: DailyStats(
                seed: dailySeed, won: won, elapsedTime: elapsedTime, flagCount: markCount
            ))

            // Save to daily namespace for restoration when continuous play is toggled off.
            // This is intentionally a separate save from save() below - the daily namespace
            // preserves the completed board state even when the user plays random puzzles,
            // allowing correct visual restoration when toggling continuous play off.
            makeSnapshot().saveAsFinishedDaily()
        }

        save()
        if puzzleType != .practice {
            recordGameResult(won: won)
        }
        // Last, so that whoever hears it finds everything about the game in place.
        finishedGameCount += 1
    }
}
