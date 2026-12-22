import Foundation

/// Every game in the app, and which one the player is on.
///
/// Each game keeps its own session, so switching puts one down exactly as it was and picks the
/// other up.
@Observable
final class GameLibrary {
    /// In the order the player sees them.
    let sessions: [GameSession]
    private(set) var current: GameSession
    /// Whether the panel is up, which is when the current game's clock may run.
    @ObservationIgnored var isShowing = false

    /// - Parameter sessions: At least one, and one for each game at most.
    init(sessions: [GameSession], selected: GameKind? = nil) {
        guard let first = sessions.first else { preconditionFailure("A library needs a game") }
        self.sessions = sessions
        current = sessions.first { $0.game == selected } ?? first
    }

    /// The games as they were left.
    static func restored() -> GameLibrary {
        let stored = UserDefaults.standard.string(forKey: Constants.SettingsKeys.selectedGame)
        return GameLibrary(
            sessions: GameKind.released.map { $0.restoredSession() },
            selected: stored.flatMap(GameKind.init)
        )
    }

    var games: [GameKind] { sessions.map(\.game) }

    /// A game's session, or nil if the library doesn't have the game.
    func session(for game: GameKind) -> GameSession? {
        sessions.first { $0.game == game }
    }

    /// Switches to a game. The one being left stops its clock and is saved. With the panel up the
    /// new one's clock goes on here, not when its view appears: switched there and back in one
    /// turn, nothing appears, and the clock would stand still.
    func select(_ game: GameKind) {
        guard game != current.game, let session = session(for: game) else { return }
        current.pauseTimer()
        current.save()
        current = session
        if isShowing {
            session.resumeTimer()
        }
        UserDefaults.standard.set(game.rawValue, forKey: Constants.SettingsKeys.selectedGame)
    }

    func dayMayHaveChanged() {
        sessions.forEach { $0.dayMayHaveChanged() }
    }

    /// Stops the clock and saves every game, as the app quits.
    func saveAll() {
        for session in sessions {
            session.pauseTimer()
            session.save()
        }
    }
}
