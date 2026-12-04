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

    // MARK: - Rooftop Runner: platformer

    /// Builds a stage the same way the stress bed's micro
    /// levels work: a flat roof (surface row 2 by default)
    /// with placed features given as (character, col,
    /// row-from-bottom). Rows come back TOP FIRST, ready for
    /// RooftopTileMap.
    private func rooftopStage(width: Int = 40,
                              ground: (Int, Int)? = nil,
                              surface: Int = 2,
                              placements: [(Character, Int, Int)]) -> RooftopTileMap {
        var grid = [[Character]](repeating: [Character](repeating: ".", count: width), count: 12)
        let span = ground ?? (0, width - 1)
        for c in span.0...span.1 {
            for r in 0..<surface { grid[r][c] = "#" }
        }
        for (ch, c, r) in placements { grid[r][c] = ch }
        return RooftopTileMap(rows: grid.reversed().map { String($0) })
    }

    private func rooftopEngine(_ map: RooftopTileMap, timeLimit: Int = 300) -> RooftopPlatformerEngine {
        RooftopPlatformerEngine(map: map, timeLimit: timeLimit)
    }

    /// Ticks the engine at the fixed step; the input closure
    /// is asked fresh every tick (with the tick index and the
    /// post-previous-tick engine) so tests can react to the
    /// run exactly like the stress bed's probes do.
    private func rooftopTick(_ engine: RooftopPlatformerEngine, _ ticks: Int,
                             input: (Int, RooftopPlatformerEngine) -> RooftopInput) {
        for t in 0..<ticks {
            if engine.finished { break }
            engine.tick(dt: 1.0 / 60.0, input: input(t, engine))
        }
    }

    private func rooftopSprint(jump: Bool = false, fire: Bool = false) -> RooftopInput {
        var input = RooftopInput()
        input.right = true
        input.sprint = true
        input.jump = jump
        input.fire = fire
        return input
    }

    func testRooftopLevelsAreValidData() {
        XCTAssertEqual(RooftopLevels.all.count, 15)
        var encodings = Set<String>()
        for (index, rows) in RooftopLevels.all.enumerated() {
            let level = index + 1
            XCTAssertEqual(rows.count, 12, "level \(level): 12 rows")
            let width = rows[0].count
            XCTAssertTrue((100...200).contains(width), "level \(level): width \(width)")
            XCTAssertTrue(rows.allSatisfy { $0.count == width }, "level \(level): rectangular")
            let flat = rows.joined()
            XCTAssertTrue(flat.allSatisfy { RooftopTile.legend.contains($0) },
                          "level \(level): legend characters only")
            XCTAssertEqual(flat.filter { $0 == "S" }.count, 1, "level \(level): exactly one spawn")
            XCTAssertEqual(flat.filter { $0 == "F" }.count, 1, "level \(level): exactly one flagpole")
            XCTAssertGreaterThanOrEqual(flat.filter { $0 == "o" }.count, 5, "level \(level): coins")
            XCTAssertTrue(flat.contains("?") || flat.contains("*"), "level \(level): a supply crate")
            let map = RooftopLevels.map(level: level)
            XCTAssertEqual(map.width, width, "level \(level): parsed width")
            XCTAssertFalse(map.enemySpawns.isEmpty, "level \(level): enemies")
            XCTAssertTrue(map.isSolid(map.spawnCol, map.spawnRow - 1),
                          "level \(level): the spawn stands on solid ground")
            let flagRow = rows.count - 1 - rows.firstIndex { $0.contains("F") }!
            XCTAssertTrue(map.isSolid(map.flagCol, flagRow - 1),
                          "level \(level): the flagpole stands on solid ground")
            encodings.insert(flat)
        }
        XCTAssertEqual(encodings.count, 15, "the 15 stages are distinct")
    }

    func testRooftopPowerStateMachine() {
        var state = RooftopPowerState.small
        XCTAssertEqual(state.height, RooftopPhysics.smallHeight)
        state.powerUp()
        XCTAssertEqual(state, .superForm)
        XCTAssertEqual(state.height, RooftopPhysics.bigHeight)
        state.powerUp()
        XCTAssertEqual(state, .bolt)
        state.powerUp()
        XCTAssertEqual(state, .bolt, "bolt is the top rung — power-ups cap there")
        state.stepDown()
        XCTAssertEqual(state, .superForm)
        state.stepDown()
        XCTAssertEqual(state, .small)
        state.stepDown()
        XCTAssertEqual(state, .small, "small is the floor — a hit there costs a life instead")
    }

    func testRooftopJumpHeightsTapVsHold() {
        // Measured on the reference physics: a 3-tick tap arcs
        // ~1.35 tiles, a full hold ~3.87. The bands are the
        // stress bed's, with the same margins.
        func apex(holdTicks: Int) -> Double {
            let engine = rooftopEngine(rooftopStage(placements: [("S", 3, 2), ("F", 36, 2)]))
            var peak = 0.0
            rooftopTick(engine, 200) { t, e in
                peak = max(peak, e.y - e.spawnY)
                return rooftopSprint(jump: (3..<3 + holdTicks).contains(t))
            }
            return peak
        }
        let tap = apex(holdTicks: 3)
        let full = apex(holdTicks: 30)
        XCTAssertTrue((1.15...1.60).contains(tap), "tap apex \(tap)")
        XCTAssertTrue((3.75...3.95).contains(full), "full-hold apex \(full)")
        XCTAssertLessThan(tap, full, "holding jump must arc higher than a tap")
    }

    func testRooftopCoyoteWindow() {
        // Walk off a ledge: a press inside the 0.10 s coyote
        // window still jumps; after it, the press does nothing.
        func jumped(delayTicks: Int) -> Bool {
            let engine = rooftopEngine(rooftopStage(ground: (0, 14),
                                                    placements: [("S", 3, 2), ("F", 36, 2)]))
            var fellAt: Int? = nil
            var didJump = false
            rooftopTick(engine, 200) { t, e in
                if fellAt == nil, !e.grounded { fellAt = t - 1 }
                if e.vy > 15 { didJump = true }
                return rooftopSprint(jump: fellAt.map { t == $0 + delayTicks } ?? false)
            }
            return didJump
        }
        XCTAssertTrue(jumped(delayTicks: 3), "a press 3 ticks after the edge must still jump")
        XCTAssertTrue(jumped(delayTicks: 5), "a press 5 ticks after the edge must still jump")
        XCTAssertFalse(jumped(delayTicks: 10), "a press 10 ticks after the edge is past the window")
        XCTAssertFalse(jumped(delayTicks: 14), "a press 14 ticks after the edge is past the window")
    }

    func testRooftopJumpBufferWindow() {
        // Press jump just before landing: inside the 0.10 s
        // buffer the landing re-jumps (as a cut hop — the
        // signal is leaving the ground again, upward).
        func rejumped(pressEarlyTicks: Int) -> Bool {
            let stage = rooftopStage(placements: [("S", 3, 2), ("F", 36, 2)])
            let probe = rooftopEngine(stage)
            var landTick: Int? = nil
            var airborne = false
            rooftopTick(probe, 200) { t, e in
                if !e.grounded { airborne = true }
                else if airborne, landTick == nil { landTick = t - 1 }
                return rooftopSprint(jump: (3..<33).contains(t))
            }
            guard let land = landTick else { return false }
            let engine = rooftopEngine(stage)
            var did = false
            rooftopTick(engine, 200) { t, e in
                if land < t, t <= land + 4, !e.grounded, e.vy > 3 { did = true }
                return rooftopSprint(jump: (3..<33).contains(t) || t == land - pressEarlyTicks)
            }
            return did
        }
        XCTAssertTrue(rejumped(pressEarlyTicks: 3), "a press 3 ticks before landing must re-jump")
        XCTAssertFalse(rejumped(pressEarlyTicks: 9), "a press 9 ticks before landing is past the buffer")
    }

    func testRooftopStompVersusSideHit() {
        // Stomp: the pigeon patrols a 1-wide pit under a high
        // roof; the runner sprints off the roof, slides down
        // the pit wall and lands on it. Geometry, not timing,
        // decides — the pigeon cannot leave the pit.
        var placements: [(Character, Int, Int)] = [("S", 3, 5), ("P", 20, 2), ("F", 36, 2)]
        for c in 0...19 { for r in 2...4 { placements.append(("#", c, r)) } }
        for r in 2...4 { placements.append(("#", 21, r)) }
        let pit = rooftopEngine(rooftopStage(placements: placements))
        rooftopTick(pit, 300) { _, _ in rooftopSprint() }
        XCTAssertFalse(pit.enemies[0].alive, "the fall onto the pigeon must stomp it")
        XCTAssertEqual(pit.score, 200, "a stomp pays 200")
        XCTAssertEqual(pit.lives, 3, "a stomp costs nothing")

        // Side hit: run into the same pigeon on flat ground
        // as Small — that costs a life.
        let flat = rooftopEngine(rooftopStage(placements: [("S", 3, 2), ("P", 14, 2), ("F", 36, 2)]))
        rooftopTick(flat, 240) { _, _ in rooftopSprint() }
        XCTAssertEqual(flat.lives, 2, "side contact as Small costs a life")
    }

    func testRooftopCoinToLifeConversion() {
        var placements: [(Character, Int, Int)] = [("S", 2, 2), ("F", 126, 2)]
        for c in 5...109 { placements.append(("o", c, 3)) }
        let engine = rooftopEngine(rooftopStage(width: 130, placements: placements))
        rooftopTick(engine, 1500) { _, _ in rooftopSprint() }
        XCTAssertGreaterThanOrEqual(engine.coins, 100, "the row holds 105 coins")
        XCTAssertEqual(engine.lives, 4, "the 100th coin adds a life")
        XCTAssertGreaterThanOrEqual(engine.score, 100 * 100, "every coin pays 100")
    }

    func testRooftopTimerAndLivesFlow() {
        let engine = rooftopEngine(rooftopStage(placements: [("S", 3, 2), ("F", 36, 2)]),
                                   timeLimit: 1)
        var captured: RooftopRun? = nil
        engine.onFinish = { captured = $0 }
        rooftopTick(engine, 400) { _, _ in RooftopInput() }
        XCTAssertTrue(engine.finished)
        XCTAssertEqual(engine.endCause, "time", "three countdown expiries end the run as time")
        XCTAssertEqual(engine.lives, 0)
        XCTAssertEqual(captured?.endCause, "time")
        XCTAssertEqual(captured?.won, false)
    }

    func testRooftopBlockHits() {
        // ? pays a coin and goes used; * releases a power-up
        // (collect it to turn Super); a loose-tile brick at
        // head height for the tall form breaks for +50.
        let engine = rooftopEngine(rooftopStage(width: 44, placements: [
            ("S", 3, 2), ("?", 6, 3), ("*", 12, 3), ("B", 20, 4), ("F", 40, 2)]))
        var bumpedCoin = false, bumpedPower = false, brokeBrick = false
        rooftopTick(engine, 900) { _, e in
            var input = rooftopSprint()
            if !bumpedCoin {
                input.jump = e.grounded && e.x >= 5.2
                if e.coins == 1 { bumpedCoin = true }
            } else if !bumpedPower {
                input.jump = e.grounded && e.x >= 11.2
                if e.item != nil { bumpedPower = true }
            } else if e.power == .small {
                input.jump = false   // chase the power-up on foot
            } else if !brokeBrick {
                input.jump = e.grounded && e.x >= 19.2
                if e.map.tile(20, 4) == "." { brokeBrick = true }
            } else {
                input.right = false
                input.sprint = false
            }
            return input
        }
        XCTAssertTrue(bumpedCoin, "the ? crate must bump")
        XCTAssertTrue(bumpedPower, "the * crate must bump")
        XCTAssertTrue(brokeBrick, "the brick must break in Super form")
        XCTAssertEqual(engine.coins, 1)
        XCTAssertEqual(engine.power, .superForm)
        XCTAssertEqual(engine.score, 100 + 500 + 50, "coin 100 + power-up 500 + brick 50")
        XCTAssertEqual(engine.map.tile(6, 3), "u", "a bumped crate is spent")
        XCTAssertEqual(engine.map.tile(12, 3), "u")
        XCTAssertEqual(engine.map.tile(20, 4), ".", "a broken brick is gone")
    }

    func testRooftopGoalAndTimeBonus() {
        let engine = rooftopEngine(rooftopStage(width: 30, placements: [("S", 3, 2), ("F", 26, 2)]),
                                   timeLimit: 200)
        var captured: RooftopRun? = nil
        engine.onFinish = { captured = $0 }
        rooftopTick(engine, 600) { _, _ in rooftopSprint() }
        XCTAssertTrue(engine.finished)
        XCTAssertEqual(engine.endCause, "goal")
        XCTAssertEqual(engine.score, Int(engine.timeLeft) * 10,
                       "the goal banks 10 points per second left")
        XCTAssertGreaterThan(engine.score, 0)
        XCTAssertEqual(captured?.goalReached, true)
        XCTAssertEqual(captured?.won, true)
        XCTAssertEqual(captured?.score, engine.score)
    }

    func testRooftopProjectileState() {
        // Two power crates climb Small -> Super -> Bolt; in
        // Bolt the FIRE button throws a bolt that kills the
        // pigeon down the roof (+200).
        let engine = rooftopEngine(rooftopStage(width: 60, placements: [
            ("S", 3, 2), ("*", 6, 3), ("*", 12, 4), ("P", 24, 2), ("F", 56, 2)]))
        var bumpedFirst = false, bumpedSecond = false, fired = false, sawBolt = false
        rooftopTick(engine, 1200) { _, e in
            var input = rooftopSprint()
            if !bumpedFirst {
                input.jump = e.grounded && e.x >= 5.2
                if e.item != nil { bumpedFirst = true }
            } else if e.power == .small {
                input.jump = false   // chase the first power-up
            } else if !bumpedSecond {
                input.jump = e.grounded && e.x >= 11.2
                if e.item != nil { bumpedSecond = true }
            } else if e.power == .superForm {
                input.jump = false   // chase the second power-up
            } else if !fired {
                input.right = false
                input.sprint = false
                input.fire = true
                fired = true
            } else {
                input.right = false
                input.sprint = false
            }
            if !e.projectiles.isEmpty { sawBolt = true }
            return input
        }
        XCTAssertTrue(bumpedFirst && bumpedSecond, "both power crates must bump")
        XCTAssertTrue(sawBolt, "Bolt form must throw a projectile on FIRE")
        XCTAssertFalse(engine.enemies[0].alive, "the bolt must kill the pigeon")
        XCTAssertEqual(engine.score, 500 + 500 + 200, "two power-ups and a bolt kill")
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

    /// The redesign's WIDTH readout: the moving block's width
    /// in sixteenths of the run's starting width — full width
    /// reads 16 with the bar full; the 0.75 trim (a drop centred
    /// 0.25 off the base) reads 12 with the bar at 75%, exactly
    /// as the approved preview's frame shows.
    func testStackTowerWidthReadoutInSixteenths() {
        var logic = StackTowerLogic()
        XCTAssertEqual(logic.widthFraction, 1.0, accuracy: 1e-12)
        XCTAssertEqual(logic.widthUnits, 16)
        let outcome = logic.drop(atPosition: 0.25)
        XCTAssertEqual(outcome, .placed(newWidth: 0.75, newOffset: 0.125))
        XCTAssertEqual(logic.widthFraction, 0.75, accuracy: 1e-12)
        XCTAssertEqual(logic.widthUnits, 12)
        // A perfect keeps the width — the readout holds.
        XCTAssertEqual(logic.drop(atPosition: 0.125), .perfect)
        XCTAssertEqual(logic.widthUnits, 12)
        // Under a level config the fraction is against THAT
        // level's starting width, not the base 1.0.
        let spec = ArcadeLevels.stackTowerLevel(15)
        var hard = StackTowerLogic(config: .init(startWidth: spec.startWidth,
                                                 baseSpeed: spec.baseSpeed,
                                                 speedPerFloor: spec.speedPerFloor,
                                                 maxSpeed: StackTowerLogic.maxSpeed))
        XCTAssertEqual(hard.widthFraction, 1.0, accuracy: 1e-12)
        XCTAssertEqual(hard.widthUnits, 16)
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
        // The cap is scaled too (the redesign's slower block):
        // the effective top speed is the raw cap × speedScale.
        XCTAssertEqual(StackTowerLogic.speed(forFloor: 100),
                       StackTowerLogic.maxSpeed * StackTowerLogic.speedScale,
                       accuracy: 1e-12)
    }
}
