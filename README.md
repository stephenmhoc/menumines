# MenuMines

Minesweeper and other small daily puzzles for your menu bar.

## What is MenuMines?

MenuMines puts two daily puzzles in the macOS menu bar, Minesweeper and Beacons, a logic puzzle:

- **Always accessible** - Lives in your menu bar, one click away
- **Daily puzzles** - The same boards for everyone, every day, with a streak for each game
- **On all your Macs** - Daily results and streaks stay in step through iCloud
- **No decisions** - Just open and play, no setup required
- **Distraction-free** - No dock icon, no clutter

## Installation

### Download

Download the latest release from the Releases page.

1. Download `MenuMines.dmg`
2. Open the DMG and drag MenuMines to Applications
3. Launch MenuMines from Applications
4. Click the MenuMines grid icon in your menu bar to play

### Build from Source

Requires Xcode 26+ to build. The app runs on macOS 14+ (Sonoma).

```bash
git clone https://github.com/stephenmhoc/menumines.git
cd menumines
xcodebuild build \
  -scheme MenuMines \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGN_IDENTITY=""
```

Build products are generated in Xcode DerivedData (default) unless you override output paths.

## Distribution

MenuMines is a direct download, signed with a Developer ID and notarized by Apple, and updates itself
through Sparkle. (It was on the Mac App Store until December 2026.)

### Releasing

The `VERSION` file at the repo root is the single source of truth, and the release refuses to build a
tag that disagrees with it. Set it with the script, which keeps the Xcode project in step, commit and
push to `main`, wait for CI, then tag:

```bash
scripts/set-version.sh 1.2.3
git commit -am "Bump version to 1.2.3" && git push
git tag v1.2.3-direct && git push origin v1.2.3-direct
```

For release notes of its own, start the workflow by hand instead of pushing the tag, and it makes the
tag itself:

```bash
gh workflow run release-direct.yml --ref main -f version=1.2.3 -f release_notes="<h2>…</h2>"
```

The `release-direct.yml` workflow:
1. Builds the `Release` configuration, signs it with the Developer ID certificate and its provisioning
   profile, and starts the result once to check that macOS lets it open
2. Notarizes the app with Apple, then a DMG of it
3. Makes a ZIP for Sparkle and signs it
4. Generates `appcast.xml`, signs it and checks the signature
5. Creates a GitHub Release with the DMG, ZIP and appcast, and marks it `Latest`, which is where the
   website's download link points
6. Publishes `appcast.xml` to the fixed `appcast` release, which is what `SUFeedURL` points at and
   what offers the update to everyone

The feed has a fixed URL because `Latest` can move: another release once claimed it, the feed 404'd and
auto-updates broke silently for two months. Tags still end in `-direct` because the App Store releases
had the plain ones.

`scripts/release-direct.sh` does the same from a Mac that has the certificate, profile and keys.

### Required GitHub Secrets

| Secret | Description |
|--------|-------------|
| `DEVELOPER_ID_CERT_BASE64` | Base64-encoded Developer ID Application certificate |
| `DEVELOPER_ID_CERT_PASSWORD` | Certificate password |
| `DEVELOPER_ID_PROFILE_BASE64` | Base64-encoded Developer ID provisioning profile, for iCloud. Made for that one certificate, so replace the two together |
| `APPLE_ID` | Apple ID for notarization |
| `APPLE_ID_PASSWORD` | App-specific password for notarization |
| `APPLE_TEAM_ID` | Apple Developer Team ID |
| `SPARKLE_PRIVATE_KEY` | Sparkle Ed25519 private key |
| `SPARKLE_PUBLIC_ED_KEY` | Sparkle Ed25519 public key |
| `SENTRY_DSN` | Optional: Sentry DSN for error tracking |
| `SENTRY_AUTH_TOKEN` | Optional: uploads debug symbols, so crash reports are readable |

### Generating Sparkle Keys

After adding the Sparkle package, build the project to generate the key tool:

```bash
# Build to fetch Sparkle package
xcodebuild -scheme MenuMines -configuration Release CODE_SIGNING_ALLOWED=NO

# Find and run the key generator
./DerivedData/MenuMines-*/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
```

This outputs:
- Private key saved to `~/.sparkle_private_key`
- Public key printed to stdout

Add both keys to GitHub Secrets as described above.

## Development

`project.yml` generates the Xcode project: edit it, then run `xcodegen generate`. Debug builds use the `com.merimerimeri.MenuMines.dev` identity and a separate icon, so they run alongside a real install without sharing its data. `scripts/test.sh` runs the tests and builds the released configuration.

## How to Play

Switch games at the top of the panel, or with ⌘1 and ⌘2.

### Minesweeper

Clear the 9x9 board without hitting any of the 12 hidden mines.

### Controls

| Action | Mouse | Keyboard |
|--------|-------|----------|
| Reveal cell | Click | Space or Return |
| Place or remove a flag | Right-click or Control-click | F |
| Reveal around a fully flagged number | Click the number, or middle-click | Space or Return on the number |
| Move selection | - | Arrow keys |

### Beacons

Place one beacon in each row, column and colored region of the 9x9 grid. Beacons can't touch, not even at a corner. Every puzzle has one solution and can be worked out without guessing. Nothing you do can lose the game, except asking for the solution (Show Solution in the gear menu).

| Action | Mouse | Keyboard |
|--------|-------|----------|
| Place or remove a beacon | Click | Space or Return |
| Rule a cell out, or clear the mark | Right-click or Control-click | F |
| Rule out several cells | Drag | - |
| Undo | - | ⌘Z |

### Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| ⌘R | New Game, or Restart on a board that starts over |
| ⌘1, ⌘2 | Minesweeper, Beacons |
| ⌘, | Settings |
| ⌘Q | Quit |

### Minesweeper Rules

- Numbers show how many mines are in adjacent cells (including diagonals)
- Flag cells you think contain mines
- Reveal all non-mine cells to win
- Hit a mine and it's game over

## Daily Board

Every day, MenuMines generates a new puzzle using a deterministic seed based on the date. This means:

- Everyone gets the same board on the same day
- You can compare times with friends
- Come back tomorrow for a fresh challenge

After the daily puzzle, win or lose, New Game deals as many random puzzles as you like. Only the daily puzzle counts toward streaks. MenuMines opens on a random puzzle once the daily is done; turn Continuous play off in Settings to have it open on the finished daily instead.

Each daily Minesweeper board starts fully covered, with the same safe opening cell marked by a dot, so every player can begin from the identical position. Opening a mine on a daily loses. Random puzzles guarantee a safe first click instead.

## Accessibility

MenuMines is designed to be fully playable with VoiceOver:

- **Screen reader support** - All cells and controls have descriptive labels
- **Keyboard navigation** - Full game control via arrow keys, Space or Return, and F
- **State announcements** - Win/loss states are announced automatically

To enable VoiceOver, press Cmd+F5 or go to System Settings → Accessibility → VoiceOver.

## Requirements

- macOS 14.0 (Sonoma) or later

## License

PolyForm Noncommercial 1.0.0 - See [LICENSE](LICENSE) for details.
