import Foundation
import WidgetKit

/// The bridge between the app and the home-screen widget (Item 7).
///
/// The widget extension cannot read the app's UserDefaults, so the
/// app publishes a tiny daily-status record into the shared App
/// Group container ("group.com.parthey.dailygames"): today's date,
/// the current account's namespace key, and one done/not-done flag
/// per game the user has ENABLED (Word Trio always; the optional
/// games follow their Profile toggles — a disabled game simply
/// isn't in the record, exactly as it isn't in the tab bar).
///
/// The record describes the CURRENT account only (guest = the
/// guest namespace): sign in as someone else and the next refresh
/// overwrites it with that account's status. Deliberately simple.
///
/// Refresh points: app launch, every return to the foreground, and
/// every move to the background (the background write is the one
/// that captures a just-finished game before the user looks at
/// their home screen). Each write also asks WidgetKit to reload
/// the widget's timelines; the widget additionally refreshes
/// itself at local midnight rollover.
enum DailyStatusStore {
    static let appGroupID = "group.com.parthey.dailygames"
    static let recordKey = "dailyStatus.v1"

    struct GameStatus: Codable, Equatable {
        let id: String
        let title: String
        let done: Bool
    }

    struct Snapshot: Codable, Equatable {
        let date: String
        let account: String
        let games: [GameStatus]
        var doneCount: Int { games.filter(\.done).count }
    }

    /// Computes today's status from the same per-game progress
    /// stores the games and the reminder planner already read.
    static func todaysSnapshot() -> Snapshot {
        let today = Date()
        // Numeric order (the user's rule, 2026-12-03): Odd One 1,
        // Twin Two 2, Word Trio 3, Group Four 4, Draft Five 5,
        // Rare Six 6, Seven Skies 7 — the widget lists them in
        // exactly this order.
        var games: [GameStatus] = []
        if GameAccess.isEnabled(.oddOne) {
            games.append(GameStatus(id: "oddOne", title: "Odd One",
                                    done: OddOneProgress.load(date: today).decided))
        }
        if GameAccess.isEnabled(.twinTwo) {
            games.append(GameStatus(id: "twinTwo", title: "Twin Two",
                                    done: TwinTwoProgress.load(date: today).finished))
        }
        games.append(GameStatus(id: "wordTrio", title: "Word Trio",
                                done: ReminderCompletion.isWordTrioFinished(on: today)))
        if GameAccess.isEnabled(.groupFour) {
            games.append(GameStatus(id: "groupFour", title: "Group Four",
                                    done: ReminderCompletion.isGroupFourFinished(on: today)))
        }
        if GameAccess.isEnabled(.draftFive) {
            games.append(GameStatus(id: "draftFive", title: "Draft Five",
                                    done: DraftFiveProgress.load(date: today).finished))
        }
        if GameAccess.isEnabled(.rareSix) {
            games.append(GameStatus(id: "rareSix", title: "Rare Six",
                                    done: RareSixProgress.load(date: today).finished))
        }
        if GameAccess.isEnabled(.rareSeven) {
            games.append(GameStatus(id: "rareSeven", title: "Seven Skies",
                                    done: SevenSkiesProgress.hasRecordedFlight(date: today)))
        }
        return Snapshot(date: GameCalendar.key(for: today),
                        account: AuthManager.currentStorageKey,
                        games: games)
    }

    /// Writes the current snapshot to the shared container and
    /// reloads the widget. If the App Group isn't available to
    /// this build (unsigned CI builds have no group entitlement),
    /// the suite is nil and this quietly does nothing — the widget
    /// then shows its placeholder state.
    static func refresh() {
        guard let suite = UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(todaysSnapshot()) else { return }
        suite.set(data, forKey: recordKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
