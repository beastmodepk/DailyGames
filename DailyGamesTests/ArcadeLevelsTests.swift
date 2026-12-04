import XCTest
@testable import DailyGames

/// Level banks (2026-12-04, the user's order: 10-15 levels
/// saved up per Arcade game, a NEW one dealt every play instead
/// of the same one always). These tests pin the bank specs, the
/// generation determinism, the STRICT course invariants (the
/// ulp-clamp regression), and the dealing rotation. The
/// exhaustive randomised coverage lives in the three Python
/// stress beds (each carries a level-bank section); these pin
/// the same maths at the unit level in CI.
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

    func testRooftopLevelSpecsStayInProvenEnvelope() {
        var prev = ArcadeLevels.rooftopLevel(1)
        for level in 1...15 {
            let spec = ArcadeLevels.rooftopLevel(level)
            XCTAssertLessThanOrEqual(spec.gapRoll, RooftopCourseGenerator.classicGapRoll)
            XCTAssertLessThanOrEqual(spec.stepHalf, RooftopCourseGenerator.classicStepHalf)
            XCTAssertLessThanOrEqual(spec.spikeThreshold, RooftopCourseGenerator.classicSpikeThreshold)
            XCTAssertLessThanOrEqual(spec.stairThreshold, RooftopCourseGenerator.classicStairThreshold)
            XCTAssertGreaterThanOrEqual(spec.gapRoll, prev.gapRoll)
            XCTAssertGreaterThanOrEqual(spec.stepHalf, prev.stepHalf)
            XCTAssertGreaterThanOrEqual(spec.spikeThreshold, prev.spikeThreshold)
            XCTAssertGreaterThanOrEqual(spec.stairThreshold, prev.stairThreshold)
            prev = spec
        }
        let top = ArcadeLevels.rooftopLevel(15)
        XCTAssertEqual(top.gapRoll, RooftopCourseGenerator.classicGapRoll)
        XCTAssertEqual(top.stepHalf, RooftopCourseGenerator.classicStepHalf)
        XCTAssertEqual(top.spikeThreshold, RooftopCourseGenerator.classicSpikeThreshold)
        XCTAssertEqual(top.stairThreshold, RooftopCourseGenerator.classicStairThreshold)
        // Level 1 stays welcoming: the gentlest stair rate.
        XCTAssertEqual(ArcadeLevels.rooftopLevel(1).stairThreshold, 1)
        // Every tread rise cap sits under even level 1's step
        // cap — the chained-rise proof covers every level.
        XCTAssertLessThanOrEqual(RooftopCourseGenerator.maxStairRise,
                                 Double(ArcadeLevels.rooftopLevel(1).stepHalf) / 10.0)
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

    func testRooftopLevelCoursesDeterministicAndDistinct() {
        var courses: [RooftopCourse] = []
        for level in 1...15 {
            let a = RooftopCourseGenerator.course(level: level)
            XCTAssertEqual(a, RooftopCourseGenerator.course(level: level),
                           "level \(level) course must be deterministic")
            XCTAssertFalse(courses.contains(a), "level \(level) duplicates an earlier course")
            courses.append(a)
        }
    }

    // MARK: - STRICT course invariants (the ulp-clamp regression)
    //
    // CI on the universes push (8603d7d) failed
    // testRooftopCourseInvariants on derived gaps of
    // 5.400000000000006 and 2.999999999999943 — Doubles
    // subtracted an ulp outside the generated range. The
    // generator now clamps the derived values itself, so the
    // invariants below are asserted EXACTLY (closed ranges, no
    // tolerance) over the CI-implicated date sample AND all 15
    // level courses.

    private func assertStrictInvariants(_ course: RooftopCourse,
                                        maxGap: Double, maxStep: Double,
                                        _ label: String) {
        XCTAssertEqual(course.buildings.count, RooftopCourseGenerator.buildingCount, label)
        let start = course.buildings[0]
        XCTAssertEqual(start.startX, 0, label)
        XCTAssertNil(start.spikeOffset, "\(label): building 0 must be a safe start")
        for i in 1..<course.buildings.count {
            let prev = course.buildings[i - 1]
            let b = course.buildings[i]
            XCTAssertTrue((5.0...22.0).contains(b.width),
                          "\(label) building \(i): width \(b.width) outside the v2 bands")
            // The transition contract, EXACT (the generator
            // clamps every segment itself): a plain transition
            // is one in-range gap + one in-cap step; a stair
            // transition is two in-range gaps around 2...3
            // contiguous treads, every chained rise within the
            // tread cap. A roof difference beyond maxStep is
            // legal ONLY across a stair run.
            let treads = course.steps.filter { $0.startX >= prev.endX && $0.endX <= b.startX }
            if treads.isEmpty {
                let gap = b.startX - prev.endX
                XCTAssertTrue((3.0...maxGap).contains(gap),
                              "\(label) building \(i): derived gap \(gap) outside [3.0, \(maxGap)]")
                XCTAssertLessThanOrEqual(abs(b.roofY - prev.roofY), maxStep,
                                         "\(label) building \(i): derived roof step")
            } else {
                XCTAssertTrue((2...3).contains(treads.count),
                              "\(label) building \(i): stair tread count \(treads.count)")
                XCTAssertTrue((3.0...maxGap).contains(treads[0].startX - prev.endX),
                              "\(label) building \(i): stair entry gap")
                XCTAssertTrue((3.0...maxGap).contains(b.startX - treads[treads.count - 1].endX),
                              "\(label) building \(i): stair exit gap")
                var chainRoof = prev.roofY
                for (j, tread) in treads.enumerated() {
                    if j > 0 {
                        XCTAssertEqual(tread.startX, treads[j - 1].endX,
                                       "\(label) building \(i): treads must be contiguous (derived gap exactly 0)")
                    }
                    XCTAssertTrue((2.2...3.0).contains(tread.width),
                                  "\(label) building \(i): tread width \(tread.width)")
                    XCTAssertLessThanOrEqual(abs(tread.roofY - chainRoof),
                                             RooftopCourseGenerator.maxStairRise,
                                             "\(label) building \(i): tread rise")
                    chainRoof = tread.roofY
                }
                XCTAssertLessThanOrEqual(abs(b.roofY - chainRoof),
                                         RooftopCourseGenerator.maxStairRise,
                                         "\(label) building \(i): exit rise off the last tread")
            }
            if let range = b.spikeRange {
                XCTAssertGreaterThanOrEqual(b.width, 9.0,
                                            "\(label) building \(i): spiked roof width")
                XCTAssertGreaterThanOrEqual(range.lowerBound - b.startX, 2.5,
                                            "\(label) building \(i): spike left clearance")
                XCTAssertGreaterThanOrEqual(b.endX - range.upperBound, 2.5,
                                            "\(label) building \(i): spike right clearance")
            }
        }
        for coin in course.coins {
            XCTAssertNil(course.building(atX: coin.x),
                         "\(label): coin \(coin.index) floats over a roof")
            XCTAssertNil(course.step(atX: coin.x),
                         "\(label): coin \(coin.index) floats over a tread")
        }
    }

    func testRooftopDateCoursesSatisfyStrictInvariants() {
        // The same day sample NewGamesTests uses — the range in
        // which CI caught the epsilon failures.
        for day in stride(from: 19900, to: 20100, by: 7) {
            assertStrictInvariants(RooftopCourseGenerator.course(dayNumber: day),
                                   maxGap: 5.4, maxStep: 1.5, "day \(day)")
        }
    }

    func testRooftopLevelCoursesSatisfyStrictInvariants() {
        for level in 1...15 {
            let spec = ArcadeLevels.rooftopLevel(level)
            assertStrictInvariants(RooftopCourseGenerator.course(level: level),
                                   maxGap: Double(30 + spec.gapRoll - 1) / 10.0,
                                   maxStep: Double(spec.stepHalf) / 10.0,
                                   "level \(level)")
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
        // The speed curve follows the level's ramp, capped.
        XCTAssertEqual(logic.currentSpeed,
                       min(spec.baseSpeed + spec.speedPerFloor, 3.0), accuracy: 1e-12)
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
        let low = RooftopRun(distanceMetres: 100, dots: 0, endCause: "fall")    // 100 pts
        let high = RooftopRun(distanceMetres: 200, dots: 2, endCause: "spike")  // 250 pts
        let mid = RooftopRun(distanceMetres: 150, dots: 0, endCause: "fall")    // 150 pts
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
