import XCTest
import SwiftUI
import UIKit
@testable import DailyGames

final class DailyGamesTests: XCTestCase {

    // MARK: - Word evaluation

    func testExactMatchAllCorrect() {
        let result = WordEvaluator.evaluate(guess: "CRANE", answer: "CRANE")
        XCTAssertEqual(result, [.correct, .correct, .correct, .correct, .correct])
    }

    func testAbsentLetters() {
        let result = WordEvaluator.evaluate(guess: "CRANE", answer: "MUSIC")
        XCTAssertEqual(result[2], .absent)
        XCTAssertEqual(result[3], .absent)
    }

    func testPresentLetter() {
        let result = WordEvaluator.evaluate(guess: "AUDIO", answer: "CRANE")
        XCTAssertEqual(result[0], .present)
    }

    func testDuplicateHandlingSpeedVsErase() {
        let result = WordEvaluator.evaluate(guess: "SPEED", answer: "ERASE")
        XCTAssertEqual(result, [.present, .absent, .present, .present, .absent])
    }

    func testDuplicateDoesNotOvercount() {
        let result = WordEvaluator.evaluate(guess: "EERIE", answer: "SPEED")
        let presentOrCorrect = result.filter { $0 == .present || $0 == .correct }.count
        XCTAssertEqual(presentOrCorrect, 2)
        XCTAssertEqual(result[3], .absent)
    }

    func testDailyWordsDeterministicAndValid() {
        for difficulty in WordDifficulty.allCases {
            let a = DailyWordProvider.dailyWord(difficulty: difficulty)
            let b = DailyWordProvider.dailyWord(difficulty: difficulty)
            XCTAssertEqual(a, b)
            XCTAssertEqual(a.count, 5, "\(difficulty) word \(a) must be 5 letters")
            XCTAssertTrue(WordLists.isValidGuess(a), "\(a) should be a valid guess")
            XCTAssertGreaterThanOrEqual(difficulty.answers.count, 30)
            for w in difficulty.answers { XCTAssertEqual(w.count, 5, "\(w) must be 5 letters") }
        }
    }

    // MARK: - Enriched word lists

    func testEarthIsAValidGuess() {
        // Regression: Build 91 rejected EARTH with "Not in word list".
        XCTAssertTrue(WordLists.isValidGuess("EARTH"))
        XCTAssertTrue(WordLists.isValidGuess("earth"))
    }

    func testCommonWordsAlwaysValid() {
        // Must-pass common words (EARTH and TREAD were both rejected by
        // Build 91's tiny hand-typed list). Cross-checked against the
        // google-10000-english frequency list and wordfreq's top 10,000:
        // every ordinary 5-letter English word in them validates; the
        // only non-validating entries in those lists are proper nouns,
        // brands and apostrophe-less contractions, which stay out.
        let mustPass = ["EARTH", "TREAD", "AUDIO", "HEART", "WORLD", "PLANT", "BRAVE",
                        "WATER", "HOUSE", "LIGHT", "SOUND", "POINT", "THING", "STORY",
                        "LEARN", "WRITE", "SPEAK", "WATCH", "YOUNG", "CLEAN", "DIRTY",
                        "HAPPY", "QUICK", "MOIST", "CRANE", "SLATE", "ADIEU"]
        for w in mustPass {
            XCTAssertTrue(WordLists.isValidGuess(w), "\(w) must be a valid guess")
        }
    }

    func testDictionarySampleWordsValidate() {
        for w in ["AUDIO", "CRANE", "SLATE", "HEART", "WORLD", "PLANT", "BRAVE", "MOIST", "FJORD", "JAZZY", "TRAIL", "STARE"] {
            XCTAssertTrue(WordLists.isValidGuess(w), "\(w) should validate")
        }
        XCTAssertFalse(WordLists.isValidGuess("XXXXX"))
        XCTAssertFalse(WordLists.isValidGuess("ZZZZZ"))
        XCTAssertGreaterThanOrEqual(WordDictionary.count, 8000)
    }

    func testDictionaryExactTokenIntegrity() {
        // Build 111 bug: the dictionary's raw string was built from many
        // string literals joined by +. Swift inserts NOTHING between
        // literals, so literals missing trailing spaces merged boundary
        // word pairs into bogus 10-letter tokens (HEART + HEAST became
        // HEARTHEAST) and both real words vanished from the Set — while
        // substring checks still "found" them. The dictionary now lives
        // in ONE multiline literal split on any whitespace, so merges
        // are structurally impossible; these exact token invariants
        // catch any regression regardless of storage format: one lost
        // word drops the count, one merged token breaks the length rule.
        XCTAssertEqual(WordDictionary.count, 21664)
        XCTAssertTrue(WordDictionary.guessSet.allSatisfy { $0.count == 5 },
                      "every dictionary token must be exactly 5 letters")
        let aToZ = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        XCTAssertTrue(WordDictionary.guessSet.allSatisfy { word in word.allSatisfy { aToZ.contains($0) } },
                      "every dictionary token must be uppercase A-Z")
    }

    func testDictionaryBoundaryWordsSurvive() {
        // Words that sat at string-literal boundaries in Build 111 and
        // were destroyed by the merge bug, plus their merge partners.
        for w in ["HEART", "HEAST", "CLEAN", "CRANE", "ABATE", "ABAUE"] {
            XCTAssertTrue(WordLists.isValidGuess(w), "\(w) must be a valid guess (boundary regression)")
        }
        XCTAssertFalse(WordLists.isValidGuess("HEARTHEAST"))
        // Answer-bank boundary pairs from the same bug.
        XCTAssertTrue(WordLists.easyAnswers.contains("GRAPE"))
        XCTAssertTrue(WordLists.easyAnswers.contains("PLANT"))
        XCTAssertTrue(WordLists.mediumAnswers.contains("GUSTO"))
        XCTAssertTrue(WordLists.mediumAnswers.contains("HASTE"))
        XCTAssertTrue(WordLists.hardAnswers.contains("NYMPH"))
        XCTAssertTrue(WordLists.hardAnswers.contains("OXIDE"))
    }

    func testAnswerBanksEnrichedAndWellFormed() {
        XCTAssertEqual(WordLists.easyAnswers.count, 300)
        XCTAssertEqual(WordLists.mediumAnswers.count, 300)
        XCTAssertEqual(WordLists.hardAnswers.count, 200)
        for list in [WordLists.easyAnswers, WordLists.mediumAnswers, WordLists.hardAnswers] {
            XCTAssertEqual(list.count, Set(list).count, "answers must be unique within a bank")
            for w in list {
                XCTAssertEqual(w.count, 5, "\(w) must be 5 letters")
                XCTAssertTrue(WordLists.isValidGuess(w), "answer \(w) must be a valid guess")
            }
        }
        XCTAssertTrue(Set(WordLists.easyAnswers).isDisjoint(with: Set(WordLists.mediumAnswers)))
        XCTAssertTrue(Set(WordLists.easyAnswers).isDisjoint(with: Set(WordLists.hardAnswers)))
        XCTAssertTrue(Set(WordLists.mediumAnswers).isDisjoint(with: Set(WordLists.hardAnswers)))
    }

    func testDailyWordDeterminismWithNewBanks() {
        let today = GameCalendar.today
        let yesterday = GameCalendar.adding(days: -1, to: today)
        for difficulty in WordDifficulty.allCases {
            XCTAssertEqual(DailyWordProvider.dailyWord(difficulty: difficulty, date: yesterday),
                           DailyWordProvider.dailyWord(difficulty: difficulty, date: yesterday))
            XCTAssertTrue(difficulty.answers.contains(DailyWordProvider.dailyWord(difficulty: difficulty, date: today)),
                          "daily word must come from the \(difficulty) bank")
        }
    }

    // MARK: - Duplicate guesses

    func testDuplicateGuessRefusedOnSameBoard() {
        let board = ["AUDIO", "EARTH"]
        XCTAssertTrue(WordLists.alreadyGuessed("EARTH", guesses: board))
        XCTAssertTrue(WordLists.alreadyGuessed("earth", guesses: board))
        XCTAssertTrue(WordLists.alreadyGuessed("AUDIO", guesses: board))
        XCTAssertFalse(WordLists.alreadyGuessed("HEART", guesses: board))
        XCTAssertFalse(WordLists.alreadyGuessed("EARTH", guesses: []))
    }

    func testSameWordAllowedOnDifferentBoard() {
        // Scope is per date + difficulty, derived from the saved guesses:
        // a word scored on Medium yesterday is not a duplicate on Easy
        // that day, nor on Medium today.
        let date = GameCalendar.adding(days: -1, to: GameCalendar.today)
        WordleProgress.save(guesses: ["CRANE"], date: date, difficulty: .medium)
        let mediumBoard = WordleProgress.load(date: date, difficulty: .medium)
        let easyBoard = WordleProgress.load(date: date, difficulty: .easy)
        let todayBoard = WordleProgress.load(date: GameCalendar.today, difficulty: .medium)
        XCTAssertTrue(WordLists.alreadyGuessed("CRANE", guesses: mediumBoard))
        XCTAssertFalse(WordLists.alreadyGuessed("CRANE", guesses: easyBoard))
        XCTAssertFalse(WordLists.alreadyGuessed("CRANE", guesses: todayBoard))
    }

    // MARK: - Group Four

    func testConnectionsPuzzlesWellFormed() {
        XCTAssertGreaterThanOrEqual(ConnectionsPuzzles.all.count, 14)
        for puzzle in ConnectionsPuzzles.all {
            XCTAssertEqual(puzzle.groups.count, 4)
            XCTAssertEqual(puzzle.allWords.count, 16)
            XCTAssertEqual(Set(puzzle.allWords).count, 16, "words must be unique per puzzle")
            for group in puzzle.groups { XCTAssertEqual(group.words.count, 4) }
        }
    }

    func testConnectionsMatchingGroup() {
        let puzzle = ConnectionsPuzzles.all[0]
        let group = puzzle.groups[0]
        XCTAssertEqual(ConnectionsLogic.matchingGroup(selected: Set(group.words), in: puzzle), group)
    }

    func testConnectionsOneAway() {
        let puzzle = ConnectionsPuzzles.all[0]
        var selected = Set(puzzle.groups[0].words.prefix(3))
        selected.insert(puzzle.groups[1].words[0])
        XCTAssertTrue(ConnectionsLogic.isOneAway(selected: selected, in: puzzle))
        XCTAssertNil(ConnectionsLogic.matchingGroup(selected: selected, in: puzzle))
    }

    func testConnectionsSolved() {
        let puzzle = ConnectionsPuzzles.all[0]
        XCTAssertTrue(ConnectionsLogic.isSolved(puzzle: puzzle, solved: puzzle.groups))
        XCTAssertFalse(ConnectionsLogic.isSolved(puzzle: puzzle, solved: []))
    }

    func testConnectionsDailyDeterministic() {
        XCTAssertEqual(ConnectionsPuzzles.daily(), ConnectionsPuzzles.daily())
    }

    // MARK: - Date navigation

    func testGameCalendarKeyAndDisplay() {
        var comps = DateComponents(); comps.year = 2026; comps.month = 11; comps.day = 26
        let date = Calendar.current.date(from: comps)!
        XCTAssertEqual(GameCalendar.key(for: date), "2026-11-26")
        XCTAssertEqual(GameCalendar.display(for: date), "Thursday, November 26, 2026")
    }

    func testGameCalendarNeverGoesFuture() {
        XCTAssertFalse(GameCalendar.canGoForward(from: GameCalendar.today))
        let yesterday = GameCalendar.adding(days: -1, to: GameCalendar.today)
        XCTAssertTrue(GameCalendar.canGoForward(from: yesterday))
        XCTAssertEqual(GameCalendar.adding(days: 1, to: yesterday), GameCalendar.today)
        XCTAssertEqual(GameCalendar.adding(days: 1, to: GameCalendar.today), GameCalendar.today)
        XCTAssertTrue(GameCalendar.isToday(GameCalendar.today))
        XCTAssertFalse(GameCalendar.isToday(yesterday))
    }

    /// History limit: the pager reaches back at most 5 days.
    func testGameCalendarBackLimitIsFiveDays() {
        let today = GameCalendar.today
        XCTAssertEqual(GameCalendar.earliestDate, GameCalendar.adding(days: -5, to: today))
        XCTAssertTrue(GameCalendar.canGoBack(from: today))
        XCTAssertTrue(GameCalendar.canGoBack(from: GameCalendar.adding(days: -4, to: today)))
        XCTAssertFalse(GameCalendar.canGoBack(from: GameCalendar.earliestDate),
                       "at today − 5 the back button stops")
    }

    func testDailyPuzzlesAreForSelectedDate() {
        let today = GameCalendar.today
        let yesterday = GameCalendar.adding(days: -1, to: today)
        for difficulty in WordDifficulty.allCases {
            XCTAssertEqual(DailyWordProvider.dailyWord(difficulty: difficulty, date: yesterday),
                           DailyWordProvider.dailyWord(difficulty: difficulty, date: yesterday))
            XCTAssertEqual(DailyWordProvider.dailyWord(difficulty: difficulty, date: yesterday).count, 5)
        }
        XCTAssertEqual(ConnectionsPuzzles.daily(date: yesterday), ConnectionsPuzzles.daily(date: yesterday))
        XCTAssertEqual(ConnectionsPuzzles.daily(date: yesterday).allWords.count, 16)
    }

    func testPerDateProgressRoundTrip() {
        let date = GameCalendar.adding(days: -2, to: GameCalendar.today)
        WordleProgress.save(guesses: ["CRANE", "SLATE"], date: date, difficulty: .medium)
        XCTAssertEqual(WordleProgress.load(date: date, difficulty: .medium), ["CRANE", "SLATE"])
        XCTAssertEqual(WordleProgress.load(date: date, difficulty: .easy), [])
        let puzzle = ConnectionsPuzzles.daily(date: date)
        ConnectionsProgress.save(date: date, solved: [puzzle.groups[0]], remaining: ["APPLE"],
                                 mistakes: 2, finished: false, won: false)
        let saved = ConnectionsProgress.load(date: date, puzzle: puzzle)
        XCTAssertEqual(saved?.solved, [puzzle.groups[0]])
        XCTAssertEqual(saved?.mistakes, 2)
        XCTAssertEqual(saved?.remaining, ["APPLE"])
    }

    // MARK: - Auth & history

    func testAuthProvidersConfiguration() {
        XCTAssertTrue(AuthProviders.isConfigured(.apple))
        XCTAssertFalse(AuthProviders.isConfigured(.google))
        XCTAssertFalse(AuthProviders.isConfigured(.email))
    }

    func testGuestStorageKeyAndHistoryRoundTrip() {
        XCTAssertEqual(AuthManager.currentStorageKey, "guest")
        GameHistory.record(dateKey: "2026-11-25", game: "Word Trio Easy", detail: "Won in 3", won: true)
        let entries = GameHistory.entries()
        XCTAssertTrue(entries.contains { $0.dateKey == "2026-11-25" && $0.game == "Word Trio Easy" && $0.won })
    }

    // MARK: - Reminders (one toggle per game, both OFF by default)

    private func reminderCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    /// Fresh-install state: no keys present = both toggles off, nothing
    /// enabled, and the planner schedules nothing.
    func testRemindersDefaultOff() {
        for game in ReminderGame.allCases {
            UserDefaults.standard.removeObject(forKey: "reminders.enabled.\(game.rawValue)")
        }
        for game in ReminderGame.allCases {
            XCTAssertFalse(ReminderSettings.isEnabled(game), "\(game) must default to OFF")
        }
        XCTAssertTrue(ReminderSettings.enabledGames.isEmpty)
        XCTAssertFalse(ReminderSettings.anyEnabled)
        let planned = ReminderPlanner.plan(
            now: Date(), enabled: ReminderSettings.enabledGames,
            wordTrioUnfinished: { _ in [.easy, .medium, .hard] },
            isGroupFourFinished: { _ in false })
        XCTAssertTrue(planned.isEmpty)
    }

    /// Word Trio with every level finished → no Word Trio reminders.
    func testPlannerWordTrioAllFinishedGetsNone() {
        let cal = reminderCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 8))!
        let planned = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: [.wordTrio],
            wordTrioUnfinished: { _ in [] },
            isGroupFourFinished: { _ in false })
        XCTAssertTrue(planned.isEmpty)
    }

    /// Word Trio with any level unfinished + toggle on → ONE reminder per
    /// slot (3/day) naming the unfinished levels.
    func testPlannerWordTrioAnyUnfinishedGetsThreePerDay() {
        let cal = reminderCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 8))!
        let planned = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: [.wordTrio],
            wordTrioUnfinished: { _ in [.easy, .hard] },
            isGroupFourFinished: { _ in true })
        XCTAssertEqual(planned.count, 3 * 7)
        XCTAssertTrue(planned.allSatisfy { $0.game == .wordTrio })
        XCTAssertTrue(planned.allSatisfy { $0.body.contains("Easy and Hard") })
        let hours = Set(planned.map { cal.component(.hour, from: $0.fireDate) })
        XCTAssertEqual(hours, Set([9, 13, 19]))
    }

    /// Word Trio toggle OFF → no Word Trio reminders, even when unfinished.
    func testPlannerWordTrioOffGetsNone() {
        let cal = reminderCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 8))!
        let planned = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: [.groupFour],
            wordTrioUnfinished: { _ in [.easy, .medium, .hard] },
            isGroupFourFinished: { _ in false })
        XCTAssertFalse(planned.contains { $0.game == .wordTrio })
        XCTAssertEqual(planned.count, 3 * 7)
    }

    /// Group Four: finished → none; unfinished + on → 3 per day.
    func testPlannerGroupFourFinishedAndUnfinished() {
        let cal = reminderCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 8))!
        let finished = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: [.groupFour],
            wordTrioUnfinished: { _ in [] },
            isGroupFourFinished: { _ in true })
        XCTAssertTrue(finished.isEmpty)
        let unfinished = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: [.groupFour],
            wordTrioUnfinished: { _ in [] },
            isGroupFourFinished: { _ in false })
        XCTAssertEqual(unfinished.count, 3 * 7)
        XCTAssertTrue(unfinished.allSatisfy { $0.game == .groupFour })
    }

    /// Times already past today are skipped; later days keep all 3.
    func testPlannerSkipsPastTimesToday() {
        let cal = reminderCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 14))!
        let planned = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: Set(ReminderGame.allCases),
            wordTrioUnfinished: { _ in [.medium] },
            isGroupFourFinished: { _ in false })
        // Per game: today only 19:00 remains (1) + six more days × 3 = 19.
        // (The three newer games use the default finished closures
        // here, so they plan nothing — exactly 2 games × 19.)
        XCTAssertEqual(planned.count, 19 * 2)
        XCTAssertTrue(planned.allSatisfy { $0.fireDate > now })
    }

    /// The reminders merge: with every game enabled and unfinished,
    /// the planner schedules all SIX word/skies games — 3 slots ×
    /// 7 days each — and every body names its game. (The two Arcade
    /// games use the default finished closures here and plan
    /// nothing; Twin Two was parked/removed 2026-12-04 — its
    /// tombstone case sits in the enabled set below and must plan
    /// NOTHING, ever.)
    func testPlannerCoversEveryGameWhenEnabled() {
        let cal = reminderCalendar()
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 8))!
        let planned = ReminderPlanner.plan(
            now: now, calendar: cal, enabled: Set(ReminderGame.allCases),
            wordTrioUnfinished: { _ in [.easy] },
            isGroupFourFinished: { _ in false },
            isDraftFiveFinished: { _ in false },
            isRareSixFinished: { _ in false },
            isSevenSkiesFinished: { _ in false },
            isOddOneFinished: { _ in false })
        XCTAssertEqual(planned.count, 6 * 3 * 7)
        for game in [ReminderGame.wordTrio, .groupFour, .draftFive, .rareSix, .rareSeven, .oddOne] {
            XCTAssertEqual(planned.filter { $0.game == game }.count, 3 * 7,
                           "\(game) gets its 3 daily reminders")
        }
        XCTAssertTrue(planned.filter { $0.game == .twinTwo }.isEmpty,
                      "the parked Twin Two tombstone must never be planned")
        XCTAssertTrue(planned.filter { $0.game == .rareSix }
            .allSatisfy { $0.body.contains("Rare Six is ready") })
        XCTAssertTrue(planned.filter { $0.game == .draftFive }
            .allSatisfy { $0.body.contains("Draft Five is ready") })
        XCTAssertTrue(planned.filter { $0.game == .rareSeven }
            .allSatisfy { $0.body.contains("Seven Skies is ready") })
        XCTAssertTrue(planned.filter { $0.game == .oddOne }
            .allSatisfy { $0.body.contains("Odd One is ready") })
    }

    /// The reminders merge: the scheduler's game set is derived from
    /// the Profile games list — Word Trio always in; optional games
    /// in iff enabled; a legacy reminders-on preference for a
    /// DISABLED game stays silent (game off wins).
    func testReminderEnablementFollowsGamesList() {
        resetGameState()
        XCTAssertEqual(ReminderScheduler.enabledReminderGames, [.wordTrio, .groupFour],
                       "defaults: Word Trio always, Group Four on by default")
        GameAccess.setEnabled(.groupFour, false)
        XCTAssertEqual(ReminderScheduler.enabledReminderGames, [.wordTrio])
        GameAccess.setEnabled(.draftFive, true)
        GameAccess.setEnabled(.rareSix, true)
        XCTAssertEqual(ReminderScheduler.enabledReminderGames,
                       [.wordTrio, .draftFive, .rareSix])
        // Legacy standalone preference says Rare Seven reminders ON,
        // but the game itself is disabled → silent.
        ReminderSettings.setEnabled(.rareSeven, true)
        XCTAssertFalse(ReminderScheduler.enabledReminderGames.contains(.rareSeven),
                       "game off wins over a legacy reminders-on preference")
        UserDefaults.standard.removeObject(forKey: "reminders.enabled.rareSeven")
        resetGameState()
    }

    // MARK: - Free games & Pro

    private func resetPremiumState() {
        let d = UserDefaults.standard
        let acct = AuthManager.currentStorageKey
        d.removeObject(forKey: "acct.\(acct).premium.playedDates")
        d.removeObject(forKey: "acct.\(acct).premium.playedGames")
        d.removeObject(forKey: "acct.\(acct).premium.playedGamesMigrated")
        d.removeObject(forKey: "acct.\(acct).premium.proOwned")
        d.removeObject(forKey: "acct.\(acct).premium.owned.wordTrio")
        d.removeObject(forKey: "acct.\(acct).premium.owned.groupFour")
        // The migration sources too, so each premium test derives
        // from a known-empty history.
        d.removeObject(forKey: "history.\(acct)")
        for storedKey in d.dictionaryRepresentation().keys
        where storedKey.hasPrefix("acct.\(acct).") && storedKey.contains(".recorded.") {
            d.removeObject(forKey: storedKey)
        }
        for storedKey in d.dictionaryRepresentation().keys
        where storedKey.hasPrefix("acct.\(acct).connections.") {
            d.removeObject(forKey: storedKey)
        }
    }

    /// A free game is one recorded play of one game on one date:
    /// every different game on ONE day uses exactly one each; the
    /// same game on another day uses one more; replaying a counted
    /// game+date counts nothing more; paging/opening records nothing.
    func testFreeGamesCountPerGamePerDate() {
        resetPremiumState()
        let today = GameCalendar.today
        let yesterday = GameCalendar.adding(days: -1, to: today)
        XCTAssertEqual(PremiumAccess.usedGames, 0)
        XCTAssertEqual(PremiumAccess.freeGamesLeft, 20)

        for game in PlayedGame.allCases {
            PremiumAccess.recordPlayed(game: game, date: today)
        }
        XCTAssertEqual(PremiumAccess.usedGames, PlayedGame.allCases.count,
                       "every different game on one day = one free game each")
        XCTAssertEqual(PremiumAccess.freeGamesLeft, 20 - PlayedGame.allCases.count)

        PremiumAccess.recordPlayed(game: .wordTrio, date: today)
        PremiumAccess.recordPlayed(game: .draftFive, date: today)
        XCTAssertEqual(PremiumAccess.usedGames, PlayedGame.allCases.count, "a counted game+date never counts twice")

        PremiumAccess.recordPlayed(game: .wordTrio, date: yesterday)
        XCTAssertEqual(PremiumAccess.usedGames, PlayedGame.allCases.count + 1, "the same game on a second day counts again")
        XCTAssertEqual(PremiumAccess.snapshot(game: .wordTrio, on: today).counterText,
                       "Free games used: \(PlayedGame.allCases.count + 1) of 20 · \(20 - PlayedGame.allCases.count - 1) free games left")
        resetPremiumState()
    }

    /// After 20 counted games, a 21st distinct (game, date) locks —
    /// even a NEW game on an already-played date; counted
    /// (game, date) plays stay open; the single Pro purchase
    /// unlocks everything.
    func testTwentyFirstGameLocksUntilPro() {
        resetPremiumState()
        let today = GameCalendar.today
        for offset in 0..<20 {
            PremiumAccess.recordPlayed(game: .wordTrio,
                                       date: GameCalendar.adding(days: -offset, to: today))
        }
        XCTAssertEqual(PremiumAccess.usedGames, 20)
        XCTAssertEqual(PremiumAccess.freeGamesLeft, 0)

        XCTAssertFalse(PremiumAccess.canPlay(game: .groupFour, on: today),
                       "a new game on a played date is a 21st game — locked")
        let fresh = Calendar.current.date(byAdding: .day, value: -20, to: today)!
        XCTAssertFalse(PremiumAccess.canPlay(game: .wordTrio, on: fresh))
        XCTAssertTrue(PremiumAccess.canPlay(game: .wordTrio, on: today),
                      "an already-counted game+date stays playable")
        XCTAssertFalse(PremiumAccess.snapshot(game: .wordTrio, on: fresh).isPro)

        PremiumAccess.buyProTestPurchase()
        XCTAssertTrue(PremiumAccess.isProOwned)
        XCTAssertTrue(PremiumAccess.canPlay(game: .groupFour, on: today),
                      "the one Pro purchase unlocks every game")
        XCTAssertTrue(PremiumAccess.snapshot(game: .wordTrio, on: fresh).isPro)
        resetPremiumState()
    }

    /// Migration: an account from the days model gets its pool
    /// derived from what its records prove — per-game recorded
    /// flags (Word Trio once per date across difficulties), Group
    /// Four progress dates, and finished-game history — never a
    /// blind 1 day = 1 game mapping. The derivation runs once.
    func testPlayedGamesMigrationDerivesFromProvenHistory() {
        resetPremiumState()
        let d = UserDefaults.standard
        let acct = AuthManager.currentStorageKey
        d.set(true, forKey: "acct.\(acct).wordle.recorded.2026-11-20.easy")
        d.set(true, forKey: "acct.\(acct).wordle.recorded.2026-11-20.hard")
        d.set(true, forKey: "acct.\(acct).wordle.recorded.2026-11-21.easy")
        d.set(true, forKey: "acct.\(acct).draftfive.recorded.2026-11-20")
        d.set("4", forKey: "acct.\(acct).connections.2026-11-22.mistakes")
        GameHistory.record(dateKey: "2026-11-23", game: "Rare Six",
                           detail: "Finished", won: false)

        XCTAssertEqual(Set(PremiumAccess.playedGameKeys()), [
            "wordTrio|2026-11-20", "wordTrio|2026-11-21",
            "draftFive|2026-11-20", "groupFour|2026-11-22",
            "rareSix|2026-11-23",
        ])
        XCTAssertEqual(PremiumAccess.usedGames, 5,
                       "two games sharing 2026-11-20 count as 2, not 1")

        // One-time: a source key appearing after migration is NOT
        // folded in — the pool is maintained by recordPlayed alone.
        d.set(true, forKey: "acct.\(acct).raresix.recorded.2026-11-24")
        XCTAssertEqual(PremiumAccess.usedGames, 5)
        resetPremiumState()
    }

    /// Continuity: a legacy per-game premium flag from the old model
    /// counts as Pro-owned after unification.
    func testLegacyPerGamePremiumCountsAsPro() {
        resetPremiumState()
        let acct = AuthManager.currentStorageKey
        UserDefaults.standard.set(true, forKey: "acct.\(acct).premium.owned.wordTrio")
        XCTAssertTrue(PremiumAccess.isProOwned)
        let today = GameCalendar.today
        for offset in 0..<20 {
            PremiumAccess.recordPlayed(game: .wordTrio,
                                       date: GameCalendar.adding(days: -offset, to: today))
        }
        let fresh = Calendar.current.date(byAdding: .day, value: -20, to: today)!
        XCTAssertTrue(PremiumAccess.canPlay(game: .wordTrio, on: fresh),
                      "legacy Word Trio premium carries over to Pro")
        resetPremiumState()
        XCTAssertFalse(PremiumAccess.isProOwned)
    }

    // MARK: - Opt-in games (Profile toggles)

    private func resetGameState() {
        let d = UserDefaults.standard
        let acct = AuthManager.currentStorageKey
        for game in OptionalGame.allCases {
            d.removeObject(forKey: "acct.\(acct).games.enabled.\(game.rawValue)")
        }
    }

    /// Defaults: Group Four ON (it predates opt-in — nobody loses a
    /// game they have); every newer game OFF until enabled in
    /// Profile — Draft Five, Seven Skies (the .rareSeven case),
    /// and Rare Six.
    func testOptionalGameDefaults() {
        resetGameState()
        XCTAssertTrue(GameAccess.isEnabled(.groupFour))
        XCTAssertFalse(GameAccess.isEnabled(.draftFive))
        XCTAssertFalse(GameAccess.isEnabled(.rareSeven))
        XCTAssertFalse(GameAccess.isEnabled(.rareSix))
        resetGameState()
    }

    /// Toggling persists per account and overrides the default both
    /// ways.
    func testOptionalGameTogglesPersist() {
        resetGameState()
        GameAccess.setEnabled(.draftFive, true)
        XCTAssertTrue(GameAccess.isEnabled(.draftFive))
        GameAccess.setEnabled(.groupFour, false)
        XCTAssertFalse(GameAccess.isEnabled(.groupFour),
                       "Group Four can be turned off despite its on-default")
        GameAccess.setEnabled(.groupFour, true)
        XCTAssertTrue(GameAccess.isEnabled(.groupFour))
        resetGameState()
        XCTAssertTrue(GameAccess.isEnabled(.groupFour), "back to defaults after reset")
    }

    // MARK: - Rare Six (the timed prompt game)

    /// Rare Six deal fixtures (2026-12-03): the seeded block
    /// deal's exact dealt indices for a spread of dayNumbers,
    /// generated from the reference implementation of the deal
    /// (the Muse testbed's maths — FNV-1a + mulberry32
    /// Fisher-Yates block permutations with the boundary
    /// repair). Includes both sides of two block boundaries
    /// (20789/20790 and 20800/20801). (Until its removal on
    /// 2026-12-04, Twin Two's prompt was the day's FIRST dealt
    /// index; that assertion now lives in the park's extract.)
    func testRareSixDealFixtures() {
        let fixtures: [(Int, [Int])] = [
            (20779, [22, 62, 56, 14, 51, 58]),
            (20787, [43, 54, 53, 1, 61, 18]),
            (20789, [5, 38, 12, 52, 59, 3]),
            (20790, [51, 28, 62, 56, 0, 57]),
            (20791, [44, 15, 16, 33, 58, 26]),
            (20800, [47, 13, 52, 12, 2, 43]),
            (20801, [33, 15, 57, 56, 58, 0]),
            (21000, [37, 4, 7, 33, 40, 65]),
            (22000, [59, 34, 12, 44, 29, 39]),
        ]
        for (day, expected) in fixtures {
            let date = Date(timeIntervalSince1970: TimeInterval(day) * 86400 + 43200)
            XCTAssertEqual(RareSixData.dailyPromptIndices(date: date), expected, "day \(day)")
            XCTAssertEqual(RareSixData.dailyPrompts(date: date).map { $0.prompt },
                           expected.map { RareSixData.all[$0].prompt }, "day \(day)")
        }
    }

    /// The deal's headline guarantee: across ~27 blocks, EVERY
    /// rolling 10-day window deals 60 distinct prompts (no
    /// repeat within any 10 days), and every 11-day block deals
    /// the whole bank exactly once.
    func testRareSixDealNoRepeatWithinTenDays() {
        var stream: [Int] = []
        for day in 20300..<20600 {
            let date = Date(timeIntervalSince1970: TimeInterval(day) * 86400 + 43200)
            stream += RareSixData.dailyPromptIndices(date: date)
        }
        XCTAssertEqual(stream.count, 300 * 6)
        for start in 0..<(300 - 10) {
            let window = stream[(start * 6)..<((start + 10) * 6)]
            XCTAssertEqual(Set(window).count, 60, "10-day window starting at stream day \(start)")
        }
        // Aligned blocks: 20300 is not a block boundary, so check
        // whole-bank coverage on the block containing it via the
        // permutation itself.
        for block in [1845, 1846, 1870] {
            XCTAssertEqual(Set(RareSixData.blockPermutation(block)).count, 66,
                           "block \(block) is a full permutation")
        }
    }

    /// The audited bank fixes (the banks are the audited set):
    /// Cat is a Common answer for the fish-eating-animal prompt
    /// (Eagle is gone entirely), Nachos is in the corn bank
    /// (Arepas gone), Cornflakes matches by alias.
    func testRareSixBankFixes() {
        let fish = RareSixData.all.first { $0.prompt.contains("eats fish") }!
        XCTAssertEqual(AnswerMatcher.match("Cat", in: fish.bank)?.tier.points, 10)
        XCTAssertNil(AnswerMatcher.match("Eagle", in: fish.bank))
        let corn = RareSixData.all.first { $0.prompt.contains("made from corn") }!
        XCTAssertEqual(AnswerMatcher.match("Nachos", in: corn.bank)?.tier.points, 25)
        XCTAssertEqual(AnswerMatcher.match("Cornflakes", in: corn.bank)?.canonical, "Corn Flakes")
        XCTAssertNil(AnswerMatcher.match("Arepas", in: corn.bank))
    }

    /// Rare Six banks: 66 prompts x 36 answers; a day state
    /// round-trips and totals are the sum of resolved prompts.
    func testRareSixBasics() {
        XCTAssertEqual(RareSixData.all.count, 66)
        for prompt in RareSixData.all {
            XCTAssertEqual(prompt.bank.count, 36, prompt.prompt)
        }
        XCTAssertEqual(RareSixData.promptsPerDay, 6)
        XCTAssertEqual(RareSixData.maxTotal, 600)
        let date = Date(timeIntervalSince1970: 20787 * 86400 + 3600)
        var state = RareSixDayState()
        state.results[0] = RareSixResult(answer: "Cat", points: 10, timedOut: false)
        state.results[1] = RareSixResult(answer: nil, points: 0, timedOut: true)
        XCTAssertEqual(state.total, 10)
        XCTAssertFalse(state.finished)
        XCTAssertEqual(state.currentIndex, 2)
        RareSixProgress.save(state, date: date)
        XCTAssertEqual(RareSixProgress.load(date: date), state)
    }

    // MARK: - Typed-answer matching (Rare Six + Draft Five)

    func testAnswerMatcherExactAndAlias() {
        let bank = [BankedAnswer("United Kingdom", .common, aliases: ["UK", "Britain"]),
                    BankedAnswer("Ireland", .common)]
        XCTAssertEqual(AnswerMatcher.match("United Kingdom", in: bank)?.canonical, "United Kingdom")
        XCTAssertEqual(AnswerMatcher.match("  united kingdom ", in: bank)?.canonical, "United Kingdom")
        XCTAssertEqual(AnswerMatcher.match("UK", in: bank)?.canonical, "United Kingdom")
        XCTAssertEqual(AnswerMatcher.match("britain", in: bank)?.canonical, "United Kingdom")
        XCTAssertNil(AnswerMatcher.match("France", in: bank))
        XCTAssertNil(AnswerMatcher.match("", in: bank))
    }

    func testAnswerMatcherFuzzyGuardrail() {
        let bank = [BankedAnswer("United Kingdom", .common, aliases: ["UK"]),
                    BankedAnswer("Ireland", .common)]
        // One edit, same first letter: accepted.
        XCTAssertEqual(AnswerMatcher.match("Irelan", in: bank)?.canonical, "Ireland")
        XCTAssertEqual(AnswerMatcher.match("Irelend", in: bank)?.canonical, "Ireland")
        // First letter changed: refused even at one edit.
        XCTAssertNil(AnswerMatcher.match("Xreland", in: bank))
        // Two edits: refused.
        XCTAssertNil(AnswerMatcher.match("Irelanndd", in: bank))
        // Three letters or fewer: never fuzzy-matched.
        XCTAssertNil(AnswerMatcher.match("UKK", in: bank))
    }

    func testAnswerMatcherAmbiguousFuzzyRefused() {
        let bank = [BankedAnswer("Cats", .common), BankedAnswer("Cuts", .common)]
        XCTAssertNil(AnswerMatcher.match("Cots", in: bank),
                     "one edit from two different entries must not be guessed")
        XCTAssertEqual(AnswerMatcher.match("Cats", in: bank)?.canonical, "Cats")
    }

    func testBankParserFormat() {
        let bank = BankParser.parse("Apple~10|Dragon Fruit~85~DF,Dragfruit|Fig~40")
        XCTAssertEqual(bank.count, 3)
        XCTAssertEqual(bank[0], BankedAnswer("Apple", .common))
        XCTAssertEqual(bank[1].tier, .buried)
        XCTAssertEqual(bank[1].aliases, ["DF", "Dragfruit"])
        XCTAssertEqual(bank[2].tier, .rare)
    }

    // MARK: - Seven Skies

    /// The seeded generator's invariants, checked across a spread of
    /// dayNumbers: deterministic, exactly 7 specials with the exact
    /// tier multiset, all spawns inside the 600 ds flight, lanes in
    /// range, tiers from the allowed set only, output sorted.
    func testSevenSkiesGeneratorInvariants() {
        for day in [0, 1, 20787, 20788, 20812, 30000, 45678] {
            let sched = SevenSkiesGenerator.schedule(dayNumber: day)
            XCTAssertEqual(sched, SevenSkiesGenerator.schedule(dayNumber: day),
                           "day \(day) not deterministic")
            let specials = sched.filter { $0.special }
            XCTAssertEqual(specials.count, 7, "day \(day)")
            XCTAssertEqual(specials.map { $0.tier }.sorted(),
                           SevenSkiesGenerator.specialTiers.sorted(), "day \(day)")
            for p in sched {
                XCTAssertTrue((0..<600).contains(p.timeDs), "day \(day) time \(p.timeDs)")
                XCTAssertTrue((0...4).contains(p.lane), "day \(day) lane \(p.lane)")
                XCTAssertTrue([10, 25, 40, 60, 85, 100].contains(p.tier), "day \(day) tier \(p.tier)")
                XCTAssertEqual(p.special, p.tier >= 40, "day \(day)")
            }
            let times = sched.map { $0.timeDs }
            XCTAssertEqual(times, times.sorted(), "day \(day) not sorted")
            XCTAssertTrue(sched.contains { !$0.special }, "day \(day) has no commons")
        }
    }

    /// Parity fixtures: full schedules for three fixed dates, pinned
    /// to the reference implementation (validation/stress_seven_skies.py
    /// and the Muse testbed generator produce these exact strings).
    /// Format per entry: "time-tier-lane-kind" (S = special, C = common).
    func testSevenSkiesScheduleFixtures() {
        let fixtures: [Int: String] = [
            20787: "10-10-2-C,24-10-1-C,36-25-0-C,48-10-4-C,59-10-4-C,72-10-2-C,84-25-3-C,93-10-0-C,105-10-4-C,108-100-2-S,115-10-1-C,126-25-3-C,135-10-2-C,143-10-4-C,156-10-0-C,167-25-4-C,175-10-0-C,185-60-2-S,185-10-4-C,199-10-2-C,211-25-3-C,225-10-1-C,237-10-0-C,242-85-0-S,247-10-3-C,263-25-3-C,275-10-3-C,285-10-1-C,298-10-4-C,306-25-2-C,319-85-1-S,321-10-0-C,330-10-3-C,344-10-1-C,352-25-2-C,362-10-2-C,374-10-2-C,376-60-0-S,390-10-3-C,402-25-2-C,410-10-0-C,419-10-1-C,430-10-4-C,442-25-4-C,450-10-0-C,460-10-0-C,473-10-1-C,485-40-0-S,488-25-2-C,503-10-4-C,519-10-0-C,535-10-0-C,538-40-1-S,550-25-4-C,560-10-4-C,572-10-4-C,588-10-4-C",
            20788: "10-10-1-C,22-25-4-C,36-10-0-C,49-10-2-C,59-10-1-C,67-25-3-C,79-10-1-C,85-40-0-S,95-10-1-C,105-10-4-C,114-25-2-C,129-10-1-C,140-10-2-C,154-10-2-C,166-60-3-S,170-25-0-C,186-10-3-C,196-10-0-C,212-10-3-C,223-25-2-C,236-10-3-C,243-85-2-S,246-10-1-C,258-10-3-C,268-25-3-C,283-10-0-C,298-10-2-C,312-40-1-S,313-10-4-C,329-25-1-C,339-10-0-C,350-10-1-C,364-10-2-C,380-25-0-C,389-10-0-C,397-85-0-S,399-10-1-C,413-10-0-C,424-25-3-C,435-10-0-C,448-10-0-C,458-100-1-S,461-10-3-C,474-25-2-C,490-10-0-C,506-10-0-C,515-10-2-C,526-25-2-C,541-10-0-C,550-10-1-C,562-10-4-C,567-60-0-S,575-25-4-C,586-10-1-C",
            20812: "10-10-3-C,24-25-3-C,33-10-1-C,41-10-4-C,56-10-4-C,66-25-1-C,77-85-4-S,79-10-0-C,89-10-1-C,103-10-4-C,111-25-4-C,124-10-2-C,134-10-2-C,144-10-0-C,155-25-4-C,163-10-0-C,177-10-2-C,178-60-0-S,187-10-3-C,197-25-3-C,211-85-2-S,212-10-4-C,223-10-1-C,237-10-3-C,253-25-3-C,266-10-4-C,276-10-4-C,290-10-1-C,305-25-0-C,313-10-3-C,324-40-2-S,324-10-0-C,335-10-2-C,349-25-0-C,358-10-4-C,368-10-4-C,382-10-0-C,395-25-4-C,401-100-4-S,408-10-1-C,423-10-3-C,435-10-4-C,445-25-3-C,460-10-0-C,466-60-0-S,468-10-0-C,478-10-4-C,492-25-0-C,508-10-2-C,517-10-0-C,529-10-3-C,539-25-1-C,548-10-4-C,551-40-4-S,559-10-1-C,569-10-1-C,579-25-3-C",
        ]
        for (day, expected) in fixtures {
            let got = SevenSkiesGenerator.schedule(dayNumber: day)
                .map { "\($0.timeDs)-\($0.tier)-\($0.lane)-\($0.special ? "S" : "C")" }
                .joined(separator: ",")
            XCTAssertEqual(got, expected, "day \(day) schedule drifted from the reference")
        }
    }

    /// Recording rule: the FIRST completed flight of a date is the
    /// recorded one; a later flight never overwrites it. Scoring is
    /// recomputed from caught indices against the schedule.
    func testSevenSkiesRecordingRule() {
        resetGameState()
        var comps = DateComponents(); comps.year = 2026; comps.month = 11; comps.day = 30
        let date = Calendar.current.date(from: comps)!
        let sched = SevenSkiesGenerator.schedule(for: date)
        XCTAssertNil(SevenSkiesProgress.load(date: date))
        XCTAssertFalse(SevenSkiesProgress.hasRecordedFlight(date: date))

        let first = SevenSkiesFlight(caughtIndices: [0, 1])
        XCTAssertTrue(SevenSkiesProgress.record(first, date: date),
                      "the first flight must be recorded")
        XCTAssertTrue(SevenSkiesProgress.hasRecordedFlight(date: date))
        XCTAssertEqual(SevenSkiesProgress.load(date: date), first)
        XCTAssertEqual(first.total(schedule: sched),
                       sched[0].tier + sched[1].tier)
        XCTAssertEqual(first.bestTier(schedule: sched),
                       max(sched[0].tier, sched[1].tier))

        let replay = SevenSkiesFlight(caughtIndices: [0, 1, 2, 3])
        XCTAssertFalse(SevenSkiesProgress.record(replay, date: date),
                       "a replay must never overwrite the recorded flight")
        XCTAssertEqual(SevenSkiesProgress.load(date: date), first)
        resetGameState()
    }

    /// Storm hazard (user's order, 2026-12-02: "make the storm
    /// cloud lose points not add"): a flight's total is the
    /// caught tiers minus 25 per storm hit, floored at 0 — and a
    /// flight recorded before the hazard rule (no stormHits key
    /// in its JSON) still decodes, as 0 hits.
    func testSevenSkiesStormHazard() {
        var comps = DateComponents(); comps.year = 2026; comps.month = 11; comps.day = 30
        let date = Calendar.current.date(from: comps)!
        let sched = SevenSkiesGenerator.schedule(for: date)

        let oneHit = SevenSkiesFlight(caughtIndices: [0, 1], stormHits: 1)
        XCTAssertEqual(oneHit.total(schedule: sched),
                       max(0, sched[0].tier + sched[1].tier - SevenSkiesFlight.stormPenalty))
        let costly = SevenSkiesFlight(caughtIndices: [0], stormHits: 5)
        XCTAssertEqual(costly.total(schedule: sched), 0,
                       "the score floors at 0 — storm hits can never make it negative")
        XCTAssertEqual(SevenSkiesFlight.stormPenalty, 25)

        // Legacy decode: JSON written before stormHits existed.
        let legacy = #"{"caughtIndices":[0,1]}"#.data(using: .utf8)!
        let decoded = try? JSONDecoder().decode(SevenSkiesFlight.self, from: legacy)
        XCTAssertEqual(decoded?.stormHits, 0)
        XCTAssertEqual(decoded?.total(schedule: sched), sched[0].tier + sched[1].tier)

        // Round-trip: the hit count survives encode/decode.
        let encoded = try? JSONEncoder().encode(oneHit)
        let roundTripped = encoded.flatMap { try? JSONDecoder().decode(SevenSkiesFlight.self, from: $0) }
        XCTAssertEqual(roundTripped, oneHit)
    }

    /// Plane visibility (user, Build 411: "bring back the
    /// plane"): the sprite's code existed and ran — but the
    /// white fuselage on the pale sky read as GONE. This test
    /// proves the plane actually PAINTS: it rasterises the
    /// sprite over the flight sky with ImageRenderer and counts
    /// the plane's pixels inside its bounding box, for every
    /// ladder stage. A sprite that draws nothing — or washes
    /// out — fails here, not on the user's phone.
    ///
    /// Dot Matrix (2026-12-03): the sky is now the NIGHT radial,
    /// so the test counts the plane's LIGHT pixels (near-white
    /// fuselage + white belly) instead of its dark edge — the
    /// night sky's brightest tone is ~54/255, far under the
    /// 200 threshold, so only the plane can trip it.
    @MainActor
    func testSevenSkiesPlaneActuallyRenders() {
        for stage in 0...5 {
            let view = Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                    Gradient(colors: [Color(red: 0.106, green: 0.157, blue: 0.212),
                                      Color(red: 0.043, green: 0.043, blue: 0.043)]),
                    center: CGPoint(x: size.width / 2, y: 0),
                    startRadius: 0, endRadius: size.height * 0.9))
                PlaneSprite.draw(&ctx, center: CGPoint(x: size.width / 2, y: size.height / 2),
                                 stage: stage, bank: 0, now: 0, reduceMotion: true)
            }
            .frame(width: 200, height: 120)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.uiImage, let cg = image.cgImage else {
                XCTFail("stage \(stage): ImageRenderer produced no image")
                continue
            }
            let width = cg.width
            let height = cg.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            guard let bitmap = CGContext(
                data: &pixels, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else {
                XCTFail("stage \(stage): could not create a bitmap context")
                continue
            }
            bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

            // The plane's box: centre ± ~45pt horizontally,
            // ± ~25pt vertically (at 2x: ±90 / ±50 px).
            var light = 0
            let cx = width / 2
            let cy = height / 2
            for y in max(0, cy - 50)..<min(height, cy + 50) {
                for x in max(0, cx - 90)..<min(width, cx + 90) {
                    let i = (y * width + x) * 4
                    if pixels[i] > 200 && pixels[i + 1] > 200 && pixels[i + 2] > 200 {
                        light += 1
                    }
                }
            }
            XCTAssertGreaterThan(light, 300,
                                 "stage \(stage): the plane must paint a readable light body against the night sky (found \(light) light pixels)")
        }
    }

    /// Progression per 100 points (user's order, 2026-12-02:
    /// "have planes get better after each 100 points" — this
    /// replaced the per-grab ladder): stage = score / 100 capped
    /// at 5, speed = 1 + 0.1 per stage, thresholds exactly at
    /// the hundreds. Presentation pacing only — the generator
    /// fixtures above pin the schedule.
    func testSevenSkiesProgressionPerHundred() {
        let cases: [(score: Int, stage: Int)] = [
            (0, 0), (99, 0), (100, 1), (101, 1), (250, 2),
            (499, 4), (500, 5), (600, 5), (10_000, 5),
        ]
        for (score, expected) in cases {
            XCTAssertEqual(SevenSkiesProgression.stage(forScore: score), expected,
                           "score \(score)")
            XCTAssertEqual(SevenSkiesProgression.speedMultiplier(forScore: score),
                           1.0 + 0.1 * Double(expected),
                           accuracy: 0.0001, "score \(score)")
        }
        XCTAssertEqual(SevenSkiesProgression.stage(forScore: -50), 0)
        XCTAssertEqual(SevenSkiesProgression.maxStage, 5)
        // Speed never decreases as the score rises through the
        // whole reachable range.
        for score in 0..<600 {
            XCTAssertGreaterThanOrEqual(
                SevenSkiesProgression.speedMultiplier(forScore: score + 1),
                SevenSkiesProgression.speedMultiplier(forScore: score),
                "speed must never decrease as score rises")
        }
    }

    /// Personal best: the max total across all recorded flights,
    /// recomputed from the store; replays (never recorded) and
    /// other dates' smaller flights don't move it. ISOLATION:
    /// progress stores persist across the suite (resetGameState
    /// clears only opt-in keys), so this test uses dates no other
    /// test records on — 2026-11-30 belongs to
    /// testSevenSkiesRecordingRule, which asserts it starts
    /// empty; recording there broke that test on CI (Build run
    /// #39's simulator test step) — and asserts against the
    /// baseline best instead of assuming an empty store.
    func testSevenSkiesPersonalBest() {
        let baseline = SevenSkiesProgress.personalBest()
        var comps = DateComponents(); comps.year = 2027; comps.month = 1; comps.day = 15
        let dayA = Calendar.current.date(from: comps)!
        comps.day = 16
        let dayB = Calendar.current.date(from: comps)!
        XCTAssertNil(SevenSkiesProgress.load(date: dayA))
        XCTAssertNil(SevenSkiesProgress.load(date: dayB))
        let schedA = SevenSkiesGenerator.schedule(for: dayA)
        let schedB = SevenSkiesGenerator.schedule(for: dayB)

        let flightA = SevenSkiesFlight(caughtIndices: [0])
        XCTAssertTrue(SevenSkiesProgress.record(flightA, date: dayA))
        XCTAssertEqual(SevenSkiesProgress.personalBest(),
                       max(baseline, flightA.total(schedule: schedA)))

        let flightB = SevenSkiesFlight(caughtIndices: [0, 1, 2])
        XCTAssertTrue(SevenSkiesProgress.record(flightB, date: dayB))
        XCTAssertEqual(SevenSkiesProgress.personalBest(),
                       max(baseline, flightA.total(schedule: schedA), flightB.total(schedule: schedB)))
    }

    /// Taken-check correctness (user screenshot, 2026-12-02:
    /// Professions, House holds Doctor, player holds Scientist,
    /// "Already taken" showing over a fresh TEACHER entry). The
    /// check itself — match, then exact membership of the matched
    /// canonical in the taken set — must accept TEACHER for its
    /// tier and refuse only genuinely taken answers, by canonical,
    /// alias or the player's own earlier pick.
    func testDraftFiveTakenCheck() {
        let category = DraftFiveData.all.first { $0.name == "Professions" }!
        var state = DraftFiveDayState()
        state.housePicks = [DraftPick(canonical: "Doctor", points: 10)]
        state.playerPicks = [DraftPick(canonical: "Scientist", points: 40)]
        let taken = DraftFiveEngine.takenCanonicals(state)

        // TEACHER is in the bank, untaken: matched, and its
        // canonical is NOT in the taken set — submitPick accepts
        // it for its tier (10).
        let teacher = AnswerMatcher.match("TEACHER", in: category.bank)
        XCTAssertEqual(teacher?.canonical, "Teacher")
        XCTAssertEqual(teacher?.tier.points, 10)
        XCTAssertFalse(taken.contains(AnswerMatcher.normalize(teacher!.canonical)),
                       "TEACHER must not read as taken")

        // The House's exact answer is refused.
        let doctor = AnswerMatcher.match("Doctor", in: category.bank)
        XCTAssertTrue(taken.contains(AnswerMatcher.normalize(doctor!.canonical)))

        // The player's OWN earlier pick is refused too.
        let scientist = AnswerMatcher.match("scientist", in: category.bank)
        XCTAssertTrue(taken.contains(AnswerMatcher.normalize(scientist!.canonical)))

        // An alias resolves to its canonical before the check:
        // "Veterinarian" is Vet — untaken here, so acceptable;
        // once Vet is on the board, the alias is refused as well.
        let vet = AnswerMatcher.match("Veterinarian", in: category.bank)
        XCTAssertEqual(vet?.canonical, "Vet")
        XCTAssertFalse(taken.contains(AnswerMatcher.normalize(vet!.canonical)))
        state.playerPicks.append(DraftPick(canonical: "Vet", points: 25))
        let taken2 = DraftFiveEngine.takenCanonicals(state)
        XCTAssertTrue(taken2.contains(AnswerMatcher.normalize(vet!.canonical)),
                      "an alias of a taken answer must read as taken")
    }

    /// Board slots: exactly lineupSize entries at every step —
    /// the picks in order, then nil placeholders; a pass occupies
    /// its slot as a pass.
    func testDraftFiveBoardSlots() {
        for n in 0...DraftFiveData.lineupSize {
            let picks = (0..<n).map { DraftPick(canonical: "Answer \($0)", points: 10) }
            let slots = DraftFiveEngine.slots(picks: picks)
            XCTAssertEqual(slots.count, DraftFiveData.lineupSize, "\(n) picks")
            for i in 0..<DraftFiveData.lineupSize {
                if i < n {
                    XCTAssertEqual(slots[i]?.canonical, "Answer \(i)")
                } else {
                    XCTAssertNil(slots[i], "slot \(i) must be a placeholder at \(n) picks")
                }
            }
        }
        var withPass = [DraftPick(canonical: "Doctor", points: 10),
                        DraftPick(canonical: DraftFiveData.passMarker, points: 0)]
        let slots = DraftFiveEngine.slots(picks: withPass)
        XCTAssertEqual(slots[1]?.isPass, true)
        withPass.removeAll()
        XCTAssertTrue(DraftFiveEngine.slots(picks: withPass).allSatisfy { $0 == nil })
    }

    // MARK: - Draft Five

    func testDraftFiveBanksWellFormed() {
        XCTAssertEqual(DraftFiveData.all.count, 14)
        for category in DraftFiveData.all {
            XCTAssertEqual(category.bank.count, 42, category.name)
            let points = category.bank.map { $0.tier.points }
            XCTAssertEqual(points, points.sorted(), "\(category.name) must be most-obvious first")
            let dist = Dictionary(grouping: category.bank, by: { $0.tier })
            XCTAssertEqual(dist[.common]?.count, 8, category.name)
            XCTAssertEqual(dist[.uncommon]?.count, 8, category.name)
            XCTAssertEqual(dist[.rare]?.count, 8, category.name)
            XCTAssertEqual(dist[.deepCut]?.count, 7, category.name)
            XCTAssertEqual(dist[.buried]?.count, 6, category.name)
            XCTAssertEqual(dist[.oneInAMillion]?.count, 5, category.name)
            let canonicals = category.bank.map { AnswerMatcher.normalize($0.canonical) }
            XCTAssertEqual(Set(canonicals).count, canonicals.count, "duplicates in \(category.name)")
        }
        // Bank-order reference points (Muse parity, 2026-11-30 probe).
        XCTAssertEqual(DraftFiveData.all[11].name, "Board games")
        XCTAssertEqual(DraftFiveData.all[11].bank[0].canonical, "Monopoly")
        // The user's Item 8 examples: famous board games players
        // actually type must be in the bank, at LOW tiers.
        let boardGames = DraftFiveData.all[11].bank
        XCTAssertEqual(boardGames.first { $0.canonical == "Sequence" }?.tier, .uncommon)
        XCTAssertEqual(boardGames.first { $0.canonical == "Exploding Kittens" }?.tier, .uncommon)
    }

    /// Pass slots (Item 8): a pass is a pick with the pass marker
    /// and 0 points. A draft of 3 picks + 2 passes finishes, totals
    /// only the real picks, and the House still ends with exactly
    /// 5 picks (opener + one after each non-final player action).
    func testDraftFivePassSlots() {
        let category = DraftFiveData.all[11]
        var state = DraftFiveDayState()
        func housePick() {
            if let house = DraftFiveEngine.nextHousePick(
                category: category, taken: DraftFiveEngine.takenCanonicals(state)) {
                state.housePicks.append(DraftPick(canonical: house.canonical, points: house.tier.points))
            }
        }
        housePick() // opener
        let actions: [DraftPick] = [
            DraftPick(canonical: "Chess", points: 10),
            DraftPick(canonical: DraftFiveData.passMarker, points: 0),
            DraftPick(canonical: "Sequence", points: 25),
            DraftPick(canonical: DraftFiveData.passMarker, points: 0),
            DraftPick(canonical: "Go", points: 100),
        ]
        for action in actions {
            state.playerPicks.append(action)
            if !state.finished { housePick() }
        }
        XCTAssertTrue(state.finished)
        XCTAssertEqual(state.playerPicks.filter { $0.isPass }.count, 2)
        XCTAssertEqual(state.playerTotal, 135, "passes score 0; total sums real picks only")
        XCTAssertEqual(state.housePicks.count, 5, "the House makes exactly 5 picks, passes included")
    }

    func testDraftFiveDailyRotation() {
        var comps = DateComponents(); comps.year = 2026; comps.month = 11; comps.day = 30
        let date = Calendar.current.date(from: comps)!
        let day = Int(date.timeIntervalSince1970 / 86400)
        XCTAssertEqual(DraftFiveData.daily(date: date), DraftFiveData.all[abs(day) % DraftFiveData.all.count])
    }

    func testDraftFiveHouseTakesMostObviousFirst() {
        let category = DraftFiveData.all[11] // Board games
        var state = DraftFiveDayState()
        // House opens with the single most obvious answer.
        let opener = DraftFiveEngine.nextHousePick(category: category,
                                                   taken: DraftFiveEngine.takenCanonicals(state))
        XCTAssertEqual(opener?.canonical, "Monopoly")
        state.housePicks.append(DraftPick(canonical: "Monopoly", points: 10))
        // A taken answer is refused by the taken set, and the House's
        // next pick is the next most obvious remaining answer.
        XCTAssertTrue(DraftFiveEngine.takenCanonicals(state).contains(
            AnswerMatcher.normalize("Monopoly")))
        let second = DraftFiveEngine.nextHousePick(category: category,
                                                   taken: DraftFiveEngine.takenCanonicals(state))
        XCTAssertEqual(second?.canonical, category.bank[1].canonical)
        // The draft finishes exactly at five player picks.
        XCTAssertFalse(state.finished)
        state.playerPicks = (0..<5).map { DraftPick(canonical: "P\($0)", points: 10) }
        XCTAssertTrue(state.finished)
        XCTAssertEqual(state.playerTotal, 50)
    }

    // MARK: - All games share the one access rule

    /// Every game reads the same PremiumAccess.canPlay(game:on:):
    /// playable while free games remain and on counted (game, date)
    /// plays afterwards; a new (game, date) locks once the 20 are
    /// used up, until Pro.
    func testAllGamesShareThePlayedGamesPool() {
        resetPremiumState()
        let today = GameCalendar.today
        for game in PlayedGame.allCases {
            XCTAssertTrue(PremiumAccess.canPlay(game: game, on: today))
        }
        for offset in 0..<20 {
            PremiumAccess.recordPlayed(game: .wordTrio,
                                       date: GameCalendar.adding(days: -offset, to: today))
        }
        let fresh = Calendar.current.date(byAdding: .day, value: -20, to: today)!
        for game in PlayedGame.allCases {
            XCTAssertFalse(PremiumAccess.canPlay(game: game, on: fresh),
                           "\(game) locks on a new date at the cap")
        }
        XCTAssertTrue(PremiumAccess.canPlay(game: .wordTrio, on: today),
                      "an already-counted game+date stays playable")
        XCTAssertTrue(PremiumAccess.showCountdownWarning,
                      "0 free games left is inside the last-5 countdown")
        resetPremiumState()
        XCTAssertFalse(PremiumAccess.showCountdownWarning,
                       "20 free games left shows no countdown")
    }

    /// The countdown rule itself (unified): nothing above 5 free
    /// games left, warning at exactly 5 and below while Pro is not
    /// owned; owning Pro silences it.
    func testCountdownWarningThreshold() {
        resetPremiumState()
        let today = GameCalendar.today
        for offset in 0..<14 {
            PremiumAccess.recordPlayed(game: .wordTrio,
                                       date: GameCalendar.adding(days: -offset, to: today))
        }
        XCTAssertEqual(PremiumAccess.freeGamesLeft, 6)
        XCTAssertFalse(PremiumAccess.snapshot(game: .wordTrio, on: today).showCountdownWarning)
        PremiumAccess.recordPlayed(game: .wordTrio,
                                   date: GameCalendar.adding(days: -14, to: today))
        XCTAssertEqual(PremiumAccess.freeGamesLeft, 5)
        let snap = PremiumAccess.snapshot(game: .wordTrio, on: today)
        XCTAssertTrue(snap.showCountdownWarning)
        XCTAssertEqual(snap.countdownText, "5 free games left")
        PremiumAccess.buyProTestPurchase()
        XCTAssertFalse(PremiumAccess.snapshot(game: .wordTrio, on: today).showCountdownWarning,
                       "owning Pro silences the countdown")
        resetPremiumState()
    }

    // MARK: - Pro content (Word Trio Pro Hard; Group Four decoys are the standard set)

    func testConnectionsDecoysDocumentedAndPlaced() {
        XCTAssertEqual(ConnectionsPuzzles.decoys.count, 14)
        for (puzzle, decoys) in zip(ConnectionsPuzzles.all, ConnectionsPuzzles.decoys) {
            XCTAssertEqual(decoys.count, 2, "exactly 2 decoys per puzzle")
            let finalGroup = puzzle.groups[3]
            for decoy in decoys {
                XCTAssertTrue(finalGroup.words.contains(decoy.word),
                              "decoy sits in the final group")
                XCTAssertEqual(decoy.home, finalGroup.category,
                               "decoy's home is the final group's category")
                let mimic = puzzle.groups.first { $0.category == decoy.mimic }
                XCTAssertNotNil(mimic, "mimic category is in the same puzzle")
                XCTAssertFalse(mimic?.words.contains(decoy.word) ?? true,
                               "decoy is not a member of the group it mimics")
            }
        }
    }

    func testConnectionsDailyRotationSlot() {
        // Daily slot: abs(dayNumber) % 14 — 2026-11-30 is day 20787, slot 11.
        let date = Date(timeIntervalSince1970: 20787 * 86400 + 43200) // 2026-11-30
        XCTAssertEqual(ConnectionsPuzzles.daily(date: date).groups.map { $0.category },
                       ConnectionsPuzzles.all[11].groups.map { $0.category })
        XCTAssertEqual(ConnectionsPuzzles.daily(date: date).groups.count, 4)
    }

    func testProHardBankWellFormed() {
        let bank = ProHardBank.answers
        XCTAssertEqual(bank.count, 195)
        XCTAssertEqual(Set(bank).count, 195)
        XCTAssertTrue(bank.allSatisfy { $0.count == 5 })
        XCTAssertTrue(Set(bank).isSubset(of: WordDictionary.guessSet),
                      "every Pro Hard answer is a dictionary token")
        XCTAssertTrue(Set(bank).isSubset(of: Set(WordLists.hardAnswers)),
                      "Pro Hard bank is drawn from the standard Hard bank")
        for dropped in ["XYLEM", "IVORY", "MYRRH", "VODKA", "AXIAL"] {
            XCTAssertFalse(bank.contains(dropped), "\(dropped) has no twin and stays out")
        }
    }

    func testProHardEveryWordHasATwin() {
        let dict = WordDictionary.guessSet
        for word in ProHardBank.answers {
            let chars = Array(word)
            var found = false
            outer: for i in 0..<5 {
                for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" where letter != chars[i] {
                    var candidate = chars
                    candidate[i] = letter
                    if dict.contains(String(candidate)) { found = true; break outer }
                }
            }
            XCTAssertTrue(found, "\(word) must have a one-letter twin in the dictionary")
        }
    }

    // MARK: Fresh-start reset (one-time, build-keyed)

    /// The reset fires exactly once: with the marker absent it
    /// wipes the domain (played dates, the onboarding flag —
    /// everything) and writes the marker AFTER the wipe; with
    /// the marker present it leaves the store untouched, so
    /// anything recorded after the reset survives later launches.
    func testFreshStartResetFiresExactlyOnce() {
        let suiteName = "freshstart.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("2026-12-01,2026-12-02", forKey: "acct.guest.premium.playedDates")
        defaults.set(true, forKey: "onboarding.completed.v1")
        XCTAssertTrue(FreshStartReset.runIfNeeded(defaults: defaults, appDomain: suiteName),
                      "first launch of the build must wipe")
        XCTAssertNil(defaults.string(forKey: "acct.guest.premium.playedDates"))
        XCTAssertFalse(defaults.bool(forKey: "onboarding.completed.v1"))
        XCTAssertTrue(defaults.bool(forKey: FreshStartReset.markerKey),
                      "the marker is written after the wipe and survives it")

        defaults.set("2026-12-03", forKey: "acct.guest.premium.playedDates")
        XCTAssertFalse(FreshStartReset.runIfNeeded(defaults: defaults, appDomain: suiteName),
                       "with the marker present the reset must not fire again")
        XCTAssertEqual(defaults.string(forKey: "acct.guest.premium.playedDates"), "2026-12-03")
    }

    func testClearHistoryWipesOnlyCurrentAccount() {
        // The Clear history button's contract: the ACTIVE
        // account's plays / progress / stats / history and the
        // free-games counter are emptied; sign-in state,
        // enabled-games choices and Pro ownership survive; every
        // OTHER account's namespace is byte-untouched.
        let suiteName = "clearhistory.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Alice (the active account): history-bearing stores…
        defaults.set("wordTrio|2026-12-01,rareSix|2026-12-02", forKey: "acct.alice.premium.playedGames")
        defaults.set("2026-12-01", forKey: "acct.alice.premium.playedDates")
        defaults.set(true, forKey: "acct.alice.premium.playedGamesMigrated")
        defaults.set("x", forKey: "acct.alice.wordle.2026-12-01.easy")
        defaults.set(3, forKey: "acct.alice.wordstats.easy.played")
        defaults.set("x", forKey: "acct.alice.raresix.2026-12-02")
        defaults.set(Data([1, 2, 3]), forKey: "history.alice")
        // …and the stores that are NOT history and must survive.
        defaults.set(true, forKey: "acct.alice.premium.proOwned")
        defaults.set(true, forKey: "acct.alice.premium.owned.wordTrio")
        defaults.set(false, forKey: "acct.alice.games.enabled.rareSix")
        // Bob and the guest: everything must survive.
        defaults.set("draftFive|2026-12-01", forKey: "acct.bob.premium.playedGames")
        defaults.set(Data([4, 5]), forKey: "history.bob")
        defaults.set("x", forKey: "acct.guest.wordle.2026-12-01.easy")
        // App-level state: untouched by an account clear.
        defaults.set("alice", forKey: "auth.accountId")
        defaults.set(true, forKey: "onboarding.completed.v1")

        let removed = AccountHistoryClear.clear(defaults: defaults, storageKey: "alice")

        // Alice's counter inputs are gone (⇒ free-games counter 0).
        XCTAssertNil(defaults.string(forKey: "acct.alice.premium.playedGames"))
        XCTAssertNil(defaults.string(forKey: "acct.alice.premium.playedDates"))
        XCTAssertNil(defaults.object(forKey: "acct.alice.premium.playedGamesMigrated"))
        XCTAssertNil(defaults.string(forKey: "acct.alice.wordle.2026-12-01.easy"))
        XCTAssertNil(defaults.object(forKey: "acct.alice.wordstats.easy.played"))
        XCTAssertNil(defaults.string(forKey: "acct.alice.raresix.2026-12-02"))
        XCTAssertNil(defaults.data(forKey: "history.alice"))
        XCTAssertTrue(removed.contains("history.alice"))
        // Survivors: Pro, ownership flags, enabled games, auth, onboarding.
        XCTAssertTrue(defaults.bool(forKey: "acct.alice.premium.proOwned"))
        XCTAssertTrue(defaults.bool(forKey: "acct.alice.premium.owned.wordTrio"))
        XCTAssertEqual(defaults.object(forKey: "acct.alice.games.enabled.rareSix") as? Bool, false)
        XCTAssertEqual(defaults.string(forKey: "auth.accountId"), "alice")
        XCTAssertTrue(defaults.bool(forKey: "onboarding.completed.v1"))
        // Other accounts: byte-untouched.
        XCTAssertEqual(defaults.string(forKey: "acct.bob.premium.playedGames"), "draftFive|2026-12-01")
        XCTAssertEqual(defaults.data(forKey: "history.bob"), Data([4, 5]))
        XCTAssertEqual(defaults.string(forKey: "acct.guest.wordle.2026-12-01.easy"), "x")
        // Clearing again is a no-op that removes nothing.
        XCTAssertEqual(AccountHistoryClear.clear(defaults: defaults, storageKey: "alice"), [])
    }

    // MARK: - Odd One (ported from the Muse prototype)

    func testOddOnePuzzleAudit() {
        // 14 authored puzzles; each has exactly 4 group words and
        // an impostor that is NOT one of them; all five words
        // unique; connection + fake connection present.
        XCTAssertEqual(OddOneData.puzzles.count, 14)
        for puzzle in OddOneData.puzzles {
            XCTAssertEqual(puzzle.group.count, 4, puzzle.connection)
            XCTAssertFalse(puzzle.group.contains(puzzle.impostor), puzzle.impostor)
            XCTAssertEqual(Set(puzzle.group + [puzzle.impostor]).count, 5, puzzle.connection)
            XCTAssertFalse(puzzle.connection.isEmpty)
            XCTAssertFalse(puzzle.fakeConnection.isEmpty)
        }
    }

    func testOddOneRotation() {
        // abs(dayNumber) % 14 — 2026-11-30 is dayNumber 20787 → 11.
        let d = { (day: Int) in Date(timeIntervalSince1970: TimeInterval(day * 86400 + 43200)) }
        XCTAssertEqual(OddOneData.puzzleIndex(date: d(20787)), 11)
        XCTAssertEqual(OddOneData.daily(date: d(20787)).impostor, "Monsoon")
        XCTAssertEqual(OddOneData.daily(date: d(20788)).impostor, "Bamboo")
        XCTAssertEqual(OddOneData.daily(date: d(20790)).impostor, "Pluto")
        XCTAssertEqual(OddOneData.daily(date: d(20812)).impostor, "Switzerland")
    }

    func testOddOneWordOrderParityWithMuse() {
        // Fixtures generated from the Muse testbed itself
        // (hashString + seededShuffle over "<date>|oddOne"): the
        // Swift FNV-1a + mulberry32 shuffle must reproduce the
        // exact per-date word order.
        let fixtures: [(String, Int, [String])] = [
            ("2026-11-30", 11, ["Spring", "Summer", "Winter", "Monsoon", "Autumn"]),
            ("2026-12-01", 12, ["Bamboo", "Maple", "Oak", "Pine", "Birch"]),
            ("2026-12-02", 13, ["Arizona", "Alaska", "California", "Texas", "Florida"]),
            ("2026-12-03", 0, ["Mars", "Pluto", "Mercury", "Venus", "Jupiter"]),
            ("2026-12-25", 8, ["Switzerland", "Italy", "France", "Spain", "Germany"]),
            ("2027-01-15", 1, ["Violin", "Cello", "Double Bass", "Guitar", "Viola"]),
        ]
        for (dateKey, index, expected) in fixtures {
            let puzzle = OddOneData.puzzles[index]
            let words = SeededShuffle.shuffle(puzzle.group + [puzzle.impostor],
                                              seed: SeededShuffle.fnv1a("\(dateKey)|oddOne"))
            XCTAssertEqual(words, expected, dateKey)
        }
    }

    func testOddOneScoring() {
        var state = OddOneDayState(puzzleIndex: 0)
        XCTAssertEqual(state.points, 0)
        XCTAssertFalse(state.decided)
        state.picked = "Pluto"; state.solved = true
        XCTAssertEqual(state.points, 100)
        state.solved = false
        XCTAssertEqual(state.points, 0)
    }

    func testProHardDailySelectionMirrorsMuse() {
        // Muse testbed: abs(dayNumber * 31 + 202) % 195 over the same
        // bank order. 2026-11-30 is dayNumber 20787 and deals MAGNA.
        let date = Date(timeIntervalSince1970: 20787 * 86400 + 43200)
        XCTAssertEqual(ProHardBank.dailyWord(date: date), "MAGNA")
        XCTAssertEqual(ProHardBank.dailyWord(date: date), ProHardBank.dailyWord(date: date),
                       "deterministic")
        XCTAssertEqual(ProHardBank.answers.first, "JAZZY")
        XCTAssertEqual(ProHardBank.answers.last, "AVIAN")
    }

    func testDraftFiveHouseEscalation() {
        // The House escalation (2026-12-03): its pick in round r
        // scores 10 × r — 10 / 20 / 30 / 40 / 50, max 150 — NOT
        // the answer's printed tier. The player is unchanged.
        XCTAssertEqual((1...5).map { DraftFiveEngine.housePoints(round: $0) },
                       [10, 20, 30, 40, 50])
        let category = DraftFiveData.all[0]
        var taken: Set<String> = []
        var rounds: [Int] = []
        var picked: [String] = []
        for round in 1...5 {
            let pick = DraftFiveEngine.nextHouseDraftPick(category: category, taken: taken, round: round)
            XCTAssertNotNil(pick)
            rounds.append(pick!.points)
            picked.append(pick!.canonical)
            taken.insert(AnswerMatcher.normalize(pick!.canonical))
        }
        XCTAssertEqual(rounds, [10, 20, 30, 40, 50])
        XCTAssertEqual(rounds.reduce(0, +), 150)
        // The picks themselves are still the most obvious answers
        // in bank order — only their points changed.
        XCTAssertEqual(picked, category.bank.prefix(5).map { $0.canonical })
    }

    // MARK: - Layout MEASUREMENT (2026-12-03): the date at the very top, proven

    /// The pager-at-the-top fix is verified by MEASUREMENT, not by
    /// the inset constants (Build 421's constants were "right" while
    /// the pager sat a measured 71pt too low — the tab container
    /// insets tab content by the safe area UNDER the scaffold's
    /// manual padding, counting the safe area twice). These tests
    /// host the real views in a real window on the test device
    /// (real size, real safe areas), let the pager's and keyboard's
    /// own frame reporters (LayoutMetrics) fire, and assert the
    /// MEASURED frames: the pager's top edge within 8pt of the
    /// safe-area top in every game, and Word Trio's keyboard grown
    /// past the standard 54pt rows with its bottom edge above the
    /// MENU zone.

    /// Borrows a throwaway account namespace for the duration of a
    /// layout test (fresh free-games pool, so no earlier test can
    /// have locked the hosted games), restoring the previous
    /// account afterwards. Returns the restore closure.
    private func borrowLayoutAccount() -> () -> Void {
        let d = UserDefaults.standard
        let previous = d.string(forKey: "auth.accountId")
        d.set("layout-measurement", forKey: "auth.accountId")
        return {
            if let previous {
                d.set(previous, forKey: "auth.accountId")
            } else {
                d.removeObject(forKey: "auth.accountId")
            }
        }
    }

    /// Windows created by earlier layout tests in this run —
    /// retired (hidden, content removed) before each new host so
    /// their views stop reporting frames into LayoutMetrics and
    /// cannot pollute a later test's samples.
    private static var retiredLayoutWindows: [UIWindow] = []

    /// Hosts `build`'s view in a real window attached to the app's
    /// window scene (real device size, real safe areas), passing
    /// the window's measured safe-area insets to the builder (the
    /// scaffold replica needs them), pumps the run loop until the
    /// layout reporters have fired, and returns the window.
    private func hostForLayout<V: View>(_ build: (CGFloat, CGFloat) -> V) -> UIWindow? {
        // The scene may not exist yet if the host app is still
        // launching — spin briefly for it instead of failing.
        var scene: UIWindowScene?
        let sceneDeadline = Date(timeIntervalSinceNow: 5.0)
        while scene == nil && Date() < sceneDeadline {
            scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first
            if scene == nil {
                RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            }
        }
        guard let scene else { return nil }
        for old in Self.retiredLayoutWindows {
            old.isHidden = true
            old.rootViewController = nil
        }
        Self.retiredLayoutWindows.removeAll()
        let window = UIWindow(windowScene: scene)
        Self.retiredLayoutWindows.append(window)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: Color.clear)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let top = window.safeAreaInsets.top
        let bottom = window.safeAreaInsets.bottom
        window.rootViewController = UIHostingController(rootView: build(top, bottom))
        // Wait for a STABLE pager sample: layout on a loaded CI
        // runner can take seconds, and a single early sample may
        // predate the final layout. Stable = the same minY twice,
        // 0.25s apart, within a 10s budget.
        let deadline = Date(timeIntervalSinceNow: 10.0)
        var lastMinY: CGFloat?
        var stableSince: Date?
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            window.layoutIfNeeded()
            guard let minY = LayoutMetrics.pagerMinY else { continue }
            if minY == lastMinY {
                if stableSince == nil { stableSince = Date() }
                if Date().timeIntervalSince(stableSince!) > 0.25 { break }
            } else {
                lastMinY = minY
                stableSince = nil
            }
        }
        window.layoutIfNeeded()
        return window
    }

    /// Reports the HOSTED view's own global frame bottom into
    /// LayoutMetrics (pass 3): attached to a game view (or the
    /// probe) BEFORE the scaffold chrome is applied, so what it
    /// measures is that view's own frame edge — inside the
    /// chrome's padding — never the padded wrapper.
    private struct HostFrameReporter: ViewModifier {
        func body(content: Content) -> some View {
            content.background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { LayoutMetrics.reportHostFrame(maxY: geo.frame(in: .global).maxY) }
                        .onChange(of: geo.frame(in: .global)) { _, frame in
                            LayoutMetrics.reportHostFrame(maxY: frame.maxY)
                        }
                }
            }
        }
    }

    /// THE NEUTRAL PROBE (pass 3): a plain view that fills its
    /// frame, with a marker bar pinned to its frame's bottom
    /// edge. Hosted in the identical replica + chrome as the
    /// games, its frame bottom is the container's true
    /// reference edge — measured, not derived from any game.
    private struct PinningProbeView: View {
        var body: some View {
            ZStack(alignment: .bottom) {
                Color.clear
                Rectangle().fill(Color.red).frame(height: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The pinning test's replica of the REAL scaffold
    /// (ContentView's body): a GeometryReader root running
    /// full-bleed, the TabView in a column over the MENU bar's
    /// footprint — 48pt above the safe area (DottedRule 2 +
    /// 8 top pad + the 38pt row, ContentView's menuBar) plus
    /// the safe-area bottom the bar pads by — with the column
    /// ignoring the bottom safe area exactly as the scaffold
    /// does. (The older layout tests' bare-VStack replica is
    /// confined to the safe area and leaves the tab region
    /// ~93pt shorter than the device's; it survives for the
    /// pager assertions, which are position-from-top and
    /// unaffected, but a bottom-pinning measurement needs the
    /// scaffold's real heights.)
    private func pinningReplica<Content: View>(bottom: CGFloat,
                                                @ViewBuilder content: () -> Content) -> some View {
        GeometryReader { _ in
            ZStack {
                VStack(spacing: 0) {
                    TabView { content() }
                    Color.clear.frame(height: 48 + bottom)
                }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Hosts `build`'s view exactly as hostForLayout does, but
    /// the run-loop wait keys on the frames this measurement
    /// READS — the hosted view's frame bottom, and the
    /// keyboard's frame when one is expected — holding until
    /// BOTH are unchanged for 0.3s. (hostForLayout's pager
    /// stability is not enough here: the pager is top-anchored
    /// and stops moving while a fresh window's bottom is still
    /// settling, which is how pass 2's Twin Two and Rare Six
    /// samples came to predate the final layout.)
    private func hostForPinning<V: View>(expectKeyboard: Bool,
                                         _ build: (CGFloat, CGFloat) -> V) -> UIWindow? {
        var scene: UIWindowScene?
        let sceneDeadline = Date(timeIntervalSinceNow: 5.0)
        while scene == nil && Date() < sceneDeadline {
            scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first
            if scene == nil {
                RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            }
        }
        guard let scene else { return nil }
        for old in Self.retiredLayoutWindows {
            old.isHidden = true
            old.rootViewController = nil
        }
        Self.retiredLayoutWindows.removeAll()
        let window = UIWindow(windowScene: scene)
        Self.retiredLayoutWindows.append(window)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: Color.clear)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let top = window.safeAreaInsets.top
        let bottom = window.safeAreaInsets.bottom
        window.rootViewController = UIHostingController(rootView: build(top, bottom))
        let deadline = Date(timeIntervalSinceNow: 10.0)
        var lastHost: CGFloat?
        var lastKeyboard: CGRect?
        var stableSince: Date?
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            window.layoutIfNeeded()
            let host = LayoutMetrics.hostFrameMaxY
            let keyboard = LayoutMetrics.keyboardFrame
            let ready = host != nil && (!expectKeyboard || keyboard != nil)
            if ready && host == lastHost && keyboard == lastKeyboard {
                if stableSince == nil { stableSince = Date() }
                if Date().timeIntervalSince(stableSince!) > 0.3 { break }
            } else {
                lastHost = host
                lastKeyboard = keyboard
                stableSince = nil
            }
        }
        window.layoutIfNeeded()
        return window
    }

    private func assertPagerAtTop(_ window: UIWindow, _ label: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let safeTop = window.safeAreaInsets.top
        XCTAssertGreaterThan(safeTop, 0, "\(label): test window must have a real safe area", file: file, line: line)
        XCTAssertGreaterThan(LayoutMetrics.pagerSamples, 0, "\(label): the pager never reported its frame", file: file, line: line)
        guard let minY = LayoutMetrics.pagerMinY else {
            XCTFail("\(label): no pager frame reported", file: file, line: line)
            return
        }
        let gap = minY - safeTop
        XCTAssertGreaterThanOrEqual(gap, -1, "\(label): pager overlaps the status area (gap \(gap))", file: file, line: line)
        XCTAssertLessThanOrEqual(gap, 8, "\(label): pager sits \(gap)pt below the safe-area top — the date must be all the way up", file: file, line: line)
    }

    func testLayoutPagerAtTopInFullScaffold() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        LayoutMetrics.reset()
        let auth = AuthManager()
        guard let window = hostForLayout({ _, _ in
            ContentView().environmentObject(auth)
        }) else { XCTFail("no window scene to host in"); return }
        assertPagerAtTop(window, "full scaffold (Word Trio)")
        // The keyboard verdict lives in the isolated-host test
        // below: in the full scaffold every built tab carries a
        // keyboard, so a keyboard sample here could come from
        // any of them — only the pager's position is asserted
        // against the real scaffold.
    }

    /// Dot Matrix chrome (user, 2026-12-03): the bottom bar
    /// sits FLUSH at the very bottom of the screen — no
    /// floating inset, no gap beneath it. Proven the house
    /// way: the bar reports its REAL global bottom edge
    /// (LayoutMetrics.reportMenuBar, fed by the bar's own
    /// background geometry) and this test asserts it lands on
    /// the window's bottom edge, measured, in the full
    /// scaffold.
    func testLayoutMenuBarFlushAtBottom() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        LayoutMetrics.reset()
        let auth = AuthManager()
        guard let window = hostForLayout({ _, _ in
            ContentView().environmentObject(auth)
        }) else { XCTFail("no window scene to host in"); return }
        XCTAssertGreaterThan(LayoutMetrics.menuBarSamples, 0,
                             "the menu bar never reported its frame")
        guard let maxY = LayoutMetrics.menuBarMaxY else {
            XCTFail("no menu bar frame reported")
            return
        }
        let gap = window.frame.height - maxY
        XCTAssertLessThanOrEqual(abs(gap), 1,
            "the bar's bottom edge sits \(gap)pt from the screen's bottom edge — the bar must be FLUSH")
    }

    func testLayoutPagerAtTopInEveryGame() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        let today = GameCalendar.today
        // Each game view is built INSIDE its host closure, fresh
        // for that window — no pre-built view is re-hosted.
        let games: [(String, () -> AnyView)] = [
            ("Word Trio", { AnyView(WordleView(selectedDate: .constant(today))) }),
            ("Group Four", { AnyView(ConnectionsView(selectedDate: .constant(today))) }),
            ("Draft Five", { AnyView(DraftFiveView(selectedDate: .constant(today))) }),
            ("Rare Six", { AnyView(RareSixView(selectedDate: .constant(today))) }),
            ("Odd One", { AnyView(OddOneView(selectedDate: .constant(today))) }),
        ]
        for (name, makeGame) in games {
            LayoutMetrics.reset()
            guard let window = hostForLayout({ top, bottom in
                TabView {
                    makeGame()
                        .gameTabChrome(top: top + ChromeInsets.topGap, bottom: bottom + 10)
                        .toolbar(.hidden, for: .tabBar)
                }
            }) else { XCTFail("\(name): no window scene to host in"); continue }
            assertPagerAtTop(window, name)
        }
    }

    func testLayoutSevenSkiesPagerAtTop() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        LayoutMetrics.reset()
        let today = GameCalendar.today
        guard let window = hostForLayout({ top, bottom in
            TabView {
                SevenSkiesView(selectedDate: .constant(today),
                               safeTopInset: top,
                               bottomInset: bottom + 10 + 42)
                    .ignoresSafeArea(edges: [.top, .bottom])
                    .toolbar(.hidden, for: .tabBar)
            }
        }) else { XCTFail("no window scene to host in"); return }
        assertPagerAtTop(window, "Seven Skies")
    }

    func testLayoutWordTrioKeyboardGrownAndAboveNav() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        LayoutMetrics.reset()
        let today = GameCalendar.today
        guard let window = hostForLayout({ top, bottom in
            VStack(spacing: 0) {
                TabView {
                    WordleView(selectedDate: .constant(today))
                        .gameTabChrome(top: top + ChromeInsets.topGap, bottom: bottom + 10)
                        .toolbar(.hidden, for: .tabBar)
                }
                // The menu bar's footprint, as in the real
                // scaffold (Dot Matrix flush bar: the fixed
                // 48pt above the safe area — top pad 8 + the
                // 38pt row + the dotted rule): the keyboard
                // must end above this zone.
                Color.clear.frame(height: 48 + bottom)
            }
        }) else { XCTFail("no window scene to host in"); return }
        XCTAssertGreaterThan(LayoutMetrics.keyboardSamples, 0, "the keyboard never reported its frame")
        if let height = LayoutMetrics.keyboardLetterHeight {
            // The UNIFIED size (2026-12-03): exactly the grown
            // 68pt standard — not merely "past" anything.
            XCTAssertEqual(height, 68, accuracy: 0.6,
                           "Word Trio key height \(height) is not the unified 68")
        } else {
            XCTFail("no keyboard letter height reported")
        }
        if let frame = LayoutMetrics.keyboardFrame {
            let navZoneTop = window.frame.height - (48 + window.safeAreaInsets.bottom)
            XCTAssertLessThanOrEqual(frame.maxY, navZoneTop + 1,
                                     "keyboard bottom \(frame.maxY) reaches into the nav zone (top \(navZoneTop))")
            XCTAssertEqual(frame.height, 218, accuracy: 1,
                           "Word Trio keyboard height \(frame.height) is not the unified 218 (3 x 68 + 14)")
        } else {
            XCTFail("no keyboard frame reported")
        }
    }

    /// UNIFIED KEYBOARD (user's order, 2026-12-03): the same
    /// component at the same size in EVERY game that types.
    /// Each of Draft Five and Rare Six is hosted
    /// alone in the scaffold replica and its keyboard must
    /// MEASURE the identical letter height as Word Trio's —
    /// 68pt — and the identical total for a space-row keyboard
    /// (279 = 218 + 7 + 54). A game that quietly re-sizes its
    /// keyboard fails here, not on the user's phone. (Twin Two
    /// was the third space-row game until its removal on
    /// 2026-12-04.)
    func testLayoutUnifiedKeyboardAcrossGames() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        let today = GameCalendar.today
        let games: [(String, () -> AnyView)] = [
            ("Draft Five", { AnyView(DraftFiveView(selectedDate: .constant(today))) }),
            ("Rare Six", { AnyView(RareSixView(selectedDate: .constant(today))) }),
        ]
        for (name, makeGame) in games {
            LayoutMetrics.reset()
            guard let window = hostForLayout({ top, bottom in
                VStack(spacing: 0) {
                    TabView {
                        makeGame()
                            .gameTabChrome(top: top + ChromeInsets.topGap, bottom: bottom + 10)
                            .toolbar(.hidden, for: .tabBar)
                    }
                    Color.clear.frame(height: 48 + bottom)
                }
            }) else { XCTFail("\(name): no window scene to host in"); continue }
            XCTAssertGreaterThan(LayoutMetrics.keyboardSamples, 0,
                                 "\(name): the keyboard never reported its frame")
            if let height = LayoutMetrics.keyboardLetterHeight {
                XCTAssertEqual(height, 68, accuracy: 0.6,
                               "\(name): key height \(height) is not the unified 68")
            } else {
                XCTFail("\(name): no keyboard letter height reported")
            }
            if let frame = LayoutMetrics.keyboardFrame {
                XCTAssertEqual(frame.height, 279, accuracy: 1,
                               "\(name): keyboard height \(frame.height) is not the unified 279 (218 + 7 + 54 space row)")
                let navZoneTop = window.frame.height - (48 + window.safeAreaInsets.bottom)
                XCTAssertLessThanOrEqual(frame.maxY, navZoneTop + 1,
                                         "\(name): keyboard bottom \(frame.maxY) reaches into the nav zone (top \(navZoneTop))")
            } else {
                XCTFail("\(name): no keyboard frame reported")
            }
        }
    }

    /// RARE SIX KEYBOARD PINNED TO THE BOTTOM (user screenshot,
    /// 2026-12-04): the unified test above only asserts the
    /// keyboard does not reach INTO the nav zone — a keyboard
    /// floating far ABOVE it passed, and did: Rare Six's stage
    /// column sized to its content (no spacer, no full-height
    /// frame), so all leftover stage height fell BELOW the
    /// entry and the SPACE row hung a measured ~120pt above the
    /// MENU bar's rule on the user's phone. This test asserts
    /// the other side: the keyboard's bottom must be CLOSE to
    /// the bottom, not merely above the nav zone.
    ///
    /// PASS 3 — PROBE-BASED DECOMPOSITION (2026-12-04). Two
    /// earlier models failed on CI and this one is built so it
    /// cannot drift the same way: every quantity is either
    /// MEASURED in the same run or traced to a line of app
    /// code. The pass-2 model derived a uniform container
    /// offset (27) from Word Trio's gap and predicted
    /// 71/75/75/79 for Trio/Draft/Twin/Rare; CI measured
    /// 71/40.3/88/86 (run 47349939268). Reading the four views
    /// against those numbers, the games genuinely differ —
    /// and so did the replica:
    ///
    /// * REPLICA FIDELITY: the old replica was a bare VStack
    ///   in a hosting controller, which SwiftUI confines to
    ///   the safe area; the real scaffold (ContentView) roots
    ///   at a GeometryReader and runs full-bleed with
    ///   .ignoresSafeArea(edges: .bottom), its MENU bar a
    ///   layout participant UNDER the TabView (ContentView
    ///   body). The replica below now mirrors that structure
    ///   exactly — GeometryReader root, bar footprint
    ///   48 + safeBottom (DottedRule 2 + 8 top pad + 38 row,
    ///   ContentView's menuBar) — so every game is hosted at
    ///   its real on-device height.
    /// * THE PROBE replaces the derived constant: a plain
    ///   view with a marker bar pinned to its own frame's
    ///   bottom edge, hosted in the identical chrome. Its
    ///   marker-to-nav-zone gap (probeOffset) IS the true
    ///   container + chrome offset — container inset plus the
    ///   chrome's bottom padding (safeBottom + 10,
    ///   gameTabChrome as ContentView.resolvedBottomInset
    ///   computes it) — measured, never derived from a game.
    /// * PER-GAME ACCOUNTING — the points between a game's
    ///   keyboard bottom and its OWN frame bottom, each traced
    ///   to code: Word Trio 0 (gameGroup is bottom-anchored in
    ///   the GeometryReader region that ends at the root's
    ///   bottom — WordleView.gameGroup), Draft Five 4
    ///   (entrySection .padding(.bottom, 4) — DraftFiveView),
    ///   Rare Six 8
    ///   (promptStage .padding(.vertical, 8) with the column
    ///   framed to the stage's full height — RareSixView).
    ///   So: gap(game) == probeOffset + own(game), asserted
    ///   per game at ±4, AND decomposed: each game's own frame
    ///   bottom must equal the probe's (±2 — the container
    ///   treats every game identically), and frame-bottom −
    ///   keyboard-bottom must equal own (±4).
    /// * DRAFT FIVE'S 40.3 EXPLAINED AND FIXED IN CODE: under
    ///   the decomposition its keyboard sat ~35pt BELOW its
    ///   accounted position — its fixed column (pager +
    ///   category card + persistent board + entry, ~690pt)
    ///   exceeds the interior the scaffold leaves, so the
    ///   top-anchored column overflowed and pushed the entry
    ///   down by the excess (the fractional .3 is the deficit
    ///   distributing through the column's layout). Not a
    ///   replica artefact: the column's height and the
    ///   scaffold's interior are the same on device. Draft
    ///   Five's constants now pay back ~43pt (see the height
    ///   budget note in DraftFiveView) so the column fits and
    ///   its pinning spacer has real leftover again.
    /// * TWIN TWO'S +13 / RARE SIX'S +7 EXPLAINED: both read
    ///   HIGH (keyboard above its accounted position) — the
    ///   old host waited only for the PAGER's frame to settle;
    ///   the pager is top-anchored and stops moving while the
    ///   fresh window's bottom is still settling, so the
    ///   keyboard's last report could predate the final
    ///   layout. (Word Trio, hosted first on a cold scene,
    ///   settled fully and matched its accounting exactly.)
    ///   hostForPinning therefore waits for the KEYBOARD and
    ///   HOST frames themselves to be stable before reading.
    ///
    /// A return of any float (a lost spacer, a stage sizing
    /// to content, a column overflowing again) moves exactly
    /// one game's internal term by the full leftover and
    /// fails that game's assertions alone.
    func testLayoutRareSixKeyboardPinnedToBottom() {
        let restore = borrowLayoutAccount()
        defer { restore() }
        let today = GameCalendar.today
        // (name, view, unified keyboard height, the game's own
        // accounted points below its keyboard — traced above)
        let games: [(String, () -> AnyView, CGFloat, CGFloat)] = [
            ("Word Trio", { AnyView(WordleView(selectedDate: .constant(today))) }, 218, 0),
            ("Draft Five", { AnyView(DraftFiveView(selectedDate: .constant(today))) }, 279, 4),
            ("Rare Six", { AnyView(RareSixView(selectedDate: .constant(today))) }, 279, 8),
        ]

        // THE PROBE: hosted first, in the identical replica +
        // chrome. probeOffset is this run's measured container
        // + chrome offset; probeFrameBottom is the neutral
        // frame edge every game's frame is compared against.
        LayoutMetrics.reset()
        guard let probeWindow = hostForPinning(expectKeyboard: false, { top, bottom in
            pinningReplica(bottom: bottom) {
                PinningProbeView()
                    .modifier(HostFrameReporter())
                    .gameTabChrome(top: top + ChromeInsets.topGap, bottom: bottom + 10)
                    .toolbar(.hidden, for: .tabBar)
            }
        }) else { XCTFail("probe: no window scene to host in"); return }
        let probeSafeBottom = probeWindow.safeAreaInsets.bottom
        guard let probeFrameBottom = LayoutMetrics.hostFrameMaxY else {
            XCTFail("probe: the probe never reported its frame")
            return
        }
        let probeNavZoneTop = probeWindow.frame.height - (48 + probeSafeBottom)
        let probeOffset = probeNavZoneTop - probeFrameBottom
        // The probe offset is the chrome's own padding
        // (safeBottom + 10) plus a container inset that is a
        // real container property: at least nothing beyond the
        // padding itself, at most one safe-area bottom more
        // (the two CI runs behind this test measured 27).
        XCTAssertGreaterThanOrEqual(probeOffset, probeSafeBottom + 10 - 4,
            "probe offset \(probeOffset) is less than the chrome padding alone — the replica no longer mirrors the scaffold")
        XCTAssertLessThanOrEqual(probeOffset, probeSafeBottom + 10 + probeSafeBottom + 6,
            "probe offset \(probeOffset) exceeds chrome + one safeBottom — the replica no longer mirrors the scaffold")

        for (name, makeGame, keyboardHeight, own) in games {
            LayoutMetrics.reset()
            guard let window = hostForPinning(expectKeyboard: true, { top, bottom in
                pinningReplica(bottom: bottom) {
                    makeGame()
                        .modifier(HostFrameReporter())
                        .gameTabChrome(top: top + ChromeInsets.topGap, bottom: bottom + 10)
                        .toolbar(.hidden, for: .tabBar)
                }
            }) else { XCTFail("\(name): no window scene to host in"); continue }
            let safeBottom = window.safeAreaInsets.bottom
            let navZoneTop = window.frame.height - (48 + safeBottom)
            XCTAssertGreaterThan(LayoutMetrics.keyboardSamples, 0,
                                 "\(name): the keyboard never reported its frame")
            XCTAssertGreaterThan(LayoutMetrics.hostFrameSamples, 0,
                                 "\(name): the game never reported its frame")
            guard let kbFrame = LayoutMetrics.keyboardFrame,
                  let gameFrameBottom = LayoutMetrics.hostFrameMaxY else {
                XCTFail("\(name): missing a measured frame (keyboard \(String(describing: LayoutMetrics.keyboardFrame)), host \(String(describing: LayoutMetrics.hostFrameMaxY)))")
                continue
            }
            let gap = navZoneTop - kbFrame.maxY
            let measured = "measured — probe offset \(probeOffset), \(name): gap \(gap), frame bottom \(gameFrameBottom) (probe \(probeFrameBottom)), keyboard bottom \(kbFrame.maxY)"
            // The unified keyboard height stays exact.
            XCTAssertEqual(kbFrame.height, keyboardHeight, accuracy: 1,
                           "\(name): keyboard height \(kbFrame.height) is not the unified \(keyboardHeight) (\(measured))")
            // Never into the nav zone.
            XCTAssertLessThanOrEqual(kbFrame.maxY, navZoneTop + 1,
                                     "\(name): keyboard bottom reaches into the nav zone (\(measured))")
            // The container treats every game exactly as it
            // treats the probe: same frame bottom, ±2.
            XCTAssertEqual(gameFrameBottom, probeFrameBottom, accuracy: 2,
                           "\(name): its frame bottom sits \(gameFrameBottom - probeFrameBottom)pt from the probe's — the container is treating this game differently (\(measured))")
            // Inside its own frame, the keyboard lands exactly
            // its accounted points above the frame's bottom.
            let internalGap = gameFrameBottom - kbFrame.maxY
            XCTAssertEqual(internalGap, own, accuracy: 4,
                           "\(name): keyboard sits \(internalGap)pt above its frame bottom, not its accounted \(own) — the game itself is displaced (\(measured))")
            // The headline: gap == probe + own, ±4.
            XCTAssertEqual(gap, probeOffset + own, accuracy: 4,
                           "\(name): keyboard gap \(gap) is not probe offset (\(probeOffset)) + its own accounted points (\(own)) (\(measured))")
        }
    }
}
