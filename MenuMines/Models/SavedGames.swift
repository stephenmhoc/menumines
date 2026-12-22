import Foundation

/// What to put on a game's board.
enum StartingPoint {
    /// A saved game, as it was left.
    case saved(any SessionSnapshot)
    /// A finished day whose board wasn't saved. The result is all there is to rebuild it from.
    case finished(DailyStats)
    /// A new board.
    case fresh(seed: Int64, type: PuzzleType)
}

/// Decides which of a game's saved games to come back to. Every game follows the same rules.
///
/// - With continuous play on: the daily that's under way (today's, or one carried over from its
///   own day), otherwise a new board.
/// - With it off: exactly what was saved.
struct SavedGames {
    let game: GameKind
    private let record: DailyRecord
    private var todaySeed: Int64 { seedFromDate(Date()) }

    init(_ game: GameKind) {
        self.game = game
        record = DailyRecord(game)
    }

    private var snapshots: any SessionSnapshot.Type { game.snapshotType }

    /// Where the app starts.
    func atLaunch() -> StartingPoint {
        UserDefaults.standard.bool(forKey: Constants.SettingsKeys.continuousPlay) ? inProgressOrNew() : today()
    }

    /// Continuous play is about what comes after the daily. Losing a game to a restart or an
    /// update would also hand the player a fresh clock on a board they've already seen.
    ///
    /// That includes a daily carried over from an earlier day, exactly as with continuous play
    /// off. Dropping it would leave its day unplayed, so it could be started again as a fresh,
    /// recorded past daily: a free retry, and the player's progress gone.
    private func inProgressOrNew() -> StartingPoint {
        if let snapshot = snapshots.loadAnyDay(), snapshot.status == .playing, snapshot.puzzleType == .daily {
            return .saved(snapshot)
        }

        snapshots.clear()
        return record.isComplete(forSeed: todaySeed)
            ? .fresh(seed: GameSession.randomPuzzleSeed(), type: .random)
            : .fresh(seed: todaySeed, type: .daily)
    }

    /// Today's puzzle in whatever state it was left, including finished, or a daily that's been
    /// carried over. Used with continuous play off, to come back from a past day, and to show a
    /// result from another Mac.
    func today() -> StartingPoint {
        if let snapshot = snapshots.loadAnyDay() {
            // A game still under way comes back whichever day it's from.
            if snapshot.dailySeed == todaySeed || snapshot.status == .playing {
                return .saved(snapshot)
            }
            snapshots.clear()
        }

        // Kept apart from the active game, so it's there even after random puzzles.
        let finished = snapshots.withStorageKey(snapshots.dailyNamespace) { snapshots.load() }
        if let finished {
            return .saved(finished)
        }

        // No board, but better than nothing.
        if record.isComplete(forSeed: todaySeed), let stats = record.stats(forSeed: todaySeed) {
            if stats.seed == todaySeed {
                return .finished(stats)
            }
            Telemetry.warn("Stats seed mismatch", area: "persistence")
        }
        return .fresh(seed: todaySeed, type: .daily)
    }
}
