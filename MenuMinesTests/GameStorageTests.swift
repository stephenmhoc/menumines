import Foundation
import Testing
@testable import MenuMines

/// Each game's results, saved games and streak are its own.
@Suite("Storage per game", .serialized)
@MainActor
struct GameStorageTests {
    /// Every key UserDefaults has for a game's records, by its stored prefix.
    private func beaconsKeys() -> Set<String> {
        Set(UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("beacons.") })
    }

    private func cleanUp() {
        beaconsKeys().forEach(UserDefaults.standard.removeObject)
    }

    private func result(_ seed: Int64, type: PuzzleType = .daily) -> GameResult {
        GameResult(
            won: true, elapsedTime: 60, dailySeed: seed,
            completedAt: Date(timeIntervalSinceReferenceDate: 1_000), puzzleType: type
        )
    }

    /// The names players' data is already under. A change here loses it.
    @Test("Minesweeper keeps the names it has always used")
    func minesweeperKeysAreFrozen() {
        for name in ["gameResults", "gameSnapshot", "statsResetAt", "dailyStats_20260301", "results.", "past."] {
            #expect(GameKind.minesweeper.storageKey(name) == name)
            #expect(GameKind.beacons.storageKey(name) == "beacons.\(name)")
        }
        #expect(GameKind.allCases.map(\.rawValue) == ["minesweeper", "beacons"])
        #expect(GameKind.minesweeper.launchSeed == 2026_01_31)
        #expect(GameKind.minesweeper.leaderboardID == "com.merimerimeri.MenuMines.daily.time")
    }

    @Test("Finishing a day in one game leaves the other's day open")
    func completionIsPerGame() {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        defer { cleanup(); cleanUp() }
        let today = seedFromDate(Date())

        DailyRecord(.beacons).complete(with: DailyStats(seed: today, won: true, elapsedTime: 50, flagCount: 9))
        #expect(DailyRecord(.beacons).isTodayComplete)
        #expect(!DailyRecord(.minesweeper).isTodayComplete)
        #expect(DailyRecord(.minesweeper).stats(forSeed: today) == nil)
    }

    @Test("Saved games don't replace each other")
    func snapshotsArePerGame() throws {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        defer { cleanup(); cleanUp() }
        let yesterday = seedFromDate(Date().addingTimeInterval(-86_400))

        let snapshot = BeaconsSnapshot(
            board: BeaconsBoard(seed: 1), status: .playing, elapsedTime: 12,
            selectedRow: 0, selectedCol: 0, dailySeed: yesterday, puzzleType: .daily
        )
        snapshot.save()
        #expect(BeaconsSnapshot.carriedOverDaily(todaySeed: seedFromDate(Date())) == snapshot)
        #expect(GameSnapshot.loadAnyDay() == nil)

        var past = snapshot
        past.puzzleType = .pastDaily
        past.saveAsPastDaily()
        #expect(BeaconsSnapshot.pastDailySeedsInProgress() == [yesterday])
        #expect(GameSnapshot.pastDailySeedsInProgress().isEmpty)

        GameSnapshot.clear()
        #expect(BeaconsSnapshot.loadAnyDay() == snapshot)
    }

    /// Earlier versions read every iCloud key that starts with these as Minesweeper's.
    @Test("In iCloud, nothing of another game's looks like Minesweeper's")
    func cloudIsPerGame() {
        cleanUp()
        UserDefaults.standard.removeObject(forKey: "statsResetAt")
        defer { cleanUp() }
        let cloud = InMemoryCloud()
        let store = StatsStore.forTesting(
            .beacons, with: [result(2026_12_22)], pastDailyResults: [result(2026_12_23, type: .pastDaily)]
        )
        DailyResultsCloud(cloud: cloud, stats: store).sync()
        #expect(Set(cloud.allKeys) == ["beacons.results.202612", "beacons.past.202612"])

        let minesweeper = StatsStore.forTesting()
        #expect(!DailyResultsCloud(cloud: cloud, stats: minesweeper).sync())
        #expect(!minesweeper.hasResults)

        // And erasing one game's statistics leaves the other's.
        DailyResultsCloud(cloud: cloud, stats: minesweeper).publishReset(at: Date())
        #expect(Set(cloud.allKeys) == ["beacons.results.202612", "beacons.past.202612", "statsResetAt"])
        let other = StatsStore.forTesting(.beacons)
        DailyResultsCloud(cloud: cloud, stats: other).sync()
        #expect(other.dailyGamesPlayed == 1)
        #expect(other.pastDailyGamesPlayed == 1)
    }

    /// Written out in full, not worked out from the code. These are where players' games are.
    @Test("Minesweeper's data goes under the names every version has used")
    func minesweeperStorageNames() throws {
        let cleanup = setupCleanPersistenceState(continuousPlay: true)
        let defaults = UserDefaults.standard
        let past = Int64(2026_02_03)
        let own = ["dailyStats_20260203", "gameSnapshot.past.20260203"]
        let shared = ["gameResults", "pastDailyResults", "statsResetAt"]
        let before = shared.map { defaults.object(forKey: $0) }
        defer {
            own.forEach(defaults.removeObject)
            for (key, value) in zip(shared, before) { defaults.set(value, forKey: key) }
            cleanup()
        }
        (own + shared).forEach(defaults.removeObject)

        DailyRecord(.minesweeper).complete(with: DailyStats(seed: past, won: true, elapsedTime: 9, flagCount: 12))
        let session = MinesweeperSession(board: Board(dailySeed: past), dailySeed: past)
        session.status = .playing
        let snapshot = session.makeSnapshot()
        snapshot.save()
        snapshot.saveAsFinishedDaily()
        snapshot.saveAsPastDaily()
        for key in ["gameSnapshot", "gameSnapshot.daily", "dailyCompletionSeed", "dailyStatsRecordedSeed"] + own {
            #expect(defaults.object(forKey: key) != nil, "\(key)")
        }

        let cloud = InMemoryCloud()
        let store = StatsStore.forTesting()
        store.record(result(past))
        store.record(result(2026_02_04, type: .pastDaily))
        #expect(defaults.object(forKey: "gameResults") != nil)
        #expect(defaults.object(forKey: "pastDailyResults") != nil)
        DailyResultsCloud(cloud: cloud, stats: store).sync()
        #expect(Set(cloud.allKeys) == ["results.202602", "past.202602"])
        store.reset()
        #expect(defaults.object(forKey: "statsResetAt") != nil)
    }

    @Test("A time agreed between Macs goes to that game's saved board")
    func agreedResultIsPerGame() throws {
        let cleanup = setupCleanPersistenceState(continuousPlay: false)
        defer { cleanup(); cleanUp() }
        cleanUp()
        let today = seedFromDate(Date())
        let stats = DailyStats(seed: today, won: true, elapsedTime: 90, flagCount: 9)
        for game in GameKind.allCases { DailyRecord(game).complete(with: stats) }

        let beacons = BeaconsSession(board: BeaconsBoard(seed: 1))
        beacons.status = .won
        beacons.elapsedTime = 90
        beacons.makeSnapshot().saveAsFinishedDaily()
        let minesweeper = MinesweeperSession(board: Board(dailySeed: today))
        minesweeper.status = .won
        minesweeper.elapsedTime = 90
        minesweeper.makeSnapshot().saveAsFinishedDaily()

        DailyRecord(.beacons).adoptAgreedStats(DailyStats(seed: today, won: true, elapsedTime: 40, flagCount: 9))
        #expect(BeaconsSnapshot.withStorageKey("daily") { BeaconsSnapshot.load()?.elapsedTime } == 40)
        #expect(GameSnapshot.withStorageKey("daily") { GameSnapshot.load()?.elapsedTime } == 90)
        #expect(DailyRecord(.minesweeper).stats(forSeed: today)?.elapsedTime == 90)
    }

    @Test("Naming one game's saved game doesn't move another's")
    func namespacesArePerGame() {
        defer { cleanUp() }
        GameSnapshot.withStorageKey("daily") {
            BeaconsSession(board: BeaconsBoard(seed: 1)).makeSnapshot().save()
        }
        #expect(beaconsKeys() == ["beacons.gameSnapshot"])
    }
}
