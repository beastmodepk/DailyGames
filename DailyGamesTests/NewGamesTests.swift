import XCTest
@testable import DailyGames

/// Universes build (2026-12-04): core-logic tests for the two
/// new Arcade games + the registration invariants the rest of
/// the app leans on (stable PlayedGame raw values, new games
/// default OFF). The exhaustive randomised coverage lives in
/// the Python stress beds (stress_rooftop_runner.py,
/// stress_stack_tower.py — 5,000 cases each); these tests pin
/// the same maths at the unit level in CI.
final class NewGamesTests: XCTestCase {

    // MARK: - Registration invariants

    func testPlayedGameRawValuesStable() {
        // Saved free-games pools store these raw values; they
        // must never change or existing accounts lose their
        // counted games.
        // Odd One was removed completely on 2026-12-04 (no park
        // copy — git history is its archive); its case is a
        // tombstone and this pin is the guarantee that the
        // reserved raw value is never reused or changed, so old
        // pools containing "oddOne|<date>" entries stay valid.
        XCTAssertEqual(PlayedGame.oddOne.rawValue, "oddOne")
        // Twin Two was parked/removed on 2026-12-04; its case is
        // a tombstone and this pin is now the guarantee that the
        // reserved raw value is never reused or changed, so old
        // pools containing "twinTwo|<date>" entries stay valid.
        XCTAssertEqual(PlayedGame.twinTwo.rawValue, "twinTwo")
        XCTAssertEqual(PlayedGame.wordTrio.rawValue, "wordTrio")
        XCTAssertEqual(PlayedGame.groupFour.rawValue, "groupFour")
        XCTAssertEqual(PlayedGame.draftFive.rawValue, "draftFive")
        XCTAssertEqual(PlayedGame.rareSix.rawValue, "rareSix")
        XCTAssertEqual(PlayedGame.rareSeven.rawValue, "rareSeven")
        XCTAssertEqual(PlayedGame.rooftopRunner.rawValue, "rooftopRunner")
        XCTAssertEqual(PlayedGame.stackTower.rawValue, "stackTower")
    }

    func testNewArcadeGamesDefaultOff() {
        XCTAssertFalse(OptionalGame.rooftopRunner.defaultEnabled)
        XCTAssertFalse(OptionalGame.stackTower.defaultEnabled)
        XCTAssertEqual(OptionalGame.rooftopRunner.title, "Rooftop Runner")
        XCTAssertEqual(OptionalGame.stackTower.title, "Stack Tower")
        XCTAssertEqual(OptionalGame.groupFour.title, "In Common")
    }

    // MARK: - Rooftop Runner: seeded course

    func testRooftopCourseDeterministicPerDay() {
        for day in [20000, 20351, 20787, 21000] {
            XCTAssertEqual(RooftopCourseGenerator.course(dayNumber: day),
                           RooftopCourseGenerator.course(dayNumber: day))
        }
        XCTAssertNotEqual(RooftopCourseGenerator.course(dayNumber: 20000),
                          RooftopCourseGenerator.course(dayNumber: 20001))
    }

    /// The transition contract (generator v2): between two
    /// consecutive buildings there is either a PLAIN transition
    /// (one gap in range, one step inside the step cap) or a
    /// STAIR run — two gaps in range with 2...3 contiguous
    /// treads between them, each tread's rise within the tread
    /// cap and all rises in one direction, chaining to exactly
    /// the buildings' roof difference. A roof difference beyond
    /// the step cap is legal ONLY with a stair run between.
    private func assertRooftopTransition(_ course: RooftopCourse,
                                         from prev: RooftopBuilding,
                                         to b: RooftopBuilding,
                                         maxGap: Double, maxStep: Double,
                                         _ label: String) {
        let treads = course.steps.filter { $0.startX >= prev.endX && $0.endX <= b.startX }
        if treads.isEmpty {
            let gap = b.startX - prev.endX
            XCTAssertTrue((3.0...maxGap).contains(gap),
                          "\(label): plain gap \(gap) outside [3.0, \(maxGap)]")
            XCTAssertLessThanOrEqual(abs(b.roofY - prev.roofY), maxStep,
                                     "\(label): plain step \(prev.roofY) -> \(b.roofY) exceeds the cap with no stair run")
            return
        }
        XCTAssertTrue((2...3).contains(treads.count),
                      "\(label): a stair run has 2...3 treads, got \(treads.count)")
        let gapOn = treads[0].startX - prev.endX
        let gapOff = b.startX - treads[treads.count - 1].endX
        XCTAssertTrue((3.0...maxGap).contains(gapOn),
                      "\(label): stair entry gap \(gapOn) outside [3.0, \(maxGap)]")
        XCTAssertTrue((3.0...maxGap).contains(gapOff),
                      "\(label): stair exit gap \(gapOff) outside [3.0, \(maxGap)]")
        var chainRoof = prev.roofY
        var totalRise = 0.0
        var sign = 0.0
        for (j, tread) in treads.enumerated() {
            if j > 0 {
                XCTAssertEqual(tread.startX, treads[j - 1].endX,
                               "\(label): treads must be contiguous")
            }
            XCTAssertTrue((2.2...3.0).contains(tread.width),
                          "\(label): tread width \(tread.width) outside [2.2, 3.0]")
            let rise = tread.roofY - chainRoof
            XCTAssertLessThanOrEqual(abs(rise), RooftopCourseGenerator.maxStairRise,
                                     "\(label): tread rise \(rise) exceeds the tread cap")
            XCTAssertGreaterThanOrEqual(abs(rise), 0.4 - 1e-9,
                                        "\(label): tread rise \(rise) below the generated band")
            if sign == 0 { sign = rise > 0 ? 1 : -1 }
            XCTAssertEqual(rise > 0 ? 1 : -1, sign,
                           "\(label): a stair run rises (or drops) in one direction only")
            totalRise += rise
            chainRoof = tread.roofY
        }
        let exitRise = b.roofY - chainRoof
        XCTAssertLessThanOrEqual(abs(exitRise), RooftopCourseGenerator.maxStairRise,
                                 "\(label): the hop off the last tread (\(exitRise)) exceeds the tread cap")
        totalRise += exitRise
        XCTAssertEqual(totalRise, b.roofY - prev.roofY, accuracy: 1e-6,
                       "\(label): the chained rises must sum to the buildings' roof difference")
    }

    func testRooftopCourseInvariants() {
        for day in stride(from: 19900, to: 20100, by: 7) {
            let course = RooftopCourseGenerator.course(dayNumber: day)
            XCTAssertEqual(course.buildings.count, RooftopCourseGenerator.buildingCount)
            let start = course.buildings[0]
            XCTAssertEqual(start.startX, 0)
            XCTAssertNil(start.spikeOffset, "building 0 must be a safe start")
            XCTAssertEqual(start.kind, .plain, "building 0 is always plain")
            for i in 1..<course.buildings.count {
                let prev = course.buildings[i - 1]
                let b = course.buildings[i]
                XCTAssertTrue((5.0...22.0).contains(b.width),
                              "width \(b.width) outside the v2 bands on day \(day)")
                assertRooftopTransition(course, from: prev, to: b,
                                        maxGap: 5.4, maxStep: 1.5, "day \(day) building \(i)")
                if let range = b.spikeRange {
                    XCTAssertGreaterThanOrEqual(b.width, 9.0,
                                                "day \(day) building \(i): a spiked roof must be wide enough for the clearances")
                    XCTAssertGreaterThanOrEqual(range.lowerBound - b.startX, 2.5)
                    XCTAssertGreaterThanOrEqual(b.endX - range.upperBound, 2.5)
                }
            }
            // Coins live strictly over gaps (never over a roof
            // or a stair tread).
            for coin in course.coins {
                XCTAssertNil(course.building(atX: coin.x),
                             "coin at \(coin.x) should hang over a gap")
                XCTAssertNil(course.step(atX: coin.x),
                             "coin at \(coin.x) should hang over a gap, not a tread")
            }
        }
    }

    func testRooftopBuildingKindsDeterministicAndVaried() {
        // Kind assignment is part of the course value: the same
        // seed regenerates the identical kinds, and across a
        // sample of courses every one of the five kinds appears.
        var kinds = Set<RooftopBuildingKind>()
        for day in stride(from: 20000, to: 20060, by: 1) {
            let a = RooftopCourseGenerator.course(dayNumber: day)
            let b = RooftopCourseGenerator.course(dayNumber: day)
            XCTAssertEqual(a.buildings.map { $0.kind }, b.buildings.map { $0.kind },
                           "day \(day): kinds must be deterministic per seed")
            kinds.formUnion(a.buildings.map { $0.kind })
        }
        for level in 1...15 {
            kinds.formUnion(RooftopCourseGenerator.course(level: level).buildings.map { $0.kind })
        }
        XCTAssertEqual(kinds, [.plain, .waterTower, .antenna, .acUnit, .billboard],
                       "all five building kinds must appear across the sample")
    }

    func testRooftopRoofLengthsSpanShortAndLong() {
        // The v2 bands: short roofs (5.0...8.0) and long roofs
        // (17.0...22.0) must both actually occur alongside the
        // classic band, and nothing may fall outside 5.0...22.0.
        var minWidth = Double.greatestFiniteMagnitude
        var maxWidth = 0.0
        for day in stride(from: 20000, to: 20060, by: 1) {
            for b in RooftopCourseGenerator.course(dayNumber: day).buildings {
                minWidth = min(minWidth, b.width)
                maxWidth = max(maxWidth, b.width)
            }
        }
        for level in 1...15 {
            for b in RooftopCourseGenerator.course(level: level).buildings {
                minWidth = min(minWidth, b.width)
                maxWidth = max(maxWidth, b.width)
            }
        }
        XCTAssertLessThanOrEqual(minWidth, 8.0, "short roofs must occur (min seen \(minWidth))")
        XCTAssertGreaterThanOrEqual(minWidth, 5.0)
        XCTAssertGreaterThanOrEqual(maxWidth, 17.0, "long roofs must occur (max seen \(maxWidth))")
        XCTAssertLessThanOrEqual(maxWidth, 22.0)
    }

    func testRooftopStairsChainBeyondTheSingleStepCap() {
        // Across the bank + a date sample: stair runs exist,
        // and at least one chains a TOTAL rise beyond the
        // classic 1.5 m single-step cap — the whole point of
        // stairs — while (per the transition assertions in the
        // invariants tests) every individual rise stays capped.
        var stairRuns = 0
        var bestTotal = 0.0
        func scan(_ course: RooftopCourse) {
            for i in 1..<course.buildings.count {
                let prev = course.buildings[i - 1]
                let b = course.buildings[i]
                let treads = course.steps.filter { $0.startX >= prev.endX && $0.endX <= b.startX }
                if !treads.isEmpty {
                    stairRuns += 1
                    bestTotal = max(bestTotal, abs(b.roofY - prev.roofY))
                }
            }
        }
        for level in 1...15 { scan(RooftopCourseGenerator.course(level: level)) }
        for day in stride(from: 20000, to: 20060, by: 1) {
            scan(RooftopCourseGenerator.course(dayNumber: day))
        }
        XCTAssertGreaterThan(stairRuns, 0, "stair runs must occur across the sample")
        XCTAssertGreaterThan(bestTotal, 1.5,
                             "some stair run must chain past the 1.5 m single-step cap (best total \(bestTotal))")
    }

    func testRooftopDoubleJumpCarriesTheWidestGap() {
        // The physics promise the generator relies on: a double
        // jump at run speed carries farther than the widest gap
        // even landing on a roof 1.5 m higher.
        let v1 = RooftopPhysics.jumpVelocity, v2 = RooftopPhysics.doubleJumpVelocity
        let g = -RooftopPhysics.gravity
        // Time to apex of jump 1, then double jump at apex; solve
        // the fall to (roof step) 1.5 m above the take-off roof.
        let tApex = v1 / g
        let apexHeight = v1 * tApex - 0.5 * g * tApex * tApex
        // From the apex with v2: height above take-off over time
        // is apex + v2 t - g/2 t^2; find t where it returns to 1.5.
        let target = 1.5 - apexHeight
        let disc = v2 * v2 - 2 * g * target
        XCTAssertGreaterThan(disc, 0)
        let tFall = (v2 + disc.squareRoot()) / g
        let carry = RooftopPhysics.runSpeed * (tApex + tFall)
        XCTAssertGreaterThan(carry, 5.4 + 2.0, "double jump must clear the widest gap with margin")
    }

    func testRooftopScoreFormula() {
        XCTAssertEqual(RooftopScoring.score(distanceMetres: 100.9, dots: 0), 100)
        XCTAssertEqual(RooftopScoring.score(distanceMetres: 100.9, dots: 4), 200)
        XCTAssertEqual(RooftopScoring.score(distanceMetres: -5, dots: 0), 0)
    }

    // MARK: - Stack Tower: trim / perfect / miss

    func testStackPerfectKeepsWidthAndCounts() {
        var logic = StackTowerLogic()
        let outcome = logic.drop(atPosition: 0.02)   // within epsilon of centre 0
        XCTAssertEqual(outcome, .perfect)
        XCTAssertEqual(logic.topBlock.width, 1.0)
        XCTAssertEqual(logic.topBlock.offset, 0)
        XCTAssertEqual(logic.perfects, 1)
        XCTAssertEqual(logic.floors, 1)
    }

    func testStackTrimTakesTheOverlap() {
        var logic = StackTowerLogic()
        // Moving block (width 1.0) centred at +0.3 over the base
        // [-0.5, 0.5]: overlap is [-0.2, 0.5] -> width 0.7,
        // centre 0.15.
        let outcome = logic.drop(atPosition: 0.3)
        XCTAssertEqual(outcome, .placed(newWidth: 0.7, newOffset: 0.15))
        XCTAssertEqual(logic.topBlock.width, 0.7)
        XCTAssertEqual(logic.floors, 1)
        XCTAssertFalse(logic.isOver)
    }

    func testStackMissEndsTheRun() {
        var logic = StackTowerLogic()
        let outcome = logic.drop(atPosition: 1.05)   // fully past the base's right edge
        XCTAssertEqual(outcome, .missed)
        XCTAssertTrue(logic.isOver)
        XCTAssertEqual(logic.floors, 0)
        // Further drops are refused and change nothing.
        XCTAssertEqual(logic.drop(atPosition: 0), .missed)
        XCTAssertEqual(logic.floors, 0)
    }

    func testStackWidthNeverIncreasesAcrossASequence() {
        var logic = StackTowerLogic()
        var lastWidth = logic.topBlock.width
        for pos in [0.3, -0.25, 0.18, -0.1, 0.42, -0.35, 0.05] {
            _ = logic.drop(atPosition: pos)
            if logic.isOver { break }
            XCTAssertLessThanOrEqual(logic.topBlock.width, lastWidth)
            lastWidth = logic.topBlock.width
        }
        XCTAssertEqual(logic.floors + (logic.isOver ? 0 : 0), logic.tower.count - 1)
    }

    func testStackMovingPositionIsBoundedAndSpeedsUp() {
        let logic = StackTowerLogic()
        for t in stride(from: 0.0, to: 20.0, by: 0.05) {
            XCTAssertLessThanOrEqual(abs(logic.movingPosition(atTime: t)),
                                     StackTowerLogic.slideAmplitude + 0.0001)
        }
        XCTAssertLessThan(StackTowerLogic.speed(forFloor: 0),
                          StackTowerLogic.speed(forFloor: 5))
        XCTAssertEqual(StackTowerLogic.speed(forFloor: 100), StackTowerLogic.maxSpeed)
    }
}
