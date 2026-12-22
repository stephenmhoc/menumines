import SwiftUI
import AppKit

/// The game panel's content: the player's current game.
struct MenuContentView: View {
    let library: GameLibrary
    /// The selection's ring only means something once the player is steering with the keyboard.
    /// Kept here so that it carries over when they switch games.
    @State private var usesKeyboard: Bool
    /// The question over the game. Kept here because the picker waits for its answer too.
    @State private var confirmation: PanelConfirmation?

    /// - Parameter opensWithKeyboard: Whether a key opened the panel, so the selection shows
    ///   from the start.
    init(library: GameLibrary, opensWithKeyboard: Bool = false) {
        self.library = library
        _usesKeyboard = State(initialValue: opensWithKeyboard)
    }

    var body: some View {
        // The game brings a margin of its own, and the picker sits a little way into it.
        VStack(spacing: GameView.rowSpacing - GameView.margin) {
            if GamePicker.isNeeded(for: library) {
                GamePicker(library: library, usesKeyboard: $usesKeyboard)
                    .disabled(confirmation != nil)
                    .accessibilityHidden(confirmation != nil)
                    .padding(.top, GameView.margin)
            }

            // Another game is another view, with nothing left over from the last one.
            GameView(
                session: library.current,
                library: library,
                confirmation: $confirmation,
                usesKeyboard: $usesKeyboard
            )
            .id(library.current.game)
        }
        // A past day or a shortcut can change the game under a question, which was about the last.
        .onChange(of: library.current.game) { confirmation = nil }
        .frame(width: 300, height: Self.contentHeight(for: library), alignment: .top)
    }

    /// The panel's height: the header, board and footer, the space between them, and the same
    /// margin all round. Fixed, so the panel never changes size during a game.
    static func contentHeight(for library: GameLibrary) -> CGFloat {
        GameView.margin * 2
            + HeaderView.height + GameView.rowSpacing + GameBoardView.height + GameView.rowSpacing + FooterView.height
            + (GamePicker.isNeeded(for: library) ? GamePicker.height + GameView.rowSpacing : 0)
    }
}

/// Switches between the games, when there's more than one.
private struct GamePicker: View {
    let library: GameLibrary
    @Binding var usesKeyboard: Bool

    static let height: CGFloat = 24

    static func isNeeded(for library: GameLibrary) -> Bool {
        library.sessions.count > 1
    }

    var body: some View {
        Picker(String(localized: "game_picker"), selection: Binding(
            get: { library.current.game },
            set: {
                // With Keyboard Navigation on, the arrows work the picker too.
                usesKeyboard = NSApp.currentEvent?.type == .keyDown
                library.select($0)
            }
        )) {
            ForEach(library.games) { Text($0.name).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: GameBoardView.width, height: Self.height)
        .background {
            // ⌘1 is the first game, ⌘2 the second. A segment can't carry a shortcut.
            ForEach(Array(library.games.prefix(9).enumerated()), id: \.element) { index, game in
                Button(game.name) {
                    usesKeyboard = true
                    library.select(game)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            .focusable(false)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// One game in the panel: its header, board and footer, the keys, and what shows over it.
private struct GameView: View {
    let session: GameSession
    let library: GameLibrary

    @AppStorage(Constants.SettingsKeys.showStreaks) private var showStreaks = true
    @AppStorage(Constants.SettingsKeys.confirmBeforeReset) private var confirmBeforeReset = false
    @AppStorage(Constants.SettingsKeys.boardTheme) private var boardTheme = BoardTheme.defaultTheme.rawValue
    /// What the player is being asked to confirm, while they are.
    @Binding var confirmation: PanelConfirmation?
    @State private var showCelebration = false
    /// Whether a click marks a cell, with a flag say, instead of playing it.
    @State private var isMarkingMode = false
    @State private var isHoldingCell = false
    /// Whether the player is steering with the keyboard, so that the selection shows.
    @Binding var usesKeyboard: Bool
    /// What to say about the game that has just ended, while it's being said.
    @State private var highlights: [String] = []
    @State private var hoveredCell: BoardPosition?
    /// Where the pointer was when a key last moved the selection.
    @State private var pointerAtLastKey = NSEvent.mouseLocation
    @FocusState private var isBoardFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct BoardPosition: Equatable {
        let row: Int
        let col: Int
    }

    private var isGameComplete: Bool {
        session.status.isFinished
    }

    static let rowSpacing: CGFloat = 12
    static let margin: CGFloat = 16

    /// Tells VoiceOver which board has just arrived, since nothing else about a covered
    /// board says which day it is or whether it counts.
    private func announceBoard() {
        guard let message = session.boardAnnouncement else { return }
        AccessibilityNotification.Announcement(message).post()
    }

    private func copyShareTextToClipboard() {
        guard let text = session.shareText() else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Handles the board's keys. They only arrive while the board has keyboard focus, so a
    /// focused button gets Space for itself and can't reveal a hidden cell.
    ///
    /// The board keeps focus under the reset confirmation and lets its keys go by, so Return
    /// reaches the default button and Escape the cancel action. Making the board unfocusable
    /// for the confirmation instead detached SwiftUI's key view, and about one time in four
    /// the board never took the keyboard back.
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // Just switched away from, and on screen until the other game's board is drawn.
        guard library.current === session else { return .handled }
        guard confirmation == nil else { return .ignored }
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }

        switch press.key {
        case .upArrow:
            moveSelection(.up)
        case .downArrow:
            moveSelection(.down)
        case .leftArrow:
            moveSelection(.left)
        case .rightArrow:
            moveSelection(.right)
        case .space, .return:
            // Held down, it's still the board's key: passed on, each repeat would beep.
            if press.phase == .down {
                openSelection()
            }
        default:
            guard press.characters.lowercased() == "f" else { return .ignored }
            if press.phase == .down {
                markAtPointerOrSelection()
            }
        }
        return .handled
    }

    /// Whether the pointer has moved since a key was used. A panel that opens under a pointer at
    /// rest, or a board that redraws under one, counts as hovering but isn't using the mouse.
    private var hasPointerMoved: Bool {
        let now = NSEvent.mouseLocation
        return hypot(now.x - pointerAtLastKey.x, now.y - pointerAtLastKey.y) > 2
    }

    private func moveSelection(_ direction: Direction) {
        usesKeyboard = true
        pointerAtLastKey = NSEvent.mouseLocation
        session.moveSelection(direction)
    }

    /// Shows where the selection is, if it wasn't showing.
    /// - Returns: Whether it was. A key mustn't act on a cell the player can't see is selected:
    ///   opening one unseen can lose the day's only game.
    private func isSelectionShowing() -> Bool {
        pointerAtLastKey = NSEvent.mouseLocation
        guard !usesKeyboard else { return true }
        usesKeyboard = true
        session.announceSelectedCell()
        return false
    }

    /// Does what a click on the selected cell would, marking mode included.
    private func openSelection() {
        guard isSelectionShowing() else { return }
        session.activate(row: session.selectedRow, col: session.selectedCol, marking: isMarkingMode)
        announceMove()
    }

    private func markAtPointerOrSelection() {
        if let hoveredCell, !usesKeyboard {
            session.select(row: hoveredCell.row, col: hoveredCell.col)
        } else if !isSelectionShowing() {
            return
        }
        session.mark(row: session.selectedRow, col: session.selectedCol)
        announceMove()
    }

    /// Says what a key did to the cell: the number it opened, or that a beacon breaks a rule. The
    /// end of a game has an announcement of its own.
    private func announceMove() {
        guard !isGameComplete else { return }
        session.announceSelectedCell()
    }

    /// Plays a cell with the mouse, which also moves the selection there and hides its ring.
    /// A button held down as the panel closes or a question comes up can still be let go or
    /// dragged after it, and must do nothing then: a cell opened unseen can lose the day's game.
    private func play(row: Int, col: Int, _ move: (Int, Int) -> Void) {
        guard library.isShowing, library.current === session, confirmation == nil else { return }
        usesKeyboard = false
        isBoardFocused = true
        session.select(row: row, col: col)
        move(row, col)
    }

    private func hover(row: Int, col: Int, isHovering: Bool) {
        if isHovering {
            hoveredCell = BoardPosition(row: row, col: col)
            if hasPointerMoved {
                usesKeyboard = false
            }
        } else if hoveredCell == BoardPosition(row: row, col: col) {
            hoveredCell = nil
        }
    }

    /// The board for the game that's on.
    @ViewBuilder
    private var board: some View {
        switch session {
        case let session as MinesweeperSession:
            GameBoardView(
                board: session.board,
                gameStatus: session.status,
                selectedRow: session.selectedRow,
                selectedCol: session.selectedCol,
                showsSelection: usesKeyboard && isBoardFocused,
                startHint: session.startHint,
                isFlagMode: isMarkingMode,
                onReveal: { play(row: $0, col: $1, session.reveal) },
                onFlag: { play(row: $0, col: $1, session.toggleFlag) },
                onChord: { play(row: $0, col: $1, session.chordReveal) },
                onHover: hover,
                onHoldChanged: { isHoldingCell = $0 },
                onAccessibilityFocus: session.select
            )
        case let session as BeaconsSession:
            BeaconsBoardView(
                board: session.board,
                gameStatus: session.status,
                selectedRow: session.selectedRow,
                selectedCol: session.selectedCol,
                showsSelection: usesKeyboard && isBoardFocused,
                isMarkingMode: isMarkingMode,
                isEnabled: confirmation == nil,
                onPlay: { row, col in
                    play(row: row, col: col) { session.activate(row: $0, col: $1, marking: isMarkingMode) }
                },
                onMark: { play(row: $0, col: $1, session.mark) },
                onSecondaryPress: { play(row: $0, col: $1, session.beginMarking) },
                onDrag: { play(row: $0, col: $1, session.drag) },
                onDragEnd: session.endDrag,
                onHover: hover,
                onHoldChanged: { isHoldingCell = $0 },
                onAccessibilityFocus: session.select
            )
        default:
            // Every game has a case above.
            EmptyView()
        }
    }

    private func handleResetRequest() {
        // Prevent multiple reset requests while confirmation dialog is already showing
        guard confirmation == nil else { return }

        if confirmBeforeReset {
            confirmation = .reset
        } else {
            session.reset()
        }
    }

    private func confirm(_ confirmed: PanelConfirmation) {
        confirmation = nil
        switch confirmed {
        case .reset: session.reset()
        case .showSolution: session.showSolution()
        }
    }

    /// Gives the board the keyboard back, on the next turn, once whatever had it has gone.
    private func giveBoardFocus() {
        Task { @MainActor in
            isBoardFocused = true
        }
    }

    private func announceGameResult(won: Bool) {
        let detail = highlights.isEmpty ? nil : highlights.formatted(.list(type: .and))
        let message: String
        if won {
            let time = session.elapsedTime.spokenDuration
            message = detail.map { String(localized: "announcement_win_detail \(time) \($0)") }
                ?? String(localized: "announcement_win \(time)")
        } else {
            message = session.lossAnnouncement(detail: detail)
        }
        AccessibilityNotification.Announcement(message).post()
    }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: Self.rowSpacing) {
                HeaderView(
                    game: session.game,
                    status: session.status,
                    elapsedTime: { session.elapsedTime },
                    markCount: session.markCount,
                    canReset: session.canReset,
                    isHoldingCell: isHoldingCell,
                    resetAction: session.resetAction,
                    resetLockedHint: session.resetLockedHint,
                    onReset: handleResetRequest
                )

                board
                .environment(\.boardTheme, BoardTheme(storedValue: boardTheme))
                .focusable()
                .focusEffectDisabled()
                .focused($isBoardFocused)
                .onChange(of: isBoardFocused) { _, focused in
                    // Tabbing back to the board (with Keyboard Navigation on) is steering by
                    // keyboard, so show where the selection is. A click focuses it too, and
                    // says otherwise itself.
                    if focused, NSApp.currentEvent?.type == .keyDown {
                        usesKeyboard = true
                    }
                }
                .onKeyPress(phases: [.down, .repeat], action: handleKey)

                FooterView(
                    game: session.game,
                    isGameComplete: isGameComplete,
                    puzzleType: session.puzzleType,
                    canReset: session.canReset,
                    isMarkingMode: isMarkingMode,
                    shareText: isGameComplete ? session.shareText() : nil,
                    pastDay: session.pastDay,
                    resetAction: session.resetAction,
                    resetLockedHint: session.resetLockedHint,
                    onReset: handleResetRequest,
                    onToggleMarkingMode: {
                        isMarkingMode.toggle()
                    },
                    canUndo: session.canUndo && confirmation == nil,
                    onUndo: session.undo,
                    canClearBoard: session.canClearBoard && confirmation == nil,
                    onClearBoard: session.clearBoard,
                    canShowSolution: session.canShowSolution && confirmation == nil,
                    // Always asked first. It ends the game, and there's no taking it back.
                    onShowSolution: { confirmation = .showSolution },
                    onHelpClosed: giveBoardFocus,
                    canShowRules: { library.isShowing && confirmation == nil },
                    onCopy: copyShareTextToClipboard,
                    onReturnToToday: {
                        session.returnToToday()
                        session.resumeTimer()
                        isBoardFocused = true
                    },
                    onDailyHistory: {
                        AppWindows.showDailyHistory(library: library)
                    },
                    onStats: {
                        AppWindows.showStats(library: library)
                    },
                    onSettings: AppWindows.showSettings,
                    onAbout: AboutWindow.show
                )
            }
            .padding(Self.margin)

            ConfettiView(isActive: showCelebration)

            // Over the bottom of the board, clear of the clock and the buttons.
            ZStack(alignment: .bottom) {
                Color.clear
                if !highlights.isEmpty {
                    OutcomeBanner(highlights: highlights)
                        .transition(.opacity)
                }
            }
            .padding(.bottom, Self.margin + FooterView.height + Self.rowSpacing + 12)
            .allowsHitTesting(false)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: highlights)
            .task(id: highlights) {
                guard !highlights.isEmpty else { return }
                try? await Task.sleep(for: OutcomeBanner.duration)
                guard !Task.isCancelled else { return }
                highlights = []
            }

            // Inline reset confirmation overlay. The fade is scoped to this container, so the
            // reset that confirming deals isn't animated along with it.
            ZStack {
                if let confirmation {
                    ConfirmationOverlay(
                        title: confirmation.title(for: session),
                        message: confirmation.message(for: session),
                        actionTitle: confirmation.actionTitle(for: session),
                        coverAbove: GamePicker.isNeeded(for: library) ? GamePicker.height + Self.rowSpacing : 0,
                        onCancel: { self.confirmation = nil },
                        onConfirm: { confirm(confirmation) }
                    )
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: confirmation)
        }
        // No background of its own: the panel puts it on the system material.
        .onAppear {
            session.dayMayHaveChanged()
            session.checkContinuousPlaySetting()
            // Not if it only appears as the panel fades out.
            if library.isShowing {
                session.resumeTimer()
            }
            isBoardFocused = true
            // Again once the last game's board has gone, since that can take the focus with it
            // and leave no key working until a click.
            giveBoardFocus()
            if session.puzzleType.isPastDay {
                announceBoard()
            }
        }
        .onChange(of: session.boardIdentity) {
            // A new board has nothing to celebrate and no cell being held.
            showCelebration = false
            highlights = []
            announceBoard()
        }
        .onDisappear {
            isHoldingCell = false
            hoveredCell = nil
            // Switched away from and back to at once, the old view can go after the new one has come.
            guard !library.isShowing || library.current !== session else { return }
            session.pauseTimer()
            session.save()
        }
        .onChange(of: confirmation) { _, shown in
            guard shown == nil else { return }
            // A confirmation button may have taken focus, with Keyboard Navigation on.
            giveBoardFocus()
        }
        .onChange(of: session.finishedGameCount) {
            let won = session.status == .won
            showCelebration = won
            highlights = session.outcome?.highlights(showsStreak: showStreaks) ?? []
            announceGameResult(won: won)
        }
        .onChange(of: session.status) { oldStatus, newStatus in
            switch newStatus {
            case .won, .lost:
                isMarkingMode = false
            case .playing, .notStarted:
                // The same board can start again, as a replay does.
                highlights = []
                // Clear celebration when resetting from won state
                if oldStatus == .won {
                    showCelebration = false
                }
            }
        }
    }
}

private extension GameSession {
    /// The day on the board, when it's an earlier one.
    var pastDay: Date? {
        puzzleType.isPastDay ? dateFromSeed(dailySeed) : nil
    }

    /// Changes whenever a different board is put in the panel.
    var boardIdentity: String {
        "\(puzzleType.rawValue)-\(dailySeed)"
    }

    /// What to tell VoiceOver about the board, if it's worth saying.
    var boardAnnouncement: String? {
        if let pastDay {
            return puzzleType.pastDayDescription(for: pastDay)
        }
        return puzzleType == .daily ? String(localized: "announcement_todays_puzzle") : nil
    }
}

/// Something the player is asked about before it's done.
private enum PanelConfirmation {
    case reset
    case showSolution

    func title(for session: GameSession) -> String {
        switch self {
        case .reset: session.resetAction.confirmationTitle
        case .showSolution: String(localized: "show_solution_confirmation_title")
        }
    }

    func message(for session: GameSession) -> String {
        switch self {
        case .reset: session.resetAction.hint
        case .showSolution:
            String(localized: session.puzzleType == .practice
                ? "show_solution_confirmation_message_replay"
                : "show_solution_confirmation_message")
        }
    }

    func actionTitle(for session: GameSession) -> String {
        switch self {
        case .reset: session.resetAction.title
        case .showSolution: String(localized: "show_solution_confirm")
        }
    }
}

/// Inline confirmation, for what can't be taken back.
/// Uses an overlay instead of system alert so that the game panel stays open.
private struct ConfirmationOverlay: View {
    let title: String
    let message: String
    let actionTitle: String
    /// How far up the shade goes past the game, to take in the picker.
    let coverAbove: CGFloat
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            // Enough to set the card apart and say the board is out of reach, while it stays
            // in view behind.
            Color.black.opacity(colorScheme == .dark ? 0.3 : 0.15)
                .ignoresSafeArea()
                .padding(.top, -coverAbove)
                .accessibilityHidden(true)

            // Confirmation card
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .combine)

                // Return keeps the game: this can't be undone, so it isn't the default.
                HStack(spacing: 12) {
                    Button(role: .destructive) {
                        onConfirm()
                    } label: {
                        Text(actionTitle)
                            .foregroundStyle(Color(nsColor: .systemRed))
                    }

                    Button(String(localized: "reset_confirmation_cancel")) {
                        onCancel()
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .controlSize(.large)
                .background {
                    // Escape cancels too. A button carries one shortcut, so this one is unseen.
                    Button(String(localized: "reset_confirmation_cancel"), action: onCancel)
                        .keyboardShortcut(.cancelAction)
                        .focusable(false)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 10)
            .accessibilityAddTraits(.isModal)
        }
    }
}

#Preview {
    MenuContentView(library: GameLibrary(sessions: [MinesweeperSession(board: Board(seed: 12345))]))
}
