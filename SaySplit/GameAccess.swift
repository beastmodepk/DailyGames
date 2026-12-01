import Foundation
import SwiftUI

/// The games a user can enable or disable from the Profile (Account)
/// screen. Word Trio is the always-on core game and is deliberately
/// NOT in this list — it can never be turned off.
///
/// DEFAULTS (the user's opt-in rule, 2026-12-01): the new games of
/// this release (Draft Five, Seven Skies) default to DISABLED — a
/// fresh user sees Word Trio and Group Four until they opt in.
/// Group Four predates the opt-in rule and existing users already
/// play it, so it defaults to ENABLED; its toggle still lets anyone
/// turn it off. A future game joins this list with its own
/// `defaultEnabled` (new games should default off). Rare Seven
/// (restored, new id `rareAnswers` — the `rareSeven` case is Seven
/// Skies and keeps its slot) and Rare Six joined later the same
/// day, both defaulting OFF like every new game.
enum OptionalGame: String, CaseIterable, Identifiable {
    case groupFour, draftFive, rareAnswers, rareSix, rareSeven

    var id: String { rawValue }

    var title: String {
        switch self {
        case .groupFour: return "Group Four"
        case .draftFive: return "Draft Five"
        case .rareAnswers: return "Rare Seven"
        case .rareSix: return "Rare Six"
        case .rareSeven: return "Seven Skies"
        }
    }

    /// One-line description shown next to the Profile toggle.
    var summary: String {
        switch self {
        case .groupFour: return "Sort 16 words into four groups of four."
        case .draftFive: return "Draft a 5-answer lineup against the House — rarer picks score more."
        case .rareAnswers: return "7 prompts a day, 25 seconds each — rarer answers score more."
        case .rareSix: return "One category a day — hunt six answers, rarer scores more. No timer — the hunt is the game."
        case .rareSeven: return "A calm 60-second flight — steer the plane, catch rare skies, find the seven specials."
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .groupFour: return true
        case .draftFive, .rareAnswers, .rareSix, .rareSeven: return false
        }
    }
}

/// Per-account enable state, stored with the same namespacing as
/// everything else ("acct.<account>.games.enabled.<game>", guest
/// included). Enabling is FREE and entirely separate from Pro: it
/// changes which games exist for the user, never the access rules,
/// the free-days pool, or any saved progress — a disabled game's
/// data is left exactly where it was and comes back on re-enable.
enum GameAccess {
    private static func key(_ game: OptionalGame) -> String {
        "acct.\(AuthManager.currentStorageKey).games.enabled.\(game.rawValue)"
    }

    static func isEnabled(_ game: OptionalGame) -> Bool {
        let defaults = UserDefaults.standard
        // No stored value = the account has never touched the toggle:
        // fall back to the game's default.
        guard defaults.object(forKey: key(game)) != nil else { return game.defaultEnabled }
        return defaults.bool(forKey: key(game))
    }

    static func setEnabled(_ game: OptionalGame, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: key(game))
    }
}

/// Observable bridge between the Profile toggles and the tab
/// scaffold: ContentView owns one of these, AccountView flips
/// switches through it, and the tab bar rebuilds the moment a game
/// is enabled or disabled.
final class GamePreferences: ObservableObject {
    @Published private(set) var enabled: [OptionalGame: Bool] = [:]

    init() { reload() }

    /// Re-reads the stored flags for the CURRENT account (call on
    /// sign-in / sign-out, when the namespacing changes).
    func reload() {
        var map: [OptionalGame: Bool] = [:]
        for game in OptionalGame.allCases { map[game] = GameAccess.isEnabled(game) }
        enabled = map
    }

    func isEnabled(_ game: OptionalGame) -> Bool {
        enabled[game] ?? game.defaultEnabled
    }

    func setEnabled(_ game: OptionalGame, _ on: Bool) {
        GameAccess.setEnabled(game, on)
        enabled[game] = on
        // A disabled game must not send reminders. The reminder
        // PREFERENCE is untouched — sync() simply plans around the
        // disabled game, and re-enabling restores its reminders.
        ReminderScheduler.sync()
    }
}
