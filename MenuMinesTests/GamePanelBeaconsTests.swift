import AppKit
import SwiftUI
import Testing
@testable import MenuMines

/// More than one game in a real panel: switching, and Beacons by keyboard and mouse.
extension GamePanelTests {
    private struct Games {
        let library: GameLibrary
        let mines: GameState
        let beacons: BeaconsSession
        let cleanUp: () -> Void
    }

    private func bothGames() -> Games {
        let defaults = UserDefaults.standard
        let keys = [Constants.SettingsKeys.selectedGame, Constants.SettingsKeys.hasSeenBeaconsRules]
        let before = keys.map { defaults.object(forKey: $0) }
        let cleanBeacons = setupCleanBeaconsState()
        let cleanMines = setupCleanPersistenceState(continuousPlay: true)
        // Or its popover takes the keyboard.
        defaults.set(true, forKey: Constants.SettingsKeys.hasSeenBeaconsRules)
        let mines = todaysDaily()
        let beacons = BeaconsSession(board: BeaconsBoard(seed: seedFromDate(Date())))
        return Games(library: GameLibrary(sessions: [mines, beacons]), mines: mines, beacons: beacons) {
            cleanMines()
            cleanBeacons()
            for (key, value) in zip(keys, before) { defaults.set(value, forKey: key) }
        }
    }

    private static let one: (code: UInt16, characters: String) = (18, "1")
    private static let two: (code: UInt16, characters: String) = (19, "2")
    private static let undo: (code: UInt16, characters: String) = (6, "z")
    private static let delete: (code: UInt16, characters: String) = (51, "\u{7F}")

    /// Steers until the board answers. A slow Mac takes longer to put up another game's board
    /// than any fixed wait, and this fails if the board never gets the keyboard.
    private func waitForKeys(in session: GameSession, of controller: StatusItemController) async throws {
        let (row, col) = (session.selectedRow, session.selectedCol)
        for _ in 0..<20 where (session.selectedRow, session.selectedCol) == (row, col) {
            try await press(Key.right, in: controller)
        }
        let responder = controller.panel.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
        try #require(
            (session.selectedRow, session.selectedCol) != (row, col),
            "The board never got the keyboard: it's with \(responder), key: \(controller.panel.isKeyWindow), open: \(controller.isOpen)"
        )
    }

    @Test("A key pressed before the new board is drawn doesn't play in the game just left")
    func keyRightAfterSwitching() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = StatusItemController(library: games.library)
        defer { controller.close() }
        controller.open(withKeyboard: true)
        try await settle()
        try await takeKeyboard(for: controller)
        try selectSafeCell(in: games.mines)

        games.library.select(.beacons)
        // No wait before this one.
        try await press(Key.space, in: controller)
        #expect(games.mines.status == .notStarted)
    }

    @Test("⌘2 and ⌘1 switch games, stopping one clock and starting the other, and the board gets the keys")
    func switchingGames() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = StatusItemController(library: games.library)
        defer { controller.close() }
        controller.open(withKeyboard: true)
        try await settle()

        try selectSafeCell(in: games.mines)
        try await press(Key.space, in: controller)
        #expect(games.mines.status == .playing && !games.mines.isPaused)

        try await pressCommand(Self.two, in: controller)
        #expect(games.library.current === games.beacons)
        #expect(games.mines.isPaused)
        try await waitForKeys(in: games.beacons, of: controller)
        try await press(Key.space, in: controller)
        #expect(games.beacons.markCount == 1)
        #expect(games.beacons.status == .playing && !games.beacons.isPaused)

        try await pressCommand(Self.one, in: controller)
        #expect(games.library.current === games.mines)
        #expect(!games.mines.isPaused, "Its clock goes on")
        #expect(games.beacons.isPaused)

        // There and back before the panel can redraw.
        games.library.select(.beacons)
        games.library.select(.minesweeper)
        try await settle()
        #expect(!games.mines.isPaused && games.beacons.isPaused)

        controller.close()
        #expect(games.mines.isPaused)
        // As the panel fades, nothing may start a clock.
        games.library.select(.beacons)
        try await settle()
        #expect(games.mines.isPaused && games.beacons.isPaused)
    }

    @Test("Beacons by keyboard: Space places, F rules out, ⌘Z takes back")
    func beaconsKeys() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        games.library.select(.beacons)
        let controller = StatusItemController(library: games.library)
        defer { controller.close() }
        controller.open(withKeyboard: true)
        try await settle()

        try await press(Key.space, in: controller)
        try await press(Key.right, in: controller)
        try await press(Key.flag, in: controller)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .beacon)
        #expect(games.beacons.board.mark(row: 0, col: 1) == .ruledOut)
        try await pressCommand(Self.undo, in: controller)
        #expect(games.beacons.board.mark(row: 0, col: 1) == .empty)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .beacon)
        try await pressCommand(Self.delete, in: controller)
        #expect(!games.beacons.board.hasMarks)
        try await pressCommand(Self.undo, in: controller)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .beacon)
    }

    /// One mouse event through the panel, at a point in one of its views.
    private func send(
        _ type: NSEvent.EventType, at point: NSPoint, in view: NSView, of controller: StatusItemController
    ) throws {
        controller.panel.sendEvent(try #require(NSEvent.mouseEvent(
            with: type, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: controller.panel.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )))
    }

    @Test("A button let go or dragged after the panel starts closing plays nothing, in either game")
    func mouseHeldAsPanelCloses() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = StatusItemController(library: games.library)
        defer { controller.close(returningFocus: false, immediately: true) }
        controller.open()
        try await settle()

        let cell = try #require(Self.find(ClickableNSView.self, in: controller.panel.contentView))
        let middle = NSPoint(x: cell.bounds.midX, y: cell.bounds.midY)
        try send(.leftMouseDown, at: middle, in: cell, of: controller)
        controller.close()
        try send(.leftMouseUp, at: middle, in: cell, of: controller)
        #expect(games.mines.status == .notStarted)
        controller.close(returningFocus: false, immediately: true)

        games.library.select(.beacons)
        controller.open()
        try await settle()
        let grid = try #require(Self.find(BoardMouseView.self, in: controller.panel.contentView))
        let empty = games.beacons.board.marks
        try send(.leftMouseDown, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        controller.close()
        try send(.leftMouseDragged, at: NSPoint(x: 150, y: 15), in: grid, of: controller)
        try send(.leftMouseUp, at: NSPoint(x: 150, y: 15), in: grid, of: controller)
        #expect(games.beacons.board.marks == empty)
    }

    @Test("Another puzzle dealt with the button down calls the press off")
    func mouseHeldAsBoardChanges() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = try await openBeacons(games)
        defer { controller.close() }
        let grid = try #require(Self.find(BoardMouseView.self, in: controller.panel.contentView))
        try send(.leftMouseDown, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        grid.regions = grid.regions.reversed()
        try send(.leftMouseUp, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .empty)
        try send(.leftMouseDown, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        grid.isEnabled = false
        try send(.leftMouseUp, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .empty)
    }

    @Test("A second mouse button does nothing until the first is let go")
    func beaconsBothButtons() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = try await openBeacons(games)
        defer { controller.close() }
        let grid = try #require(Self.find(BoardMouseView.self, in: controller.panel.contentView))
        let first = NSPoint(x: 15, y: 15), third = NSPoint(x: 73, y: 15)
        try send(.rightMouseDown, at: first, in: grid, of: controller)
        try send(.leftMouseDown, at: first, in: grid, of: controller)
        try send(.leftMouseDragged, at: third, in: grid, of: controller)
        try send(.leftMouseUp, at: third, in: grid, of: controller)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .ruledOut)
        #expect(games.beacons.board.mark(row: 0, col: 2) == .empty)
        // The right button's drag is still its own, and one step to undo.
        try send(.rightMouseDragged, at: third, in: grid, of: controller)
        try send(.rightMouseUp, at: third, in: grid, of: controller)
        #expect((0...2).allSatisfy { games.beacons.board.mark(row: 0, col: $0) == .ruledOut })
        games.beacons.undo()
        #expect((0...2).allSatisfy { games.beacons.board.mark(row: 0, col: $0) == .empty })
    }

    @Test("The games can't be switched, nor a held button played, with a question up")
    func questionHoldsTheGame() async throws {
        let games = bothGames()
        let confirmKey = Constants.SettingsKeys.confirmBeforeReset
        let initialConfirm = UserDefaults.standard.object(forKey: confirmKey)
        UserDefaults.standard.set(true, forKey: confirmKey)
        defer {
            games.cleanUp()
            UserDefaults.standard.set(initialConfirm, forKey: confirmKey)
        }
        games.beacons.puzzleType = .practice
        let controller = try await openBeacons(games)
        defer { controller.close() }
        let grid = try #require(Self.find(BoardMouseView.self, in: controller.panel.contentView))

        try send(.leftMouseDown, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        try await pressCommand(Key.commandR, in: controller)
        try send(.leftMouseUp, at: NSPoint(x: 15, y: 15), in: grid, of: controller)
        #expect(games.beacons.board.mark(row: 0, col: 0) == .empty)
        try await pressCommand(Self.one, in: controller)
        #expect(games.library.current === games.beacons)

        try await pressThroughApp(Key.escape, in: controller)
        #expect(controller.isOpen)
        try await pressCommand(Self.one, in: controller)
        #expect(games.library.current === games.mines)
    }

    /// Presses, moves and releases on Beacons' grid, through the panel, as the mouse's events come.
    /// Each place is a row and a column, and fractions of a cell are allowed.
    private func drag(
        _ places: [(row: Double, col: Double)], secondary: Bool = false, in controller: StatusItemController
    ) async throws {
        // Something else on this Mac may have closed the panel since the last one.
        try await takeKeyboard(for: controller)
        let grid = try #require(Self.find(BoardMouseView.self, in: controller.panel.contentView))
        let last = places.count - 1
        var path = places.enumerated().map { ($0.offset == 0 ? 0 : 1, $0.element) }
        path.append((2, places[last]))
        for (step, place) in path {
            let types: [NSEvent.EventType] = secondary
                ? [.rightMouseDown, .rightMouseDragged, .rightMouseUp]
                : [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
            let point = NSPoint(x: (place.col + 0.5) * CellMetrics.size, y: (place.row + 0.5) * CellMetrics.size)
            try send(types[step], at: point, in: grid, of: controller)
        }
        try await settle()
    }

    private func openBeacons(_ games: Games) async throws -> StatusItemController {
        games.library.select(.beacons)
        let controller = StatusItemController(library: games.library)
        controller.open()
        try await settle()
        try await takeKeyboard(for: controller)
        return controller
    }

    @Test("Beacons by mouse: a click places, a drag rules out every cell on the way, as one step")
    func beaconsMouse() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = try await openBeacons(games)
        defer { controller.close() }
        func row(_ row: Int) -> [BeaconsBoard.Mark] { (0..<9).map { games.beacons.board.mark(row: row, col: $0) } }

        try await drag([(2, 3)], in: controller)
        #expect(row(2)[3] == .beacon)
        // One jump right across the row, as a fast drag arrives.
        try await drag([(2, 0), (2, 8)], in: controller)
        #expect(row(2).filter { $0 == .ruledOut }.count == 8 && row(2)[3] == .beacon)
        games.beacons.undo()
        #expect(row(2).filter { $0 == .empty }.count == 8)
        games.beacons.undo()
        #expect(row(2)[3] == .empty)
    }

    @Test("A click that slips a little is still a click, and one let go off the board is called off")
    func beaconsClickSlips() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = try await openBeacons(games)
        defer { controller.close() }

        // From just inside the cell's edge to just over it.
        try await drag([(4, 4.45), (4, 4.55)], in: controller)
        #expect(games.beacons.board.mark(row: 4, col: 4) == .beacon)
        #expect(games.beacons.board.mark(row: 4, col: 5) == .empty)
        // Straight off the bottom.
        try await drag([(8, 8), (11, 8)], in: controller)
        #expect(games.beacons.board.mark(row: 8, col: 8) == .empty)
    }

    @Test("A right-click rules a beacon's cell out, however the hand shakes, and goes on as a drag")
    func beaconsSecondaryClick() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let controller = try await openBeacons(games)
        defer { controller.close() }

        try await drag([(5, 5)], in: controller)
        try await drag([(5, 5), (5.1, 5.1), (5, 5.05)], secondary: true, in: controller)
        #expect(games.beacons.board.mark(row: 5, col: 5) == .ruledOut)
        games.beacons.undo()
        #expect(games.beacons.board.mark(row: 5, col: 5) == .beacon, "One step to undo")

        try await drag([(5, 5), (5, 7)], secondary: true, in: controller)
        #expect((5...7).allSatisfy { games.beacons.board.mark(row: 5, col: $0) == .ruledOut })
        try await drag([(5, 6), (5, 7)], secondary: true, in: controller)
        #expect(games.beacons.board.mark(row: 5, col: 5) == .ruledOut)
        #expect(games.beacons.board.mark(row: 5, col: 7) == .empty, "Begun on a ruled-out cell, it clears")
    }

    @Test("Beacons shows its rules the first time only")
    func beaconsRulesOnce() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        let key = Constants.SettingsKeys.hasSeenBeaconsRules
        UserDefaults.standard.set(false, forKey: key)
        func popovers() -> Int {
            NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }.count
        }
        games.library.select(.beacons)
        let controller = StatusItemController(library: games.library)
        defer { controller.close() }

        // Gone before they came up, they're kept for next time.
        controller.open()
        controller.close(returningFocus: false, immediately: true)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!UserDefaults.standard.bool(forKey: key))
        // Nor do they come up on a panel that's fading out.
        let opened = ContinuousClock.now
        controller.open()
        try await Task.sleep(for: .milliseconds(230))
        controller.close()
        // On a slow Mac the wait can run over, and then they'd come up before the close.
        let closedInTime = ContinuousClock.now - opened < .milliseconds(300)
        try await Task.sleep(for: .milliseconds(500))
        // The fade takes longer there too. The popover goes when the panel does.
        for _ in 0..<50 where controller.panel.contentViewController != nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(popovers() == 0)
        if closedInTime {
            #expect(!UserDefaults.standard.bool(forKey: key))
        }
        UserDefaults.standard.set(false, forKey: key)

        controller.open()
        for _ in 0..<30 where popovers() == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(UserDefaults.standard.bool(forKey: key))
        #expect(popovers() == 1)
        controller.close(returningFocus: false, immediately: true)
        try await settle()

        controller.open()
        try await Task.sleep(for: .milliseconds(800))
        #expect(popovers() == 0)
    }

    @Test("Statistics opens on the game that's on, and a past day is played in its own game")
    func statisticsPerGame() async throws {
        let games = bothGames()
        defer { games.cleanUp() }
        games.library.select(.beacons)
        AppWindows.showStats(library: games.library)
        defer { NSApp.windows.first { $0.title == String(localized: "stats_window_title") }?.close() }
        #expect(AppWindows.statsNavigation.game == .beacons)

        let yesterday = yesterdaySeed()
        AppWindows.playPastDay(seed: yesterday, of: .minesweeper, in: games.library)
        #expect(games.library.current === games.mines)
        #expect(games.mines.dailySeed == yesterday)
        #expect(games.beacons.dailySeed == seedFromDate(Date()))

        // Not a day it can be played on, so nothing changes.
        AppWindows.playPastDay(seed: 2020_01_01, of: .beacons, in: games.library)
        #expect(games.library.current === games.mines)
    }

    private static func find<View: NSView>(_ type: View.Type, in view: NSView?) -> View? {
        guard let view else { return nil }
        if let match = view as? View { return match }
        for subview in view.subviews {
            if let match = find(type, in: subview) { return match }
        }
        return nil
    }
}
