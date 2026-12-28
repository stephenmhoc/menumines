import SwiftUI

struct FooterView: View {
    var game: GameKind = .minesweeper
    let isGameComplete: Bool
    let puzzleType: PuzzleType
    let canReset: Bool
    /// Whether clicks mark cells, with a flag say, instead of playing them.
    let isMarkingMode: Bool
    /// Finished text for the result, once there is one.
    var shareText: String?
    /// The day on the board, when it's an earlier one.
    var pastDay: Date?
    /// What the reset command does with this board.
    var resetAction: ResetAction = .restartToday
    /// Why reset is unavailable, when the puzzle type alone doesn't say.
    var resetLockedHint: String?
    let onReset: () -> Void
    let onToggleMarkingMode: () -> Void
    var canUndo = false
    var onUndo: () -> Void = {}
    var canClearBoard = false
    var onClearBoard: () -> Void = {}
    var canShowSolution = false
    var onShowSolution: () -> Void = {}
    /// Told when the help goes away, since it may have taken the keyboard.
    var onHelpClosed: () -> Void = {}
    /// Whether the player would see the rules if they came up now.
    var canShowRules: () -> Bool = { true }
    let onCopy: () -> Void
    var onReturnToToday: () -> Void = {}
    var onDailyHistory: () -> Void = {}
    let onStats: () -> Void
    let onSettings: () -> Void
    let onAbout: () -> Void

    @State private var showCopiedFeedback = false
    @State private var showControls = false

    private var isPastDay: Bool { puzzleType.isPastDay }

    var body: some View {
        HStack(spacing: 6) {
            // Left side: where the player is, or what they can do with a finished game.
            if isPastDay {
                returnToTodayButton
            }

            if isGameComplete {
                copyButton

                if let shareText {
                    ResultShareButton(text: shareText)
                }
            } else if isPastDay {
                // Which day this is, and whether it counts. The button beside it already
                // says it isn't today.
                if let pastDay {
                    let description = puzzleType.pastDayDescription(for: pastDay)
                    HStack(spacing: 4) {
                        Image(systemName: puzzleType.iconName)
                            .font(.caption)
                        Text(pastDay.formatted(Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()))
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .help(description)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(description)
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: puzzleType.iconName)
                        .font(.caption)
                    Text(puzzleType.label)
                        .font(.caption)
                        .fontWeight(.medium)
                }
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(puzzleType.accessibilityName)
            }

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                if game == .beacons, !isGameComplete {
                    Button(action: onUndo) {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(FooterIconButtonStyle())
                    // The gear menu shows ⌘Z too, but a menu that isn't open answers no shortcuts.
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!canUndo)
                    .help(String(localized: "undo_menu_item"))
                    .accessibilityLabel(String(localized: "undo_menu_item"))

                    // Never asked about first: Undo puts it all back.
                    Button(action: onClearBoard) {
                        Image(systemName: "eraser")
                    }
                    .buttonStyle(FooterIconButtonStyle())
                    // What the Delete key sends. `.delete` is a backspace, which menus match to the
                    // key and buttons don't.
                    .keyboardShortcut("\u{7F}", modifiers: .command)
                    .disabled(!canClearBoard)
                    .help(String(localized: "clear_board_menu_item"))
                    .accessibilityLabel(String(localized: "clear_board_menu_item"))
                }

                if isGameComplete {
                    resetButton
                } else {
                    Toggle(isOn: Binding(get: { isMarkingMode }, set: { _ in onToggleMarkingMode() })) {
                        Image(systemName: game.markingModeSymbol(isOn: isMarkingMode))
                    }
                    .toggleStyle(FooterIconToggleStyle())
                    .help(game.markingModeHelp)
                    .accessibilityLabel(game.markingModeName)
                }

                Button {
                    showControls.toggle()
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .buttonStyle(FooterIconButtonStyle())
                .help(game.helpTitle)
                .popover(isPresented: $showControls) {
                    ControlsPopoverView(game: game)
                }
                .accessibilityLabel(game.helpTitle)
                .task { await showRulesOnce() }
                .onChange(of: showControls) { _, isShowing in
                    if !isShowing { onHelpClosed() }
                }

                gearMenu
            }
        }
        .frame(width: GameBoardView.width, height: Self.height)
    }

    private func reset() {
        showCopiedFeedback = false
        onReset()
    }

    /// Everyone knows Minesweeper. Beacons explains itself the first time it's opened.
    private func showRulesOnce() async {
        let key = Constants.SettingsKeys.hasSeenBeaconsRules
        guard game == .beacons, !UserDefaults.standard.bool(forKey: key) else { return }
        // A popover needs its button to be on screen first. Gone again by then, or fading out,
        // it's for next time.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, canShowRules() else { return }
        UserDefaults.standard.set(true, forKey: key)
        showControls = true
    }

    /// As tall as its icon buttons. The panel's height is worked out from it.
    static let height = FooterIconMetrics.size

    /// Spelled out while there's room, and an icon beside a finished game's Copy and Share, or a
    /// game with an Undo button, where the words would push the footer past the board. Today's
    /// calendar page, not a curved arrow, which would say Undo.
    @ViewBuilder
    private var returnToTodayButton: some View {
        let title = String(localized: "return_to_today_button")
        Group {
            if isGameComplete || game == .beacons {
                Button(action: onReturnToToday) {
                    Image(systemName: "calendar")
                        .accessibilityLabel(title)
                }
            } else {
                Button(title, action: onReturnToToday)
            }
        }
        .buttonStyle(.bordered)
        .fixedSize()
        .help(puzzleType.returnToTodayHelp)
    }

    /// The way on from a finished game. The face does this too, but doesn't look as if it would, and
    /// has the ⌘R. An icon on a past day, where Back to Today takes the room.
    @ViewBuilder
    private var resetButton: some View {
        if isPastDay {
            Button(action: reset) {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(FooterIconButtonStyle())
            .help(resetAction.title)
            .accessibilityLabel(resetAction.title)
            .accessibilityHint(resetAction.hint)
        } else {
            Button(resetAction.title, action: reset)
                .buttonStyle(.bordered)
                .fixedSize()
                .padding(.trailing, 4)
                .accessibilityHint(resetAction.hint)
        }
    }

    private var copyButton: some View {
        Button {
            onCopy()
            showCopiedFeedback = true
            AccessibilityNotification.Announcement(String(localized: "share_copied")).post()
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                showCopiedFeedback = false
            }
        } label: {
            // Both words are laid out and one is shown, so the button keeps the width of the
            // longer one and doesn't shove its neighbours when it changes.
            ZStack {
                Text(String(localized: "copy_result_button"))
                    .opacity(showCopiedFeedback ? 0 : 1)
                Text(String(localized: "share_copied"))
                    .opacity(showCopiedFeedback ? 1 : 0)
            }
        }
        .buttonStyle(.bordered)
        .keyboardShortcut("c", modifiers: .command)
        .fixedSize()
        .accessibilityLabel(String(localized: "copy_result_button"))
    }

    private var gearMenu: some View {
        Menu {
            if isPastDay {
                Button(String(localized: "return_to_today_button"), action: onReturnToToday)
            }

            Button(resetAction.title, action: reset)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!canReset)
            .accessibilityHint(canReset ? resetAction.hint : (resetLockedHint ?? puzzleType.resetLockedHint))

            if game == .beacons {
                Button(String(localized: "undo_menu_item"), action: onUndo)
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!canUndo)

                Button(String(localized: "clear_board_menu_item"), action: onClearBoard)
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(!canClearBoard)

                Button(String(localized: "show_solution_menu_item"), action: onShowSolution)
                    .disabled(!canShowSolution)
            }

            Divider()

            Button(String(localized: "daily_history_menu_item"), action: onDailyHistory)

            Button(String(localized: "stats_menu_item"), action: onStats)

            Button(String(localized: "settings_menu_item"), action: onSettings)
            .keyboardShortcut(",", modifiers: .command)

            #if SPARKLE_ENABLED
            Divider()

            Button(String(localized: UpdateManager.isUpdatePending
                ? "update_available_menu_item"
                : "check_for_updates_menu_item")) {
                UpdateManager.checkForUpdates()
            }
            .disabled(!UpdateManager.canCheckForUpdates)
            #endif

            Divider()

            Button(String(localized: "about_menu_item")) {
                onAbout()
            }

            Button(String(localized: "quit_menu_item")) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: FooterIconMetrics.size, height: FooterIconMetrics.size)
        .modifier(HoverBacking())
        .help(String(localized: "footer_menu_accessibility_label"))
        .accessibilityLabel(String(localized: "footer_menu_accessibility_label"))
    }
}

extension GameKind {
    var markingModeName: String {
        switch self {
        case .minesweeper: String(localized: "controls_flag_mode")
        case .beacons: String(localized: "controls_mark_mode")
        }
    }

    var markingModeHelp: String {
        switch self {
        case .minesweeper: String(localized: "flag_mode_button_help")
        case .beacons: String(localized: "mark_mode_help")
        }
    }

    /// What the "?" button is called. Beacons has rules to explain, not only controls.
    var helpTitle: String {
        switch self {
        case .minesweeper: String(localized: "controls_button_accessibility")
        case .beacons: String(localized: "beacons_rules_title")
        }
    }

    func markingModeSymbol(isOn: Bool) -> String {
        switch self {
        case .minesweeper: isOn ? "flag.fill" : "flag"
        case .beacons: isOn ? "xmark.square.fill" : "xmark.square"
        }
    }
}

extension GameSession {
    /// Why reset is unavailable. A daily carried over from its day isn't today's puzzle.
    var resetLockedHint: String {
        if isCarriedOverDaily {
            return String(localized: "reset_locked_hint_carried_over")
        }
        return puzzleType.resetLockedHint
    }
}

extension PuzzleType {
    /// The short name shown beside the board.
    var label: String {
        switch self {
        case .daily:
            String(localized: "puzzle_type_daily")
        case .random:
            String(localized: "puzzle_type_random")
        case .practice:
            String(localized: "puzzle_type_practice")
        case .pastDaily:
            String(localized: "puzzle_type_past_daily")
        }
    }

    /// The type named in full, for VoiceOver.
    var accessibilityName: String {
        switch self {
        case .daily:
            String(localized: "puzzle_type_daily_accessibility")
        case .random:
            String(localized: "puzzle_type_random_accessibility")
        case .practice:
            String(localized: "puzzle_type_practice_accessibility")
        case .pastDaily:
            String(localized: "puzzle_type_past_daily_accessibility")
        }
    }

    var iconName: String {
        switch self {
        case .daily:
            "calendar"
        case .random:
            "shuffle"
        case .practice:
            "clock.arrow.circlepath"
        case .pastDaily:
            "calendar.badge.clock"
        }
    }

    /// Whether the board is an earlier day's, as a past daily or a replay.
    var isPastDay: Bool {
        self == .practice || self == .pastDaily
    }

    /// Why reset is unavailable, when it is.
    var resetLockedHint: String {
        String(localized: self == .pastDaily ? "reset_locked_hint_past_daily" : "reset_locked_hint")
    }

    var returnToTodayHelp: String {
        String(localized: self == .pastDaily ? "return_to_today_help_past_daily" : "return_to_today_help")
    }

    /// Says which earlier day is on the board and whether its result counts, in full.
    func pastDayDescription(for date: Date) -> String {
        let day = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
        return self == .pastDaily
            ? String(localized: "past_daily_description \(day)")
            : String(localized: "replay_description \(day)")
    }
}

/// Offers the result's text through the system's share menu, or dragged out of the panel.
/// Text, not a picture of it, so it can be pasted, edited and read by a screen reader
/// wherever it lands.
private struct ResultShareButton: View {
    let text: String

    var body: some View {
        ShareLink(item: text, preview: SharePreview(String(localized: "share_preview_title"))) {
            Image(systemName: "square.and.arrow.up")
        }
        .buttonStyle(FooterIconButtonStyle())
        .draggable(text)
        .help(String(localized: "share_button"))
        .accessibilityLabel(String(localized: "share_button"))
    }
}

// MARK: - Previews

#Preview("Footer - Game In Progress") {
    FooterView(
        isGameComplete: false,
        puzzleType: .daily,
        canReset: true,
        isMarkingMode: false,
        onReset: {},
        onToggleMarkingMode: {},
        onCopy: {},
        onStats: {},
        onSettings: {},
        onAbout: {}
    )
        .padding()
}

#Preview("Footer - Game Complete") {
    FooterView(
        isGameComplete: true,
        puzzleType: .random,
        canReset: true,
        isMarkingMode: true,
        onReset: {},
        onToggleMarkingMode: {},
        onCopy: {},
        onStats: {},
        onSettings: {},
        onAbout: {}
    )
        .padding()
}
