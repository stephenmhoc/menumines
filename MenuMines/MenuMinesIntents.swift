import AppIntents

/// What the app offers Shortcuts, Spotlight and Siri.

extension GameKind: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "intent_game_type"
    static let caseDisplayRepresentations: [GameKind: DisplayRepresentation] = [
        .minesweeper: "game_minesweeper",
        .beacons: "game_beacons"
    ]
}

/// Opens the game under the menu bar icon, as a click on it does.
struct OpenGameIntent: AppIntent {
    static let title: LocalizedStringResource = "intent_open_title"
    static let description = IntentDescription("intent_open_description")
    /// Brings the app forward. Otherwise Spotlight, closing, hands focus to the app before it,
    /// and the panel closes for that as it would for any other app coming to the front.
    static let openAppWhenRun = true

    /// Without one, the game the player was on.
    @Parameter(title: "intent_open_game_parameter")
    var game: GameKind?

    @MainActor
    func perform() async throws -> some IntentResult {
        // The app may only just have been launched for this, and the icon that the panel hangs
        // from takes a moment to get its place.
        for _ in 0..<20 where AppWindows.onOpenGame == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(300))
        if let game {
            AppDelegate.library?.select(game)
        }
        AppWindows.onOpenGame?()
        return .result()
    }
}

/// Says how many days in a row the daily puzzle has been played, for use in a shortcut.
struct CurrentStreakIntent: AppIntent {
    static let title: LocalizedStringResource = "intent_streak_title"
    static let description = IntentDescription("intent_streak_description")

    @Parameter(title: "intent_streak_game_parameter", default: .minesweeper)
    var game: GameKind

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let streak = StatsStore.of(game).currentStreak
        return .result(value: streak, dialog: "intent_streak_dialog \(streak)")
    }
}

struct MenuMinesShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenGameIntent(),
            phrases: ["Open \(.applicationName)", "Play \(.applicationName)"],
            shortTitle: "intent_open_title",
            systemImageName: "square.grid.3x3.fill"
        )
        AppShortcut(
            intent: CurrentStreakIntent(),
            phrases: ["What's my \(.applicationName) streak"],
            shortTitle: "intent_streak_title",
            systemImageName: "flame"
        )
    }
}
