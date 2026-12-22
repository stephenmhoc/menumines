import AppKit
import Foundation

/// Handles VoiceOver announcements with debouncing to prevent overlapping messages.
final class AccessibilityAnnouncer {
    /// Task for debouncing selection change announcements.
    private var announcementTask: Task<Void, Never>?

    /// How long the selection has to rest on a cell before it's announced.
    private let debounceDelay: Duration = .milliseconds(150)

    /// Says a message to VoiceOver. Replaced in tests, to hear what would be said.
    var post: (String) -> Void = { message in
        AccessibilityNotification.Announcement(message).post()
    }

    /// Announces a message once nothing newer has come along for a moment, so that moving
    /// quickly through a grid says only where the player stopped.
    func announceWhenSettled(_ message: String) {
        announcementTask?.cancel()

        let post = post
        announcementTask = Task { @MainActor in
            try? await Task.sleep(for: debounceDelay)
            guard !Task.isCancelled else { return }
            post(message)
        }
    }

    /// Announces a message at once, in place of anything still waiting to be said, which would
    /// cut it off and may no longer be so.
    func announceNow(_ message: String) {
        cancelPendingAnnouncement()
        post(message)
    }

    /// Cancels any pending announcement.
    func cancelPendingAnnouncement() {
        announcementTask?.cancel()
        announcementTask = nil
    }
}

extension Cell {
    /// What VoiceOver says about this cell, for its label and for selection announcements.
    /// - Parameters:
    ///   - isStartHint: Whether this is the day's marked safe opening cell.
    ///   - isGameLost: Whether the game was lost, which shows up flags on cells without a mine.
    func accessibilityStateDescription(isStartHint: Bool = false, isGameLost: Bool = false) -> String {
        if isExploded {
            return String(localized: "cell_state_exploded_mine")
        }

        switch state {
        case .hidden where isStartHint:
            return String(localized: "cell_state_covered_safe_start")
        case .hidden:
            return String(localized: "cell_state_covered")
        case .flagged where isGameLost && !hasMine:
            return String(localized: "cell_state_wrong_flag")
        case .flagged:
            return String(localized: "cell_state_flagged")
        case .revealed(let adjacentMines):
            if hasMine {
                return String(localized: "cell_state_mine")
            } else if adjacentMines == 0 {
                return String(localized: "cell_state_empty")
            } else {
                return String(localized: "cell_state_mines \(adjacentMines)")
            }
        }
    }
}
