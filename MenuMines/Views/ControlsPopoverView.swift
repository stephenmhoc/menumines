import SwiftUI

/// What the board answers to, from the keyboard and the mouse.
struct ControlsPopoverView: View {
    var game: GameKind = .minesweeper

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if game == .beacons {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "beacons_rules_title"))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(String(localized: "beacons_rules"))
                        .frame(width: 290, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text(String(localized: "controls_title"))
                .font(.headline)

            // One grid for both sections, so keys and gestures share a column.
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                sectionHeader(String(localized: "controls_section_keyboard"))
                keyRow(["↑", "↓", "←", "→"], action: String(localized: "controls_move"))
                keyRow(
                    [String(localized: "controls_key_space"), String(localized: "controls_key_return")],
                    action: playAction
                )
                keyRow(["F"], action: markAction)
                if game == .beacons {
                    keyRow(["⌘Z"], action: String(localized: "controls_undo"))
                    keyRow(["⌘⌫"], action: String(localized: "controls_clear_board"))
                }
                keyRow(["⌘R"], action: String(localized: "controls_reset"))
                keyRow(["⌘C"], action: String(localized: "controls_copy"))
                if GameKind.released.count > 1 {
                    keyRow(
                        GameKind.released.indices.map { "⌘\($0 + 1)" },
                        action: String(localized: "controls_switch_game")
                    )
                }
                keyRow(
                    [String(localized: "controls_key_escape"), "⌘W"],
                    action: String(localized: "controls_close")
                )

                sectionHeader(String(localized: "controls_section_mouse"))
                    .padding(.top, 4)
                mouseRow(String(localized: "controls_mouse_click"), action: playAction)
                mouseRow(String(localized: "controls_mouse_secondary"), action: markAction)
                switch game {
                case .minesweeper:
                    mouseRow(String(localized: "controls_mouse_chord"), action: String(localized: "controls_chord"))
                case .beacons:
                    mouseRow(String(localized: "controls_mouse_drag"), action: String(localized: "controls_rule_out_many"))
                }
                GridRow {
                    Image(systemName: game.markingModeSymbol(isOn: false))
                        .accessibilityLabel(markingModeDescription)
                    actionText(markingModeDescription)
                        .accessibilityHidden(true)
                }
            }
        }
        .font(.callout)
        .padding()
    }

    private var playAction: String {
        switch game {
        case .minesweeper: String(localized: "controls_reveal")
        case .beacons: String(localized: "controls_place_beacon")
        }
    }

    private var markAction: String {
        switch game {
        case .minesweeper: String(localized: "controls_flag")
        case .beacons: String(localized: "controls_rule_out")
        }
    }

    private var markingModeDescription: String {
        switch game {
        case .minesweeper: String(localized: "controls_flag_mode_description")
        case .beacons: String(localized: "controls_mark_mode_description")
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .gridCellColumns(2)
            .accessibilityAddTraits(.isHeader)
    }

    /// Wraps rather than widening the popover.
    private func actionText(_ text: String) -> some View {
        Text(text)
            // The ideal width is what the popover is sized by. Without it a line that wraps is
            // measured as one, and the popover comes out too short.
            .frame(idealWidth: 180, maxWidth: 180, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    // A row is read once, as the keys or gesture and then what they do. Accessibility
    // modifiers on a `GridRow` go to each of its cells, which read the row twice, so the first
    // cell carries it and the second is hidden.

    private func keyRow(_ keys: [String], action: String) -> some View {
        GridRow {
            HStack(spacing: 3) {
                ForEach(keys, id: \.self) { Keycap(label: $0) }
            }
            // Any one of the keys will do.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(keys.formatted(.list(type: .or)))
            .accessibilityValue(action)
            actionText(action)
                .accessibilityHidden(true)
        }
    }

    private func mouseRow(_ gesture: String, action: String) -> some View {
        GridRow {
            Text(gesture)
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityLabel(gesture)
                .accessibilityValue(action)
            actionText(action)
                .accessibilityHidden(true)
        }
    }
}

/// A key drawn the way the system draws one in its own shortcut lists.
private struct Keycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .frame(minWidth: 12)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.5)
            )
    }
}
