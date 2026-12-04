import SwiftUI

// Rooftop Runner — the Arcade one-tap side-scroller.
//
// The runner auto-runs across a skyline of rooftops: buildings of
// varying heights, lit windows, and gaps between them. One tap =
// jump; a tap mid-air = double jump (at most 2 jumps per airborne
// stretch). Red dots (coins) float in arcs over the gaps — flying
// through one collects it (+25). Spikes on a roof end the run;
// falling into a gap ends the run.
//
// SAME COURSE FOR EVERYONE — RETIRED 2026-12-04 (the user's
// level bank order): the course used to be deterministic from
// the date via ONE seeded generator. A run now runs a BANK
// LEVEL's course (ArcadeLevels): the level's fixed seed and its
// ramped ranges through the SAME generator core, dealt fresh
// every play by the per-account rotation — a new course every
// run instead of the same one all day. The date path survives
// below (the classic settings at full width), and the generator
// is implemented identically here (Swift) and in the Python
// reference in validation/stress_rooftop_runner.py; the stress
// bed pins the generation invariants and the physics over 5,000
// date seeds, plus the 15 level courses exactly.
//
// GENERATOR SPEC (v2 — the variety & challenge upgrade,
// 2026-12-04, the user's order: "different types of buildings
// and longer roof, shorter roof, stairs maybe to go up etc"):
// PRNG LCG, state = (1664525*state + 1013904223) mod 2^32,
// seeded with dayNumber (date path) or the level's seed (bank
// path); randBelow(n) advances once and returns state % n. All
// course geometry is generated in integer TENTHS of a metre
// (then divided by 10) so Swift and the Python reference agree
// exactly. The ranges below are the CLASSIC (widest) settings;
// a bank level narrows the gap roll, the roof-step roll, the
// spike threshold and the stair threshold (see
// ArcadeLevels.rooftopLevel) but never exceeds them. 40
// buildings per course:
//   building 0 — the safe start: startX 0, width 18.0, roofY 8.0,
//     plain kind, no spikes, no rolls consumed.
//   building i (1...39) — rolls consumed in THIS order:
//     kind roll = randBelow(5): 0 plain, 1 water tower,
//       2 antenna, 3 AC unit, 4 billboard — the building's
//       silhouette in the scene (scenery only, see the kind).
//     elevation: mode roll = randBelow(10); a STAIR candidate
//       iff roll < stairThreshold (classic 3). A candidate
//       rolls direction (randBelow(2): 0 = up, 1 = down),
//       tread count 2 + randBelow(2) (2...3), and per tread a
//       rise of 4 + randBelow(5) tenths (0.4...0.8 m) and a
//       width of 22 + randBelow(9) tenths (2.2...3.0 m). The
//       stair STANDS iff the final roof (prev +/- total rise)
//       stays inside 4.0...14.0 m; otherwise the transition
//       falls back to a plain step (the rolls stay consumed).
//     gaps: a stair transition rolls TWO gaps (one onto the
//       first tread, one off the last tread onto the roof),
//       each 30 + randBelow(gapRoll) tenths (classic
//       3.0...5.4 m); a plain transition rolls ONE gap and the
//       classic roof step: roofYTenths = clamp(prev +
//       randBelow(2*stepHalf+1) - stepHalf, 40, 140).
//     width: band roll = randBelow(100) — short roofs
//       (roll < 25): 50 + randBelow(31) tenths (5.0...8.0 m);
//       medium (roll < 75): 90 + randBelow(71) (9.0...16.0 m,
//       the classic band); long: 170 + randBelow(51)
//       (17.0...22.0 m).
//     spike roll  = randBelow(10); a spike exists iff
//       roll < spikeThreshold AND widthTenths >= 90 (a shorter
//       roof cannot hold a spike with the guaranteed clearances,
//       so short roofs never carry one)
//       spikeWidthTenths  = 9 + randBelow(7)      (0.9...1.5 m)
//       spikeOffsetTenths = 25 + randBelow(maxOffset - 25 + 1),
//         where maxOffset = widthTenths - spikeWidthTenths - 50
//         (the spike keeps >= 2.5 m of clear roof on both sides)
//     coins over the gap BEFORE this building (for a stair,
//       over the FIRST gap — the leap onto the staircase):
//       3 + randBelow(3) coins (3...5) spaced evenly across
//       the gap on a sine arc peaking 1.2 + 1.6 m above the
//       higher of the two surfaces it joins; every 6th coin
//       of the course (global index % 6 == 5) is a bonus coin,
//       drawn dotted gold — same 25 pts, only the clothes differ.
//
// TRAVERSABILITY (pinned by the invariants tests and the
// stress bed's per-transition bot): every SEGMENT of a
// transition sits inside the proven jump envelope — each gap
// is 3.0...maxGap like a plain transition, each individual
// rise (plain step, single stair tread, or the hop off the
// last tread onto the roof) is at most the level's step cap,
// and stair treads cap at 0.8 m, under every level's step cap.
// A stair's TOTAL rise (up to 3 x 0.8 = 2.4 m) may exceed the
// single-step cap precisely because it is climbed in chained
// rises, each one provably crossable; consecutive buildings
// may therefore differ by more than the step cap ONLY when a
// stair run stands between them. Treads are contiguous (each
// starts exactly where the previous one ends), so the run up
// or down a staircase is grounded running between two ordinary
// gap jumps.
//
// PHYSICS (RooftopPhysics — mirrored numerically by the stress
// bed): run speed 9.0 m/s, gravity -30.0 m/s^2, jump velocity
// 11.0 m/s, double-jump velocity 10.0 m/s. A double jump from the
// edge carries ~9.7 m to a roof 1.5 m higher, against a maximum
// generated gap of 5.4 m — every gap is crossable with margin,
// which the stress bed's perfect-play bot proves per transition.
//
// SCORING & RECORDING: score = distance in whole metres (1 pt
// per metre) + 25 per dot collected. Mirroring Seven Skies
// EXACTLY: exactly 3 runs a day (the shared ArcadeAttemptStore
// HARD CAP, 2026-12-04) — a run may only start by claiming one
// of the day's 3 slots, every completed run is recorded, and
// the day's BEST recorded run is the stored one — the
// game+date counts once in the shared 20-free-games pool via
// PremiumAccess however many of the 3 slots are used, the
// personal best is the best RECORDED score, and a new best
// earns its own history row. When the 3 are used the day is
// done: no fourth run can start. A run is a "win" for
// history when it reaches RooftopScoring.winThreshold (500 pts).
//
// INTEGRATION NOTE: this file references two cases the
// integrator adds alongside it — PlayedGame.rooftopRunner
// (WordGame.swift) and ReminderGame.rooftopRunner
// (Reminders.swift) — exactly as Seven Skies uses .rareSeven.
//
// FULL SCREEN (2026-12-04, the user's order from a TestFlight
// screenshot): the run used to sit in a 340pt dotted box in the
// top ~40% of the screen, dead black below it, taps registering
// only inside the box. The scene is now FULL-BLEED in every
// state — the skyline paints the whole screen area edge to
// edge, the date pager / HUD / bottom bar float over it, and a
// tap anywhere on the scene jumps — the Seven Skies treatment,
// mirrored. The scaffold still pads this tab (gameTabChrome),
// so the scene layer paints on an oversized, offset canvas
// whose overflow covers the scaffold's inset zones (under the
// status bar, behind the bottom bar) while every gameplay
// anchor is computed in the tab's own frame, so the rendering
// is identical whether or not the overflow is clipped by the
// tab container. Speeds, physics, course generation, scoring
// and the recording model are UNCHANGED.

// MARK: - Physics & scoring constants

/// The one set of physics/scoring constants for the game. The
/// Python stress bed mirrors these numbers exactly; change them
/// in both places or not at all.
enum RooftopPhysics {
    /// Horizontal auto-run speed, metres per second.
    static let runSpeed: Double = 9.0
    /// Gravity, metres per second squared (signed: downward).
    static let gravity: Double = -30.0
    /// Take-off velocity of the first jump, m/s.
    static let jumpVelocity: Double = 11.0
    /// Take-off velocity of the mid-air double jump, m/s.
    static let doubleJumpVelocity: Double = 10.0
    /// Max jumps per airborne stretch (jump + double jump).
    static let maxJumps = 2
    /// Height of a spike cluster, metres — running (or landing)
    /// into this band above a spiked roof ends the run.
    static let spikeHeight: Double = 1.0
    /// The runner's centre height above its feet, for coin reach.
    static let runnerCentreHeight: Double = 0.9
    /// Coin collection radius, metres (centre to centre).
    static let coinRadius: Double = 1.15
    /// A run ends as a fall once the feet drop below this y.
    static let fallDeathY: Double = -2.0
    /// Where the runner starts on the first roof, metres.
    static let startX: Double = 2.0
}

enum RooftopScoring {
    /// Points per dot (coin) collected.
    static let coinPoints = 25
    /// The history "won" bar: a recorded run at or above this
    /// score counts as a win.
    static let winThreshold = 500

    /// The score formula — the ONLY place it is computed, so the
    /// HUD, the record and the stress bed can never disagree:
    /// whole metres run + 25 per dot.
    static func score(distanceMetres: Double, dots: Int) -> Int {
        max(0, Int(distanceMetres)) + coinPoints * dots
    }
}

// MARK: - Course model

/// A building's silhouette in the scene (variety upgrade,
/// 2026-12-04). Assigned deterministically by the course seed
/// (one randBelow(5) roll per building; building 0 is always
/// plain). VISUAL ONLY: the roof line, the spike placement and
/// the physics never read the kind — the furniture is drawn
/// behind the runner's plane, set on the roof, and carries no
/// hitbox; the only obstacles in the game remain the spikes.
enum RooftopBuildingKind: Equatable {
    case plain
    case waterTower
    case antenna
    case acUnit
    case billboard
}

struct RooftopBuilding: Equatable {
    let index: Int
    /// Left edge, metres from the course origin.
    let startX: Double
    let width: Double
    /// Roof height (the y the runner stands on), metres.
    let roofY: Double
    /// Spike cluster offset from the building's left edge, and
    /// its width — nil when the roof carries no spikes. Never on
    /// building 0, and always >= 2.5 m clear of both roof edges.
    let spikeOffset: Double?
    let spikeWidth: Double
    /// The building's silhouette (scenery only — see the kind).
    let kind: RooftopBuildingKind

    var endX: Double { startX + width }
    var spikeRange: ClosedRange<Double>? {
        guard let spikeOffset else { return nil }
        return (startX + spikeOffset)...(startX + spikeOffset + spikeWidth)
    }
    func contains(x: Double) -> Bool { x >= startX && x <= endX }
}

/// One tread of a stair run between two buildings (variety
/// upgrade, 2026-12-04). A stair transition replaces the plain
/// gap+step with gap -> 2...3 contiguous treads -> gap: each
/// tread rises (or drops) 0.4...0.8 m from the previous surface,
/// so the chained total (up to 2.4 m) can exceed the single-step
/// cap while every individual rise stays inside it. Treads are
/// landable surfaces (see RooftopCourse.surface) but never carry
/// spikes or coins.
struct RooftopStep: Equatable {
    /// Left edge, metres from the course origin.
    let startX: Double
    let width: Double
    /// Tread height (the y the runner stands on), metres.
    let roofY: Double
    /// The lower roof of the transition the stair belongs to —
    /// the scene fills the tread block down to this y, giving
    /// the staircase its solid silhouette. Drawing only.
    let baseY: Double

    var endX: Double { startX + width }
    func contains(x: Double) -> Bool { x >= startX && x <= endX }
}

/// A landable surface under a point: a building's roof (with
/// its spike range, if any) or a stair tread (never spiked).
/// The engine runs on surfaces, so stairs need no physics of
/// their own — landing, snapping and walking off an edge all
/// behave exactly as they do on a roof.
struct RooftopSurface: Equatable {
    let roofY: Double
    let spikeRange: ClosedRange<Double>?
}

struct RooftopCoin: Equatable {
    let index: Int
    let x: Double
    let y: Double
    /// Bonus coins are drawn dotted gold; same 25 pts.
    let isBonus: Bool
}

struct RooftopCourse: Equatable {
    let buildings: [RooftopBuilding]
    let coins: [RooftopCoin]
    /// Every stair tread in the course, in course order
    /// (empty when a course rolled no stairs).
    let steps: [RooftopStep]

    /// The building whose roof is under `x`, if any (nil = a gap).
    func building(atX x: Double) -> RooftopBuilding? {
        buildings.first { $0.contains(x: x) }
    }

    /// The stair tread under `x`, if any.
    func step(atX x: Double) -> RooftopStep? {
        steps.first { $0.contains(x: x) }
    }

    /// The landable surface under `x`, if any (nil = a gap).
    /// Buildings and treads never overlap in x — a tread stands
    /// strictly inside the gap between its two buildings.
    func surface(atX x: Double) -> RooftopSurface? {
        if let building = building(atX: x) {
            return RooftopSurface(roofY: building.roofY, spikeRange: building.spikeRange)
        }
        if let step = step(atX: x) {
            return RooftopSurface(roofY: step.roofY, spikeRange: nil)
        }
        return nil
    }
}

// MARK: - Seeded course generator

enum RooftopCourseGenerator {
    static let buildingCount = 40

    /// The classic date-course settings — the widest ranges the
    /// generator ever runs. Bank level 15's spec equals these;
    /// no level exceeds them (ArcadeLevels.rooftopLevel).
    static let classicGapRoll = 25
    static let classicStepHalf = 15
    static let classicSpikeThreshold = 4
    static let classicStairThreshold = 3

    /// Stair geometry bounds (generator v2): a tread rises or
    /// drops 0.4...0.8 m — the cap below is under EVERY level's
    /// step cap (the tightest is level 1's 0.9 m), which is what
    /// makes every tread individually provably climbable — and
    /// a tread is 2.2...3.0 m wide, wide enough to land on out
    /// of the gap jump in front of it (the bed's bot proves it).
    static let maxStairRise: Double = 0.8

    static func course(dayNumber: Int) -> RooftopCourse {
        course(seed: dayNumber, gapRoll: classicGapRoll,
               stepHalf: classicStepHalf, spikeThreshold: classicSpikeThreshold,
               stairThreshold: classicStairThreshold)
    }

    /// A bank level's course (ArcadeLevels): the level's fixed
    /// seed and its ramped ranges through the same core.
    static func course(level: Int) -> RooftopCourse {
        let spec = ArcadeLevels.rooftopLevel(level)
        return course(seed: spec.seed, gapRoll: spec.gapRoll,
                      stepHalf: spec.stepHalf, spikeThreshold: spec.spikeThreshold,
                      stairThreshold: spec.stairThreshold)
    }

    /// The generator core. Geometry is rolled in integer TENTHS
    /// (so Swift and the Python reference agree exactly on the
    /// rolls), then placed as Doubles — with one correction:
    ///
    /// THE ULP CLAMP (CI epsilon failure, universes push
    /// 8603d7d): the model derives a gap by SUBTRACTING Doubles
    /// (next.startX - prev.endX), and that subtraction can land
    /// an ulp outside the generated range — the unit tests
    /// caught gaps of 5.400000000000006 and 2.999999999999943
    /// against the strict [3.0, 5.4] invariant. So after
    /// placing each SURFACE (building or stair tread) the
    /// generator recomputes the DERIVED gap and rise from the
    /// model's own Doubles (prevEndX / prevRoofY below, which
    /// track the previously placed surface) and nudges startX /
    /// roofY by ulps (nextUp / nextDown) until both hold
    /// EXACTLY. The nudges are ~1e-13 m — physics and scoring
    /// never see them, and the coins are placed from the
    /// integer tenths regardless — the invariants hold by
    /// construction, not by tolerance. The stress bed mirrors
    /// the clamp.
    static func course(seed: Int, gapRoll: Int, stepHalf: Int,
                       spikeThreshold: Int, stairThreshold: Int) -> RooftopCourse {
        var state: UInt32 = UInt32(truncatingIfNeeded: seed)
        func randBelow(_ n: Int) -> Int {
            state = state &* 1664525 &+ 1013904223
            return Int(state % UInt32(n))
        }

        var buildings: [RooftopBuilding] = []
        var coins: [RooftopCoin] = []
        var steps: [RooftopStep] = []
        // Building 0: the safe start — wide, mid-height, plain,
        // no spikes.
        var prevEndT = 180            // tenths: start 0 + width 18.0
        var prevRoofT = 80            // tenths: roofY 8.0
        buildings.append(RooftopBuilding(index: 0, startX: 0, width: 18.0,
                                         roofY: 8.0, spikeOffset: nil, spikeWidth: 0,
                                         kind: .plain))
        // The model's own Doubles for the previously placed
        // SURFACE (the previous building, or the last tread of
        // a stair run while a transition is being placed) —
        // the clamp derives gaps/rises exactly as the model
        // (and the unit-test invariants) compute them.
        var prevEndX = 18.0           // building 0's startX + width
        var prevRoofY = 8.0           // building 0's roofY
        let maxGap = Double(30 + gapRoll - 1) / 10.0
        let maxStep = Double(stepHalf) / 10.0

        /// THE ULP CLAMP for one placed segment (see the core's
        /// doc comment): nudges a placed startX by ulps until
        /// its derived gap from `fromEndX` lies in [3.0, maxGap]
        /// EXACTLY.
        func clampedStartX(_ startX: Double, fromEndX: Double) -> Double {
            var startX = startX
            let derivedGap = startX - fromEndX
            if derivedGap < 3.0 {
                startX = fromEndX + 3.0
                while startX - fromEndX < 3.0 { startX = startX.nextUp }
            } else if derivedGap > maxGap {
                startX = fromEndX + maxGap
                while startX - fromEndX > maxGap { startX = startX.nextDown }
            }
            return startX
        }

        /// THE ULP CLAMP for one placed rise: nudges a placed
        /// roofY by ulps until its derived rise from `fromRoofY`
        /// is within `cap` EXACTLY.
        func clampedRoofY(_ roofY: Double, fromRoofY: Double, cap: Double) -> Double {
            var roofY = roofY
            while abs(roofY - fromRoofY) > cap {
                roofY = roofY > fromRoofY ? roofY.nextDown : roofY.nextUp
            }
            return roofY
        }

        for i in 1..<buildingCount {
            // 1. The building's kind (scenery only).
            let kind: RooftopBuildingKind
            switch randBelow(5) {
            case 1: kind = .waterTower
            case 2: kind = .antenna
            case 3: kind = .acUnit
            case 4: kind = .billboard
            default: kind = .plain
            }

            // 2. Elevation: a stair candidate rolls its whole
            // staircase up front; it stands iff the final roof
            // stays inside 4.0...14.0 m, else the transition
            // falls back to a plain step below.
            var isStair = false
            var stairSign = 1
            var treadRisesT: [Int] = []
            var treadWidthsT: [Int] = []
            var finalRoofT = prevRoofT
            if randBelow(10) < stairThreshold {
                let up = randBelow(2) == 0
                let treadCount = 2 + randBelow(2)
                var rises: [Int] = []
                var widths: [Int] = []
                for _ in 0..<treadCount {
                    rises.append(4 + randBelow(5))     // 0.4...0.8 m
                    widths.append(22 + randBelow(9))   // 2.2...3.0 m
                }
                let target = up ? prevRoofT + rises.reduce(0, +)
                                : prevRoofT - rises.reduce(0, +)
                if (40...140).contains(target) {
                    isStair = true
                    stairSign = up ? 1 : -1
                    treadRisesT = rises
                    treadWidthsT = widths
                    finalRoofT = target
                }
            }

            // 3. Gaps and this building's roof (integer tenths).
            let gap1T = 30 + randBelow(gapRoll)
            let gap2T = isStair ? 30 + randBelow(gapRoll) : 0
            let roofT = isStair ? finalRoofT
                : min(140, max(40, prevRoofT + randBelow(2 * stepHalf + 1) - stepHalf))
            let treadSpanT = treadWidthsT.reduce(0, +)
            let startT = prevEndT + gap1T + treadSpanT + gap2T

            // 4. Width: the band roll — short / classic / long.
            let bandRoll = randBelow(100)
            let widthT: Int
            if bandRoll < 25 {
                widthT = 50 + randBelow(31)            // 5.0...8.0 m
            } else if bandRoll < 75 {
                widthT = 90 + randBelow(71)            // 9.0...16.0 m
            } else {
                widthT = 170 + randBelow(51)           // 17.0...22.0 m
            }

            // 5. Spikes — never on a roof too short to hold one
            // with the guaranteed 2.5 m clearances (width < 9.0).
            var spikeOffset: Double? = nil
            var spikeWidth: Double = 0
            if randBelow(10) < spikeThreshold && widthT >= 90 {
                let spikeWidthT = 9 + randBelow(7)
                let maxOffsetT = widthT - spikeWidthT - 50
                let spikeOffsetT = 25 + randBelow(maxOffsetT - 25 + 1)
                spikeOffset = Double(spikeOffsetT) / 10.0
                spikeWidth = Double(spikeWidthT) / 10.0
            }

            // 6. Place the stair treads, segment by segment,
            // each clamped against the previously placed
            // surface. Tread 1 is placed from its tenths and
            // gap-clamped like a building; every later tread
            // starts EXACTLY at the previous tread's end
            // (contiguous — the derived gap is 0 by
            // construction); every tread's rise is clamped to
            // the 0.8 m tread cap.
            var firstTreadRoofT = roofT
            if isStair {
                let baseY = Double(min(prevRoofT, finalRoofT)) / 10.0
                var treadStartT = prevEndT + gap1T
                var cumRiseT = 0
                for j in 0..<treadWidthsT.count {
                    cumRiseT += treadRisesT[j]
                    let treadRoofT = prevRoofT + stairSign * cumRiseT
                    if j == 0 { firstTreadRoofT = treadRoofT }
                    var treadStartX = Double(treadStartT) / 10.0
                    if j == 0 {
                        treadStartX = clampedStartX(treadStartX, fromEndX: prevEndX)
                    } else {
                        treadStartX = prevEndX   // contiguous, exactly
                    }
                    let treadRoofY = clampedRoofY(Double(treadRoofT) / 10.0,
                                                  fromRoofY: prevRoofY,
                                                  cap: maxStairRise)
                    let tread = RooftopStep(startX: treadStartX,
                                            width: Double(treadWidthsT[j]) / 10.0,
                                            roofY: treadRoofY,
                                            baseY: baseY)
                    steps.append(tread)
                    prevEndX = tread.startX + tread.width
                    prevRoofY = tread.roofY
                    treadStartT += treadWidthsT[j]
                }
            }

            // 7. Place the building: its gap is measured from
            // the last placed surface (the previous building, or
            // the staircase's last tread), and its rise is
            // clamped to the step cap — or, off a staircase, to
            // the tread cap, since the hop from the last tread
            // is one of the stair's chained rises.
            var startX = Double(startT) / 10.0
            startX = clampedStartX(startX, fromEndX: prevEndX)
            let roofY = clampedRoofY(Double(roofT) / 10.0, fromRoofY: prevRoofY,
                                     cap: isStair ? maxStairRise : maxStep)

            let building = RooftopBuilding(index: i,
                                           startX: startX,
                                           width: Double(widthT) / 10.0,
                                           roofY: roofY,
                                           spikeOffset: spikeOffset,
                                           spikeWidth: spikeWidth,
                                           kind: kind)
            buildings.append(building)
            prevEndX = building.startX + building.width
            prevRoofY = building.roofY

            // Coins arc over the FIRST gap of the transition
            // (between the previous building's end and this
            // building's start — or, for a stair, the first
            // tread's start: the leap onto the staircase).
            let coinCount = 3 + randBelow(3)
            let gapStart = Double(prevEndT) / 10.0
            let gapWidth = Double(gap1T) / 10.0
            let arcBase = max(Double(prevRoofT), Double(firstTreadRoofT)) / 10.0
            for k in 0..<coinCount {
                let frac = Double(k + 1) / Double(coinCount + 1)
                let coinIndex = coins.count
                coins.append(RooftopCoin(
                    index: coinIndex,
                    x: gapStart + frac * gapWidth,
                    y: arcBase + 1.2 + sin(.pi * frac) * 1.6,
                    isBonus: coinIndex % 6 == 5))
            }

            prevEndT = startT + widthT
            prevRoofT = roofT
        }
        return RooftopCourse(buildings: buildings, coins: coins, steps: steps)
    }

    static func course(for date: Date) -> RooftopCourse {
        course(dayNumber: DailyWordProvider.dayNumber(for: date))
    }
}

// MARK: - Run result & progress store

/// A completed run: everything about it is recomputed from these
/// three numbers via RooftopScoring, one source of truth (the
/// Seven Skies flight pattern).
struct RooftopRun: Codable, Equatable {
    var distanceMetres: Double
    var dots: Int
    /// How the run ended: "spike" or "fall".
    var endCause: String

    var score: Int { RooftopScoring.score(distanceMetres: distanceMetres, dots: dots) }
    var won: Bool { score >= RooftopScoring.winThreshold }
}

/// Per-date Rooftop Runner recordings, keyed
/// "rooftoprunner.<yyyy-MM-dd>" inside the per-account namespace
/// (same pattern as Seven Skies). The stored run is the day's
/// BEST recorded run: 3 runs a day, each claimed at its start
/// (ArcadeAttemptStore's hard cap), and a recorded run replaces
/// the stored one only when it scores higher (the user's
/// order, 2026-12-04).
enum RooftopRunnerProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).rooftoprunner.\(GameCalendar.key(for: date))"
    }

    static func load(date: Date) -> RooftopRun? {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let run = try? JSONDecoder().decode(RooftopRun.self, from: data)
        else { return nil }
        return run
    }

    static func hasRecordedRun(date: Date) -> Bool { load(date: date) != nil }

    private static func save(_ run: RooftopRun, date: Date) {
        if let data = try? JSONEncoder().encode(run) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }

    /// Records a completed run in the slot it claimed at its
    /// start (`attempt`, from ArcadeAttemptStore.claimAttempt
    /// — the hard cap means a run only ever completes with a
    /// slot in hand, so every completed run is recorded); the
    /// run is stored when it is the day's first recorded run or
    /// it beats the stored best.
    @discardableResult
    static func record(_ run: RooftopRun, date: Date, attempt: Int) -> ArcadeRecordOutcome {
        let existing = load(date: date)
        let setBest = existing.map { run.score > $0.score } ?? false
        if existing == nil || setBest { save(run, date: date) }
        return .recorded(attempt: attempt, setDailyBest: setBest)
    }

    /// The personal best: the highest score among ALL recorded
    /// (best-of-date) runs in this account's store. Recomputed
    /// from the stored runs, so it can never drift from the
    /// recordings it summarises. The per-date keys end in the
    /// date itself; the "….recorded.<date>" once-only history
    /// flags share the prefix but their suffix is not a bare
    /// date, so they are skipped.
    static func personalBest() -> Int {
        let prefix = "acct.\(AuthManager.currentStorageKey).rooftoprunner."
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var best = 0
        for storedKey in UserDefaults.standard.dictionaryRepresentation().keys {
            guard storedKey.hasPrefix(prefix) else { continue }
            let suffix = String(storedKey.dropFirst(prefix.count))
            guard suffix.count == 10, let date = f.date(from: suffix),
                  let run = load(date: date) else { continue }
            best = max(best, run.score)
        }
        return best
    }
}

// MARK: - Run engine

/// Runs one run: a 60 fps timer advances the physics in fixed
/// steps of dt. The physics core (tick(dt:)) is pure Foundation —
/// no SwiftUI — so it is directly testable, and the Python stress
/// bed mirrors it step for step:
///   1. x advances at runSpeed;
///   2. if airborne, vy += gravity * dt, then y += vy * dt;
///   3. coins within coinRadius of the runner's centre collect;
///   4. spikes kill (feet within spikeHeight of a spiked roof
///      while over the spike range), a falling runner lands when
///      it crosses a roof from above, walking off an edge starts
///      a fall with the first jump spent, and y < fallDeathY is
///      a fatal fall.
final class RooftopRunnerEngine: ObservableObject {
    let course: RooftopCourse
    @Published private(set) var runnerX: Double = RooftopPhysics.startX
    @Published private(set) var runnerY: Double = 8.0   // building 0's roof
    @Published private(set) var velocityY: Double = 0
    @Published private(set) var grounded = true
    @Published private(set) var jumpsUsed = 0
    @Published private(set) var collectedCoins: Set<Int> = []
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var finished = false
    @Published private(set) var endCause: String? = nil

    private var timer: Timer?
    private var lastTick: Date?
    var onFinish: ((RooftopRun) -> Void)?

    init(course: RooftopCourse) {
        self.course = course
        runnerY = course.buildings.first?.roofY ?? 8.0
    }

    var distanceMetres: Double { max(0, runnerX - RooftopPhysics.startX) }
    var dots: Int { collectedCoins.count }
    var score: Int { RooftopScoring.score(distanceMetres: distanceMetres, dots: dots) }

    /// One tap: jump from the ground, double jump mid-air, and
    /// nothing once both jumps are spent.
    func jump() {
        guard !finished else { return }
        if grounded {
            velocityY = RooftopPhysics.jumpVelocity
            grounded = false
            jumpsUsed = 1
        } else if jumpsUsed < RooftopPhysics.maxJumps {
            velocityY = RooftopPhysics.doubleJumpVelocity
            jumpsUsed = RooftopPhysics.maxJumps
        }
    }

    func start() {
        guard timer == nil, !finished else { return }
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Date()
            let dt = min(now.timeIntervalSince(lastTick ?? now), 0.1)
            lastTick = now
            self.tick(dt: dt)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// One physics step — the testable core (see the type comment
    /// for the step order the stress bed mirrors).
    func tick(dt: Double) {
        guard !finished, dt > 0 else { return }
        elapsed += dt
        let previousY = runnerY
        runnerX += RooftopPhysics.runSpeed * dt

        if !grounded {
            velocityY += RooftopPhysics.gravity * dt
            runnerY += velocityY * dt
        }

        // Coins: flying through one collects it.
        let centreY = runnerY + RooftopPhysics.runnerCentreHeight
        for coin in course.coins where !collectedCoins.contains(coin.index) {
            let dx = coin.x - runnerX
            guard abs(dx) <= RooftopPhysics.coinRadius else { continue }
            let dy = coin.y - centreY
            if dx * dx + dy * dy <= RooftopPhysics.coinRadius * RooftopPhysics.coinRadius {
                collectedCoins.insert(coin.index)
            }
        }

        if let surface = course.surface(atX: runnerX) {
            // Spikes: feet inside the spike band over the spike
            // range ends the run — running into them on the roof
            // or dropping onto them alike. (Stair treads are
            // surfaces with no spike range: they land and snap
            // exactly like a roof, which is all a staircase
            // needs — climbing one is grounded running over a
            // chain of small surfaces.)
            if let range = surface.spikeRange, range.contains(runnerX),
               runnerY - surface.roofY < RooftopPhysics.spikeHeight,
               runnerY - surface.roofY >= -0.5 {
                finish(cause: "spike")
                return
            }
            if grounded {
                runnerY = surface.roofY
            } else if velocityY <= 0, previousY >= surface.roofY, runnerY <= surface.roofY {
                // Landing: crossed this surface from above this step.
                runnerY = surface.roofY
                velocityY = 0
                grounded = true
                jumpsUsed = 0
            }
        } else if grounded {
            // Ran off a roof edge: the fall begins, and leaving
            // the ground spends the first jump — one air jump
            // (the double jump) remains.
            grounded = false
            velocityY = 0
            jumpsUsed = 1
        }

        if runnerY < RooftopPhysics.fallDeathY {
            finish(cause: "fall")
        }
    }

    private func finish(cause: String) {
        guard !finished else { return }
        finished = true
        endCause = cause
        stop()
        onFinish?(RooftopRun(distanceMetres: distanceMetres,
                             dots: dots, endCause: cause))
    }
}

// MARK: - View

struct RooftopRunnerView: View {
    @Binding var selectedDate: Date

    @State private var recorded: RooftopRun? = nil
    @State private var lastRun: RooftopRun? = nil
    @State private var lastRunSetBest = false
    /// The 3-plays-a-day HARD CAP (2026-12-04): the slot the
    /// last run took, whether it set a new daily best, and how
    /// many of the shown date's slots are used — the briefing
    /// and results status lines read from these.
    @State private var lastRunAttempt: Int? = nil
    @State private var lastRunSetDailyBest = false
    @State private var attemptsUsedToday = 0
    @State private var personalBest = 0
    @State private var engine: RooftopRunnerEngine? = nil
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft
    /// Level banks (2026-12-04): the level the NEXT run will
    /// run, peeked from the per-account rotation (peeking never
    /// consumes; the draw happens when a run completes).
    @State private var dealtLevel: Int = 1

    private var course: RooftopCourse { RooftopCourseGenerator.course(level: dealtLevel) }
    private var running: Bool { engine != nil && !(engine?.finished ?? true) }

    /// The play status for the shown date (3 plays a day, hard
    /// cap, the day's best is the score — the user's orders,
    /// 2026-12-04): which play comes next, or that the day's
    /// plays are used up and nothing more can start today.
    private var attemptsStatusText: String {
        if playsExhausted {
            return "\(ArcadeAttemptStore.maxRecordedPerDay) OF \(ArcadeAttemptStore.maxRecordedPerDay) PLAYS USED — COME BACK TOMORROW"
        }
        return "PLAY \(attemptsUsedToday + 1) OF \(ArcadeAttemptStore.maxRecordedPerDay) COUNTS — BEST OF THE DAY IS YOUR SCORE"
    }

    /// The hard cap state: all 3 of the shown date's plays are
    /// used — no run can start again on this date.
    private var playsExhausted: Bool {
        attemptsUsedToday >= ArcadeAttemptStore.maxRecordedPerDay
    }

    /// The used-up block shown where the results screen's Run
    /// Again control would be when the day's plays are
    /// exhausted: the count, and the only way back — tomorrow.
    private var playsUsedUpView: some View {
        VStack(spacing: 4) {
            Text("\(ArcadeAttemptStore.maxRecordedPerDay) OF \(ArcadeAttemptStore.maxRecordedPerDay) PLAYS USED")
                .font(AppTheme.mono(12, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.75))
            Text("COME BACK TOMORROW")
                .font(AppTheme.mono(12, weight: .bold))
                .foregroundStyle(AppTheme.red)
        }
        .multilineTextAlignment(.center)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Layer 1: the full-bleed skyline, in EVERY state —
            // the live scene while a run is on, a still of
            // today's course behind the briefing / results /
            // lock. No box, no border, no side padding.
            sceneLayer

            // Layer 2: the chrome column — the shared date
            // pager, the free-games countdown, and the state
            // content, floating over the scene. Only its real
            // controls are hit-testable, so during a run a tap
            // anywhere else falls through to the scene and
            // jumps (the pager keeps its own taps).
            VStack(spacing: 12) {
                DatePagerView(selectedDate: $selectedDate)

                if canPlay && PremiumAccess.showCountdownWarning {
                    FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
                }

                if !canPlay {
                    Spacer(minLength: 0)
                    ProLockView(gameTitle: "Rooftop Runner") {
                        refreshAccess()
                    }
                    .padding(.horizontal)
                    Spacer(minLength: 0)
                } else if let engine, !engine.finished {
                    RooftopHUDView(engine: engine, personalBest: personalBest, level: dealtLevel)
                } else if let run = lastRun ?? recorded {
                    resultsView(run: run)
                } else {
                    briefingView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { loadDay() }
        .onChange(of: selectedDate) { _, _ in loadDay() }
        .onDisappear { engine?.stop() }
    }

    /// The scene layer: the live run canvas (observing the
    /// engine, tap = jump) or the still backdrop of the dealt
    /// level's course in the non-running states.
    @ViewBuilder
    private var sceneLayer: some View {
        if let engine, !engine.finished {
            RooftopCanvasView(engine: engine)
        } else {
            RooftopBackdropView(course: course)
        }
    }

    private var briefingView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            MicroLabel(text: "Rooftop Runner")
            Text("One tap to jump, tap again mid-air to double jump. Leap the gaps, fly through the red dots (+25 each), and never land on the spikes. Every metre is a point — how far can you run this skyline?")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            if personalBest > 0 {
                Text("Your best run: \(personalBest) pts")
                    .font(.headline)
                    .foregroundStyle(Color.white)
            }
            Text("LEVEL \(dealtLevel) — a new course every run")
                .font(AppTheme.mono(11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.6))
            Text(attemptsStatusText)
                .font(AppTheme.mono(11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.6))
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 4) {
                legendRow("Distance", "1 pt per metre")
                legendRow("Red dot", "+\(RooftopScoring.coinPoints) pts")
                legendRow("Win bar", "\(RooftopScoring.winThreshold) pts")
            }
            .padding(12)
            .dottedSurface(cornerRadius: 14)
            if !playsExhausted {
                Button {
                    startRun()
                } label: {
                    Text("Run")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(RedButtonStyle())
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private func legendRow(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).font(.caption.bold())
            Spacer()
            Text(value).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func resultsView(run: RooftopRun) -> some View {
        let best = max(personalBest, run.score)
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            MicroLabel(text: run.endCause == "spike" ? "Run ended · Spikes" : "Run ended · Fell")
            VStack(spacing: 6) {
                Text("Score")
                    .font(AppTheme.mono(13, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(Color.white.opacity(0.6))
                Text("\(run.score) pts")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.white)
            }
            Text("Dots: \(run.dots) · Distance: \(Int(run.distanceMetres)) m")
                .font(.headline)
                .foregroundStyle(Color.white)
            Text("Best: \(best) pts" + (lastRun != nil && lastRunSetBest ? " — new personal best! 🎉" : ""))
                .font(.headline)
                .foregroundStyle(Color.white)
            if lastRun != nil, let attempt = lastRunAttempt {
                Text("PLAY \(attempt) OF \(ArcadeAttemptStore.maxRecordedPerDay) — RECORDED")
                    .font(AppTheme.mono(12, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.75))
                if lastRunSetDailyBest {
                    Text("NEW DAILY BEST")
                        .font(AppTheme.mono(12, weight: .bold))
                        .foregroundStyle(AppTheme.red)
                }
            }
            if playsExhausted {
                playsUsedUpView
            } else {
                Button {
                    startRun()
                } label: {
                    Text("Run Again")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(RedButtonStyle())
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    // MARK: - Flow

    private func loadDay() {
        engine?.stop()
        engine = nil
        lastRun = nil
        lastRunSetBest = false
        lastRunAttempt = nil
        lastRunSetDailyBest = false
        recorded = RooftopRunnerProgress.load(date: selectedDate)
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .rooftopRunner, date: selectedDate, hasRecord: recorded != nil)
        personalBest = RooftopRunnerProgress.personalBest()
        dealtLevel = ArcadeLevelStore.currentLevel(for: .rooftopRunner)
        refreshAccess()
    }

    private func startRun() {
        // THE HARD CAP GATE (the user's order, 2026-12-04): a
        // run may only BEGIN by claiming one of the day's 3
        // recorded slots — the claim IS the start permission,
        // taken before any engine exists. A refused claim (all
        // 3 used) starts nothing: the screen stays on the
        // briefing / results in their used-up state. There is
        // no unrecorded run.
        guard let attempt = ArcadeAttemptStore.claimAttempt(
            game: .rooftopRunner, date: selectedDate, hasRecord: recorded != nil)
        else {
            attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
                game: .rooftopRunner, date: selectedDate, hasRecord: recorded != nil)
            return
        }
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .rooftopRunner, date: selectedDate, hasRecord: recorded != nil)
        let eng = RooftopRunnerEngine(course: course)
        eng.onFinish = { run in
            finishRun(run, attempt: attempt)
        }
        engine = eng
        eng.start()
    }

    private func finishRun(_ run: RooftopRun, attempt: Int) {
        let previousBest = personalBest
        let outcome = RooftopRunnerProgress.record(run, date: selectedDate, attempt: attempt)
        lastRunSetBest = false
        lastRunSetDailyBest = false
        switch outcome {
        case .recorded(let attempt, let setDailyBest):
            lastRunAttempt = attempt
            lastRunSetDailyBest = setDailyBest
            // A recorded run is real play: it counts this
            // game+date toward the shared 20 free games — ONCE:
            // recordPlayed is idempotent per game+date, so
            // recorded runs 2 and 3 never recount.
            PremiumAccess.recordPlayed(game: .rooftopRunner, date: selectedDate)
            recorded = RooftopRunnerProgress.load(date: selectedDate)
            // History carries ONE row per game per day, holding
            // the day's best: written for the first recorded
            // run, rewritten whenever a recorded run sets a new
            // daily best (the run passed IS that best).
            if attempt == 1 || setDailyBest {
                recordHistory(run)
            }
            // Personal best: refresh from the store (this run
            // included); a new best earns its own history row.
            personalBest = RooftopRunnerProgress.personalBest()
            if run.score > previousBest {
                lastRunSetBest = true
                GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                                   game: "Rooftop Runner",
                                   detail: "New personal best — \(run.score) pts",
                                   won: true)
            }
            ReminderScheduler.cancelRemainingToday(for: .rooftopRunner)
        }
        lastRun = run
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .rooftopRunner, date: selectedDate, hasRecord: recorded != nil)
        // EVERY completed run draws the next level from the
        // rotation (the user's order: a new one every time, not
        // the same course always).
        ArcadeLevelStore.drawNext(for: .rooftopRunner)
        dealtLevel = ArcadeLevelStore.currentLevel(for: .rooftopRunner)
        DailyStatusStore.refresh()
        refreshAccess()
    }

    /// The day's history row: ONE entry per game per day,
    /// carrying the day's best run. Called for the first
    /// recorded run and again whenever a recorded run sets a
    /// new daily best — GameHistory.record replaces the same
    /// (date, game) entry, so the row always shows the best.
    /// The "rooftoprunner.recorded.<date>" flag is set on the
    /// way through (the free-games migration reads those flags
    /// as proof of play).
    private func recordHistory(_ run: RooftopRun) {
        let key = "acct.\(AuthManager.currentStorageKey).rooftoprunner.recorded.\(GameCalendar.key(for: selectedDate))"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
        }
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Rooftop Runner",
                           detail: "Run \(run.score) pts · \(run.dots) dots · \(Int(run.distanceMetres)) m",
                           won: run.won)
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .rooftopRunner, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}

// MARK: - Live run scene (full-bleed)

/// The live run scene. A separate view that OBSERVES the engine
/// (@ObservedObject) so every physics tick re-renders the canvas —
/// the Seven Skies flight-view lesson. The canvas is FULL-BLEED:
/// it fills the tab's whole frame (the GeometryReader's size,
/// which is also the tap layer's hit area — a tap anywhere in
/// the game area jumps, tap mid-air = double jump), and it
/// PAINTS on an oversized, offset canvas whose overflow covers
/// the scaffold's inset zones above and below the frame (under
/// the status bar, behind the bottom bar) wherever the tab
/// container lets it show. All gameplay anchoring is computed
/// in the tab frame's coordinates (see drawRooftopScene), so
/// the picture is the same whether or not the overflow paints.
struct RooftopCanvasView: View {
    @ObservedObject var engine: RooftopRunnerEngine

    var body: some View {
        GeometryReader { geo in
            let topOverflow = geo.frame(in: .global).minY
            Canvas { context, size in
                context.translateBy(x: 0, y: topOverflow)
                drawRooftopScene(&context, canvasSize: size,
                                 topOverflow: topOverflow,
                                 visibleHeight: geo.size.height,
                                 course: engine.course,
                                 runnerX: engine.runnerX,
                                 runnerY: engine.runnerY,
                                 collected: engine.collectedCoins,
                                 elapsed: engine.elapsed,
                                 grounded: engine.grounded)
            }
            .frame(width: geo.size.width,
                   height: geo.size.height + topOverflow + 220)
            .offset(y: -topOverflow)
        }
        .contentShape(Rectangle())
        .onTapGesture { engine.jump() }
    }
}

/// The still skyline behind the briefing / results / lock
/// states: today's course at the start line, the runner standing
/// on the first roof — the same full-bleed painting as the live
/// scene, with no gesture (the state's own buttons take the taps).
struct RooftopBackdropView: View {
    let course: RooftopCourse

    var body: some View {
        GeometryReader { geo in
            let topOverflow = geo.frame(in: .global).minY
            Canvas { context, size in
                context.translateBy(x: 0, y: topOverflow)
                drawRooftopScene(&context, canvasSize: size,
                                 topOverflow: topOverflow,
                                 visibleHeight: geo.size.height,
                                 course: course,
                                 runnerX: RooftopPhysics.startX,
                                 runnerY: course.buildings.first?.roofY ?? 8.0,
                                 collected: [],
                                 elapsed: 0,
                                 grounded: true)
            }
            .frame(width: geo.size.width,
                   height: geo.size.height + topOverflow + 220)
            .offset(y: -topOverflow)
        }
    }
}

/// The run-state chrome that must tick with the engine: the
/// SCORE / DOTS / BEST chips under the pager, and the steer hint
/// floating at the bottom of the scene. Observes the engine
/// itself (the parent holds it unobserved in @State, so the
/// chips would otherwise freeze on the first frame). Neither
/// element takes a gesture — taps fall through to the scene.
struct RooftopHUDView: View {
    @ObservedObject var engine: RooftopRunnerEngine
    let personalBest: Int
    /// The bank level being run (level banks, 2026-12-04),
    /// shown as a HUD chip like every other readout.
    let level: Int

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                hudChip("SCORE \(engine.score)")
                hudChip("DOTS \(engine.dots)")
                hudChip("LEVEL \(level)")
                Spacer()
                hudChip("BEST \(max(personalBest, engine.score))")
            }
            Spacer(minLength: 0)
            Text("Tap anywhere to jump — tap again mid-air to double jump")
                .font(AppTheme.mono(11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.55))
        }
        .padding(.horizontal)
    }

    private func hudChip(_ text: String) -> some View {
        Text(text)
            .font(AppTheme.mono(13, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.55), in: Capsule())
            .overlay(
                Capsule().strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
            )
    }
}

// MARK: - Scene drawing (Dot Matrix: true black, mono scene, one red)

/// Paints the skyline. Coordinates: the caller has translated
/// the context so that (0, 0) is the TAB FRAME's top-left and
/// `visibleHeight` is the tab frame's height; the canvas itself
/// may extend `topOverflow` above that origin and 220pt below
/// the frame's bottom (the overflow zones the scaffold's chrome
/// floats over). The rooftops anchor toward the BOTTOM of the
/// visible frame — a mid-height roof (8 m) sits at 74% of the
/// visible height, so the taller full-screen scene is mostly
/// sky above the roofs, and the buildings run off the bottom
/// of the canvas, through the overflow, exactly as they ran
/// off the bottom of the old box — only the placement and the
/// canvas size changed; the world-to-screen scale (16 pt/m),
/// the camera and every drawn shape are the old scene's.
private func drawRooftopScene(_ context: inout GraphicsContext,
                              canvasSize: CGSize,
                              topOverflow: CGFloat,
                              visibleHeight: CGFloat,
                              course: RooftopCourse,
                              runnerX: Double, runnerY: Double,
                              collected: Set<Int>,
                              elapsed: Double, grounded: Bool) {
    /// Pixels per metre in the scene.
    let scale: CGFloat = 16

    // True black ground, wall to wall across the whole canvas
    // (in translated coordinates the canvas spans
    // -topOverflow ..< canvasSize.height - topOverflow).
    context.fill(Path(CGRect(x: 0, y: -topOverflow,
                             width: canvasSize.width, height: canvasSize.height)),
                 with: .color(AppTheme.background))

    // Camera: the runner rides at 30% of the width; the
    // vertical anchor puts a mid-height roof at 74% of the
    // VISIBLE height, so higher roofs rise into the sky and
    // the buildings fall away below the frame.
    let cameraX = runnerX - Double(canvasSize.width * 0.30) / Double(scale)
    let groundScreenY = visibleHeight * 0.74
    let sceneBottom = visibleHeight + 220
    func screenX(_ worldX: Double) -> CGFloat {
        CGFloat(worldX - cameraX) * scale
    }
    func screenY(_ worldY: Double) -> CGFloat {
        groundScreenY - CGFloat(worldY - 8.0) * scale
    }

    // Buildings: dark filled rects running off the bottom of
    // the scene, a lighter roof edge line, deterministic lit
    // windows, the kind's roof furniture, spikes as light
    // triangles on the roof line.
    for building in course.buildings {
        let left = screenX(building.startX)
        let right = screenX(building.endX)
        guard right >= -20, left <= canvasSize.width + 20 else { continue }
        let roof = screenY(building.roofY)
        let rect = CGRect(x: left, y: roof, width: right - left,
                          height: sceneBottom - roof)
        context.fill(Path(rect), with: .color(Color(white: 0.09)))
        var edge = Path()
        edge.move(to: CGPoint(x: left, y: roof))
        edge.addLine(to: CGPoint(x: right, y: roof))
        context.stroke(edge, with: .color(.white.opacity(0.55)), lineWidth: 2)

        drawRooftopWindows(&context, building: building, left: left, right: right, roof: roof)
        drawRooftopFurniture(&context, building: building, left: left, right: right,
                             roof: roof, scale: scale)

        if let range = building.spikeRange {
            let spikeLeft = screenX(range.lowerBound)
            let spikeRight = screenX(range.upperBound)
            let spikeTop = roof - CGFloat(RooftopPhysics.spikeHeight) * scale
            let teeth = max(1, Int((spikeRight - spikeLeft) / 9))
            for t in 0..<teeth {
                let x0 = spikeLeft + (spikeRight - spikeLeft) * CGFloat(t) / CGFloat(teeth)
                let x1 = spikeLeft + (spikeRight - spikeLeft) * CGFloat(t + 1) / CGFloat(teeth)
                var tooth = Path()
                tooth.move(to: CGPoint(x: x0, y: roof))
                tooth.addLine(to: CGPoint(x: (x0 + x1) / 2, y: spikeTop))
                tooth.addLine(to: CGPoint(x: x1, y: roof))
                tooth.closeSubpath()
                context.fill(tooth, with: .color(.white.opacity(0.85)))
            }
        }
    }

    // Stair treads: solid blocks from each tread's roof down
    // to the transition's lower roof — a contiguous run of them
    // reads as a staircase silhouette between the buildings.
    for step in course.steps {
        let left = screenX(step.startX)
        let right = screenX(step.endX)
        guard right >= -20, left <= canvasSize.width + 20 else { continue }
        let top = screenY(step.roofY)
        let bottom = screenY(step.baseY)
        context.fill(Path(CGRect(x: left, y: top, width: right - left,
                                 height: bottom - top)),
                     with: .color(Color(white: 0.09)))
        var edge = Path()
        edge.move(to: CGPoint(x: left, y: top))
        edge.addLine(to: CGPoint(x: right, y: top))
        context.stroke(edge, with: .color(.white.opacity(0.55)), lineWidth: 2)
    }

    // Coins: red dots; bonus coins dotted gold.
    for coin in course.coins where !collected.contains(coin.index) {
        let cx = screenX(coin.x)
        guard cx >= -20, cx <= canvasSize.width + 20 else { continue }
        let cy = screenY(coin.y)
        let r: CGFloat = coin.isBonus ? 6 : 5
        let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
        if coin.isBonus {
            context.stroke(Path(ellipseIn: rect),
                           with: .color(Color(red: 0.98, green: 0.75, blue: 0.30)),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.01, 4.5]))
        } else {
            context.fill(Path(ellipseIn: rect), with: .color(AppTheme.red))
        }
    }

    drawRooftopRunnerFigure(&context, x: screenX(runnerX), feetY: screenY(runnerY),
                            elapsed: elapsed, grounded: grounded)
}

/// Deterministic lit windows: a fixed hash of (building,
/// column, row) — scenery only, never the course seed, so the
/// seeded course stays bit-identical.
private func drawRooftopWindows(_ context: inout GraphicsContext, building: RooftopBuilding,
                                left: CGFloat, right: CGFloat, roof: CGFloat) {
    let cols = max(1, Int((right - left) / 26))
    for row in 0..<4 {
        for col in 0..<cols {
            var hash = UInt32(truncatingIfNeeded: building.index &* 7919 &+ row &* 131 &+ col &* 17 &+ 13)
            hash = hash &* 1664525 &+ 1013904223
            guard hash % 3 == 0 else { continue }
            let wx = left + 8 + CGFloat(col) * 26
            let wy = roof + 14 + CGFloat(row) * 30
            let rect = CGRect(x: wx, y: wy, width: 9, height: 12)
            context.fill(Path(rect), with: .color(Color(red: 0.98, green: 0.85, blue: 0.45).opacity(0.75)))
        }
    }
}

/// Roof furniture by building kind (variety upgrade,
/// 2026-12-04): each non-plain kind draws its silhouette ON
/// the roof — a water tower on legs, a thin antenna mast with
/// crossbars, a low AC unit, a billboard on posts. Pure
/// scenery: it is painted with the building, behind the
/// runner's plane, and the physics never sees it (the kind
/// carries no hitbox; spikes remain the only obstacle). The
/// perch position is a deterministic hash of the building
/// index — never the course seed — and a roof too narrow for
/// its furniture simply draws without it (its kind is still
/// the rolled one; the silhouette just doesn't fit).
private func drawRooftopFurniture(_ context: inout GraphicsContext, building: RooftopBuilding,
                                  left: CGFloat, right: CGFloat, roof: CGFloat, scale: CGFloat) {
    var hash = UInt32(truncatingIfNeeded: building.index &* 7919 &+ 41)
    hash = hash &* 1664525 &+ 1013904223
    let frac: CGFloat = [0.35, 0.5, 0.65][Int(hash % 3)]
    let cx = left + (right - left) * frac
    let pale = Color.white.opacity(0.5)

    switch building.kind {
    case .plain:
        break
    case .waterTower:
        guard building.width >= 6 else { return }
        let tankW: CGFloat = 2.2 * scale
        let tankH: CGFloat = 1.7 * scale
        let legsH: CGFloat = 0.9 * scale
        let tank = CGRect(x: cx - tankW / 2, y: roof - legsH - tankH,
                          width: tankW, height: tankH)
        context.fill(Path(roundedRect: tank, cornerRadius: 3), with: .color(Color(white: 0.16)))
        context.stroke(Path(roundedRect: tank, cornerRadius: 3), with: .color(pale), lineWidth: 1.5)
        var cone = Path()
        cone.move(to: CGPoint(x: cx - tankW / 2 - 2, y: roof - legsH - tankH))
        cone.addLine(to: CGPoint(x: cx, y: roof - legsH - tankH - 0.7 * scale))
        cone.addLine(to: CGPoint(x: cx + tankW / 2 + 2, y: roof - legsH - tankH))
        cone.closeSubpath()
        context.fill(cone, with: .color(Color(white: 0.22)))
        for dx in [-tankW / 2 + 3, tankW / 2 - 3] {
            var leg = Path()
            leg.move(to: CGPoint(x: cx + dx, y: roof - legsH))
            leg.addLine(to: CGPoint(x: cx + dx, y: roof))
            context.stroke(leg, with: .color(pale), lineWidth: 2.5)
        }
    case .antenna:
        let mastTop = roof - 3.1 * scale
        var mast = Path()
        mast.move(to: CGPoint(x: cx, y: roof))
        mast.addLine(to: CGPoint(x: cx, y: mastTop))
        context.stroke(mast, with: .color(Color.white.opacity(0.6)), lineWidth: 2)
        for (up, half) in [(0.8, 0.9), (1.6, 0.7), (2.4, 0.5)] as [(Double, Double)] {
            var bar = Path()
            bar.move(to: CGPoint(x: cx - CGFloat(half) * scale, y: roof - CGFloat(up) * scale))
            bar.addLine(to: CGPoint(x: cx + CGFloat(half) * scale, y: roof - CGFloat(up) * scale))
            context.stroke(bar, with: .color(Color.white.opacity(0.45)), lineWidth: 1.5)
        }
    case .acUnit:
        guard building.width >= 5 else { return }
        let boxW: CGFloat = 1.9 * scale
        let boxH: CGFloat = 0.7 * scale
        let box = CGRect(x: cx - boxW / 2, y: roof - boxH, width: boxW, height: boxH)
        context.fill(Path(box), with: .color(Color(white: 0.16)))
        context.stroke(Path(box), with: .color(pale), lineWidth: 1.5)
        let fan = CGRect(x: cx - 0.2 * scale, y: roof - boxH + 0.15 * scale,
                         width: 0.4 * scale, height: 0.4 * scale)
        context.stroke(Path(ellipseIn: fan), with: .color(pale), lineWidth: 1.2)
    case .billboard:
        guard building.width >= 7 else { return }
        let panelW = (right - left) * 0.56
        let panelH: CGFloat = 1.7 * scale
        let panelBottom = roof - 1.3 * scale
        let panel = CGRect(x: cx - panelW / 2, y: panelBottom - panelH,
                           width: panelW, height: panelH)
        for px in [cx - panelW / 2 + 4, cx + panelW / 2 - 4] {
            var post = Path()
            post.move(to: CGPoint(x: px, y: roof))
            post.addLine(to: CGPoint(x: px, y: panelBottom))
            context.stroke(post, with: .color(pale), lineWidth: 2.5)
        }
        context.fill(Path(panel), with: .color(Color(white: 0.12)))
        context.stroke(Path(panel), with: .color(Color.white.opacity(0.55)), lineWidth: 1.5)
        for k in 0..<2 {
            let ly = panel.minY + panelH * (0.32 + 0.3 * CGFloat(k))
            var line = Path()
            line.move(to: CGPoint(x: panel.minX + 8, y: ly))
            line.addLine(to: CGPoint(x: panel.maxX - 8 - CGFloat(k) * panelW * 0.2, y: ly))
            context.stroke(line, with: .color(Color.white.opacity(0.35)), lineWidth: 2)
        }
    }
}

/// The runner, drawn in code: a little character standing ON
/// the roof line — red cap, white body, legs that swing with
/// elapsed run time on the ground and tuck in the air.
private func drawRooftopRunnerFigure(_ context: inout GraphicsContext, x: CGFloat, feetY: CGFloat,
                                     elapsed: Double, grounded: Bool) {
    let swing: CGFloat = grounded
        ? CGFloat(sin(elapsed * 11)) * 6
        : 3
    let bodyTop = feetY - 30

    // Legs (two lines from the hip, swinging opposite).
    var legA = Path()
    legA.move(to: CGPoint(x: x, y: feetY - 13))
    legA.addLine(to: CGPoint(x: x + swing, y: feetY))
    context.stroke(legA, with: .color(.white), lineWidth: 3.5)
    var legB = Path()
    legB.move(to: CGPoint(x: x, y: feetY - 13))
    legB.addLine(to: CGPoint(x: x - swing, y: feetY))
    context.stroke(legB, with: .color(.white.opacity(0.65)), lineWidth: 3.5)

    // Body.
    let body = CGRect(x: x - 5, y: bodyTop, width: 10, height: 18)
    context.fill(Path(roundedRect: body, cornerRadius: 3), with: .color(.white))

    // Head + the one red cap.
    let head = CGRect(x: x - 5.5, y: bodyTop - 11, width: 11, height: 11)
    context.fill(Path(ellipseIn: head), with: .color(.white))
    let cap = CGRect(x: x - 6.5, y: bodyTop - 13, width: 15, height: 5)
    context.fill(Path(roundedRect: cap, cornerRadius: 2.5), with: .color(AppTheme.red))
}
