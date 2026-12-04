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

    func testRooftopCourseInvariants() {
        for day in stride(from: 19900, to: 20100, by: 7) {
            let course = RooftopCourseGenerator.course(dayNumber: day)
            XCTAssertEqual(course.buildings.count, RooftopCourseGenerator.buildingCount)
            let start = course.buildings[0]
            XCTAssertEqual(start.startX, 0)
            XCTAssertNil(start.spikeOffset, "building 0 must be a safe start")
            for i in 1..<course.buildings.count {
                let prev = course.buildings[i - 1]
                let b = course.buildings[i]
                let gap = b.startX - prev.endX
                XCTAssertTrue((3.0...5.4).contains(gap), "gap \(gap) out of range on day \(day)")
                XCTAssertLessThanOrEqual(abs(b.roofY - prev.roofY), 1.5)
                XCTAssertTrue((9.0...16.0).contains(b.width))
                if let range = b.spikeRange {
                    XCTAssertGreaterThanOrEqual(range.lowerBound - b.startX, 2.5)
                    XCTAssertGreaterThanOrEqual(b.endX - range.upperBound, 2.5)
                }
            }
            // Coins live strictly over gaps (never over a roof).
            for coin in course.coins {
                XCTAssertNil(course.building(atX: coin.x),
                             "coin at \(coin.x) should hang over a gap")
            }
        }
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
