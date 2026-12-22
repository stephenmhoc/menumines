import Foundation
import Testing
@testable import MenuMines

@Suite("Import from the App Store version", .serialized)
@MainActor
struct AppStoreImportTests {
    private let keys = ["gameResults", "pastDailyResults", "statsResetAt"]

    private func cleanUp() {
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    private func result(
        _ seed: Int64, type: PuzzleType = .daily, won: Bool = true, at seconds: TimeInterval = 1_000
    ) -> GameResult {
        GameResult(
            won: won, elapsedTime: 60, dailySeed: seed,
            completedAt: Date(timeIntervalSinceReferenceDate: seconds), puzzleType: type
        )
    }

    private func preferences(
        _ results: [GameResult], past: [GameResult] = [], and others: [String: Any] = [:]
    ) throws -> [String: Any] {
        others.merging([
            "gameResults": try JSONEncoder().encode(results),
            "pastDailyResults": try JSONEncoder().encode(past)
        ]) { _, new in new }
    }

    @Test("Opening the app or changing a setting isn't playing, but a game's own data is")
    func playedOrNot() {
        let opened: [String: Any] = [
            "com.menumines.hasLaunched": true, "com.menumines.boardTheme": "forest", "SULastCheckTime": Date()
        ]
        #expect(GameKind.allCases.allSatisfy { !AppStoreImport.hasBeenPlayed($0, in: opened) })
        for key in ["gameSnapshot", "gameSnapshot.past.20260301", "gameResults"] {
            #expect(AppStoreImport.hasBeenPlayed(.minesweeper, in: [key: Data()]), "\(key)")
            #expect(!AppStoreImport.hasBeenPlayed(.beacons, in: [key: Data()]), "\(key)")
            #expect(AppStoreImport.hasBeenPlayed(.beacons, in: ["beacons.\(key)": Data()]), "\(key)")
        }
    }

    @Test("Having tried one game here doesn't keep anything of another's out, nor any settings")
    func isPerGame() {
        let old: [String: Any] = [
            "gameSnapshot": Data(), "gameSnapshot.daily": Data(), "gameResults": Data(),
            "dailyStats_20260301": Data(), "com.menumines.sendCrashReports": false
        ]
        #expect(Set(AppStoreImport.valuesToCopy(from: old, over: ["beacons.gameResults": Data()]).keys) == Set(old.keys))
        // Played here too, so its results are merged instead of copied over the ones here.
        let taken = AppStoreImport.valuesToCopy(from: old, over: ["gameResults": Data()])
        #expect(Set(taken.keys) == ["com.menumines.sendCrashReports"])
    }

    @Test("A version that hasn't been played takes everything but the old version's own bookkeeping")
    func copiesEverything() {
        let old: [String: Any] = [
            "gameResults": Data(), "gameSnapshot": Data(), "gameSnapshot.daily": Data(),
            "gameSnapshot.past.20260301": Data(), "pastDailyResults": Data(), "statsResetAt": Date(),
            "dailyCompletionSeed": 20260301, "dailyStatsRecordedSeed": 20260301, "dailyStats_20260301": Data(),
            "com.menumines.sendCrashReports": false, "com.menumines.boardTheme": "forest"
        ]
        let bookkeeping: [String: Any] = [
            "iCloudHistoryReceived": true, "pendingLeaderboardScore": Data(), "NSWindow Frame Stats": "0 0 1 1",
            "com.menumines.appStoreImportAttempts": 1
        ]
        let taken = AppStoreImport.valuesToCopy(from: old.merging(bookkeeping) { $1 }, over: [:])
        #expect(Set(taken.keys) == Set(old.keys))
        #expect(taken["com.menumines.sendCrashReports"] as? Bool == false)
    }

    @Test("A setting already made here is kept")
    func keepsSettingsMadeHere() {
        let taken = AppStoreImport.valuesToCopy(
            from: ["com.menumines.boardTheme": "forest", "com.menumines.showStreaks": false],
            over: ["com.menumines.boardTheme": "retro"]
        )
        #expect(Set(taken.keys) == ["com.menumines.showStreaks"])
    }

    @Test("A version that has been played gains the results, and each day still has one")
    func mergesResults() throws {
        cleanUp()
        defer { cleanUp() }
        let store = StatsStore.forTesting(with: [
            result(2026_03_03, won: false, at: 3_000), result(2026_03_03, type: .random, at: 3_100)
        ])
        let old = try preferences(
            [
                result(2026_03_01, at: 1_000), result(2026_03_02, at: 2_000), result(2026_03_03, at: 3_500),
                result(2026_03_02, type: .random, at: 2_100)
            ],
            past: [result(2026_02_20, type: .pastDaily, at: 2_200)]
        )
        AppStoreImport.mergeResults(from: old, into: store)

        #expect(store.dailyResultsBySeed.keys.sorted() == [2026_03_01, 2026_03_02, 2026_03_03])
        #expect(store.dailyResultsBySeed[2026_03_03]?.won == false, "The first one finished stands")
        #expect(store.longestStreak == 3)
        #expect(store.gamesPlayed == 5)
        #expect(store.results.map(\.completedAt) == store.results.map(\.completedAt).sorted(by: >))
        #expect(store.pastDailyResultsBySeed.keys.sorted() == [2026_02_20])
    }

    @Test("Erasing this version's statistics earlier doesn't keep the other's out")
    func ignoresEarlierReset() throws {
        cleanUp()
        defer { cleanUp() }
        let store = StatsStore.forTesting()
        store.reset()
        AppStoreImport.mergeResults(
            from: try preferences([result(2026_03_01), result(2026_03_01, type: .random)]), into: store
        )
        #expect(store.gamesPlayed == 2)
        #expect(store.resetAt == nil)
    }

    private func snapshot(_ seed: Int64, _ status: GameStatus = .playing, type: PuzzleType = .daily) throws -> Data {
        try JSONEncoder().encode(BeaconsSnapshot(
            board: BeaconsBoard(seed: seed), status: status, elapsedTime: 12,
            selectedRow: 0, selectedCol: 0, dailySeed: seed, puzzleType: type
        ))
    }

    @Test("Unfinished dailies come along, so their days can't be started over")
    func bringsGamesUnderWay() throws {
        let old: [String: Any] = [
            "beacons.gameSnapshot": try snapshot(2026_12_24),
            "beacons.gameSnapshot.past.20261222": try snapshot(2026_12_22, type: .pastDaily),
            "beacons.gameSnapshot.daily": try snapshot(2026_12_23, .won)
        ]
        // A finished game here makes way: its board is kept under another name.
        let current: [String: Any] = ["beacons.gameSnapshot": try snapshot(2026_12_25, .won)]
        let taken = AppStoreImport.valuesToCopy(from: old, over: current)
        #expect(Set(taken.keys) == ["beacons.gameSnapshot", "beacons.gameSnapshot.past.20261222"])
    }

    @Test("A game here is never replaced, and a day finished or under way here isn't brought back")
    func keepsGamesHere() throws {
        let old: [String: Any] = [
            "beacons.gameSnapshot": try snapshot(2026_12_24),
            "beacons.gameSnapshot.past.20261222": try snapshot(2026_12_22, type: .pastDaily),
            "beacons.gameSnapshot.past.20261223": try snapshot(2026_12_23, type: .pastDaily),
            "beacons.gameSnapshot.past.20261225": try snapshot(2026_12_25, type: .pastDaily)
        ]
        let current: [String: Any] = [
            "beacons.gameSnapshot": try snapshot(2026_12_25),
            "beacons.gameResults": try JSONEncoder().encode([result(2026_12_22)]),
            "beacons.pastDailyResults": try JSONEncoder().encode([result(2026_12_23, type: .pastDaily)])
        ]
        #expect(AppStoreImport.valuesToCopy(from: old, over: current).isEmpty)
        // Nor does a random game's seed count as its day having been played.
        let random = ["beacons.gameResults": try JSONEncoder().encode([result(2026_12_24, type: .random)])]
        #expect(AppStoreImport.valuesToCopy(from: old, over: random)["beacons.gameSnapshot"] != nil)
    }

    @Test("Damaged or missing results change nothing")
    func ignoresDamage() {
        cleanUp()
        defer { cleanUp() }
        let store = StatsStore.forTesting(with: [result(2026_03_01)])
        AppStoreImport.mergeResults(from: ["gameResults": Data("no".utf8), "pastDailyResults": 3], into: store)
        AppStoreImport.mergeResults(from: [:], into: store)
        #expect(store.gamesPlayed == 1)
    }
}
