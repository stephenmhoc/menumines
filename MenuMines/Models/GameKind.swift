import Foundation

/// The games in the app. Each has its own daily puzzle, results, streak and history.
///
/// To add one: a case here, a snapshot type for its saved games, and a session and a board view
/// (see "Adding a Game" in AGENTS.md).
enum GameKind: String, CaseIterable, Identifiable, Sendable {
    // Raw values name what's stored, on this Mac and in iCloud. Never change one.
    case minesweeper
    case beacons

    /// The games the app offers. One that's still being made can be left out.
    static let released: [GameKind] = [.minesweeper, .beacons]

    var id: Self { self }

    var name: String {
        switch self {
        case .minesweeper: String(localized: "game_minesweeper")
        case .beacons: String(localized: "game_beacons")
        }
    }

    /// The game as it was left.
    func restoredSession() -> GameSession {
        switch self {
        case .minesweeper: MinesweeperSession.restored()
        case .beacons: BeaconsSession.restored()
        }
    }

    /// Where this game keeps something, in UserDefaults and in iCloud.
    ///
    /// Minesweeper came first and has the plain names. Every other game's are its own, so that a
    /// version from before it can't take its results for Minesweeper's and count them in a streak.
    func storageKey(_ name: String) -> String {
        self == .minesweeper ? name : "\(rawValue).\(name)"
    }

    /// The first day there's a puzzle to go back to: the day the game came out, in UTC.
    /// Never move one that has shipped.
    var launchSeed: Int64 {
        switch self {
        case .minesweeper: DailyHistory.launchSeed
        case .beacons: 2026_12_22
        }
    }

    /// How many marks a finished board has: a flag on every mine, or every beacon.
    var fullMarkCount: Int {
        switch self {
        case .minesweeper: Board.mineCount
        case .beacons: BeaconsPuzzle.size
        }
    }

    /// The Game Center leaderboard for the daily's time, for a game that has one. It's a
    /// recurring one set up in App Store Connect, and resets at 00:00 UTC, with the puzzle.
    var leaderboardID: String? {
        switch self {
        case .minesweeper: "com.merimerimeri.MenuMines.daily.time"
        case .beacons: nil
        }
    }

    /// What this game's saved games are made of.
    var snapshotType: any SessionSnapshot.Type {
        switch self {
        case .minesweeper: GameSnapshot.self
        case .beacons: BeaconsSnapshot.self
        }
    }
}
