import Foundation
import UserNotifications

// MARK: - Reminder games

/// Every game is remindable since the reminders merge
/// (2026-12-02): there is no separate reminders switch — a game
/// that is ON in the Profile games list gets its daily reminders,
/// a game that is OFF gets none. Word Trio is always on, so its
/// reminders always ride along.
enum ReminderGame: String, CaseIterable, Identifiable {
    case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower
    var id: String { rawValue }

    var toggleLabel: String {
        switch self {
        case .wordTrio: return "Daily Word"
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

    static func wordTrioBody(unfinished: [WordDifficulty]) -> String {
        let names = unfinished.map { $0.title }
        let list: String
        switch names.count {
        case 0: list = ""
        case 1: list = names[0]
        case 2: list = names.joined(separator: " and ")
        default: list = names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
        let verb = names.count == 1 ? "is" : "are"
        return "Daily Word: \(list) \(verb) still unfinished today. 🟩"
    }

    static let groupFourBody = "In Common is still unfinished today — sixteen words, four groups of four. 🧩"
    static let draftFiveBody = "Draft Five is ready — draft today's lineup against the House. 🏆"
    static let rareSixBody = "Rare Six is ready — 6 new prompts. 💎"
    static let sevenSkiesBody = "Seven Skies is ready — a calm 60-second flight. ✈️"
    static let oddOneBody = "Odd One is ready — spot today's impostor. 🕵️"
    static let twinTwoBody = "Twin Two is ready — one prompt, two answers. 👯"
    static let rooftopRunnerBody = "Rooftop Runner is ready — jump the gaps, grab the dots. 🏃"
    static let stackTowerBody = "Stack Tower is ready — one tap, stack it high. 🧱"
}

// MARK: - Settings (LEGACY — kept, no longer consulted)

/// One UserDefaults bool per game: "reminders.enabled.<game>".
/// These were the pre-merge standalone reminder toggles. Since
/// the reminders merge (2026-12-02) the scheduler derives
/// enablement from the games list (GameAccess) and never reads
/// these: a game the user had reminders ON for but the game
/// disabled stays silent (game off wins), and enabled games gain
/// reminders automatically. The type stays so the stored values
/// and their defaults remain readable; nothing writes it anymore.
enum ReminderSettings {
    private static func key(_ game: ReminderGame) -> String {
        "reminders.enabled.\(game.rawValue)"
    }

    static func isEnabled(_ game: ReminderGame) -> Bool {
        UserDefaults.standard.bool(forKey: key(game))
    }

    static func setEnabled(_ game: ReminderGame, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: key(game))
    }

    static var enabledGames: Set<ReminderGame> {
        Set(ReminderGame.allCases.filter { isEnabled($0) })
    }

    static var anyEnabled: Bool { !enabledGames.isEmpty }
}

// MARK: - Completion (reads the EXISTING per-date progress stores)

/// Finished = the same state the games themselves restore from:
/// a Word Trio level is finished when a winning guess is saved or all
/// 6 guesses are used; Group Four when its saved progress is finished.
/// No progress keys are changed.
enum ReminderCompletion {
    static func isLevelFinished(_ difficulty: WordDifficulty, on date: Date) -> Bool {
        let guesses = WordleProgress.load(date: date, difficulty: difficulty)
        if guesses.count >= 6 { return true }
        let answer = DailyWordProvider.dailyWord(difficulty: difficulty, date: date)
        return guesses.contains { WordEvaluator.isWin(guess: $0, answer: answer) }
    }

    /// The Word Trio levels still unfinished on a date, in Easy→Hard order.
    static func unfinishedWordTrioLevels(on date: Date) -> [WordDifficulty] {
        WordDifficulty.allCases.filter { !isLevelFinished($0, on: date) }
    }

    static func isWordTrioFinished(on date: Date) -> Bool {
        unfinishedWordTrioLevels(on: date).isEmpty
    }

    static func isGroupFourFinished(on date: Date) -> Bool {
        let puzzle = ConnectionsPuzzles.daily(date: date)
        return ConnectionsProgress.load(date: date, puzzle: puzzle)?.finished ?? false
    }

    static func isDraftFiveFinished(on date: Date) -> Bool {
        DraftFiveProgress.load(date: date).finished
    }

    static func isRareSixFinished(on date: Date) -> Bool {
        RareSixProgress.load(date: date).finished
    }

    static func isSevenSkiesFinished(on date: Date) -> Bool {
        SevenSkiesProgress.hasRecordedFlight(date: date)
    }

    static func isOddOneFinished(on date: Date) -> Bool {
        OddOneProgress.load(date: date).decided
    }

    static func isTwinTwoFinished(on date: Date) -> Bool {
        TwinTwoProgress.load(date: date).finished
    }

    static func isRooftopRunnerFinished(on date: Date) -> Bool {
        RooftopRunnerProgress.hasRecordedRun(date: date)
    }

    static func isStackTowerFinished(on date: Date) -> Bool {
        StackTowerProgress.hasRecordedRun(date: date)
    }
}

// MARK: - Planner (pure, unit-tested)

struct PlannedReminder: Equatable {
    let game: ReminderGame
    let fireDate: Date
    let body: String
}

/// Decides what SHOULD be scheduled: for each enabled game, 3 times a
/// day (9:00 AM, 1:00 PM, 7:00 PM local) over a rolling 7-day window,
/// skipping times already past — and only while that game is unfinished
/// on that day. Word Trio gets ONE reminder per slot naming the levels
/// still unfinished that day; nothing is planned once all three are done.
enum ReminderPlanner {
    static let hours = [9, 13, 19]
    static let daysAhead = 7

    static func plan(now: Date,
                     calendar: Calendar = .current,
                     enabled: Set<ReminderGame>,
                     wordTrioUnfinished: (Date) -> [WordDifficulty],
                     isGroupFourFinished: (Date) -> Bool,
                     isDraftFiveFinished: (Date) -> Bool = { _ in true },
                     isRareSixFinished: (Date) -> Bool = { _ in true },
                     isSevenSkiesFinished: (Date) -> Bool = { _ in true },
                     isOddOneFinished: (Date) -> Bool = { _ in true },
                     isTwinTwoFinished: (Date) -> Bool = { _ in true },
                     isRooftopRunnerFinished: (Date) -> Bool = { _ in true },
                     isStackTowerFinished: (Date) -> Bool = { _ in true }) -> [PlannedReminder] {
        guard !enabled.isEmpty else { return [] }
        var planned: [PlannedReminder] = []
        let start = calendar.startOfDay(for: now)
        for offset in 0..<daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            var bodies: [(ReminderGame, String)] = []
            if enabled.contains(.wordTrio) {
                let unfinished = wordTrioUnfinished(day)
                if !unfinished.isEmpty {
                    bodies.append((.wordTrio, ReminderGame.wordTrioBody(unfinished: unfinished)))
                }
            }
            if enabled.contains(.groupFour), !isGroupFourFinished(day) {
                bodies.append((.groupFour, ReminderGame.groupFourBody))
            }
            if enabled.contains(.draftFive), !isDraftFiveFinished(day) {
                bodies.append((.draftFive, ReminderGame.draftFiveBody))
            }
            if enabled.contains(.rareSix), !isRareSixFinished(day) {
                bodies.append((.rareSix, ReminderGame.rareSixBody))
            }
            if enabled.contains(.rareSeven), !isSevenSkiesFinished(day) {
                bodies.append((.rareSeven, ReminderGame.sevenSkiesBody))
            }
            if enabled.contains(.oddOne), !isOddOneFinished(day) {
                bodies.append((.oddOne, ReminderGame.oddOneBody))
            }
            if enabled.contains(.twinTwo), !isTwinTwoFinished(day) {
                bodies.append((.twinTwo, ReminderGame.twinTwoBody))
            }
            if enabled.contains(.rooftopRunner), !isRooftopRunnerFinished(day) {
                bodies.append((.rooftopRunner, ReminderGame.rooftopRunnerBody))
            }
            if enabled.contains(.stackTower), !isStackTowerFinished(day) {
                bodies.append((.stackTower, ReminderGame.stackTowerBody))
            }
            for (game, body) in bodies {
                for hour in hours {
                    var comps = calendar.dateComponents([.year, .month, .day], from: day)
                    comps.hour = hour
                    comps.minute = 0
                    guard let fire = calendar.date(from: comps), fire > now else { continue }
                    planned.append(PlannedReminder(game: game, fireDate: fire, body: body))
                }
            }
        }
        return planned
    }

    /// Live-data convenience used by the scheduler.
    static func plan(now: Date, enabled: Set<ReminderGame>) -> [PlannedReminder] {
        plan(now: now,
             enabled: enabled,
             wordTrioUnfinished: ReminderCompletion.unfinishedWordTrioLevels(on:),
             isGroupFourFinished: ReminderCompletion.isGroupFourFinished(on:),
             isDraftFiveFinished: ReminderCompletion.isDraftFiveFinished(on:),
             isRareSixFinished: ReminderCompletion.isRareSixFinished(on:),
             isSevenSkiesFinished: ReminderCompletion.isSevenSkiesFinished(on:),
             isOddOneFinished: ReminderCompletion.isOddOneFinished(on:),
             isTwinTwoFinished: ReminderCompletion.isTwinTwoFinished(on:),
             isRooftopRunnerFinished: ReminderCompletion.isRooftopRunnerFinished(on:),
             isStackTowerFinished: ReminderCompletion.isStackTowerFinished(on:))
    }

    static func identifier(game: ReminderGame, fireDate: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: fireDate)
        return "reminder.\(game.rawValue).\(GameCalendar.key(for: fireDate)).\(hour)"
    }
}

// MARK: - Scheduler (UNUserNotificationCenter)

/// Re-syncs the pending notifications with the planner: clears our old
/// ones, then — only if the user has authorized notifications —
/// schedules the rolling 7-day plan for the ENABLED games.
/// Permission is requested ONLY from the game-toggle flow (turning a
/// game on, or the onboarding picker Continue), never here.
enum ReminderScheduler {
    static let identifierPrefix = "reminder."

    /// The reminders merge (2026-12-02): reminders follow game
    /// enablement exactly. Word Trio is always enabled; each
    /// optional game contributes its reminders iff it is enabled
    /// in the Profile games list. The legacy standalone reminder
    /// preferences are not consulted — game off wins over an old
    /// reminders-on, and enabled games gain reminders.
    static var enabledReminderGames: Set<ReminderGame> {
        var games: Set<ReminderGame> = [.wordTrio]
        if GameAccess.isEnabled(.groupFour) { games.insert(.groupFour) }
        if GameAccess.isEnabled(.draftFive) { games.insert(.draftFive) }
        if GameAccess.isEnabled(.rareSix) { games.insert(.rareSix) }
        if GameAccess.isEnabled(.rareSeven) { games.insert(.rareSeven) }
        if GameAccess.isEnabled(.oddOne) { games.insert(.oddOne) }
        if GameAccess.isEnabled(.twinTwo) { games.insert(.twinTwo) }
        if GameAccess.isEnabled(.rooftopRunner) { games.insert(.rooftopRunner) }
        if GameAccess.isEnabled(.stackTower) { games.insert(.stackTower) }
        return games
    }

    static func sync() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ours = requests.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            center.getNotificationSettings { settings in
                guard settings.authorizationStatus == .authorized
                        || settings.authorizationStatus == .provisional else { return }
                // Clear-and-replan above is what cancels a disabled
                // game's pending reminders: it is simply not planned.
                let planned = ReminderPlanner.plan(now: Date(), enabled: enabledReminderGames)
                for reminder in planned {
                    let content = UNMutableNotificationContent()
                    content.title = "Daily Games"
                    content.body = reminder.body
                    content.sound = .default
                    let comps = Calendar.current.dateComponents(
                        [.year, .month, .day, .hour, .minute], from: reminder.fireDate)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    let request = UNNotificationRequest(
                        identifier: ReminderPlanner.identifier(game: reminder.game, fireDate: reminder.fireDate),
                        content: content, trigger: trigger)
                    center.add(request)
                }
            }
        }
    }

    /// Immediately cancels today's remaining reminders for one game —
    /// called the moment that game is finished for today.
    static func cancelRemainingToday(for game: ReminderGame) {
        let prefix = "reminder.\(game.rawValue).\(GameCalendar.key(for: Date()))."
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    /// Asks for authorization (only ever called when the user turns
    /// a game ON — in Profile or the onboarding picker), then syncs
    /// whatever the user decided.
    static func requestPermissionThenSync() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async { sync() }
        }
    }
}
