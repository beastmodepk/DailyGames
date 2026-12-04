import XCTest
@testable import DailyGames

/// Level banks (2026-12-04, the user's order: 10-15 levels
/// saved up per Arcade game, a NEW one dealt every play instead
/// of the same one always). These tests pin the bank specs, the
/// generation determinism, the Rooftop stage-data invariants
/// (the platformer rebuild retired the seeded course generator
/// — stages are authored tile data now), and the dealing
/// rotation. The exhaustive randomised coverage lives in the
/// three Python stress beds (each carries a level-bank
/// section); these pin the same maths at the unit level in CI.
final class ArcadeLevelsTests: XCTestCase {

    // MARK: - Bank shape

    func testBanksHave15Levels() {
        XCTAssertEqual(ArcadeLevels.levelCount, 15)
        for level in 1...ArcadeLevels.levelCount {
            XCTAssertTrue(ArcadeLevels.isValidLevel(level))
            XCTAssertEqual(ArcadeLevels.sevenSkiesLevel(level).level, level)
            XCTAssertEqual(ArcadeLevels.rooftopLevel(level).level, level)
            XCTAssertEqual(ArcadeLevels.stackTowerLevel(level).level, level)
        }
        XCTAssertFalse(ArcadeLevels.isValidLevel(0))
        XCTAssertFalse(ArcadeLevels.isValidLevel(16))
    }

    func testSevenSkiesLevelRamp() {
        var prevStorms = 0
        var prevRares = 0
        for level in 1...15 {
            let spec = ArcadeLevels.sevenSkiesLevel(level)
            XCTAssertEqual(spec.specialTiers.count, 7,
                           "level \(level): always 7 specials")
            XCTAssertGreaterThanOrEqual(spec.stormCount, prevStorms,
                                        "level \(level): storms must never fall")
            XCTAssertGreaterThanOrEqual(spec.rareCount, prevRares,
                                        "level \(level): rares must never fall")
            prevStorms = spec.stormCount
            prevRares = spec.rareCount
        }
        XCTAssertEqual(ArcadeLevels.sevenSkiesLevel(1).stormCount, 1)
        XCTAssertEqual(ArcadeLevels.sevenSkiesLevel(15).stormCount, 3)
        XCTAssertEqual(ArcadeLevels.sevenSkiesLevel(1).rareCount, 2)
        XCTAssertEqual(ArcadeLevels.sevenSkiesLevel(15).rareCount, 4)
        // Level 8's multiset is exactly the classic date-sky one.
        XCTAssertEqual(ArcadeLevels.sevenSkiesLevel(8).specialTiers.sorted(),
                       SevenSkiesGenerator.specialTiers.sorted())
    }

    func testRooftopLevelSpecsBandThemesAndCountdown() {
        // The platformer rebuild: a level spec is now just its
        // theme band (five stages per theme) and its countdown
        // (150 + 6 s per level — longer stages earn more time).
        for level in 1...15 {
            let spec = ArcadeLevels.rooftopLevel(level)
            XCTAssertEqual(spec.level, level)
            XCTAssertEqual(spec.timeLimit, 150 + 6 * level, "level \(level): countdown")
            let want: RooftopTheme = level <= 5 ? .heights : (level <= 10 ? .caverns : .storm)
            XCTAssertEqual(spec.theme, want, "level \(level): theme band")
        }
        XCTAssertEqual(ArcadeLevels.rooftopLevel(1).theme.displayName, "Rooftop Heights")
        XCTAssertEqual(ArcadeLevels.rooftopLevel(8).theme.displayName, "Skyline Caverns")
        XCTAssertEqual(ArcadeLevels.rooftopLevel(15).theme.displayName, "Penthouse Storm")
        XCTAssertLessThan(ArcadeLevels.rooftopLevel(1).timeLimit,
                          ArcadeLevels.rooftopLevel(15).timeLimit)
    }

    func testStackTowerLevelOneIsTheOriginalConfig() {
        let spec = ArcadeLevels.stackTowerLevel(1)
        XCTAssertEqual(spec.startWidth, 1.0)
        XCTAssertEqual(spec.baseSpeed, StackTowerLogic.baseSpeed)
        XCTAssertEqual(spec.speedPerFloor, StackTowerLogic.speedPerFloor)
        // A level-1 run's logic is the standard logic.
        let logic = StackTowerLogic(config: .init(startWidth: spec.startWidth,
                                                  baseSpeed: spec.baseSpeed,
                                                  speedPerFloor: spec.speedPerFloor,
                                                  maxSpeed: StackTowerLogic.maxSpeed))
        XCTAssertEqual(logic.config, .standard)
        XCTAssertEqual(logic.topBlock.width, 1.0)
    }

    func testStackTowerConfigsRamp() {
        var prev = ArcadeLevels.stackTowerLevel(1)
        for level in 2...15 {
            let spec = ArcadeLevels.stackTowerLevel(level)
            XCTAssertLessThan(spec.startWidth, prev.startWidth,
                              "level \(level): the base must narrow")
            XCTAssertGreaterThan(spec.baseSpeed, prev.baseSpeed)
            XCTAssertGreaterThan(spec.speedPerFloor, prev.speedPerFloor)
            prev = spec
        }
        XCTAssertEqual(ArcadeLevels.stackTowerLevel(15).startWidth, 0.72, accuracy: 1e-12)
    }

    /// The redesign's slower block (the user's approved order,
    /// 2026-12-04): the EFFECTIVE sweep speed at every level
    /// and floor is exactly the old curve × 0.7 — bank base +
    /// per-floor ramp, raw cap 3.0, all scaled by the one
    /// factor (StackTowerLogic.speedScale). The bank itself
    /// still deals the raw curve (testStackTowerLevelOneIsThe
    /// OriginalConfig); the scaling lives in the logic's speed
    /// computation, so the standard config scales identically.
    func testStackTowerSpeedsAreScaledByTheRedesignFactor() {
        XCTAssertEqual(StackTowerLogic.speedScale, 0.7)
        for level in [1, 8, 15] {
            let spec = ArcadeLevels.stackTowerLevel(level)
            let config = StackTowerLogic.Config(
                startWidth: spec.startWidth, baseSpeed: spec.baseSpeed,
                speedPerFloor: spec.speedPerFloor,
                maxSpeed: StackTowerLogic.maxSpeed)
            for floor in [0, 3, 10, 40] {
                let oldCurve = min(spec.baseSpeed
                                       + spec.speedPerFloor * Double(floor), 3.0)
                XCTAssertEqual(config.speed(forFloor: floor), 0.7 * oldCurve,
                               accuracy: 1e-12,
                               "level \(level) floor \(floor): effective speed "
                                   + "must be the old curve × 0.7")
            }
        }
        // Level 1, floor 0: the original 0.90 u/s is now 0.63.
        XCTAssertEqual(StackTowerLogic.speed(forFloor: 0), 0.63, accuracy: 1e-12)
        XCTAssertEqual(ArcadeLevels.stackTowerLevel(1).baseSpeed, 0.90,
                       accuracy: 1e-12)
    }

    // MARK: - Generation: determinism + distinctness

    func testSevenSkiesLevelSchedulesDeterministicAndDistinct() {
        var encodings = Set<String>()
        for level in 1...15 {
            let a = SevenSkiesGenerator.schedule(level: level)
            let b = SevenSkiesGenerator.schedule(level: level)
            XCTAssertEqual(a, b, "level \(level) sky must be deterministic")
            let specials = a.filter { $0.special }
            XCTAssertEqual(specials.map { $0.tier }.sorted(),
                           ArcadeLevels.sevenSkiesLevel(level).specialTiers.sorted(),
                           "level \(level): specials must be the level's multiset")
            encodings.insert(a.map { "\($0.timeDs)-\($0.tier)-\($0.lane)-\($0.special)" }
                .joined(separator: ","))
        }
        XCTAssertEqual(encodings.count, 15, "the 15 level skies must be distinct")
    }

    func testRooftopLevelDataDeterministicAndDistinct() {
        var encodings = Set<String>()
        for level in 1...15 {
            let a = RooftopLevels.map(level: level)
            let b = RooftopLevels.map(level: level)
            XCTAssertEqual(a.tiles, b.tiles, "level \(level) data must parse deterministically")
            encodings.insert(RooftopLevels.all[level - 1].joined(separator: "\n"))
        }
        XCTAssertEqual(encodings.count, 15, "the 15 stages must be distinct")
    }

    // MARK: - Rooftop level data invariants
    //
    // The platformer rebuild (2026-12-04) retired the seeded
    // course generator — and with it the ulp-clamp regression
    // this section used to pin: stages are authored tile data
    // now, so the invariants are DATA invariants (exactly one
    // spawn and one flagpole per stage, both standing on solid
    // ground, real content in every stage). Completability is
    // proven separately by the stress bed's bot, which plays
    // every shipped stage through the real physics
    // (validation/stress_rooftop_runner.py, section A).

    func testRooftopLevelsSatisfyDataInvariants() {
        for level in 1...15 {
            let rows = RooftopLevels.all[level - 1]
            XCTAssertEqual(rows.count, 12, "level \(level): 12 rows")
            let flat = rows.joined()
            XCTAssertEqual(flat.filter { $0 == "S" }.count, 1, "level \(level): exactly one spawn")
            XCTAssertEqual(flat.filter { $0 == "F" }.count, 1, "level \(level): exactly one flagpole")
            let map = RooftopLevels.map(level: level)
            XCTAssertTrue(map.isSolid(map.spawnCol, map.spawnRow - 1),
                          "level \(level): the spawn stands on solid ground")
            let flagRow = rows.count - 1 - rows.firstIndex { $0.contains("F") }!
            XCTAssertTrue(map.isSolid(map.flagCol, flagRow - 1),
                          "level \(level): the flagpole stands on solid ground")
            XCTAssertFalse(map.enemySpawns.isEmpty, "level \(level): needs enemies")
            XCTAssertGreaterThanOrEqual(map.coinCells.count, 5, "level \(level): needs coins")
        }
    }

    // MARK: - Dealing rotation

    func testRotationDealsEveryLevelOncePerBlock() {
        for game in ArcadeLevelGame.allCases {
            var rotation = ArcadeLevelRotation.fresh(game: game, cycle: 0)
            XCTAssertEqual(rotation.cycle, 0)
            var dealt: [Int] = []
            for _ in 0..<ArcadeLevels.levelCount {
                XCTAssertEqual(rotation.current, rotation.order[rotation.nextIndex])
                dealt.append(rotation.draw())
            }
            XCTAssertEqual(Set(dealt), Set(1...ArcadeLevels.levelCount),
                           "\(game): a block must deal every level exactly once")
            XCTAssertEqual(dealt.count, ArcadeLevels.levelCount)
            // The block is exhausted: the rotation has already
            // reshuffled into cycle 1, ready for the next play.
            XCTAssertEqual(rotation.cycle, 1)
            XCTAssertEqual(rotation.nextIndex, 0)
        }
    }

    func testRotationIsDeterministicPerCycle() {
        for game in ArcadeLevelGame.allCases {
            for cycle in 0...3 {
                let a = ArcadeLevelRotation.fresh(game: game, cycle: cycle)
                let b = ArcadeLevelRotation.fresh(game: game, cycle: cycle)
                XCTAssertEqual(a, b, "\(game) cycle \(cycle) must be deterministic")
                XCTAssertEqual(a.order.sorted(), Array(1...ArcadeLevels.levelCount),
                               "\(game) cycle \(cycle) must be a permutation of 1...15")
            }
        }
    }

    func testRotationPeekNeverConsumes() {
        var rotation = ArcadeLevelRotation.fresh(game: .sevenSkies, cycle: 0)
        let peeked = rotation.current
        XCTAssertEqual(rotation.current, peeked)
        XCTAssertEqual(rotation.draw(), peeked, "the draw must deal the peeked level")
    }

    func testLevelStorePeekAndDraw() {
        for game in ArcadeLevelGame.allCases {
            let peeked = ArcadeLevelStore.currentLevel(for: game)
            XCTAssertTrue((1...ArcadeLevels.levelCount).contains(peeked))
            XCTAssertEqual(ArcadeLevelStore.currentLevel(for: game), peeked,
                           "\(game): peeking must not consume")
            XCTAssertEqual(ArcadeLevelStore.drawNext(for: game), peeked,
                           "\(game): the draw must deal the peeked level")
            XCTAssertTrue((1...ArcadeLevels.levelCount)
                .contains(ArcadeLevelStore.currentLevel(for: game)))
        }
    }

    func testRotationCodableRoundTrip() throws {
        let rotation = ArcadeLevelRotation.fresh(game: .stackTower, cycle: 2)
        let data = try JSONEncoder().encode(rotation)
        XCTAssertEqual(try JSONDecoder().decode(ArcadeLevelRotation.self, from: data),
                       rotation)
    }

    // MARK: - Seven Skies flight level tagging

    func testSevenSkiesFlightLevelRoundTrip() throws {
        let flight = SevenSkiesFlight(caughtIndices: [0, 3], stormHits: 1, level: 7)
        let data = try JSONEncoder().encode(flight)
        let decoded = try JSONDecoder().decode(SevenSkiesFlight.self, from: data)
        XCTAssertEqual(decoded, flight)
        XCTAssertEqual(decoded.level, 7)
    }

    func testSevenSkiesLegacyFlightDecodesWithNoLevel() throws {
        // Pre-bank recordings carry no level key: they decode as
        // nil and their totals recompute from the date's sky.
        let legacy = #"{"caughtIndices":[1,2],"stormHits":0}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(SevenSkiesFlight.self, from: legacy)
        XCTAssertNil(decoded.level)
        XCTAssertEqual(decoded.caughtIndices, [1, 2])
    }

    // MARK: - Stack Tower under level configs

    func testStackTowerHardestLevelPlaysByTheSameMaths() {
        let spec = ArcadeLevels.stackTowerLevel(15)
        var logic = StackTowerLogic(config: .init(startWidth: spec.startWidth,
                                                  baseSpeed: spec.baseSpeed,
                                                  speedPerFloor: spec.speedPerFloor,
                                                  maxSpeed: StackTowerLogic.maxSpeed))
        XCTAssertEqual(logic.topBlock.width, spec.startWidth, accuracy: 1e-12)
        // A dead-centre drop is perfect and keeps the width.
        XCTAssertEqual(logic.drop(atPosition: 0), .perfect)
        XCTAssertEqual(logic.topBlock.width, spec.startWidth, accuracy: 1e-12)
        XCTAssertEqual(logic.floors, 1)
        // The speed curve follows the level's ramp, capped —
        // and scaled by the redesign's speedScale (× 0.7).
        XCTAssertEqual(logic.currentSpeed,
                       StackTowerLogic.speedScale
                           * min(spec.baseSpeed + spec.speedPerFloor, 3.0),
                       accuracy: 1e-12)
        // A drop a full width away misses and ends the run.
        XCTAssertEqual(logic.drop(atPosition: 1.1), .missed)
        XCTAssertTrue(logic.isOver)
    }

    // MARK: - Daily plays (3 a day, hard cap, best counts)

    /// A date no other test records on (the progress and
    /// attempts stores persist across the suite).
    private func attemptsDate(_ day: Int) -> Date {
        var comps = DateComponents(); comps.year = 2027; comps.month = 6; comps.day = day
        return Calendar.current.date(from: comps)!
    }

    /// The HARD CAP: exactly 3 slots per game per day — claims
    /// return 1, 2, 3, then nil, for EVERY arcade game (a
    /// refused claim is a refused START: the views claim before
    /// any run exists, so a fourth play can never begin) — and
    /// slots are per game AND per date (another game, or
    /// another date, starts fresh). A refused claim changes
    /// nothing: the count stays 3 and no slot is left, which is
    /// exactly the views' used-up condition (attemptsUsed >=
    /// maxRecordedPerDay, attemptsLeft == 0).
    func testArcadeAttemptsCapAtThreePerDay() {
        XCTAssertEqual(ArcadeAttemptStore.maxRecordedPerDay, 3)
        let sequences: [(ArcadeLevelGame, Int)] = [(.stackTower, 1), (.rooftopRunner, 6), (.sevenSkies, 7)]
        for (game, day) in sequences {
            let date = attemptsDate(day)
            XCTAssertEqual(ArcadeAttemptStore.attemptsUsed(game: game, date: date, hasRecord: false), 0)
            XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: game, date: date, hasRecord: false), 1)
            XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: game, date: date, hasRecord: false), 2)
            XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: game, date: date, hasRecord: false), 3)
            XCTAssertNil(ArcadeAttemptStore.claimAttempt(game: game, date: date, hasRecord: false),
                         "the fourth claim of the day must be refused — there is no fourth play")
            XCTAssertEqual(ArcadeAttemptStore.attemptsUsed(game: game, date: date, hasRecord: false), 3,
                           "a refused claim must not consume or change anything")
            XCTAssertEqual(ArcadeAttemptStore.attemptsLeft(game: game, date: date, hasRecord: false), 0)
        }
        // Per game: Rooftop Runner on Stack Tower's date is untouched.
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .rooftopRunner, date: attemptsDate(1), hasRecord: false), 1)
        // Per date: Stack Tower the next day starts fresh.
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .stackTower, date: attemptsDate(2), hasRecord: false), 1)
    }

    /// Legacy: a recording made under the old first-play-only
    /// rule has no attempts count stored, but the stored record
    /// itself proves slot 1 was used — the day has 2 slots left,
    /// not 3.
    func testArcadeAttemptsLegacyRecordCountsAsFirst() {
        let date = attemptsDate(3)
        XCTAssertEqual(ArcadeAttemptStore.attemptsUsed(game: .sevenSkies, date: date, hasRecord: false), 0)
        XCTAssertEqual(ArcadeAttemptStore.attemptsUsed(game: .sevenSkies, date: date, hasRecord: true), 1,
                       "a pre-existing day record counts as the first recorded play")
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .sevenSkies, date: date, hasRecord: true), 2)
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .sevenSkies, date: date, hasRecord: true), 3)
        XCTAssertNil(ArcadeAttemptStore.claimAttempt(game: .sevenSkies, date: date, hasRecord: true))
    }

    /// Rooftop Runner: the day's stored run is the BEST of the
    /// 3 recorded runs — and the hard cap means there is no
    /// fourth run at all: each run first claims its slot from
    /// ArcadeAttemptStore (exactly as the view's startRun
    /// does) and records in that slot; the fourth claim of the
    /// day is refused, so a fourth run can never begin, let
    /// alone be recorded — even a 1,000-pt run has no way in,
    /// because record only ever accepts a claimed slot.
    func testRooftopDailyBestOfThreeAttempts() {
        let baseline = RooftopRunnerProgress.personalBest()
        let date = attemptsDate(4)
        XCTAssertNil(RooftopRunnerProgress.load(date: date))
        let low = RooftopRun(score: 100, coins: 1, goalReached: false, endCause: "lives")
        let high = RooftopRun(score: 250, coins: 3, goalReached: true, endCause: "goal")
        let mid = RooftopRun(score: 150, coins: 2, goalReached: false, endCause: "time")
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .rooftopRunner, date: date, hasRecord: false), 1)
        XCTAssertEqual(RooftopRunnerProgress.record(low, date: date, attempt: 1),
                       .recorded(attempt: 1, setDailyBest: false))
        XCTAssertEqual(RooftopRunnerProgress.load(date: date), low)
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .rooftopRunner, date: date, hasRecord: true), 2)
        XCTAssertEqual(RooftopRunnerProgress.record(high, date: date, attempt: 2),
                       .recorded(attempt: 2, setDailyBest: true))
        XCTAssertEqual(RooftopRunnerProgress.load(date: date), high,
                       "the better recorded run becomes the day's record")
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .rooftopRunner, date: date, hasRecord: true), 3)
        XCTAssertEqual(RooftopRunnerProgress.record(mid, date: date, attempt: 3),
                       .recorded(attempt: 3, setDailyBest: false))
        XCTAssertEqual(RooftopRunnerProgress.load(date: date), high,
                       "a weaker recorded run leaves the daily best standing")
        XCTAssertNil(ArcadeAttemptStore.claimAttempt(game: .rooftopRunner, date: date, hasRecord: true),
                     "the fourth claim of the day must be refused — there is no fourth play")
        XCTAssertEqual(RooftopRunnerProgress.load(date: date), high)
        XCTAssertEqual(RooftopRunnerProgress.personalBest(), max(baseline, high.score),
                       "the personal best is the best RECORDED run of the day's 3 plays")
    }

    /// Stack Tower: the same rule on floors — best of the 3
    /// recorded runs is stored, and the fourth start of the
    /// day is refused at the store, so no fourth run exists.
    func testStackTowerDailyBestOfThreeAttempts() {
        let date = attemptsDate(5)
        XCTAssertNil(StackTowerProgress.load(date: date))
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .stackTower, date: date, hasRecord: false), 1)
        XCTAssertEqual(StackTowerProgress.record(StackTowerRun(floors: 5, perfects: 1), date: date, attempt: 1),
                       .recorded(attempt: 1, setDailyBest: false))
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .stackTower, date: date, hasRecord: true), 2)
        XCTAssertEqual(StackTowerProgress.record(StackTowerRun(floors: 12, perfects: 0), date: date, attempt: 2),
                       .recorded(attempt: 2, setDailyBest: true))
        XCTAssertEqual(StackTowerProgress.load(date: date)?.floors, 12)
        XCTAssertEqual(ArcadeAttemptStore.claimAttempt(game: .stackTower, date: date, hasRecord: true), 3)
        XCTAssertEqual(StackTowerProgress.record(StackTowerRun(floors: 7, perfects: 3), date: date, attempt: 3),
                       .recorded(attempt: 3, setDailyBest: false))
        XCTAssertEqual(StackTowerProgress.load(date: date)?.floors, 12,
                       "a weaker recorded run leaves the daily best standing")
        XCTAssertNil(ArcadeAttemptStore.claimAttempt(game: .stackTower, date: date, hasRecord: true),
                     "the fourth claim of the day must be refused — there is no fourth play")
        XCTAssertEqual(StackTowerProgress.load(date: date)?.floors, 12)
        XCTAssertEqual(ArcadeAttemptStore.attemptsUsed(game: .stackTower, date: date, hasRecord: true), 3)
    }
}
