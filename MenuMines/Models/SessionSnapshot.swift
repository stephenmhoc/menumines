import Foundation

/// A saved game, of any kind. What's here is where saved games are kept and which of them
/// still count; what's in one is up to its game.
///
/// Minesweeper's keys are the ones every version has used, so its saved games carry over.
protocol SessionSnapshot: Codable {
    static var game: GameKind { get }

    var status: GameStatus { get }
    var elapsedTime: TimeInterval { get set }
    var dailySeed: Int64 { get }
    var puzzleType: PuzzleType { get }
    var selectedRow: Int { get }
    var selectedCol: Int { get }
}

/// Which of a game's saved games is meant, for as long as a closure runs. It says which game, so
/// that another game's saved in the meantime goes where it always does.
private enum SnapshotNamespace {
    @TaskLocal static var current: (game: GameKind, name: String)?
}

extension SessionSnapshot {
    private static var baseStorageKey: String { game.storageKey("gameSnapshot") }

    private static var storageKey: String {
        guard let namespace = SnapshotNamespace.current, namespace.game == game, !namespace.name.isEmpty else {
            return baseStorageKey
        }
        return "\(baseStorageKey).\(namespace.name)"
    }

    /// Namespace for preserving completed daily puzzle state when playing random puzzles.
    static var dailyNamespace: String { "daily" }

    /// Executes a closure using a namespaced snapshot storage key.
    static func withStorageKey<T>(_ suffix: String, _ body: () throws -> T) rethrows -> T {
        try SnapshotNamespace.$current.withValue((game, suffix), operation: body)
    }

    /// Saves the snapshot to UserDefaults.
    func save() {
        do {
            let data = try JSONEncoder().encode(self)
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        } catch {
            Telemetry.report(error, area: "persistence", step: "snapshot_save")
        }
    }

    /// Loads a snapshot from UserDefaults if one exists and is for today's puzzle.
    /// - Returns: The snapshot if valid for today, nil otherwise.
    static func load() -> Self? {
        guard let snapshot = loadAnyDay() else { return nil }

        let todaySeed = seedFromDate(Date())
        guard snapshot.dailySeed == todaySeed else {
            clear()
            return nil
        }

        return snapshot
    }

    /// Loads a snapshot from UserDefaults regardless of which day it was saved.
    /// Used for rollover logic where we need to check the previous day's game status.
    /// - Returns: The snapshot if one exists and can be decoded, nil otherwise.
    static func loadAnyDay() -> Self? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }

        do {
            return try JSONDecoder().decode(Self.self, from: data)
        } catch {
            // Snapshot corruption detected - log to Sentry and clear
            Telemetry.report(error, area: "persistence", step: "snapshot_load")
            clear()
            return nil
        }
    }

    /// Clears any stored snapshot.
    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    // MARK: - Finished dailies

    /// Keeps a finished daily apart from the active game, which a random board takes over.
    func saveAsFinishedDaily() {
        Self.withStorageKey(Self.dailyNamespace) { save() }
    }

    /// Brings saved boards for a day into line with the result every Mac agreed on.
    ///
    /// If only the time was different they take the agreed one. If the result was, they show a
    /// game that no longer counts, so they go, and the board is rebuilt from the day's stats.
    static func adoptAgreedResult(_ agreed: DailyStats) {
        func update() {
            guard var snapshot = loadAnyDay(), snapshot.dailySeed == agreed.seed,
                  snapshot.status == .won || snapshot.status == .lost else { return }
            guard (snapshot.status == .won) == agreed.won else { return clear() }
            snapshot.elapsedTime = agreed.elapsedTime
            snapshot.save()
        }
        update()
        withStorageKey(dailyNamespace, update)
    }

    // MARK: - Carried-over dailies

    /// Today's-daily snapshot that is still under way although its day has ended: a daily
    /// started before UTC midnight and not yet finished.
    ///
    /// It is still the player's game for that day, not a past daily. It stays in the active
    /// snapshot, comes back at launch whatever continuous play is set to, can't be reset, and
    /// counts on its day when it's finished. While it's waiting here, picking its day puts it
    /// back on the board, so there's never a second attempt at the same board.
    /// - Parameter todaySeed: Today's seed. Only an earlier day's game counts as carried over.
    static func carriedOverDaily(todaySeed: Int64) -> Self? {
        guard let snapshot = loadAnyDay() else { return nil }
        guard snapshot.puzzleType == .daily, snapshot.status == .playing,
              snapshot.dailySeed < todaySeed else { return nil }
        return snapshot
    }

    // MARK: - Past dailies

    /// Prefix of the namespaces that hold past dailies left in progress, one per day
    /// (`gameSnapshot.past.<seed>`).
    ///
    /// Separate from the active snapshot so that today's game and any number of started past
    /// days can all wait for the player at once, and so that versions that can't decode a
    /// past daily never read one.
    private static var pastDailyNamespacePrefix: String { "past." }

    private static func pastDailyNamespace(forSeed seed: Int64) -> String {
        "\(pastDailyNamespacePrefix)\(seed)"
    }

    /// Saves a past daily that's under way, so it's there when the player picks its day again.
    func saveAsPastDaily() {
        Self.withStorageKey(Self.pastDailyNamespace(forSeed: dailySeed)) { save() }
    }

    /// The past daily left in progress for a day, if there is one.
    static func loadPastDaily(seed: Int64) -> Self? {
        withStorageKey(pastDailyNamespace(forSeed: seed)) {
            guard let snapshot = loadAnyDay() else { return nil }
            // Only a game under way is kept. Anything else under this key isn't one of ours.
            guard snapshot.dailySeed == seed, snapshot.status == .playing else {
                clear()
                return nil
            }
            return snapshot
        }
    }

    /// Forgets a day's saved progress, once it's finished or no longer needed.
    static func clearPastDaily(seed: Int64) {
        withStorageKey(pastDailyNamespace(forSeed: seed)) { clear() }
    }

    /// The days that have a past daily saved in progress.
    static func pastDailySeedsInProgress() -> Set<Int64> {
        let prefix = "\(baseStorageKey).\(pastDailyNamespacePrefix)"
        let seeds = UserDefaults.standard.dictionaryRepresentation().keys.compactMap { key in
            key.hasPrefix(prefix) ? Int64(key.dropFirst(prefix.count)) : nil
        }
        return Set(seeds)
    }
}
