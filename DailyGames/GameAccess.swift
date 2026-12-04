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
/// `defaultEnabled` (new games should default off). Rare Six
/// joined last (the timed prompt game — it took over the format
/// of the removed Rare Seven), defaulting OFF like every new
/// game. The `rareSeven` case is Seven Skies and keeps its slot.
/// Odd One and Twin Two joined last (ported from their Muse
/// prototypes), defaulting OFF like every new game.
///
/// TWIN TWO — PARKED / REMOVED (2026-12-04): the game left the
/// app at the user's order and is preserved in
/// ~/workspace/twin-two-parked. The `twinTwo` CASE STAYS as a
/// tombstone: its raw value is reserved forever (never reused
/// by another game) so stored enable flags
/// ("acct.<account>.games.enabled.twinTwo") keep their meaning,
/// and its title/summary/default branches below stay so the
/// switches remain exhaustive — they are UNREACHABLE: no toggle
/// row, picker row or any other surface references the case any
/// more. Reviving the game means restoring those surfaces (see
/// the park's PARKED.md), not this enum.
///
/// ODD ONE — REMOVED COMPLETELY (2026-12-04): the game left
/// the app at the user's order, with NO park copy (unlike Twin
/// Two) — git history is its archive. The `oddOne` CASE STAYS
/// as a tombstone on the same terms as Twin Two's: raw value
/// reserved forever (never reused by another game) so stored
/// enable flags ("acct.<account>.games.enabled.oddOne") keep
/// their meaning, and its title/summary/default branches below
/// stay so the switches remain exhaustive — UNREACHABLE: no
/// toggle row, picker row or any other surface references the
/// case any more.
///
/// ORDER (the user's rule, 2026-12-03): the games' names carry
/// their numbers — Odd One = 1, Twin Two = 2, Word Trio = 3,
/// Group Four = 4, Draft Five = 5, Rare Six = 6, Seven Skies = 7
/// — and every list of games runs in that numeric order. This
/// enum's case order IS the Account games list order (with the
/// always-on Word Trio slotted at 3 by AccountView), so the
/// cases are declared 1, 2, 4, 5, 6, 7 here (1 and 2 = the Odd
/// One and Twin Two tombstones above).
///
/// UNIVERSES (2026-12-04): Rooftop Runner and Stack Tower join
/// as ARCADE games (Seven Skies' universe) — appended after the
/// word games' 1-7 so every existing case keeps its position.
/// DISPLAY RENAMES the same day (ids/raw values unchanged, so
/// saved data survives): Word Trio shows as "Daily Word" and
/// Group Four as "In Common" (its `title` above).
enum OptionalGame: String, CaseIterable, Identifiable {
    case oddOne, twinTwo, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower

    var id: String { rawValue }

    var title: String {
        switch self {
        case .groupFour: return "In Common"
        case .draftFive: return "Draft Five"
        case .rareSix: return "Rare Six"
        case .rareSeven: return "Seven Skies"
        case .oddOne: return "Odd One"
        case .twinTwo: return "Twin Two"
        case .rooftopRunner: return "Rooftop Runner"
        case .stackTower: return "Stack Tower"
        }
    }

    /// One-line description shown next to the Profile toggle.
    var summary: String {
        switch self {
        case .groupFour: return "Sort 16 words into four groups of four."
        case .draftFive: return "Draft a 5-answer lineup against the House — rarer picks score more."
        case .rareSix: return "6 prompts a day, 25 seconds each — rarer answers score more."
        case .rareSeven: return "A calm 60-second flight — steer the plane, catch rare skies, find the seven specials."
        case .oddOne: return "Five words, four belong — spot the impostor. One pick decides the day."
        case .twinTwo: return "One prompt, two answers — the pair's rarity tiers add up (max 200)."
        case .rooftopRunner: return "A rooftop platformer — run, jump and stomp to the flagpole before the clock runs out."
        case .stackTower: return "One-tap timing — drop the sliding block, keep the tower wide, stack it high."
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .groupFour: return true
        case .draftFive, .rareSix, .rareSeven, .oddOne, .twinTwo, .rooftopRunner, .stackTower: return false
        }
    }

    /// The two universes (Universes build, 2026-12-04): every
    /// grouped game list — the Account Games card, Home's
    /// first-open setup mode — partitions the registry by this,
    /// so the groups can never drift from the registry itself.
    enum Universe {
        case word, arcade
    }

    var universe: Universe {
        switch self {
        case .oddOne, .twinTwo, .groupFour, .draftFive, .rareSix: return .word
        case .rareSeven, .rooftopRunner, .stackTower: return .arcade
        }
    }

    /// Whether the game appears on the enable surfaces (the
    /// Account toggles, Home's first-open setup mode). False
    /// ONLY for tombstones: Twin Two was parked / removed and
    /// Odd One removed completely (both 2026-12-04); their
    /// cases stay solely so stored flags keep their meaning —
    /// no surface may offer them. A future removal tombstones
    /// its case the same way: keep the case, flip this to
    /// false, delete the surfaces.
    var appearsOnEnableSurfaces: Bool {
        switch self {
        case .oddOne, .twinTwo: return false
        case .groupFour, .draftFive, .rareSix, .rareSeven, .rooftopRunner, .stackTower: return true
        }
    }
}

/// Per-account enable state, stored with the same namespacing as
/// everything else ("acct.<account>.games.enabled.<game>", guest
/// included). Enabling is FREE and entirely separate from Pro: it
/// changes which games exist for the user, never the access rules,
/// the free-games pool, or any saved progress — a disabled game's
/// data is left exactly where it was and comes back on re-enable.
/// Since the reminders merge (2026-12-02) enablement ALSO drives
/// reminders: an enabled game gets its daily reminders, a disabled
/// game gets none (see ReminderScheduler.enabledReminderGames).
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
        // Reminders are merged into enabling (2026-12-02): the one
        // switch does both. Turning a game ON is a permission-prime
        // moment (request, then sync); turning it OFF just re-syncs
        // — sync clears and replans, so the disabled game's pending
        // reminders are cancelled and re-enabling restores them.
        if on {
            ReminderScheduler.requestPermissionThenSync()
        } else {
            ReminderScheduler.sync()
        }
    }
}
