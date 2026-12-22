import Foundation

/// A single day's game stats.
struct DailyStats: Codable, Equatable {
    let seed: Int64
    let won: Bool
    let elapsedTime: TimeInterval
    let flagCount: Int
}

/// Which of a game's daily puzzles are finished on this Mac, and how they went.
///
/// This is what locks a finished day, and what a finished board is rebuilt from when nothing
/// better was saved. Results for statistics are kept by `StatsStore`.
struct DailyRecord {
    let game: GameKind

    init(_ game: GameKind) { self.game = game }

    private var completionKey: String { game.storageKey("dailyCompletionSeed") }
    private var recordedKey: String { game.storageKey("dailyStatsRecordedSeed") }
    private func statsKey(for seed: Int64) -> String { game.storageKey("dailyStats_\(seed)") }

    private var defaults: UserDefaults { .standard }

    // MARK: - Completion

    /// Whether today's puzzle has been finished.
    var isTodayComplete: Bool {
        isComplete(forSeed: seedFromDate(Date()))
    }

    /// Whether a day's puzzle has been finished.
    func isComplete(forSeed seed: Int64) -> Bool {
        let completedSeed = defaults.object(forKey: completionKey) as? Int64 ?? 0
        if completedSeed == seed { return true }
        // The marker only moves forward, so a puzzle finished while the clock was set ahead leaves
        // it on a day that hasn't come. Until then, a day's own record says whether it was played.
        return completedSeed > seed && defaults.data(forKey: statsKey(for: seed)) != nil
    }

    /// Marks a day's puzzle as finished.
    ///
    /// Only moves forward. Finishing a game carried over from yesterday mustn't undo a today that
    /// another Mac already completed.
    func markComplete(forSeed seed: Int64) {
        let current = defaults.object(forKey: completionKey) as? Int64 ?? 0
        guard seed >= current else { return }
        defaults.set(seed, forKey: completionKey)
    }

    // MARK: - Stats

    /// Whether a day's stats have been recorded.
    func hasStats(forSeed seed: Int64) -> Bool {
        let recordedSeed = defaults.object(forKey: recordedKey) as? Int64 ?? 0
        return recordedSeed == seed || defaults.data(forKey: statsKey(for: seed)) != nil
    }

    /// Records a day's stats. Does nothing if it already has some.
    /// - Returns: Whether they were recorded.
    @discardableResult
    func recordStats(_ stats: DailyStats) -> Bool {
        guard !hasStats(forSeed: stats.seed) else { return false }

        do {
            defaults.set(try JSONEncoder().encode(stats), forKey: statsKey(for: stats.seed))
        } catch {
            Telemetry.report(error, area: "persistence", step: "daily_stats_save")
            return false
        }
        defaults.set(stats.seed, forKey: recordedKey)
        return true
    }

    /// A day's stats, if it has any.
    func stats(forSeed seed: Int64) -> DailyStats? {
        guard let data = defaults.data(forKey: statsKey(for: seed)) else { return nil }

        do {
            return try JSONDecoder().decode(DailyStats.self, from: data)
        } catch {
            // This is the fallback the app restores a completed daily from, so a decode failure
            // here looks to the player like their result vanished.
            Telemetry.report(error, area: "persistence", step: "daily_stats_load")
            return nil
        }
    }

    /// Replaces a day's stats with the result every Mac agreed on, and brings this Mac's saved
    /// boards for the day into line with it.
    func adoptAgreedStats(_ agreed: DailyStats) {
        guard let existing = stats(forSeed: agreed.seed) else { return }
        guard existing.won != agreed.won || existing.elapsedTime != agreed.elapsedTime else { return }

        defaults.removeObject(forKey: statsKey(for: agreed.seed))
        defaults.removeObject(forKey: recordedKey)
        recordStats(agreed)
        game.snapshotType.adoptAgreedResult(agreed)
    }

    /// Records a day's stats and marks it finished, together, so that one is never there without
    /// the other.
    /// - Returns: Whether the day is now finished and has stats.
    @discardableResult
    func complete(with stats: DailyStats) -> Bool {
        guard recordStats(stats) || hasStats(forSeed: stats.seed) else { return false }

        markComplete(forSeed: stats.seed)
        return true
    }
}
