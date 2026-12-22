import Foundation

/// What's worth saying about a game that has just ended, beyond that it was won or lost.
///
/// Said only once the game is over, and never about where anything on the board was.
struct GameOutcome: Equatable {
    let won: Bool
    /// The win beat every earlier win of its kind.
    var isNewBest = false
    /// The win was made without placing a flag.
    var isFlagless = false
    /// Days in a row, today included, after a daily that counts. Nil for any other game.
    var streak: Int?
    /// After a loss, whether some cell could have been opened knowing it was safe. Nil if
    /// that couldn't be settled.
    var hadSafeMove: Bool?

    /// What to say, most notable first. Each is a phrase of its own.
    /// - Parameter showsStreak: The player's Show streaks setting.
    func highlights(showsStreak: Bool) -> [String] {
        guard won else {
            guard let hadSafeMove else { return [] }
            return [hadSafeMove
                ? String(localized: "outcome_safe_move")
                : String(localized: "outcome_unlucky")]
        }

        var highlights: [String] = []
        if isNewBest {
            highlights.append(String(localized: "outcome_new_best"))
        }
        if isFlagless {
            highlights.append(String(localized: "outcome_no_flags"))
        }
        // One day isn't a streak yet.
        if showsStreak, let streak, streak > 1 {
            highlights.append(String(localized: "outcome_streak \(streak)"))
        }
        return highlights
    }
}
