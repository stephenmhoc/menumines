# MenuMines - Development Guide

## Project Overview

MenuMines is a menu bar puzzle app for macOS with two games: Minesweeper (9x9, 12 mines) and Beacons (one beacon in each row, column and region of a 9x9 grid, none touching). Each has a daily puzzle that's the same for all players through deterministic seeding, and a streak, statistics and history of its own. More games are meant to follow: see [Games](#games).

## Technology Stack

- **Language:** Swift 5.9+
- **UI Framework:** SwiftUI
- **Target:** macOS 14+ (Sonoma) - required for @Observable macro
- **Key APIs:**
  - `NSStatusItem` and a non-activating `NSPanel` hosting SwiftUI (`MenuBarExtra` can't be opened, closed or given focus reliably)
  - `GameplayKit` `GKLinearCongruentialRandomSource` for seeded RNG
  - `.focusable()` + `.onKeyPress` on the board for keyboard input
  - `SMAppService.mainApp` for Launch at Login (no UserDefaults — system is source of truth)

## Directory Structure

```
MenuMines/
├── MenuMinesApp.swift          # App entry point, lifecycle and the menu bar icon view
├── AppWindows.swift            # Stats and Settings windows, and how they're sized
├── StatusItemController.swift  # Menu bar icon and game panel: opening and closing
├── StatusItemController+Dismissal.swift # What closes the panel: clicks elsewhere, other apps, sleep
├── StatusItemController+Position.swift # Where the panel goes: always under the icon
├── StatusItemController+Menu.swift # The icon's right-click menu
├── SettingsTabController.swift # Settings' toolbar pages, window title and height per page
├── GamePanel.swift             # The non-activating panel and its material backdrop
├── StatusIcon.swift            # Template image for the menu bar icon, kept in step with the game
├── MenuMinesIntents.swift      # App Intents: Open Game, Get Current Streak
├── GlobalHotKey.swift          # Optional global shortcut that opens the panel (Carbon hot key)
├── Constants.swift             # UserDefaults keys for settings
├── UpdateManager.swift         # Sparkle, compiled into released builds only
├── Info.plist
├── MenuMines.entitlements      # iCloud, and nothing else. Release only
├── PrivacyInfo.xcprivacy
├── Models/                     # Shared by every game
│   ├── AccessibilityAnnouncer.swift # Debounced VoiceOver announcements, Minesweeper cell descriptions
│   ├── AppStoreImport.swift    # Brings over the App Store version's results and settings, once
│   ├── DailyBoard.swift        # UTC seed/date conversion
│   ├── DailyHistory.swift      # Launch date, which past days can be played and how
│   ├── DailyRecord.swift       # Which of a game's days are finished on this Mac, and their stats
│   ├── DayWatcher.swift        # Rolls the games over at UTC midnight, wake and clock change
│   ├── GameKind.swift          # The games: storage prefix, launch day, session
│   ├── GameLibrary.swift       # Every game's session, and which one the player is on
│   ├── GameOutcome.swift       # What's worth saying when a game ends: new best, streak, unlucky
│   ├── GameResult.swift        # Win/loss result with timing, and PuzzleType
│   ├── GameSession.swift       # @Observable base of every game: daily rules, clock, saving, reset lock
│   ├── GameTimer.swift         # Monotonic game clock, MM:SS formatting
│   ├── MenuBarIconState.swift  # Menu bar icon state machine
│   ├── ResetAction.swift       # What the reset command does with a board, and its wording
│   ├── SavedGames.swift        # Which saved game to come back to
│   ├── SessionSnapshot.swift   # Where a game's saved games are kept
│   ├── StatsStore.swift        # A game's results, one store per game (`StatsStore.of`)
│   ├── StatsStore+PastDailies.swift # Past-daily results: metrics, recording, merging
│   ├── StatsSync.swift         # iCloud key-value sync, in Release only (`ICLOUD_SYNC_ENABLED`)
│   ├── Telemetry.swift         # The only file that talks to Sentry
│   ├── Minesweeper/
│   │   ├── Board.swift         # 9x9 grid, mine placement, reveal logic
│   │   ├── BoardSolver.swift   # Exact solver: was there a safe move, can a board be done without a guess
│   │   ├── Cell.swift          # Cell state enum
│   │   ├── GameSnapshot.swift  # A saved game
│   │   ├── MinesweeperSession.swift # The board, the moves, sharing
│   │   └── ShareTextGenerator.swift # Spoiler-free share text and play strip
│   └── Beacons/
│       ├── BeaconsPuzzle.swift # Regions and solution, and the generator. FROZEN
│       ├── BeaconsSolver.swift # What the generator deals by. FROZEN
│       ├── BeaconsBoard.swift  # The player's marks, clashes, solved or not
│       ├── BeaconsSession.swift # Moves, drags, undo, Show Solution, sharing
│       └── BeaconsSnapshot.swift # A saved game
├── Views/
│   ├── AboutWindow.swift       # The standard About panel and its credits
│   ├── CellView.swift          # One cell: state, accessibility, hover/press and motion
│   ├── BoardTheme.swift        # Board themes and their palettes (light, dark, Increase Contrast)
│   ├── BoardThemePicker.swift  # Settings' theme cards, each with a corner of a themed board
│   ├── CellTile.swift          # Tiles, flag and mine glyphs, the cell's click view
│   ├── ConfettiView.swift      # Win celebration animation
│   ├── ControlsPopoverView.swift # The footer's keyboard and mouse help
│   ├── FooterView.swift        # Share, flag mode, controls help and the gear menu
│   ├── FooterIconButtons.swift # The footer's hover-backed icon button and toggle styles
│   ├── GameBoardView.swift     # Minesweeper's 9x9 grid of cells
│   ├── BeaconsBoardView.swift  # Beacons' grid: region tiles, marks, and the mouse, drags included
│   ├── BeaconsRegionShape.swift # One region's rounded outline
│   ├── HeaderView.swift        # Timer, flag count, reset
│   ├── OutcomeBanner.swift     # Says it over the board for a few seconds
│   ├── MenuContentView.swift   # Game panel content for the current game: picker, keyboard handling, confirmations
│   ├── SettingsView.swift      # Settings' pages (`SettingsPage`) and their forms
│   ├── ShortcutRecorderView.swift # Records the global shortcut in Settings
│   ├── StatsWindow.swift       # Statistics: summary, recent results, toolbar tabs
│   ├── DailyHistoryView.swift  # The Daily History calendar where past days are picked
│   └── DailyHistoryTiles.swift # Its tiles, legend and colours
├── Resources/
│   ├── AppIcon.icon, AppIcon-Dev.icon # Icon Composer app icons, generated by scripts/make_app_icon.py
│   ├── Assets.xcassets         # Accent color
│   └── Localizable.xcstrings   # String Catalog, English the development language
MenuMinesTests/                 # XCTest and Swift Testing suites, hosted by the Debug app
├── AppStoreImportTests.swift   # What comes over from the App Store version, and what doesn't
├── AuditRegressionTests.swift  # Daily lifecycle, timer, iCloud sync, sharing, puzzle day
├── BeaconsPuzzleTests.swift    # The generator: sound, unbiased by number, and frozen; the board's rules
├── BeaconsRegionShapeTests.swift # Outlines hold their own cells and no others
├── BeaconsSessionTests.swift   # Beacons' moves, undo, clearing, results and restoring; GameLibrary
├── GamePanelBeaconsTests.swift # The panel suite: switching games, Beacons by key and mouse
├── GameStorageTests.swift      # Each game's keys are its own, and Minesweeper's never change
├── MinesweeperShorthand.swift  # `GameState` and other single-game names older tests use
├── BoardSolverTests.swift      # Solver soundness, no-guess random boards, daily boards frozen as shipped
├── ReviewRegressionTests.swift # Bugs from the December 2026 review, and game outcomes
├── BoardTests.swift, DailyBoardTests.swift, DailyBoardFairnessTests.swift
├── DailyCompletionTests.swift, DailyRolloverTests.swift
├── DailyHistoryTests.swift     # Launch bound, and which days are playable, practice or unavailable
├── DailyHistoryCursorTests.swift # The calendar's keyboard selection
├── GamePanelTests.swift        # Real key events sent to a real panel; windows, menus, icon
├── GlobalShortcutTests.swift   # Shortcut validation, storage and registration
├── GamePanelKeyTests.swift     # Same suite: Return, and the reset confirmation's keys
├── GamePanelPastDayTests.swift # Same suite: Daily History to the panel
├── GamePanelShortcutTests.swift # Same suite: recording the global shortcut in Settings
├── GamePanelSettingsPagesTests.swift # Same suite: Settings' tabs, titles and heights
├── GamePanelCloseTests.swift   # Same suite: closing from a key skips the fade
├── PastDaily*Tests.swift       # Play, recording, progress, replays, stats, iCloud, rules and compatibility
├── PastDailyTestHelpers.swift
├── GameState*Tests.swift       # Basic, chord, Codable, pause, persistence, selection, share, timer, win/lose
├── GameStateTestHelpers.swift
├── BoardThemeTests.swift, MenuBarIconStateTests.swift, SettingsTests.swift, SettingsViewLayoutTests.swift
└── StatsStoreTests.swift
scripts/                        # test.sh, set-version.sh, install-sentry-cli.sh, install-provisioning-profile.sh, check-signed-app.sh, check-sparkle-key.swift, release-direct.sh, notarize.sh, make_app_icon.py
```

## Project File and Build Identities

`project.yml` is the source of truth for the Xcode project; edit it and run `xcodegen generate`.
The generated `MenuMines.xcodeproj` stays committed so CI doesn't need XcodeGen.

| Configuration | Bundle ID | Icon | Sparkle | iCloud |
| --- | --- | --- | --- | --- |
| Debug | `com.merimerimeri.MenuMines.dev` | `AppIcon-Dev` | No | No |
| Release | `com.merimerimeri.MenuMines` | `AppIcon` | Yes (`SPARKLE_ENABLED`) | Yes (`ICLOUD_SYNC_ENABLED`) |

There's one app target. Debug has its own identity so it can't touch a real install's defaults, stats
or iCloud data. Because Debug compiles no Sparkle or iCloud code, `scripts/test.sh` also builds Release.

### App Icon

The icons are Icon Composer documents (`MenuMines/Resources/AppIcon.icon`, `AppIcon-Dev.icon`),
so macOS 26 draws them in Liquid Glass and in its dark, tinted and clear appearances. They're
layered SVGs in the original icon's style (a graphite fill, a grey board of bevelled tiles, a blue 1, a red flag) and are generated: change the shapes
or colours in `scripts/make_app_icon.py` and run it, rather than editing the documents by hand.
In the tinted appearances the flag and 1 turn white and the tiles fade, because tinting goes by
brightness and the dark flag would otherwise disappear. Xcode makes the `.icns` that macOS 14
and 15 use from the same document, so there's no separate PNG icon set. Look at a change with
`ictool` (inside Icon Composer.app), e.g.
`ictool MenuMines/Resources/AppIcon.icon --export-image --output-file out.png --platform macOS
--rendition TintedDark --width 512 --height 512 --scale 1`.

## Key Patterns

### Game Logic is Pure Swift
All game logic (the sessions, `Board`, `BeaconsBoard`) has no UI dependencies. This enables comprehensive unit testing without SwiftUI test harnesses.

### Views are Stateless
Views read from an `@Observable` `GameSession` and call methods on it. No view-local game state.

### Daily Seed Formula
```swift
// IMPORTANT: Use UTC timezone so all players get same puzzle globally
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "UTC")!
let seed = Int64(year * 10000 + month * 100 + day)
// Example: 2024-03-15 → 20240315
```

### Games

`GameLibrary` holds a `GameSession` per game and which one the player is on. The panel, the menu bar
icon and new Statistics windows follow the current one; Statistics can be turned to another.
`GameSession` has every rule in [State Management Rules](#state-management-rules), so a game gets
them by subclassing: it supplies a board and moves (under "What a game supplies") and calls `begin()`
on the first move that counts, `saveProgress()` after each one and `finish(_:)` when it ends.

- **Storage is per game.** `GameKind.storageKey` puts a prefix (`beacons.`) on everything a game keeps,
  in user defaults and iCloud. Minesweeper has none, because its data predates the others. Shared code
  always says which game: `StatsStore.of(game)`, `DailyRecord(game)`, `SavedGames(game)`. There's no
  default on purpose, and the tests' single-game names live in the test target only. Older versions
  read the plain names as Minesweeper's, so another game must never write one.
- **Switching** makes a new `GameView` (`.id(game)`). `GameLibrary.select` stops one clock and starts
  the other, and starts none unless the panel is up (`isShowing`), so switching there and back in one
  turn, or during the closing fade, can't leave a clock wrong. The picker over the board and ⌘1/⌘2 do
  it. The picker and `usesKeyboard` live in `MenuContentView`, outside the `.id`, so they outlast the
  switch, and so does the confirmation's state, because the picker is disabled while a question is up. With one game there's no picker.
  On macOS 26 the old board can take the keyboard focus with it, so the new one asks again a turn later
  (`giveBoardFocus`). macOS 27 doesn't show this: only CI does.
- **Generators are frozen once shipped**, solver included, and use nothing whose results or order the
  system could change (no `shuffled()`, no sets). `BeaconsPuzzleTests` holds them to it.

**Beacons:** a click places a beacon, a right-click or F rules a cell out, a drag rules out many (or
clears them, begun on a ruled-out cell) as one step, and ⌘Z or the footer's button undoes.
⌘⌫, the eraser or the gear menu's Clear Board takes every mark off as one step to undo, so it never asks. It isn't a reset: the clock runs on. A click that slips a few
points is still a click, and one let go off the board is called off. In both games a button still held as the panel
closes, or as a question comes up, plays nothing after it (`GameView.play`). The rules pop up on the first visit only. Cells a beacon rules out get a small cross by themselves. A clash is shown (by the rules only, never by
the solution) with a badge as well as by position, and regions have outlines and numbers for VoiceOver as
well as colors. Cells are rounded tiles like Minesweeper's, and each region is one rounded shape around its
tiles (`BeaconsRegionShape`), with the plate showing between regions. Regions are numbered in reading order: numbered any other way, the color can give the
beacon away. The generator turns or mirrors each puzzle at random, so no corner is favored, and allows at
most two two-cell regions. Nothing loses it but Show Solution, always confirmed, which counts as a loss. It's also how
an unfinishable daily is got out of the way, since one under way is carried over until it's done. The
clock starts at the first mark, though the puzzle can be read before it, so times aren't comparable between players.

**Adding a game:** a `GameKind` case (stored name, `launchSeed` set to its release day in UTC, wording),
a snapshot that conforms to `SessionSnapshot`, a `GameSession` subclass, a board view and its case in
`GameView.board`, its counter in `HeaderView`, its rows in `ControlsPopoverView`, strings, and tests like
Beacons'. Leave it out of `GameKind.released` until it's ready.

### Menu Bar Shell
AppKit owns the shell and SwiftUI draws the content. `StatusItemController` runs the icon and the
non-activating game panel, `AppWindows` builds Stats and Settings, and About is the standard
panel. Each panel open makes a new hosting controller, because `MenuContentView`'s `onAppear`/`onDisappear` start and stop the
game clock. The SwiftUI `Settings` scene is an empty placeholder, since an app must declare a scene.
`GamePanelTests` sends real key events to a real panel, so run them after changing focus handling. A click
anywhere else, or another app coming forward, closes the panel as it should, so using the Mac during a run
fails them with "The previous key closed the panel": run them again hands off before looking for a bug.

- **Icon:** `StatusIconUpdater` draws a template `NSImage` per `MenuBarIconState` (an SF Symbol
  grid with a badge in a punched-out ring) into the square status item, following the game by
  observation and the settings through user defaults. The button stays highlighted while the panel
  is up. Only a right-click or a Control-*click* opens the icon's menu: VoiceOver presses with
  Control held and must open the game. The menu carries the gear menu's app-wide items (keep the
  two in step); New Game/Restart and Back to Today stay in the gear menu.
- **Panel:** opens instantly and fades out over 0.15s (no fade under Reduce Motion, nor when a key
  closed it, Esc, ⌘W or the shortcut, since it stays key while it fades and typing straight after
  must reach the player's app). `isOpen` turns
  false and the clock pauses the moment it starts closing; input is dropped during the fade, and
  opening again during the fade brings the same content straight back (a new host there would have
  the old one's disappear pause the clock after the new one's appear). The content sits on Liquid Glass (`NSGlassEffectView`) on
  macOS 26 and the popover material with a hairline outline before it (`PanelBackdropController`);
  `MenuContentView` has no background of its own, and the board has a solid plate. Esc and ⌘W close
  it. It also closes on a Space change, another app activating, display sleep, screen lock and a
  user switch, and follows the icon when the screens change.
- **Position:** the panel always hangs directly under the icon, centred on it and clamped to the
  icon's screen, whichever way it opens (click, shortcut, relaunch, `openFromWindow`). The icon's
  frame is read afresh each time (`iconAnchor`), and content that changes height keeps the top edge
  pinned and grows downwards. Only when the button has no window, its window isn't up, or it lies
  off every screen (a hidden icon) does it fall back to the top middle of the main screen.
  `StatusItemController.panelOrigin(for:under:fallbackScreen:)` is pure, and tested as such.
- **Ways in:** a click, the optional global shortcut (`GlobalHotKey`, off by default, set in
  Settings, saved under `Constants.SettingsKeys.globalShortcut`), and launching the app again from
  Finder or Spotlight (`applicationShouldHandleReopen`). The last two leave the app active when one
  of its windows is in front, so they open as `openFromWindow` does and closing gives focus back.
  Recording a shortcut (`ShortcutRecorder`) turns the shortcut off and takes every key in the app,
  so it ends when its window closes or resigns key, and a key in any other window ends it and goes
  on. SwiftUI's `onDisappear` isn't called when an `AppWindows` window closes.
  Standard equivalents (⌘Q, ⌘W, ⌘C, the game's ⌘R and so on, `GlobalShortcut.isStandardShortcut`)
  are turned down, and a saved shortcut another app holds shows as unavailable in Settings
  (`GlobalHotKey.isSavedShortcutUnavailable`) rather than as set.
- **Windows:** Stats, Settings and About can't be minimised, join the active Space over full-screen
  apps, and Stats and Settings reopen where they were left. A closed window's controller is let go.
  `yieldFocusIfNoWindowsRemain` hides the app only when no titled window of any kind (Sparkle,
  alerts) is left besides the closing one. The main menu routes About, ⌘, and ⌘W to
  the app's own windows, since the SwiftUI `Settings` scene is a placeholder.

### Board and Panel Content

- **Look:** covered cells are raised tiles (`RaisedTile`, continuous corners, top highlight), opened
  cells flat (`RecessedTile`: lighter than the plate in light mode, set into it in dark), on a solid
  `BoardPlate`. Numbers are SF Rounded bold; the flag is the `flag.fill` symbol (`FlagGlyph`) and
  the mine is drawn (`MineGlyph`). After a loss a flag on a safe cell shows as `flag.slash.fill`,
  and VoiceOver says so. With Increase Contrast, tile edges and digits get heavier. Nothing on the
  board is colour-only.
- **Themes:** every colour and corner on the board comes from the `BoardPalette` of the player's
  `BoardTheme` (Classic, Retro, Forest, Midnight; stored under `Constants.SettingsKeys.boardTheme`,
  Classic when absent or unknown). `MenuContentView` puts the theme in the environment
  (`\.boardTheme`) and tiles and glyphs read it through `BoardPaletteReader`, which also gives the
  light, dark and Increase Contrast version. Classic is the system look: system number colours and
  red flag. Themes change only the board; the panel, header and footer keep the system's look, so
  the header's flag stays system red. Beacons takes `regions`, nine colours
  (`RegionColors`, computed to be far apart, with contrast measured by `BoardThemeTests`), and inks for what's on them. Every theme needs eight distinct
  number colours and nine region colours in every
  appearance (`BoardThemeTests`). Stored names are players' settings: never rename a case.
- **Hit areas:** cells sit edge to edge (`CellMetrics.size` 29pt) and draw their gap inside, so no
  click lands between cells. `ClickableNSView` accepts the first mouse; left click reveals on
  release, right/Control-click flags on press, middle click chords. A covered cell draws sunken
  while held. Hover and press feedback only while the game is in play.
- **Keyboard:** arrows, Space or Return, F, ⌘C to copy a finished result. The selection ring shows
  once the player steers by keyboard, including when Tab (Keyboard Navigation) brings focus back to
  the board, and from the start when the global shortcut opened the panel. While it isn't showing,
  the first Space, Return or F only shows it: opening a cell the player can't see is selected can
  lose the day's only game. A day's board starts with its marked safe cell selected. Space and
  Return do what a click would, flag mode included. Hovering hides the ring only if the pointer really
  moved since the last key, since a board drawn under a resting pointer counts as hovering. A held key
  is swallowed rather than beeping.
- **Redraws:** only `GameClockText` in the header reads `elapsedTime`, and `CellView` is
  `Equatable`, so the clock's tick doesn't rebuild the board. Keep body reads of `elapsedTime` out
  of `MenuContentView`.
- **End of a game:** `GameSession.outcome` holds what's worth saying (`GameOutcome`): a new best time, no
  flags used, the streak, or after a loss whether a safe move existed. `OutcomeBanner` shows it for a
  few seconds without taking clicks, and VoiceOver hears it in the result's announcement. Never says
  where anything was. The streak follows Show streaks, and is only for a daily finished on its day.
- **Motion:** reveals are instant. Flags pop in over 0.12s, a lost game's mines and a won game's flags
  spread from the cell that ended it over about 0.2s, the reset confirmation fades in, confetti eases and is cleared when
  a new board arrives. All of it is off under Reduce Motion (read from the environment).
- **Footer:** icon buttons are 24pt with a hover backing; flag mode is a toggle, which gives its place to
  a New Game (or Restart) button once the game is over. Share hands over the
  result's text (and drags it), Copy puts it on the clipboard and keeps its width when it says
  Copied. On a finished past day, Back to Today and Restart are icons so the footer fits the board.
  The reset confirmation's default button is Cancel. The board stays focusable under it and lets its
  keys go by: toggling `.focusable` detaches SwiftUI's key view, and the board then lost the keyboard.

### Settings, Statistics and About

- **Settings** is a Mac settings window of pages (`SettingsPage`), a toolbar tab each in an
  `NSTabViewController` (`SettingsTabController`, `.preference` toolbar style): General (launch at
  login, shortcut, Menu Bar), Game (continuous play, confirm reset, Statistics), Appearance (the
  board theme, `BoardThemePicker`) and Advanced (Privacy when crash reporting is compiled in,
  Updates in a released build, Build in a development one). The window is titled for its page, as the HIG asks, so tests find it by
  `AppWindows.settingsIdentifier`, not its title. It reopens on the last page for the session.
  Each page is a grouped form; labels are sentence case with a one-line description in plain HIG
  voice. The window is as tall as the page, follows it when the page changes (`AppWindows.fit`,
  top edge pinned) and scrolls only when the screen is shorter.
- **About** is AppKit's standard About panel (`NSApp.orderFrontStandardAboutPanel`): name, version
  and copyright come from the Info dictionary, the credits add the description, support address
  and, in a development build, that it is one. `AboutWindow.show` treats it like the app's own windows (panel out of the way,
  raised over other apps, joins the active Space, focus handed back on close through
  `AppWindows.windowWillClose`). AppKit builds a new panel after one is closed, so a closed one is
  never reused. In a synchronous test, reopening it inside one autorelease pool crashes AppKit;
  drain a pool between opens (the real event loop does).
- **Window size** is always set by `AppWindows.show`, never taken from a saved frame (only the
  position comes back) and never below the window's `minimumContentSize`. Content that scrolls,
  such as Settings' grouped form, reports next to no fitting height, so it passes
  `idealContentSize` (Settings measures a non-scrolling copy, `SettingsView.idealContentSize(for:)`), its
  host has no `sizingOptions`, and the form fills and scrolls in the window.
  `GamePanelWindowSizeTests` covers it, including a tiny saved frame.
- **Statistics** has its tabs (Summary, History, Recent) as a segmented control in a unified
  toolbar (`sceneBridgingOptions = [.toolbars]`, title hidden beside it). Summary and Recent are
  grouped forms of `LabeledContent`, with `ContentUnavailableView` when there's nothing yet; times
  are spoken through `TimeInterval.spokenDuration` and an empty figure as "no data". Reset
  Statistics… is a push button, and the reset alert names its game, resets the one it was asked
  about even if the window is turned to another, and says it reaches every Mac when iCloud sync is
  compiled in. The content reports its height, and `AppWindows.fit`
  resizes the window to it with the top edge pinned, animated unless Reduce Motion is on. It
  works in the toolbar-free part of the content (`contentLayoutRect`), so it can be asked again.
- **Daily History** (`DailyHistoryView.swift`, tiles in `DailyHistoryTiles.swift`) always lays out
  six weeks, so its height never changes with the month. The grid is one focusable control with
  a selected day (`DailyHistoryCursor`, pure and tested): arrows move it across months, Page
  Up/Down change month, Home goes to today, and Return/Space or a double-click play it. A click
  only selects, and the line under the grid gives the day's result and what playing it records,
  with a default Play, Continue or Replay button. VoiceOver still reaches each tile, with its
  label and hint, and activating one plays it. Moving the selection announces the day it rests on
  (its tile's label, `DailyHistory.Day.spokenLabel`, debounced). Every way in goes through `onPlay`, which is
  `AppWindows.playPastDay`. Wins are system green and losses system red whatever the accent;
  the accent means playable (today's ring, an unplayed day). Increase Contrast strengthens fills
  and outlines, and days with no board have no tile at all.
- **Launch at login** is read from `SMAppService`, never stored, and read again whenever the app
  becomes active. `.requiresApproval` shows as on, with a line and an Open Login Items button.

Picking a day in Daily History goes through `AppWindows.playPastDay`: Stats closes and the panel
opens on that board (`StatusItemController.openFromWindow`). The app is still active at that
point because Stats activated it, so `AppWindows.yieldFocusIfNoWindowsRemain` leaves it alone while
the panel is up, and closing the panel is what hands focus back.

### Agent App Configuration
Set `LSUIElement = YES` in Info.plist to hide from Dock. The UI must provide a Quit button since there's no Dock icon to right-click. `LSApplicationCategoryType` is set to `public.app-category.utilities` (not `puzzle-games`) to prevent macOS Game Mode from activating.

## Distribution & Sparkle Auto-Updates

The app is a direct download, signed with a Developer ID, notarized, and updated by Sparkle 2.x. It was
on the Mac App Store until December 2026, and won't be again.

**Players from the App Store version** have their data in that version's sandbox container
(`~/Library/Containers/com.merimerimeri.MenuMines`), which an unsandboxed app with the same bundle ID
doesn't read. `AppStoreImport` takes it over, once, before anything else reads the settings: settings
not made here, and game by game, everything if this version hasn't been played. If it has, results are merged
in (past any reset made here) and unfinished dailies come along where they don't clash. A failed read is tried again, three times in all.

### How Updates Work

- **DMG** is for first-time manual downloads (drag-to-Applications UX)
- **ZIP** is for Sparkle auto-updates — Sparkle handles ZIP natively without XPC installer services
- The `appcast.xml` `<enclosure>` points to the ZIP, not the DMG
- Release notes use inline `<description><![CDATA[...]]></description>` in the appcast (not `<sparkle:releaseNotesLink>` which renders the full GitHub page in Sparkle's WebKit view)
- Custom release notes can be passed via `RELEASE_NOTES_HTML` env var; defaults to a generic message
- **Gentle reminders:** `UpdateManager`'s `UpdateReminder` (`SPUStandardUserDriverDelegate`) never
  lets a scheduled check put Sparkle's window over the player's app. A found update sets
  `UpdateManager.isUpdatePending`: a dot on the menu bar icon (and "update available" in its
  VoiceOver label), and "Update Available…" in place of "Check for Updates…" in the gear and
  right-click menus. Choosing it shows Sparkle's window, in front; attention or the session ending
  clears the mark. Checks the player starts are shown at once, as before.
- Settings → Updates: automatic checks, automatic download and install (disabled while checks are
  off), the last check date and Check for Updates…. Debug compiles none of it.

### Sandbox and Entitlements

The app must NOT be sandboxed: Sparkle's installer fails with the sandbox on, because its XPC services
can't communicate through it. Its one entitlement is for iCloud key-value storage, which `StatsSync` uses.

That entitlement is a restricted one: macOS kills an app that has it as it starts, unless the
provisioning profile embedded in it allows it **and names the certificate that signed it**. Signing and
notarizing succeed regardless, so `scripts/check-signed-app.sh` starts the finished app
(`--launch-check`, which quits before reading anything) before a release goes further. The profile and
the certificate are a pair: a new certificate needs a new profile, and both secrets change together.
A Release build signed without that profile won't open.

The store's identifier is the App Store version's, so its players' results are already in it. Never
change it. Resets from before the two shared it are ignored (`DailyResultsCloud.firstSharedReset`):
they'd erase results played here that were never in iCloud. Game Center isn't available outside the App Store.

### Release Flow

Both `scripts/release-direct.sh` and `.github/workflows/release-direct.yml` follow the same pipeline:

1. Install the provisioning profile, then build & archive the `MenuMines` scheme in its `Release`
   configuration, and check that the exported app opens
2. Notarize the app, then create and notarize the DMG
3. Create a ZIP from the same staged `MenuMines.app` for Sparkle
4. Sign the **ZIP** (not DMG) with Sparkle's `sign_update` tool
5. Generate `appcast.xml` with inline release notes and ZIP enclosure
6. Sign the finished appcast and verify it. `SURequireSignedFeed` is on, so installed copies turn down
   an unsigned one; never edit the file after signing
7. Upload DMG + ZIP + appcast to GitHub release

The feed URL must name the repository's current owner directly.

The release jobs hold signing keys, so: no third-party actions, first-party ones pinned to a commit,
`sentry-cli` pinned to a digest (`scripts/install-sentry-cli.sh`), key files private to the user and
removed as soon as they've been used, and workflow inputs passed through `env`, never into a script.
`scripts/check-sparkle-key.swift` stops a release whose signing key isn't the one the app checks for.

### Key Files

- `MenuMines/Info.plist` — `SUFeedURL`, `SUPublicEDKey`, `SUEnableAutomaticChecks`
- `MenuMines/UpdateManager.swift` — `SPUStandardUpdaterController` init (behind `SPARKLE_ENABLED` flag)

## Releasing

See the [Distribution section in README.md](README.md#distribution) for the release workflow, tag convention, and required GitHub Secrets.

## Build Commands

```bash
# Regenerate the project, run tests, and build the released configuration
scripts/test.sh

# Build release (unsigned, since signing it takes the provisioning profile)
xcodebuild -scheme MenuMines -configuration Release CODE_SIGNING_ALLOWED=NO

# Run tests (code signing must be disabled to avoid Team ID mismatch errors)
xcodebuild test -scheme MenuMines CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=""

# Clean build
xcodebuild clean -scheme MenuMines
```

## Testing Requirements

**Tests must always be run:**
- After any substantive code change, even if not explicitly asked
- Before every commit

This is non-negotiable. CI runs on PRs, but only after a push, so a local run comes first.

## Accessibility

MenuMines must be fully playable with VoiceOver. Accessibility is a core requirement, not an afterthought.

### Required Accessibility Features

1. **Cell Labels** - Every cell needs a descriptive accessibility label:
   - Hidden cells: "Row X, Column Y, covered" or "Row X, Column Y, flagged"
   - Revealed cells: "Row X, Column Y, 1 adjacent mine" (or "3 adjacent mines") or "Row X, Column Y, empty"
   - Mines: "Row X, Column Y, mine"

2. **State Announcements** - Use `AccessibilityNotification.Announcement` to announce:
   - Game win: "You won in 1 minute, 5 seconds." (`TimeInterval.spokenDuration`)
   - Game loss: "Game over. You hit a mine."
   - Timer updates (on demand, not continuously)

3. **Keyboard Navigation** - Already implemented via arrow keys + Space/Return/F (see Controls)

4. **Control Labels** - All buttons need accessibility labels:
   - Face button: "New Game" or "Restart" (`ResetAction.title`), value the game status
   - Timer display: label "Elapsed time", value `spokenDuration` ("1 minute, 5 seconds")
   - Mine counter: "3 flags placed, 9 mines remaining"

### Implementation Notes

```swift
// Cell accessibility label example
.accessibilityLabel(cellAccessibilityLabel(row: row, col: col, cell: cell))
.accessibilityHint(String(localized: "cell_hint_reveal_or_flag"))  // "Reveals this cell."

// State announcement example
AccessibilityNotification.Announcement(String(localized: "announcement_lose")).post()
```

Hints say what happens, as a sentence ("Reveals this cell."), never which gesture to make: VoiceOver
already says how to activate, and lists custom actions such as Flag itself. A control's label is its
name, and anything that changes, such as the face's game status, goes in its value.

### Testing Accessibility

Use these tools to verify accessibility:
- **Accessibility Inspector** (Xcode → Open Developer Tool): Check labels and traits
- **VoiceOver** (Cmd+F5): Play through the entire game with VoiceOver enabled
- Test all game states: initial, in-progress, won, lost

## Code Style

- SwiftLint with default rules (`swiftlint lint MenuMines MenuMinesTests`). Nothing runs it automatically and the tree
  doesn't lint clean yet, mostly short `r`/`c` loop names, so the rule for now is not to add violations
- No force unwraps (`!`) - use `guard let` or `if let`
- Prefer `struct` over `class` where possible
- Use `@Observable` (Swift 5.9) over `@ObservableObject`

## Game Constants

- Board size: 9x9 (81 cells)
- Mine count: 12
- **Daily puzzles**: the board is fully determined by the seed and is never modified during
  play. Mines are placed avoiding a seed-derived opening cell. The board starts fully covered
  and that cell is marked with a dot (`MinesweeperSession.startHint`) until the first reveal, so every
  player can start from the identical position. Opening a mine loses — nothing is relocated
  to protect the player. Flags can be placed before the first reveal; they don't start the clock.
- **Past dailies and replays**: an earlier day's board, by the daily rules above. Nothing is
  relocated (`PuzzleType.usesDailyBoard`).
- **Random puzzles**: first click is always safe, and the board never needs a guess. On the first
  click `Board.dealForOpening` moves mines out of the 3x3 around it (`clearAreaForOpening`) and deals
  again until `BoardSolver` can finish the board, keeping any flags already placed. The board depends
  on where the player clicked.
- About one daily in five can't be finished without a guess. That's known and stays: dealing dailies
  differently would give people on different versions different boards for the same day.
  `BoardSolverTests.dailyBoardsAreFrozen` guards it.

The split exists because relocating mines around the first click made two people playing the
same daily play *different* boards. Do not
reintroduce relocation for daily puzzles — `DailyBoardFairnessTests` guards this.

## Workflow

### Linear
User stories are tracked in Linear under the MenuMines project.

**Before starting work:**
1. Move the issue to "In Progress" status
2. Read the full issue description to understand acceptance criteria
3. Check blocking issues are resolved

**While working:**
- Commit incrementally as you complete parts of the story
- Update AGENTS.md with new learnings or instructions

**When done:**
- Ensure all acceptance criteria are met
- Leave the issue in "In Progress" status (do NOT move to "Done" - another process handles that)

### Linear Details
- Organization: `merimerimeri`
- Project: MenuMines (`sweep-f5976e94df09`)
- Issue prefix: `MER` (e.g., `MER-23`)
- Workflow: Todo → In Progress → Done

### Subagent Models
- Use Fable only for planning: designing an approach, auditing, investigating a root cause.
- Use Opus or Sonnet for execution: editing code, running tests, making the changes.

## State Management Rules

The app maintains consistent behavior across resume, pause, completion, and recovery scenarios. These
rules are every game's (`GameSession`). Where a flag, mine or reveal is named, that's Minesweeper.

### Puzzle Types

| `PuzzleType` | What it is | Recorded | Streaks, daily stats | Reset |
| --- | --- | --- | --- | --- |
| `.daily` | Today's board, started on its day (may be finished after it, see below) | `StatsStore.results`, once per day | Yes | Locked once started |
| `.random` | New Game after the daily | `StatsStore.results`, every game | All-games stats only | Free |
| `.pastDaily` | An earlier day with no result, played for the first time | `StatsStore.pastDailyResults`, once per day | Never | Locked once started |
| `.practice` | An earlier day that already has a result | Never | Never | Free |

**Streaks mean "played on the day", and that is kept by storage, not by filtering.** Past-daily
results live in their own array, UserDefaults key and iCloud keys. Nothing that computes streaks,
daily stats or all-games stats reads them, so a missed day can be filled in on
the calendar without ever joining or repairing a streak. Do not move them into `results`.

- Past days run from `DailyHistory.launchSeed` (2026-01-31, the day v1.0.0 was published) through
  yesterday, UTC. Earlier days, today and future days can't be picked.
- `GameSession.playPastDay(seed:)` is the one way in. A day with no result starts or resumes a
  `.pastDaily`, and a day with a result of either kind is a `.practice` replay.
- If a day has both an on-the-day result and a past-daily result (two Macs, before syncing), the
  on-the-day one is shown and counted. `pastDailyResults` leaves that day out, so no day counts twice.
- A past daily never touches `dailyCompletionSeed`, `dailyStats_<seed>` or the menu bar icon's
  "today" state.
- Daily History is the only way to an earlier day. The panel doesn't offer one: an earlier
  "Play a Missed Day" button and gear-menu item duplicated the calendar and were removed.
- A random game under way when the player goes to a past day is held in memory (never on disk) and
  Back to Today returns to it, if today is still done and no daily is under way. Otherwise Back to Today goes to today's puzzle as usual.
- Versions up to 1.0.22 can't decode `"pastDaily"`. Past dailies are only ever written under keys
  those versions don't read, so keep them out of `gameSnapshot`, `gameSnapshot.daily`,
  `gameResults` and the `results.*` iCloud keys.

### Carried-Over Dailies

A daily started before UTC midnight and still `.playing` afterwards is **carried over**. It's the
player's one attempt at that day, so it's treated as that day's game in progress everywhere:

- **It stays a `.daily` and counts on its day.** Finishing it records an on-the-day result for its
  seed (streak, daily stats, `dailyCompletionSeed` only moves forward), whenever it's finished. The rule is
  simply "started on its day": it doesn't depend on continuous play, relaunches or visiting other days.
- **It's never dropped.** It lives in `gameSnapshot` (or on the board) until it's finished. Launch
  restores it whichever way continuous play is set (`restoreFreshGame` used to drop it with continuous
  play on), rollover never clears it, and Back to Today from a past day returns to it.
- **It can't be reset.** Today's puzzle waits until it's finished.
- **There's never a second attempt at its board.** `GameSession.playPastDay` puts the carried-over game
  back when its day is picked, instead of starting a `.pastDaily`, and clears any `gameSnapshot.past.<seed>`
  for that day. Daily History shows the day as `DailyHistory.Day.carriedOver` (in progress, "counts as
  played on the day"), ahead of any result synced from another Mac, because picking it always resumes
  this game. It's in `pastDailySeedsInProgress`.
- `SessionSnapshot.carriedOverDaily(todaySeed:)` and `GameSession.carriedOverDailySeed` find it.

Why not convert it into a `.pastDaily`: midnight UTC falls in the afternoon or evening for much of the
world, so games that span it are common, and they've always counted on their day. Converting only on
some paths (say, a relaunch with continuous play on) would make the same game count differently
depending on the setting.

### Completion
- **Completion = win or loss**: A daily puzzle is complete when the game status becomes `.won` or `.lost`
- Both outcomes mark `dailyCompletionSeed` in UserDefaults
- Both outcomes record stats (once per day, deduped by seed), before the game's end returns to the
  caller: the day is already marked done, so quitting in between would lose the result. Only the iCloud
  sync waits a turn (`StatsStore.syncSoon`), because it can come back and change the board
- A day finished while the clock was set ahead leaves `dailyCompletionSeed` in the future. Until that
  day comes, a day counts as complete if it has `dailyStats_<seed>`, and streaks ignore future days
- A Mac that wakes on a day another Mac already finished shows it finished, never a fresh board

### Timer Behavior
- **Starts**: On first `reveal()` call (not on flag)
- **Pauses**: When menu bar popover closes (`onDisappear`)
- **Resumes**: When popover reopens (`onAppear`) if status is `.playing`, and whenever another board is
  put in an open panel (Back to Today, and `AppWindows.playPastDay`, which can run
  with the panel already up when a calendar tile is activated from the keyboard or VoiceOver).
  `resumeTimer()` leaves a running clock alone, so a second call is harmless
- **Stops**: On win, loss, or reset

### Reset Lock
- Only a game that will be recorded, and is under way, is locked. Once today's puzzle is complete (win or
  loss), New Game deals a random board, and the day's result stands
- Continuous play has no say in that. It's where the app opens once the daily is done: on a random board,
  or with it off on the finished daily, which the panel goes back to unless a random game is under way
  (`checkContinuousPlaySetting`). It used to lock New Game too, and a player who had lost was stuck
- Today's daily can't be reset once started, because a reset would be a free retry at a ranked board
- A daily carried over from an earlier day can't be reset either: dropping it would leave its day
  unplayed, free to start again as a recorded past daily on a board the player has seen
- A past daily can't be reset once its first cell is revealed, for the same reason. Before that a reset
  only clears flags, and once it's finished a reset replays the board as unrecorded practice
- A replay (`.practice`) can always be reset
- Enforced in: HeaderView emoji, FooterView menu and New Game button, keyboard shortcut (⌘R)
- The command is named for what it does (`GameSession.resetAction`, which mirrors `reset()`): **New
  Game** when it deals a random board or moves on to today's puzzle, **Restart** when the same board
  starts again. Its hint, the confirmation and the face's tooltip and VoiceOver label all follow it.
  ⌘R in every case: one key for the one command, whatever it's called on this board

### Persistence

**Storage Keys** (Minesweeper's; another game has the same ones after its prefix):
- `gameSnapshot`: Active game state (cleared when starting random puzzles). A daily, today's or carried
  over, is saved here after every move (reveal, chord, flag) while it's under way, so a crash or force
  quit never rolls it back or hands out a fresh board
- `gameSnapshot.daily`: Completed daily puzzle with full board state (preserved until day changes)
- `dailyCompletionSeed`: Tracks if today's puzzle was completed
- `dailyStatsRecordedSeed`: Prevents duplicate stats recording
- `dailyStats_<seed>`: Stores DailyStats struct for each completed day
- `gameSnapshot.past.<seed>`: A past daily left in progress, one per day. Written after every move
  and whenever the game is left, cleared when it's finished. This is what stops a restart being a retry.
  Never exists for a day that has a carried-over daily
- `gameResults`: On-the-day daily results and random results (`StatsStore.results`)
- `pastDailyResults`: Past-daily results (`StatsStore.storedPastDailyResults`), one per day
- `statsResetAt`: When statistics were last erased. Covers both kinds of result

**iCloud keys:** `results.<yyyymm>` for on-the-day results, `past.<yyyymm>` for
past dailies, `statsResetAt`, and the read-only legacy `dailyResults`. Incoming results that couldn't be
real (`GameResult.isPlausibleDailyResult`) are left out. Both kinds merge the same
way: one result per day, the first finished.

**IMPORTANT: The daily namespace (`gameSnapshot.daily`) is absolutely necessary.**

When a user completes a daily puzzle with continuous play ON, then plays random puzzles, then turns continuous play OFF, they must see their completed daily puzzle with the exact revealed cell pattern—not a fresh hidden board. The stats fallback only stores metadata (won/lost, time, flags) but NOT the board state. The daily namespace preserves the full board state so the visual representation is correct when toggling continuous play off.

Do NOT attempt to simplify by removing the daily namespace in favor of stats-only restoration.

### Error Recovery
When app launches:
0. A daily in progress always comes back, today's or carried over from an earlier day, whichever way
   continuous play is set. Otherwise a launch starts on today: a past daily in progress waits under
   its own key until its day is picked again from Daily History
1. Try to load snapshot → restore full state if valid and today's seed
2. If snapshot missing/corrupted but daily complete → restore from stats (won/lost, time, flags)
3. Otherwise → fresh game with today's board

### Share Text
Boards are identical for everyone, so a grid would hand out the solution. Share text carries a
strip of `PlayStep`s (opens, cascades, chords, flags) describing how the player got there, and
says nothing about where. The header says what kind of game it was: a past daily names its day and
adds "(played later)", and a replay says it's a replay.

### Share Availability
- Share button visible when `status == .won || status == .lost`
- Persists after relaunch because snapshot preserves status

### Daily Seed
```swift
// All date-based logic uses UTC timezone
let seed = Int64(year * 10000 + month * 100 + day)
// Example: 2026-01-25 → 20260125
```

## Testing Strategy

Core game logic must be thoroughly tested since we use concrete types without protocols. Test the actual classes directly—no mocks needed.

**Required coverage:**
- Unit test all game logic (each game's board and session, `DailyRecord`, `SavedGames`)
- Test win/lose conditions
- Test reveal cascading behavior
- Test first-click safety on random puzzles (mine relocation)
- Test timer start/pause/resume behavior
- Test deterministic seeding produces identical boards
- Test UTC timezone consistency (same Date produces same seed regardless of local timezone)
- Test keyboard selection movement and bounds

**Accessibility testing (required before release):**
- Verify all cells have correct accessibility labels
- Test full game flow with VoiceOver enabled (Cmd+F5)
- Confirm win/loss announcements are spoken
- Verify keyboard navigation works with VoiceOver focus

**Optional:**
- UI testing (focus on logic correctness first)

## Localization

The app is structured to support future localization. Follow these guidelines to keep it localization-ready.

### String Handling

**Never hard-code user-facing strings.** All text shown to users must go through the String Catalog:

```swift
// ❌ Bad - hard-coded string, or a value glued on in code
Text("Reset")
String(format: String(localized: "cell_state_mines"), count)   // %d ignores the locale

// ✅ Good - a semantic key, with values interpolated into it
Button(String(localized: "quit_menu_item")) { ... }
String(localized: "cell_state_mines \(count)")              // key "cell_state_mines %lld"
```

**Emojis are locale-independent** and don't need localization: 🚩 (share text), 🙂, 😮, 😎, 😵, 🎉

### The String Catalog

All user-facing text is in `MenuMines/Resources/Localizable.xcstrings`, with English as the
development language. The app bundles it (it's under `MenuMines/`, which `project.yml`
takes whole). Keys are semantic (`reset_new_game`, not "New Game"). Every entry is marked
`"extractionState" : "manual"`: the catalog is the source, and some keys are only reached through a
variable or a ternary, which Xcode's extraction can't see and would otherwise mark stale.

- **A string with values** is keyed by its name plus the specifiers its interpolation produces: Int
  gives `%lld`, String gives `%@`. `String(localized: "share_solved \(time) \(marked) \(mines)")`
  looks up `share_solved %@ %lld %lld`. Give the English value positional specifiers (`%1$@`,
  `%2$lld`) when there's more than one, so a translation can reorder them. Interpolation also formats
  numbers for the locale, which `String(format:)` doesn't.
- **Plurals** are catalog plural variations, never a "one" key and an "other" key picked in code. A
  string with two counted values uses substitutions (`flag_count_accessibility %lld %lld`,
  `share_play_line %lld %lld %lld`).
- **Whole phrases, not glue.** Don't build a sentence from pieces with keys like `"%@, %@"`,
  `"%@: %@"` or a prefix wrapped round another phrase: give each variant its own key
  (`stats_recent_won_accessibility`, `stats_calendar_day_today_won`), use a label and a value for
  VoiceOver, or `.formatted(.list(type: .and))` / `.or` for a real list.
- **Not for the catalog:** text that isn't language, through `Text(verbatim:)` so Xcode doesn't add
  it as a key: board numbers and the mine counter (game glyphs, like the clock), emoji and previews.

Adding a string:
1. Add the key to `Localizable.xcstrings` (in Xcode's catalog editor, or as JSON keeping the file's
   formatting), with its English value, `manual` extraction state and plural variations if it counts.
2. Look it up with `String(localized:)`, interpolating its values.
3. Use a key that says what it's for, not what it says.
4. If it has values or plurals, cover it in `LocalizationTests`: a key missing from the catalog comes
   back as the key itself, so comparing the English output catches it.

### Wording

- Buttons and menu items are title case ("New Game", "Reset Statistics…"); descriptive text, toggle
  labels and footers are sentence case. An ellipsis only where the command asks for more before it
  acts ("Settings…" excepted by convention), never on a command that just opens a window
  ("Statistics", "Daily History").
- "Statistics", never "Stats", anywhere the player reads it. No exclamation marks.
- The gear menu and the right-click status menu share wording; change both.
- Time is spoken with `TimeInterval.spokenDuration` everywhere VoiceOver reads it, and shown as
  `clockString` (MM:SS) everywhere it's shown, the share text included.

### Date and Number Formatting

**Use locale-aware formatters** for user-facing dates and numbers:

```swift
// ❌ Bad - assumes specific locale format
let dateString = "\(month)/\(day)/\(year)"
Text("\(store.gamesPlayed)")

// ✅ Good - respects user's locale
let dateString = date.formatted(date: .abbreviated, time: .omitted)
Text(store.gamesPlayed.formatted())
```

**Exception:** The game timer (`%02d:%02d`) is intentionally locale-independent since `MM:SS` is a
universal stopwatch format, not a localized time display. The board's numbers and the `3/12` mine
counter are game glyphs in the same way.

**Exception:** The daily seed calculation must always use UTC timezone to ensure all players worldwide get the same puzzle - this is not a localization concern but a game design requirement.

### Testing Localization

When adding localized strings:
- Test with different system languages to catch layout issues
- Verify strings don't get truncated in UI
- Check that emojis render correctly across locales
