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
            XCTAssertGreaterThanOrEqual(spec.gapRoll, prev.gapRoll)
            XCTAssertGreaterThanOrEqual(spec.stepHalf, prev.stepHalf)
            XCTAssertGreaterThanOrEqual(spec.spikeThreshold, prev.spikeThreshold)
            prev = spec
        }
        let top = ArcadeLevels.rooftopLevel(15)
        XCTAssertEqual(top.gapRoll, RooftopCourseGenerator.classicGapRoll)
        XCTAssertEqual(top.stepHalf, RooftopCourseGenerator.classicStepHalf)
        XCTAssertEqual(top.spikeThreshold, RooftopCourseGenerator.classicSpikeThreshold)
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
            let gap = b.startX - prev.endX
            XCTAssertTrue((3.0...maxGap).contains(gap),
                          "\(label) building \(i): derived gap \(gap) outside [3.0, \(maxGap)]")
            XCTAssertLessThanOrEqual(abs(b.roofY - prev.roofY), maxStep,
                                     "\(label) building \(i): derived roof step")
            XCTAssertTrue((9.0...16.0).contains(b.width),
                          "\(label) building \(i): width \(b.width)")
            if let range = b.spikeRange {
                XCTAssertGreaterThanOrEqual(range.lowerBound - b.startX, 2.5,
                                            "\(label) building \(i): spike left clearance")
                XCTAssertGreaterThanOrEqual(b.endX - range.upperBound, 2.5,
                                            "\(label) building \(i): spike right clearance")
            }
        }
        for coin in course.coins {
            XCTAssertNil(course.building(atX: coin.x),
                         "\(label): coin \(coin.index) floats over a roof")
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
}
