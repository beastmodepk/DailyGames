import Foundation

// Arcade level banks (user, 2026-12-04: "make sure for all
// these arcade games we have 10-15 levels already saved up, so
// we give new ones every time instead of the same old one
// always").
//
// Each Arcade game owns a bank of 15 PRE-MADE levels, difficulty
// ramped 1 -> 15. A play no longer derives its layout from the
// date (Seven Skies' same-sky-for-everyone and Rooftop Runner's
// same-course-for-everyone are REPLACED by this): every play
// draws the NEXT level from a per-account rotation.
//
// DEALING (the Rare Six block-deal shape, sized to one game):
// the 15 levels are dealt in a seeded shuffled order; NO level
// repeats until all 15 have been played; when the block is
// exhausted a fresh shuffle (next cycle seed) starts a new
// block. The rotation state is persisted per account, like the
// other per-account stores, so the deal survives relaunches and
// never re-deals a level early. The recorded first play of a
// date simply uses whatever level was dealt for that play.
//
// WHAT A LEVEL IS, per game (mechanics/scoring never change —
// only the layout source):
//   Seven Skies    — a fixed seed + a special-tier multiset.
//                    Storm cells and rare skies (85/100) grow
//                    more frequent as the level rises; level 8's
//                    multiset is exactly the classic
//                    [40, 40, 60, 60, 85, 85, 100].
//   Rooftop Runner — a hand-authored TILE LEVEL per bank slot
//                    (platformer rebuild, 2026-12-04: the seeded
//                    stair-roof generator is RETIRED — levels are
//                    data now, tile strings in RooftopRunnerGame
//                    .swift, interpreted by the platformer
//                    engine). The spec carries only the level's
//                    THEME (1-5 Rooftop Heights day, 6-10 Skyline
//                    Caverns dusk, 11-15 Penthouse Storm night)
//                    and its countdown; length, gaps and enemy
//                    density escalate inside the authored data.
//                    The stress bed's bot plays all 15 authored
//                    levels through the real physics and proves
//                    every one completable.
//   Stack Tower    — a config tuple: starting width narrows
//                    (1.00 -> 0.72), base slide speed rises
//                    (0.90 -> 1.32 u/s), the per-floor speed
//                    ramp steepens (0.12 -> 0.19 u/s); the trim
//                    / perfect / miss maths is untouched.

// MARK: - Bank identity

/// The three Arcade games that own level banks. Raw values are
/// storage ids (rotation keys) — never rename them.
enum ArcadeLevelGame: String, CaseIterable, Codable {
    case sevenSkies
    case rooftopRunner
    case stackTower
}

// MARK: - Level specs

/// One Seven Skies level: the generator seed for the sky layout
/// plus the special-tier multiset the generator shuffles into
/// the flight (always 7 specials; see SevenSkiesGenerator).
struct SevenSkiesLevelSpec: Equatable {
    let level: Int
    let seed: Int
    let specialTiers: [Int]

    /// Storm cells (tier 60) in this level's sky.
    var stormCount: Int { specialTiers.filter { $0 == 60 }.count }
    /// Rare skies (tiers 85 + 100) in this level's sky.
    var rareCount: Int { specialTiers.filter { $0 >= 85 }.count }
}

/// The three Rooftop Runner stage themes (platformer
/// rebuild, 2026-12-04). The theme drives the SpriteKit
/// scene's palette, backdrop and decorations; the tile data
/// itself is theme-free (the same legend in every stage).
enum RooftopTheme: Equatable {
    /// Levels 1-5: day overworld above the rooftops.
    case heights
    /// Levels 6-10: the under-roof service level at dusk.
    case caverns
    /// Levels 11-15: the night hazard stage, storm rolling in.
    case storm

    /// Player-facing stage name (briefing + results).
    var displayName: String {
        switch self {
        case .heights: return "Rooftop Heights"
        case .caverns: return "Skyline Caverns"
        case .storm: return "Penthouse Storm"
        }
    }
}

/// One Rooftop Runner level: its theme band and its
/// countdown. The layout itself is authored tile data in
/// RooftopRunnerGame.swift (RooftopLevels) — the spec never
/// carries geometry, so a new stage is new data, not new code.
struct RooftopLevelSpec: Equatable {
    let level: Int
    let theme: RooftopTheme
    /// Stage countdown in seconds: reach the flagpole before
    /// it expires (expiry costs a life). Grows with the level
    /// because the authored stages grow longer.
    let timeLimit: Int
}

/// One Stack Tower level: the pure-logic config for a run.
struct StackTowerLevelSpec: Equatable {
    let level: Int
    /// Width of the tower's base block (normalized; base = 1.0
    /// at level 1, narrowing as levels rise).
    let startWidth: Double
    /// Slide speed on floor 0, normalized units per second.
    let baseSpeed: Double
    /// Extra slide speed per stacked floor, u/s.
    let speedPerFloor: Double
}

/// The banks themselves. Every spec is a pure function of the
/// level number (1...15) — the tables are formulas, pinned by
/// ArcadeLevelsTests and mirrored by the three stress beds.
enum ArcadeLevels {
    static let levelCount = 15

    static func isValidLevel(_ level: Int) -> Bool {
        (1...levelCount).contains(level)
    }

    // MARK: Seven Skies

    /// Storms ramp 1 -> 3 and rare skies 2 -> 4 across the
    /// bank; cumulonimbus (40) fills the rest of the 7 specials.
    /// Noctilucent (100) takes half the rares (rounded down),
    /// lenticular (85) the remainder.
    static func sevenSkiesLevel(_ level: Int) -> SevenSkiesLevelSpec {
        let l = min(max(level, 1), levelCount)
        let ramp = (l - 1) * 2 / (levelCount - 1)          // 0,0,...,0,1,...,1,2
        let storms = 1 + ramp
        let rares = 2 + ramp
        let hundreds = rares / 2
        let eightyFives = rares - hundreds
        let forties = 7 - storms - rares
        let tiers = Array(repeating: 40, count: forties)
            + Array(repeating: 60, count: storms)
            + Array(repeating: 85, count: eightyFives)
            + Array(repeating: 100, count: hundreds)
        return SevenSkiesLevelSpec(
            level: l,
            seed: Int(SeededShuffle.fnv1a("sevenskies-level-\(l)")),
            specialTiers: tiers)
    }

    // MARK: Rooftop Runner

    /// Themes band by five (1-5 Heights, 6-10 Caverns,
    /// 11-15 Storm) and the countdown grows 6 s per level
    /// (156 s -> 240 s) because the authored stages grow
    /// longer (112 -> 192 tiles) and denser as they rise.
    static func rooftopLevel(_ level: Int) -> RooftopLevelSpec {
        let l = min(max(level, 1), levelCount)
        let theme: RooftopTheme = l <= 5 ? .heights : (l <= 10 ? .caverns : .storm)
        return RooftopLevelSpec(level: l, theme: theme, timeLimit: 150 + 6 * l)
    }

    // MARK: Stack Tower

    /// The base narrows 1.00 -> 0.72, the first slide speeds up
    /// 0.90 -> 1.32 u/s and the per-floor ramp steepens
    /// 0.12 -> 0.19 u/s. Level 1 is exactly the game's original
    /// configuration.
    static func stackTowerLevel(_ level: Int) -> StackTowerLevelSpec {
        let l = min(max(level, 1), levelCount)
        let t = Double(l - 1) / Double(levelCount - 1)
        return StackTowerLevelSpec(
            level: l,
            startWidth: 1.0 - 0.28 * t,
            baseSpeed: 0.90 + 0.42 * t,
            speedPerFloor: 0.12 + 0.07 * t)
    }
}

// MARK: - Dealing rotation (pure)

/// One game's dealing state: a shuffled order of the 15 levels
/// plus the position of the next deal. Pure value type — the
/// store below only persists it — so the dealing rules are
/// unit-testable without UserDefaults.
///
/// Invariants: `order` is always a permutation of 1...15;
/// `nextIndex` is always a valid index into it; dealing the
/// whole block yields every level exactly once, and the deal
/// after the block is the first of a FRESH shuffle (cycle + 1,
/// a different seed, so the new order is independent).
struct ArcadeLevelRotation: Codable, Equatable {
    let game: ArcadeLevelGame
    private(set) var order: [Int]
    private(set) var nextIndex: Int
    private(set) var cycle: Int

    /// A fresh rotation for `cycle`: the block's order is the
    /// seeded shuffle of 1...15 (SeededShuffle — the suite's
    /// FNV-1a + mulberry32 Fisher-Yates), so the same cycle
    /// always deals the same order on every platform.
    static func fresh(game: ArcadeLevelGame, cycle: Int) -> ArcadeLevelRotation {
        let seed = SeededShuffle.fnv1a("arcadelevels-\(game.rawValue)-cycle-\(cycle)")
        return ArcadeLevelRotation(
            game: game,
            order: SeededShuffle.shuffle(Array(1...ArcadeLevels.levelCount), seed: seed),
            nextIndex: 0,
            cycle: cycle)
    }

    /// The level the NEXT play will use. Peeking never consumes.
    var current: Int { order[nextIndex] }

    /// Deals `current` and advances. When the block runs out
    /// the rotation immediately re-shuffles into the next
    /// cycle, so `current` is always ready for the next play.
    @discardableResult
    mutating func draw() -> Int {
        let dealt = order[nextIndex]
        nextIndex += 1
        if nextIndex >= order.count {
            self = .fresh(game: game, cycle: cycle + 1)
        }
        return dealt
    }
}

// MARK: - Dealing store (per account)

/// Persists one ArcadeLevelRotation per game inside the
/// per-account namespace — "acct.<account>.arcadelevels.
/// <game>.rotation" — the same pattern as the games' own
/// progress stores. State is read from UserDefaults on every
/// call (no caching), so the view layer can peek and draw
/// without keeping the rotation in sync by hand.
enum ArcadeLevelStore {
    private static func key(_ game: ArcadeLevelGame) -> String {
        "acct.\(AuthManager.currentStorageKey).arcadelevels.\(game.rawValue).rotation"
    }

    /// The game's current rotation, creating (and persisting)
    /// the cycle-0 shuffle on first use. A stored value for a
    /// DIFFERENT game (key collision paranoia) is never trusted.
    static func rotation(for game: ArcadeLevelGame) -> ArcadeLevelRotation {
        if let data = UserDefaults.standard.data(forKey: key(game)),
           let stored = try? JSONDecoder().decode(ArcadeLevelRotation.self, from: data),
           stored.game == game,
           stored.order.sorted() == Array(1...ArcadeLevels.levelCount) {
            return stored
        }
        let fresh = ArcadeLevelRotation.fresh(game: game, cycle: 0)
        persist(fresh, for: game)
        return fresh
    }

    /// The level the next play of `game` will use.
    static func currentLevel(for game: ArcadeLevelGame) -> Int {
        rotation(for: game).current
    }

    /// Deals the next level for `game` (call when a play
    /// completes) and persists the advanced rotation. Returns
    /// the level that was dealt — the one the play just used.
    @discardableResult
    static func drawNext(for game: ArcadeLevelGame) -> Int {
        var rotation = rotation(for: game)
        let dealt = rotation.draw()
        persist(rotation, for: game)
        return dealt
    }

    private static func persist(_ rotation: ArcadeLevelRotation, for game: ArcadeLevelGame) {
        if let data = try? JSONEncoder().encode(rotation) {
            UserDefaults.standard.set(data, forKey: key(game))
        }
    }
}

// MARK: - Daily recorded plays (3 a day, best counts)

/// The outcome of recording one completed Arcade play (the
/// user's orders, 2026-12-04: "Allow users to play the arcade
/// game 3 times a day and use their high score of the day for
/// each" — and, later the same day, the HARD CAP: "When we
/// allow users to play just 3 games, that is it. Do not let
/// them play but not count the score"). Shared by all three
/// Arcade games. A play may only BEGIN by claiming one of the
/// day's 3 slots through ArcadeAttemptStore.claimAttempt — a
/// refused claim starts nothing, so every completed play
/// is recorded: each game's per-date
/// progress store is handed the slot the play claimed at its
/// start and stores the play when it beats the day's best;
/// the stored record is always the day's BEST recorded play.
enum ArcadeRecordOutcome: Equatable {
    /// The play was recorded in the day's slot it claimed at
    /// its start. `attempt` is its 1-based slot number (1...3);
    /// `setDailyBest` is true when the play strictly beat the
    /// day's previously recorded best and so became the stored
    /// record (false for the day's first recorded play — it IS
    /// the best, but it beat nothing).
    case recorded(attempt: Int, setDailyBest: Bool)
}

/// Per-account, per-game, per-date counts of RECORDED plays,
/// persisted in UserDefaults exactly like the level rotations
/// ("acct.<account>.arcadeattempts.<game>.<yyyy-MM-dd>").
///
/// LEGACY: recordings made before this store existed (the old
/// first-play-only rule) have no count stored. A date that
/// already holds a stored record therefore counts as ONE used
/// slot — callers pass `hasRecord` (their progress store's
/// load(date:) != nil) and the effective count is
/// max(stored, 1). The first claim on such a date persists 2,
/// so the derivation is only ever needed once.
enum ArcadeAttemptStore {
    /// Recorded plays allowed per game per day.
    static let maxRecordedPerDay = 3

    private static func key(_ game: ArcadeLevelGame, _ date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).arcadeattempts.\(game.rawValue).\(GameCalendar.key(for: date))"
    }

    /// Recorded slots used for `game` on `date`. `hasRecord` is
    /// the legacy derivation above: a stored day record with no
    /// count of its own still counts as the first slot used.
    static func attemptsUsed(game: ArcadeLevelGame, date: Date, hasRecord: Bool) -> Int {
        let stored = UserDefaults.standard.integer(forKey: key(game, date))
        return hasRecord ? max(stored, 1) : stored
    }

    /// Recorded slots still open for `game` on `date`.
    static func attemptsLeft(game: ArcadeLevelGame, date: Date, hasRecord: Bool) -> Int {
        max(0, maxRecordedPerDay - attemptsUsed(game: game, date: date, hasRecord: hasRecord))
    }

    /// Claims the next recorded slot for `game` on `date` and
    /// returns its 1-based attempt number, or nil when the
    /// day's 3 slots are used up. Claims happen at a play's
    /// START (the hard cap): a nil claim means the play may
    /// not begin at all — there is no unrecorded play.
    @discardableResult
    static func claimAttempt(game: ArcadeLevelGame, date: Date, hasRecord: Bool) -> Int? {
        let used = attemptsUsed(game: game, date: date, hasRecord: hasRecord)
        guard used < maxRecordedPerDay else { return nil }
        UserDefaults.standard.set(used + 1, forKey: key(game, date))
        return used + 1
    }
}
