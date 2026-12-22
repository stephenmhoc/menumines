import Foundation

/// Brings over what the App Store version kept, for a player who has moved to this one.
///
/// That version was sandboxed, so its preferences are in a container, where this one doesn't
/// look. Without this, the streak, history and settings would seem to have been lost.
///
/// It's done once. Settings come along unless they've been made here too. A game that hasn't been
/// played in this version is taken as it was: boards, finished days and results. For one that has,
/// what's here stays, and results are added, by the rules for merging two Macs' history, with any
/// games under way that don't clash.
@MainActor
enum AppStoreImport {
    private static let attemptsKey = Constants.SettingsKeys.appStoreImportAttempts
    /// macOS can ask the player whether to allow this. One "Don't Allow" pressed without reading
    /// mustn't cost them their streak, and neither should it be asked at every launch for ever.
    private static let maxAttempts = 3

    /// Has to come before anything reads the player's settings, results or games.
    static func runOnce() {
        let attempts = UserDefaults.standard.integer(forKey: attemptsKey)
        guard attempts < maxAttempts, let file = containerPreferences,
              FileManager.default.fileExists(atPath: file.path) else { return }
        UserDefaults.standard.set(attempts + 1, forKey: attemptsKey)

        guard let data = try? Data(contentsOf: file),
              let old = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let domain = Bundle.main.bundleIdentifier else { return }

        let current = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        for (key, value) in valuesToCopy(from: old, over: current) {
            UserDefaults.standard.set(value, forKey: key)
        }
        for game in GameKind.allCases where hasBeenPlayed(game, in: current) {
            mergeResults(from: old, into: .of(game))
        }
        UserDefaults.standard.set(maxAttempts, forKey: attemptsKey)
    }

    private static var containerPreferences: URL? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(id)/Data/Library/Preferences/\(id).plist")
    }

    // MARK: - Rules

    /// Whether a game has been started or finished. Just opening the app saves neither.
    static func hasBeenPlayed(_ game: GameKind, in preferences: [String: Any]) -> Bool {
        preferences.keys.contains { isData(of: game, $0) }
    }

    /// Everything to take as it is, which leaves the results of games played in both to merge.
    static func valuesToCopy(from old: [String: Any], over current: [String: Any]) -> [String: Any] {
        let settings = old.filter { key, _ in
            key.hasPrefix("com.menumines.") && key != attemptsKey && current[key] == nil
        }
        return GameKind.allCases.reduce(into: settings) { values, game in
            let games = hasBeenPlayed(game, in: current)
                ? gamesUnderWay(of: game.snapshotType, in: old, notIn: current)
                : old.filter { isData(of: game, $0.key) }
            values.merge(games) { $1 }
        }
    }

    /// The dailies left unfinished there that can carry on here. Without them, their days would
    /// be dealt afresh, which would be a second attempt at a board the player has seen.
    private static func gamesUnderWay<Snapshot: SessionSnapshot>(
        of type: Snapshot.Type, in old: [String: Any], notIn current: [String: Any]
    ) -> [String: Any] {
        func underWay(_ value: Any?) -> Snapshot? {
            let snapshot = (value as? Data).flatMap { try? JSONDecoder().decode(type, from: $0) }
            return snapshot?.status == .playing ? snapshot : nil
        }
        let activeKey = type.game.storageKey("gameSnapshot")
        let active = underWay(current[activeKey])
        let results = decode(current[type.game.storageKey("gameResults")]).filter { $0.puzzleType == .daily }
            + decode(current[type.game.storageKey("pastDailyResults")])
        let days = Set(results.map(\.dailySeed) + current.values.compactMap { underWay($0)?.dailySeed })

        return old.filter { key, value in
            guard key == activeKey || key.hasPrefix("\(activeKey).past."),
                  let snapshot = underWay(value), !days.contains(snapshot.dailySeed) else { return false }
            return key != activeKey || active == nil
        }
    }

    /// Adds a game's results to those here. Statistics erased here don't stop any: erasing them
    /// said nothing about the other version's, which weren't in sight.
    static func mergeResults(from old: [String: Any], into store: StatsStore) {
        store.forgetReset()
        let results = decode(old[store.game.storageKey("gameResults")])
        store.merge(dailyResults: results)
        store.merge(pastDailyResults: decode(old[store.game.storageKey("pastDailyResults")]))
        store.add(randomResults: results)
    }

    private static func isData(of game: GameKind, _ key: String) -> Bool {
        [
            "gameSnapshot", "gameResults", "pastDailyResults", "statsResetAt",
            "dailyCompletionSeed", "dailyStatsRecordedSeed", "dailyStats_"
        ].contains { key.hasPrefix(game.storageKey($0)) }
    }

    private static func decode(_ value: Any?) -> [GameResult] {
        guard let data = value as? Data else { return [] }
        return (try? JSONDecoder().decode([GameResult].self, from: data)) ?? []
    }
}
