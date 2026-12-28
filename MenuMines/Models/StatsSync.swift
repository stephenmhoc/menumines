import Foundation

/// The parts of `NSUbiquitousKeyValueStore` that syncing uses, so the rules can be tested.
protocol CloudKeyValueStoring: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    func double(forKey key: String) -> Double
    func set(_ value: Double, forKey key: String)
    func removeObject(forKey key: String)
    var allKeys: [String] { get }
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudKeyValueStoring {
    var allKeys: [String] { Array(dictionaryRepresentation.keys) }
}

/// Reconciles this Mac's daily results with the copy in a player's iCloud.
///
/// On-the-day results and past-daily results are kept under separate keys, as they are on
/// the Mac, so that a version from before past dailies reads only what it understands and
/// can't count a day played later toward a streak.
///
/// Results are stored one key per month. A whole-history value would let a Mac that hadn't
/// finished downloading replace everything with the one day it knew about, and it would pass
/// the store's 64KB-per-value ceiling in under two years. One key per day would run into the
/// store's limit of 1024 keys in under three. At worst a month's key is overwritten by a Mac
/// that knows less, and any Mac that knows more repairs it the next time it syncs.
///
/// Every operation merges first and writes only what differs, so syncing is idempotent and
/// Macs converge whatever order they run in.
@MainActor
struct DailyResultsCloud {
    /// Written by versions before results moved to monthly keys. Read so that history comes
    /// across, and never written, because that's the key an older copy would overwrite.
    static let legacyKey = "dailyResults"
    static let monthKeyPrefix = "results."
    /// Past-daily results, one key per month of puzzle days, like `monthKeyPrefix`.
    static let pastMonthKeyPrefix = "past."
    static let resetKey = "statsResetAt"
    /// 2026-12-28, when the direct download began to sync. A reset from before then was made in
    /// the App Store version. It said nothing about results played here, which were never in
    /// iCloud, so obeying it would erase the only copy.
    static let firstSharedReset = Date(timeIntervalSinceReferenceDate: 820_108_800)

    let cloud: CloudKeyValueStoring
    let stats: StatsStore

    private var monthPrefix: String { stats.game.storageKey(Self.monthKeyPrefix) }
    private var pastMonthPrefix: String { stats.game.storageKey(Self.pastMonthKeyPrefix) }
    private var resetKey: String { stats.game.storageKey(Self.resetKey) }
    /// Only Minesweeper was around to write it.
    private var legacyKeys: [String] { stats.game == .minesweeper ? [Self.legacyKey] : [] }

    /// Merges the cloud into this Mac, then publishes whatever the cloud is missing.
    /// - Returns: Whether anything on this Mac changed.
    @discardableResult
    func sync() -> Bool {
        let changed = pull()
        publish()
        return changed
    }

    /// Merges the cloud into this Mac without writing anything back.
    /// - Returns: Whether anything on this Mac changed.
    @discardableResult
    func pull() -> Bool {
        var changed = false

        let resetAt = Date(timeIntervalSinceReferenceDate: cloud.double(forKey: resetKey))
        if resetAt >= Self.firstSharedReset {
            changed = stats.applyReset(at: resetAt)
        }

        let remote = (cloud.allKeys.filter { $0.hasPrefix(monthPrefix) } + legacyKeys)
            .compactMap { cloud.data(forKey: $0) }
            .flatMap(decode)

        if stats.merge(dailyResults: remote) {
            changed = true
        }

        let remotePast = cloud.allKeys.filter { $0.hasPrefix(pastMonthPrefix) }
            .compactMap { cloud.data(forKey: $0) }
            .flatMap(decode)

        return stats.merge(pastDailyResults: remotePast) || changed
    }

    /// Erases the cloud's history, and leaves a marker telling other Macs to do the same.
    func publishReset(at date: Date) {
        for key in cloud.allKeys where key.hasPrefix(monthPrefix) || key.hasPrefix(pastMonthPrefix) {
            cloud.removeObject(forKey: key)
        }
        legacyKeys.forEach(cloud.removeObject)
        cloud.set(date.timeIntervalSinceReferenceDate, forKey: resetKey)
        cloud.synchronize()
    }

    private func publish() {
        // Past dailies are published whole, including any for a day that has an on-the-day
        // result, so that every Mac writes the same value and none keeps rewriting another's.
        let months = Dictionary(grouping: stats.dailyResults) { "\(monthPrefix)\($0.dailySeed / 100)" }
            .merging(
                Dictionary(grouping: stats.storedPastDailyResults) { "\(pastMonthPrefix)\($0.dailySeed / 100)" }
            ) { onTheDay, _ in onTheDay }
        var didWrite = false

        for (key, results) in months {
            guard let data = encode(results), data != cloud.data(forKey: key) else { continue }
            cloud.set(data, forKey: key)
            didWrite = true
        }

        if didWrite {
            cloud.synchronize()
        }
    }

    private func encode(_ results: [GameResult]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        do {
            return try encoder.encode(results.sorted { $0.dailySeed < $1.dailySeed })
        } catch {
            Telemetry.report(error, area: "stats_sync", step: "encode")
            return nil
        }
    }

    private func decode(_ data: Data) -> [GameResult] {
        do {
            return try JSONDecoder().decode([GameResult].self, from: data)
        } catch {
            Telemetry.report(error, area: "stats_sync", step: "decode")
            return []
        }
    }
}

/// Keeps daily results in step across a player's Macs.
///
/// Streaks are the reason this exists: they are the thing that makes the daily worth coming
/// back to, and losing them to a new machine or a reinstall is the worst possible time to
/// lose them. Backed by `NSUbiquitousKeyValueStore`, which needs no CloudKit container.
///
/// Connected only where `ICLOUD_SYNC_ENABLED` is set, which is in Release. The entitlement it needs
/// is a restricted one: macOS won't launch a build that has it without an embedded provisioning
/// profile. The store is the one the App Store version used, so its players' history is in it.
@MainActor
enum StatsSync {
    /// Called with the game when another Mac's results change something here.
    static var onResultsChanged: ((GameKind) -> Void)?

    /// False on a Mac's first run until the cloud's history has had a chance to arrive.
    /// Publishing a month before that would replace it with whatever this Mac knows.
    private static var mayPublish = true

    #if ICLOUD_SYNC_ENABLED
    private static func cloud(for game: GameKind) -> DailyResultsCloud? {
        DailyResultsCloud(cloud: NSUbiquitousKeyValueStore.default, stats: .of(game))
    }
    private static var observer: NSObjectProtocol?
    private static let historyReceivedKey = "iCloudHistoryReceived"
    /// How long a first run waits to hear from iCloud. An account with no history sends
    /// nothing, so this can't wait forever.
    private static let firstRunWait: Duration = .seconds(60)

    /// Begins syncing, merging whatever the cloud already knows about.
    static func start() {
        guard observer == nil else { return }

        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated { handleExternalChange(reason: reason) }
        }

        NSUbiquitousKeyValueStore.default.synchronize()
        mayPublish = UserDefaults.standard.bool(forKey: historyReceivedKey)
        if !mayPublish {
            // Nor did a reset made here before this Mac synced say anything about what's in iCloud.
            GameKind.allCases.forEach { StatsStore.of($0).forgetReset() }
        }
        syncAll()

        if !mayPublish {
            Task {
                try? await Task.sleep(for: firstRunWait)
                allowPublishing()
                syncAll()
            }
        }
    }

    private static func allowPublishing() {
        mayPublish = true
        UserDefaults.standard.set(true, forKey: historyReceivedKey)
    }

    private static func handleExternalChange(reason: Int?) {
        switch reason {
        case NSUbiquitousKeyValueStoreQuotaViolationChange:
            Telemetry.warn("iCloud key-value quota exceeded", area: "stats_sync")
        case NSUbiquitousKeyValueStoreAccountChange:
            // These results belong to the previous account, so read the new one without
            // copying them into it.
            for game in GameKind.allCases where cloud(for: game)?.pull() == true {
                onResultsChanged?(game)
            }
        default:
            allowPublishing()
            syncAll()
        }
    }
    #else
    private static func cloud(for game: GameKind) -> DailyResultsCloud? { nil }
    static func start() {}
    #endif

    static func syncAll() {
        GameKind.allCases.forEach(sync)
    }

    /// Exchanges a game's results with the cloud.
    static func sync(_ game: GameKind) {
        let cloud = cloud(for: game)
        let changed = mayPublish ? cloud?.sync() : cloud?.pull()
        if changed == true {
            onResultsChanged?(game)
        }
    }

    /// Erases a game's history on every Mac along with this one's.
    static func publishReset(of game: GameKind, at date: Date) {
        cloud(for: game)?.publishReset(at: date)
    }
}
