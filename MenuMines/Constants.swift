import Foundation

/// Application-wide constants and configuration keys.
enum Constants {
    /// UserDefaults keys for application settings.
    enum SettingsKeys {
        /// Controls whether the menu bar icon shows dynamic status indicators.
        /// When false, the icon remains in the normal state regardless of game status.
        static let showMenuBarIndicators = "com.menumines.showMenuBarIndicators"

        /// Controls whether the menu bar icon marks a finished day with a checkmark or an X.
        /// When false, a finished day shows the plain icon. Only applies while indicators are on.
        static let showMenuBarResult = "com.menumines.showMenuBarResult"

        /// Controls whether a confirmation dialog appears before resetting the game.
        /// When false (default), reset happens immediately.
        static let confirmBeforeReset = "com.menumines.confirmBeforeReset"

        /// Controls whether streaks are displayed in the Stats window.
        /// When false, streak data is still collected but hidden in the UI.
        static let showStreaks = "com.menumines.showStreaks"

        /// Controls whether continuous play mode is enabled.
        /// When true (default), the app opens on a new random puzzle once the daily is done.
        /// When false, it opens on the finished daily. New Game deals a random one either way.
        static let continuousPlay = "com.menumines.continuousPlay"

        /// Whether crash and failure reports are sent. On unless the player turns it off.
        static let sendCrashReports = "com.menumines.sendCrashReports"

        /// The key combination that opens and closes the game from any app, as an encoded
        /// `GlobalShortcut`. Absent (the default) means there's none.
        static let globalShortcut = "com.menumines.globalShortcut"

        /// The board's look, as a `BoardTheme` raw value. Absent means Classic.
        static let boardTheme = "com.menumines.boardTheme"

        /// The game the panel shows, as a `GameKind` raw value. Absent means the first one.
        static let selectedGame = "com.menumines.selectedGame"

        /// Set once Beacons has been opened, so that it explains its rules the first time only.
        static let hasSeenBeaconsRules = "com.menumines.hasSeenBeaconsRules"

        /// Set once the app has been launched, so that the game shows itself the first time only.
        static let hasLaunched = "com.menumines.hasLaunched"

        /// How often the App Store version's data has been tried. See `AppStoreImport`.
        static let appStoreImportAttempts = "com.menumines.appStoreImportAttempts"
    }
}
