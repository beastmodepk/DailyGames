import Foundation

// Word Games — Word Trio logic and data.
// Test access: demo mode, no login/account needed.

enum WordDifficulty: String, CaseIterable, Identifiable {
    case easy, medium, hard
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var answers: [String] {
        switch self {
        case .easy: return WordLists.easyAnswers
        case .medium: return WordLists.mediumAnswers
        case .hard: return WordLists.hardAnswers
        }
    }
    var seedOffset: Int {
        switch self { case .easy: return 0; case .medium: return 101; case .hard: return 202 }
    }
}

enum LetterState: Int, Comparable {
    case unknown = 0, absent = 1, present = 2, correct = 3
    static func < (lhs: LetterState, rhs: LetterState) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum WordEvaluator {
    /// Correct duplicate-letter handling: exact matches consume letters first,
    /// then present matches consume from what remains.
    static func evaluate(guess: String, answer: String) -> [LetterState] {
        let g = Array(guess.uppercased())
        let a = Array(answer.uppercased())
        guard g.count == 5, a.count == 5 else { return [] }
        var result = [LetterState](repeating: .absent, count: 5)
        var remaining: [Character: Int] = [:]
        for i in 0..<5 {
            if g[i] == a[i] { result[i] = .correct } else { remaining[a[i], default: 0] += 1 }
        }
        for i in 0..<5 where result[i] != .correct {
            if let count = remaining[g[i]], count > 0 {
                result[i] = .present
                remaining[g[i]] = count - 1
            }
        }
        return result
    }

    static func isWin(guess: String, answer: String) -> Bool {
        guess.uppercased() == answer.uppercased()
    }
}


/// Shared date handling for the top date pager: puzzles are seeded by the
/// selected date, progress is keyed by it, and navigation never goes future.
enum GameCalendar {
    static var today: Date { Calendar.current.startOfDay(for: Date()) }
    static func startOfDay(_ date: Date) -> Date { Calendar.current.startOfDay(for: date) }
    static func adding(days: Int, to date: Date) -> Date {
        let d = Calendar.current.date(byAdding: .day, value: days, to: startOfDay(date)) ?? date
        return min(startOfDay(d), today)
    }
    static func isToday(_ date: Date) -> Bool { startOfDay(date) == today }
    static func canGoForward(from date: Date) -> Bool { startOfDay(date) < today }
    /// History limit for everyone, free or premium: the pager reaches
    /// back at most 5 days.
    static var earliestDate: Date {
        Calendar.current.date(byAdding: .day, value: -5, to: today) ?? today
    }
    static func canGoBack(from date: Date) -> Bool { startOfDay(date) > earliestDate }
    /// Stable per-date storage key, e.g. "2026-11-26".
    static func key(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    /// Header label, e.g. "Thursday, November 26, 2026".
    static func display(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, MMMM d, yyyy"
        return f.string(from: date)
    }
}

enum DailyWordProvider {
    static func dayNumber(for date: Date = Date()) -> Int {
        Int(date.timeIntervalSince1970 / 86400)
    }
    static func dailyWord(difficulty: WordDifficulty, date: Date = Date()) -> String {
        let list = difficulty.answers
        let idx = abs(dayNumber(for: date) * 31 + difficulty.seedOffset) % list.count
        return list[idx]
    }
}

enum WordLists {
    // Answer banks, curated by real word frequency (wordfreq Zipf scale):
    // Easy = most frequent everyday words, Medium = common but trickier,
    // Hard = uncommon words with rare or double letters (existing
    // favourites kept first in each bank; proper nouns, brands and
    // adult words are blocklisted out). Stored as space-joined strings,
    // split once — no giant array literals for the type-checker.
    // INVARIANT: every literal below ends with a trailing space (except
    // each bank's last one) — Swift's + inserts nothing between literals,
    // and a missing space merges two answers into one 10-letter token
    // (the Build 111 dictionary bug). validate_structure.py audits this.
    private static let easyAnswersRaw: String =
                "APPLE HOUSE WATER LIGHT MUSIC HAPPY SMILE BEACH CHAIR TABLE BREAD HEART WORLD DREAM GREEN PIZZA TIGER LEMON PEACH GRAPE " +
        "PLANT RIVER OCEAN CLOUD RAINY SUNNY PARTY CANDY LUCKY SMART BOOKS GAMES MOVIE DANCE SWEET QUICK BRAVE LEARN PLAYS CLASS " +
        "ABOUT THEIR THERE WHICH WOULD OTHER AFTER FIRST THINK COULD THESE WHERE RIGHT BEING GOING STILL NEVER THOSE GREAT WHILE " +
        "EVERY STATE THREE SINCE UNDER THING PLACE AGAIN FOUND MIGHT MONEY NIGHT UNTIL DOING GROUP WOMEN START TODAY POINT POWER " +
        "BASED SMALL WHITE LATER ORDER THANK USING BLACK WHOLE MAYBE STORY LEAST EARLY LOCAL VIDEO YOUNG COURT GIVEN LEVEL OFTEN " +
        "DEATH SOUTH KNOWN LARGE WRONG ALONG CLOSE CAUSE HUMAN WOMAN LEAVE NORTH WATCH SHORT TAKEN THIRD AMONG CHECK ASKED CHILD " +
        "MEDIA PHONE FINAL FRONT READY BRING HEARD MARCH STUDY CLEAR MONTH BOARD FIELD FIGHT FORCE ISSUE PRICE SPACE TOTAL ABOVE " +
        "SHARE SENSE BREAK EVENT SORRY ADDED ALONE TRIED WORTH SOUND VALUE ROUND STAND STUFF DRIVE MATCH MODEL TRUST RANGE TRADE " +
        "CHIEF LOWER STYLE BLOOD STAGE TITLE COVER LEGAL SEVEN STAFF SUPER UNION BEGAN BUILT DAILY PAPER VOICE WHOSE EARTH BELOW " +
        "OFFER SLEEP TRUTH BUILD PIECE VISIT WANNA WROTE SHALL SPEAK WRITE ALBUM EIGHT FUNNY PEACE SPENT STORE TRACK AHEAD ALLOW " +
        "BROWN MOVED RADIO LOVED SPEED AGREE CLEAN PHOTO SCENE SPEND COACH HEAVY TRAIN CLAIM GOTTA HOTEL NAMED BRAIN FLOOR IMAGE " +
        "MEANT REACH CIVIL STOCK TRUMP WORST ENDED OLDER COLOR GRAND TOUCH DOUBT DRINK SHOWN BASIC CARRY CRIME FULLY WORSE AWARD " +
        "BLOCK LIVED AVOID CATCH COAST TRIAL TRULY BROKE PRIOR ROYAL SERVE BEGIN TWICE WORRY BRAND COUNT FRESH MOUTH OWNER SCALE " +
        "SCORE THROW CLICK FAITH METAL AGENT APPLY ENTER PRIME WASTE WEIRD ADULT GRADE STONE APART AWARE FIFTH PROUD BIRTH LABOR " +
        "PROVE TOUGH ALIVE HORSE LIKED MAGIC OWNED STICK GUIDE RAISE TREAT YOUTH GUARD SHOOT SOLID SPORT TASTE HELLO PLANE SHAPE"
    static let easyAnswers: [String] = easyAnswersRaw.split(separator: " ").map { String($0) }
    private static let mediumAnswersRaw: String =
                "CRANE SLATE AUDIO ROATE ADIEU STARE TEARS RINSE OPERA ARISE IRATE PIVOT VIVID BLEND BRISK CIDER DWELL EPOCH FLINT GUSTO " +
        "HASTE INDEX JOLLY KNEEL LUNGE MIRTH NOBLE ONSET PLUMB QUILT RIDGE SCOUT TRAIL ALIEN BEAST CITED DATED FIFTY RELAX ACTED " +
        "ALARM GLOBE HOPED SPARE QUEST SIZED ANIME LOVER PANIC SCOPE AIMED ALPHA BRICK MERCY OUTER SCREW VENUE HABIT NAVAL ROBOT " +
        "TOXIC WIDER WOUND ASSET BAKER BRUSH ESSAY MAKER SNAKE ULTRA USAGE CANAL CLIMB FEVER FLUID NASTY TWIST UNITY BLOWN FENCE " +
        "STOLE BORED DEALT FLESH FORTY HATED LASER LOYAL PATCH RADAR VILLA ADOPT BLADE CARGO CRIED HUMOR NERVE SANDY SHEEP TRACE " +
        "CHILL GRAIN LIVER METRO RIFLE RIVAL SADLY SLEPT SPRAY SUITE VERSE CHUCK COUCH CRUSH GENRE LEASE SHINE TWEET TYLER INTER " +
        "REACT ROCKY SHADE TOMMY VOCAL YIELD BACON BURST SALAD STAKE SWIFT WELSH AWAKE BLANK CURVE HARSH HURRY MASON NANCY ORGAN " +
        "PEARL SWEAT ALIKE ARROW CABIN EAGLE EATEN GUILT HAVEN THEFT VALVE CHARM CRUEL DELTA JULIA TRIBE CANON CARED STAMP VOTER " +
        "WITCH ARRAY BELLY BOOTH CLIFF DERBY FATAL RALPH SHARK COLIN DAIRY DIARY DRILL METER OLIVE SAFER SETUP SKULL SMASH BASIN " +
        "BREED BRIDE CHICK FAIRY FREAK GRIEF LINED LODGE MERIT MICRO RAPED REBEL TOOTH VIRAL WIDOW BEARD CURSE DRAIN FLAME INTEL " +
        "NINTH PENNY PETTY REIGN SCARE CHEAT CHEER DEMON ELDER FIBER FRIED PULSE REALM SHOUT ALTER GRAPH SHOOK STACK AGING AUDIT " +
        "DRIED JESSE LOGAN SPITE BURNT BUYER CEASE CLOTH EAGER ELECT LOBBY ORBIT RANCH TRUNK BADGE CAROL DIANA FERRY GAUGE RIDER " +
        "SHELF WIDTH LEGIT LOSER SHEER STARK THUMB URGED WHEAT WRIST ACUTE CIVIC CLERK CRUDE DRONE FLOUR PAUSE PUPPY SLICE VINYL " +
        "PROBE REMIX SNEAK SPARK STEEP STRAW WEIGH ADAPT COHEN CYBER DENSE KITTY WHALE AMBER ANKLE ARMOR BERRY CLASH GRASP HANDY " +
        "MANGA POKER SALLY STEAK SWEEP TUMOR CHEEK CURRY DRAKE POLAR SKIRT SPIKE TOAST WAIST WRECK BRAKE COUGH DEPOT DRANK FEAST"
    static let mediumAnswers: [String] = mediumAnswersRaw.split(separator: " ").map { String($0) }
    private static let hardAnswersRaw: String =
                "JAZZY QUIRK ZILCH FUZZY JUMBO QUAFF VEXED WALTZ XYLEM YACHT ZESTY FJORD GLYPH VYING IVORY JUNTA KAPPA LYMPH MYRRH NYMPH " +
        "OXIDE PIXEL QUELL SLYLY TRYST UNZIP VODKA WRYLY XENON QUEEN ABYSS CRYPT GYPSY JIFFY QUOTA ARBOR FELLA ICING MIMIC NASAL " +
        "QUASI DETER SQUAT FANNY RODEO TABOO ANNOY QUAKE RACER STOUT MANIA PARRY SNIFF SQUID TERRA ABBOT DIZZY TUMMY BROOM EATER " +
        "FROZE HITCH NYLON OZONE ROTOR CROOK GENIE HUBBY LEDGE MOMMA NATAL TORSO BASAL ETHER GORGE LATEX MODEM PAPAL SNOOP ZEBRA " +
        "COCKY EVADE MAXIM DITTO OTTER REUSE AVANT EXERT AZURE CRAZE GEESE BOXED FOLLY LIBEL MAIZE SHEEN SLEEK DOGGY EERIE GEMMA " +
        "BUGGY DODGY MAMMA GLOOM BEIGE BUBBA EMERY OLLIE PIGGY TOXIN ASSAM CELLO LIPID UNDUE VERDE ASSAY GLAZE JOKED BANJO BEECH " +
        "COMMA EVOKE LOWLY PETIT POLIO EXPEL HELIX KNACK MAGNA MISSY POTTY BROOD DANDY DONNY EASED SAUNA SUEDE TIMID TWEED UNCUT " +
        "KAYAK VIGIL ANNUM AROMA LOTTO PROTO SISSY GIDDY KIDDO MELEE SERGE TEMPT WHIFF CHICO IONIC LORRY MATTY SASSY TONNE DEFER " +
        "FLUFF LOTTA MAHAL REPEL SWOOP TELLY WHOOP AMAZE DERRY DRIER FEMME FOGGY MAGMA NUTTY PLUMP BRITT CODEX PLAYA POSSE SAMBA " +
        "HILLY LEECH SALLE SEINE BAGGY GABBY NELLY STRUT THETA ZONED AXIAL CARAT FILLY FOOTY HALAL MASSE PIXIE SEVER SNUFF AVIAN"
    static let hardAnswers: [String] = hardAnswersRaw.split(separator: " ").map { String($0) }
    static var allAnswers: [String] {
        (easyAnswers + mediumAnswers + hardAnswers).map { $0.uppercased() }
    }
    static var validGuesses: Set<String> {
        // The full guess dictionary (WordDictionary.swift) already
        // includes every answer-bank word, so an answer is always legal.
        WordDictionary.guessSet
    }
    static func isValidGuess(_ word: String) -> Bool {
        validGuesses.contains(word.uppercased())
    }
    /// A word already scored on THIS board may not be played again.
    /// `guesses` is the board's own list — loaded from WordleProgress,
    /// which is keyed per account + date + difficulty — so the scope is
    /// exactly that board: the same word stays legal on another date or
    /// difficulty, and the check survives an app relaunch because it is
    /// derived from the saved guesses, not a separate store.
    static func alreadyGuessed(_ word: String, guesses: [String]) -> Bool {
        guesses.contains(word.uppercased())
    }
}

enum WordStats {
    private static func key(_ difficulty: WordDifficulty, _ field: String) -> String {
        "acct.\(AuthManager.currentStorageKey).wordstats.\(difficulty.rawValue).\(field)"
    }
    static func record(difficulty: WordDifficulty, won: Bool) {
        let d = UserDefaults.standard
        d.set(d.integer(forKey: key(difficulty, "played")) + 1, forKey: key(difficulty, "played"))
        if won {
            d.set(d.integer(forKey: key(difficulty, "won")) + 1, forKey: key(difficulty, "won"))
            d.set(d.integer(forKey: key(difficulty, "streak")) + 1, forKey: key(difficulty, "streak"))
        } else {
            d.set(0, forKey: key(difficulty, "streak"))
        }
    }
    static func played(_ difficulty: WordDifficulty) -> Int { UserDefaults.standard.integer(forKey: key(difficulty, "played")) }
    static func won(_ difficulty: WordDifficulty) -> Int { UserDefaults.standard.integer(forKey: key(difficulty, "won")) }
    static func streak(_ difficulty: WordDifficulty) -> Int { UserDefaults.standard.integer(forKey: key(difficulty, "streak")) }
}

// MARK: - Free days & Pro

/// A point-in-time view of the free-games / Pro state for one game
/// on one date, so SwiftUI can render from it and refresh it after
/// a guess lands or a purchase completes.
struct PremiumSnapshot: Equatable {
    let usedGames: Int
    let freeGamesLeft: Int
    let isPro: Bool
    let canPlay: Bool
    var counterText: String {
        "Free games used: \(usedGames) of \(PremiumAccess.freeGameLimit) · \(freeGamesLeft) free games left"
    }
    /// Game screens carry NO free-games text during the normal free
    /// period — the full counter lives on the Account screen only.
    /// The one exception is the last-5-games countdown: once 5 or
    /// fewer free games remain (and Pro isn't owned), game screens
    /// show the countdown warning below.
    var showCountdownWarning: Bool {
        !isPro && freeGamesLeft <= PremiumAccess.countdownThreshold
    }
    var countdownText: String {
        freeGamesLeft == 1 ? "1 free game left" : "\(freeGamesLeft) free games left"
    }
}

/// Stable ids for the games in the free-games pool. The optional
/// games deliberately reuse OptionalGame's raw values; Seven
/// Skies keeps its historical `rareSeven` slot. Rooftop Runner
/// and Stack Tower joined the pool with the Arcade universe
/// (2026-12-04) — appended, every existing raw value unchanged.
enum PlayedGame: String, CaseIterable {
    case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower
}

/// Free-games allowance + the single Pro subscription, stored per
/// account in UserDefaults ("acct.<account>.premium.*").
///
/// THE MODEL (unified — the user's pricing decision, 2026-12-01;
/// the free unit changed from days to GAMES on 2026-12-02): one
/// fee covers everything. FREE GAMES = 20 RECORDED PLAYS, counted
/// PER GAME: one free game is the first recorded play of one game
/// on one date — the moment that game's first accepted guess /
/// submission / flight of the date lands. Playing five different
/// games in one day uses five; the same game on three days uses
/// three; replays of the same game+date never recount. Merely
/// opening the app or paging across dates burns nothing. A counted
/// (game, date) stays playable after the allowance ends; from the
/// 21st distinct (game, date), every NEW play locks unless Pro is
/// owned. Pro is $2.99/year and also unlocks the Pro decoy features
/// (Group Four Pro puzzles, Word Trio Pro Hard) when those ship.
/// There are no per-game premiums anymore.
///
/// The older playedDates set is KEPT as an internal record (the
/// onboarding gate reads it, and per-game "date counted once"
/// mechanics build on it) — but the CAP reads only the games
/// count, never the dates.
///
/// MIGRATION: accounts created under the 15-free-days model get
/// their played-games pool derived ONCE from what their history
/// proves — each game's own `.recorded.<date>` flags, Group
/// Four's saved progress dates, and finished-game history entries
/// (see migratePlayedGamesIfNeeded). Nothing is mapped blindly
/// 1 day = 1 game.
///
/// CONTINUITY: accounts that test-bought a legacy per-game premium
/// (the "owned.wordTrio" / "owned.groupFour" flags of the old
/// model) count as Pro-owned — a one-way courtesy mapping so early
/// testers are never left locked out by the model change.
///
/// PURCHASES: real StoreKit 2 purchasing is LIVE (the App Store
/// readiness round, 2026-12-04). `ProStore` runs the purchase
/// flow against the auto-renewable subscription
/// `com.parthey.dailygames.pro.yearly` and caches the verified
/// entitlement under `storeEntitlementKey` (an app-level key —
/// a subscription belongs to the player's Apple account, not
/// to one local account namespace); `isProOwned` reads that
/// cache alongside the ownership flags below. The test-era
/// purchase seam is retired: no UI calls it any more, and the
/// flag it set survives only as the legacy grant (see
/// `grantLegacyPro`).
enum PremiumAccess {
    static let freeGameLimit = 20
    /// At or below this many free games left, game screens show the
    /// countdown warning; above it they show no free-games text at all.
    static let countdownThreshold = 5

    private static func key(_ field: String) -> String {
        "acct.\(AuthManager.currentStorageKey).premium.\(field)"
    }

    static func playedDateKeys() -> [String] {
        let raw = UserDefaults.standard.string(forKey: key("playedDates")) ?? ""
        return raw.isEmpty ? [] : raw.components(separatedBy: ",")
    }

    /// The played-games pool: "gameId|yyyy-MM-dd" entries, one per
    /// counted free game. Reading it runs the one-time migration
    /// for pre-games-model accounts first.
    static func playedGameKeys() -> [String] {
        migratePlayedGamesIfNeeded()
        let raw = UserDefaults.standard.string(forKey: key("playedGames")) ?? ""
        return raw.isEmpty ? [] : raw.components(separatedBy: ",")
    }

    static var usedGames: Int { playedGameKeys().count }
    static var freeGamesLeft: Int { max(0, freeGameLimit - usedGames) }

    static func hasPlayed(_ game: PlayedGame, on date: Date) -> Bool {
        playedGameKeys().contains("\(game.rawValue)|\(GameCalendar.key(for: date))")
    }

    /// The StoreKit entitlement cache: written ONLY by
    /// `ProStore` from verified transactions, app-level (not
    /// per-account — see the PURCHASES note above).
    static let storeEntitlementKey = "premium.storeEntitled"

    static var hasStoreEntitlement: Bool {
        UserDefaults.standard.bool(forKey: storeEntitlementKey)
    }

    static func setStoreEntitlement(_ entitled: Bool) {
        UserDefaults.standard.set(entitled, forKey: storeEntitlementKey)
    }

    /// The one Pro flag — see the continuity note above for the
    /// legacy per-game flags folded into it. Three sources, any
    /// one grants: the legacy per-account flag (test-era
    /// purchases keep working — nobody's unlock is wiped), the
    /// legacy per-game flags, and the live StoreKit entitlement.
    static var isProOwned: Bool {
        if UserDefaults.standard.bool(forKey: key("proOwned")) { return true }
        if hasStoreEntitlement { return true }
        return UserDefaults.standard.bool(forKey: key("owned.wordTrio"))
            || UserDefaults.standard.bool(forKey: key("owned.groupFour"))
    }

    /// The LEGACY grant: sets the same per-account flag the
    /// test-era purchase seam set. Accounts that test-bought
    /// already hold it — this exists so the migration and the
    /// unit tests can reproduce that state. No purchase surface
    /// calls it; buying goes through `ProStore` (StoreKit).
    static func grantLegacyPro() {
        UserDefaults.standard.set(true, forKey: key("proOwned"))
    }

    /// Whether the free-games counters are shown at all. A Pro
    /// player (entitlement or legacy grant) has no allowance to
    /// count against, so every counter surface — the Account
    /// counter + meter, the in-game countdown pill — hides for
    /// them; free players keep the counters exactly as before.
    /// (The countdown pill additionally requires the last-5
    /// threshold — see `showCountdownWarning`.)
    static var showsFreeGamesCounter: Bool { !isProOwned }

    /// Records a board date as played in the internal playedDates
    /// record. Idempotent: a date counts once, however many boards
    /// of that date get played. This record no longer drives the
    /// cap — recordPlayed(game:date:) is the counting entry point.
    static func recordPlayed(date: Date) {
        let dateKey = GameCalendar.key(for: date)
        var dates = playedDateKeys()
        guard !dates.contains(dateKey) else { return }
        dates.append(dateKey)
        dates.sort()
        UserDefaults.standard.set(dates.joined(separator: ","), forKey: key("playedDates"))
    }

    /// Records one free game: the first play of `game` on `date`.
    /// Idempotent per (game, date) — replays never recount. Also
    /// keeps the internal playedDates record up to date.
    static func recordPlayed(game: PlayedGame, date: Date) {
        recordPlayed(date: date)
        let entry = "\(game.rawValue)|\(GameCalendar.key(for: date))"
        var games = playedGameKeys()
        guard !games.contains(entry) else { return }
        games.append(entry)
        games.sort()
        UserDefaults.standard.set(games.joined(separator: ","), forKey: key("playedGames"))
    }

    /// One access rule for every game: Pro plays anything; a counted
    /// (game, date) stays playable; a new (game, date) is playable
    /// while free games remain.
    static func canPlay(game: PlayedGame, on date: Date) -> Bool {
        if isProOwned { return true }
        if hasPlayed(game, on: date) { return true }
        return usedGames < freeGameLimit
    }

    /// The last-5-games countdown, unified rule: at or below the
    /// threshold and Pro not owned.
    static var showCountdownWarning: Bool {
        showsFreeGamesCounter && freeGamesLeft <= countdownThreshold
    }

    static func snapshot(game: PlayedGame, on date: Date) -> PremiumSnapshot {
        PremiumSnapshot(usedGames: usedGames,
                        freeGamesLeft: freeGamesLeft,
                        isPro: isProOwned,
                        canPlay: canPlay(game: game, on: date))
    }

    static var counterText: String {
        "Free games used: \(usedGames) of \(freeGameLimit) · \(freeGamesLeft) free games left"
    }

    // MARK: - Migration (15 free days → 20 free games)

    private static func isDateKey(_ s: String) -> Bool {
        let parts = s.split(separator: "-")
        return s.count == 10 && parts.count == 3
            && parts[0].count == 4 && parts[1].count == 2 && parts[2].count == 2
    }

    /// One-time derivation of the played-games pool for accounts
    /// created under the days model, from what their stored records
    /// PROVE per game per date:
    ///   * each game's own recorded-play flags
    ///     ("<ns>wordle.recorded.<date>.<difficulty>" — Word Trio
    ///     counts once per date however many difficulties were
    ///     played — draftfive / raresix / sevenskies likewise);
    ///   * Group Four's saved progress dates
    ///     ("<ns>connections.<date>.<field>");
    ///   * finished-game history entries (GameHistory).
    /// Runs at most once per account (flag-guarded); afterwards the
    /// pool is maintained by recordPlayed(game:date:) alone.
    private static func migratePlayedGamesIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key("playedGamesMigrated")) == nil else { return }
        var entries = Set<String>()
        let ns = "acct.\(AuthManager.currentStorageKey)."
        let recorded: [(prefix: String, game: PlayedGame)] = [
            ("wordle.recorded.", .wordTrio),
            ("draftfive.recorded.", .draftFive),
            ("raresix.recorded.", .rareSix),
            ("sevenskies.recorded.", .rareSeven),
            ("oddone.recorded.", .oddOne),
            ("twintwo.recorded.", .twinTwo),
        ]
        for storedKey in defaults.dictionaryRepresentation().keys where storedKey.hasPrefix(ns) {
            let rest = String(storedKey.dropFirst(ns.count))
            for source in recorded where rest.hasPrefix(source.prefix) {
                let date = String(rest.dropFirst(source.prefix.count).prefix(10))
                if isDateKey(date) { entries.insert("\(source.game.rawValue)|\(date)") }
            }
            if rest.hasPrefix("connections.") {
                let date = String(rest.dropFirst("connections.".count).prefix(10))
                if isDateKey(date) { entries.insert("\(PlayedGame.groupFour.rawValue)|\(date)") }
            }
        }
        for entry in GameHistory.entries() {
            let game: PlayedGame?
            if entry.game.hasPrefix("Word Trio") { game = .wordTrio }
            else if entry.game.hasPrefix("Group Four") { game = .groupFour }
            else if entry.game == "Draft Five" { game = .draftFive }
            else if entry.game == "Rare Six" { game = .rareSix }
            else if entry.game == "Seven Skies" { game = .rareSeven }
            else if entry.game == "Odd One" { game = .oddOne }
            else if entry.game == "Twin Two" { game = .twinTwo }
            else { game = nil }
            if let game, isDateKey(entry.dateKey) {
                entries.insert("\(game.rawValue)|\(entry.dateKey)")
            }
        }
        defaults.set(entries.sorted().joined(separator: ","), forKey: key("playedGames"))
        defaults.set(true, forKey: key("playedGamesMigrated"))
    }
}
