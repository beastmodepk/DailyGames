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
// GENERATOR SPEC: PRNG LCG, state = (1664525*state + 1013904223)
// mod 2^32, seeded with dayNumber (date path) or the level's
// seed (bank path); randBelow(n) advances once and returns
// state % n. All course geometry is generated in integer
// TENTHS of a metre (then divided by 10) so Swift and the Python
// reference agree exactly. The ranges below are the CLASSIC
// (widest) settings; a bank level narrows the gap roll, the
// roof-step roll and the spike threshold (see
// ArcadeLevels.rooftopLevel) but never exceeds them. 40
// buildings per course:
//   building 0 — the safe start: startX 0, width 18.0, roofY 8.0,
//     no spikes, no rolls consumed.
//   building i (1...39) —
//     gapTenths   = 30 + randBelow(25)            (3.0...5.4 m)
//     roofYTenths = clamp(prev + randBelow(31) - 15, 40, 140)
//     widthTenths = 90 + randBelow(71)            (9.0...16.0 m)
//     spike roll  = randBelow(10); a spike exists iff roll < 4
//       spikeWidthTenths  = 9 + randBelow(7)      (0.9...1.5 m)
//       spikeOffsetTenths = 25 + randBelow(maxOffset - 25 + 1),
//         where maxOffset = widthTenths - spikeWidthTenths - 50
//         (the spike keeps >= 2.5 m of clear roof on both sides)
//     coins over the gap BEFORE this building: 3 + randBelow(3)
//       coins (3...5) spaced evenly across the gap on a sine arc
//       peaking 1.2 + 1.6 m above the higher roof; every 6th coin
//       of the course (global index % 6 == 5) is a bonus coin,
//       drawn dotted gold — same 25 pts, only the clothes differ.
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
// EXACTLY: up to 3 recorded runs a day (the shared
// ArcadeAttemptStore rule, 2026-12-04) and the day's BEST
// recorded run is the stored one — the game+date counts once
// in the shared 20-free-games pool via PremiumAccess however
// many of the 3 slots are used, plays past the third are
// practice, the personal best is the best RECORDED score, and
// a new best earns its own history row. A run is a "win" for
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

    var endX: Double { startX + width }
    var spikeRange: ClosedRange<Double>? {
        guard let spikeOffset else { return nil }
        return (startX + spikeOffset)...(startX + spikeOffset + spikeWidth)
    }
    func contains(x: Double) -> Bool { x >= startX && x <= endX }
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

    /// The building whose roof is under `x`, if any (nil = a gap).
    func building(atX x: Double) -> RooftopBuilding? {
        buildings.first { $0.contains(x: x) }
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

    static func course(dayNumber: Int) -> RooftopCourse {
        course(seed: dayNumber, gapRoll: classicGapRoll,
               stepHalf: classicStepHalf, spikeThreshold: classicSpikeThreshold)
    }

    /// A bank level's course (ArcadeLevels): the level's fixed
    /// seed and its ramped ranges through the same core.
    static func course(level: Int) -> RooftopCourse {
        let spec = ArcadeLevels.rooftopLevel(level)
        return course(seed: spec.seed, gapRoll: spec.gapRoll,
                      stepHalf: spec.stepHalf, spikeThreshold: spec.spikeThreshold)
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
    /// placing each building the generator recomputes the
    /// DERIVED gap and roof step from the model's own Doubles
    /// (prevEndX / prevRoofY below) and nudges startX / roofY
    /// by ulps (nextUp / nextDown) until both hold EXACTLY.
    /// The nudges are ~1e-13 m — physics and scoring never see
    /// them, and the coins are placed from the integer tenths
    /// regardless — the invariants hold by construction, not
    /// by tolerance. The stress bed mirrors the clamp.
    static func course(seed: Int, gapRoll: Int, stepHalf: Int, spikeThreshold: Int) -> RooftopCourse {
        var state: UInt32 = UInt32(truncatingIfNeeded: seed)
        func randBelow(_ n: Int) -> Int {
            state = state &* 1664525 &+ 1013904223
            return Int(state % UInt32(n))
        }

        var buildings: [RooftopBuilding] = []
        var coins: [RooftopCoin] = []
        // Building 0: the safe start — wide, mid-height, no spikes.
        var prevEndT = 180            // tenths: start 0 + width 18.0
        var prevRoofT = 80            // tenths: roofY 8.0
        buildings.append(RooftopBuilding(index: 0, startX: 0, width: 18.0,
                                         roofY: 8.0, spikeOffset: nil, spikeWidth: 0))
        // The model's own Doubles for the previous building —
        // the clamp derives gaps/steps exactly as the model
        // (and the unit-test invariants) compute them.
        var prevEndX = 18.0           // building 0's startX + width
        var prevRoofY = 8.0           // building 0's roofY
        let maxGap = Double(30 + gapRoll - 1) / 10.0
        let maxStep = Double(stepHalf) / 10.0

        for i in 1..<buildingCount {
            let gapT = 30 + randBelow(gapRoll)
            let roofT = min(140, max(40, prevRoofT + randBelow(2 * stepHalf + 1) - stepHalf))
            let widthT = 90 + randBelow(71)
            let startT = prevEndT + gapT

            var spikeOffset: Double? = nil
            var spikeWidth: Double = 0
            if randBelow(10) < spikeThreshold {
                let spikeWidthT = 9 + randBelow(7)
                let maxOffsetT = widthT - spikeWidthT - 50
                let spikeOffsetT = 25 + randBelow(maxOffsetT - 25 + 1)
                spikeOffset = Double(spikeOffsetT) / 10.0
                spikeWidth = Double(spikeWidthT) / 10.0
            }

            var startX = Double(startT) / 10.0
            var roofY = Double(roofT) / 10.0
            // THE ULP CLAMP (see the core's doc comment): the
            // derived gap must lie in [3.0, maxGap] and the
            // derived roof step within maxStep — exactly.
            let derivedGap = startX - prevEndX
            if derivedGap < 3.0 {
                startX = prevEndX + 3.0
                while startX - prevEndX < 3.0 { startX = startX.nextUp }
            } else if derivedGap > maxGap {
                startX = prevEndX + maxGap
                while startX - prevEndX > maxGap { startX = startX.nextDown }
            }
            while abs(roofY - prevRoofY) > maxStep {
                roofY = roofY > prevRoofY ? roofY.nextDown : roofY.nextUp
            }

            let building = RooftopBuilding(index: i,
                                           startX: startX,
                                           width: Double(widthT) / 10.0,
                                           roofY: roofY,
                                           spikeOffset: spikeOffset,
                                           spikeWidth: spikeWidth)
            buildings.append(building)
            prevEndX = building.startX + building.width
            prevRoofY = building.roofY

            // Coins arc over the gap just crossed (between the
            // previous building's end and this building's start).
            let coinCount = 3 + randBelow(3)
            let gapStart = Double(prevEndT) / 10.0
            let gapWidth = Double(gapT) / 10.0
            let arcBase = max(Double(prevRoofT), Double(roofT)) / 10.0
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
        return RooftopCourse(buildings: buildings, coins: coins)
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
/// BEST recorded run: up to 3 recorded runs a day
/// (ArcadeAttemptStore), and a recorded run replaces the stored
/// one only when it scores higher (the user's order, 2026-12-04).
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

    /// Offers a completed run to the day's record. Claims one
    /// of the day's 3 recorded slots (ArcadeAttemptStore); the
    /// run is stored when it is the day's first recorded run or
    /// it beats the stored best. Beyond the third recorded run
    /// the day is practice and nothing changes.
    @discardableResult
    static func record(_ run: RooftopRun, date: Date) -> ArcadeRecordOutcome {
        let existing = load(date: date)
        guard let attempt = ArcadeAttemptStore.claimAttempt(
            game: .rooftopRunner, date: date, hasRecord: existing != nil)
        else { return .practice }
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

        if let building = course.building(atX: runnerX) {
            // Spikes: feet inside the spike band over the spike
            // range ends the run — running into them on the roof
            // or dropping onto them alike.
            if let range = building.spikeRange, range.contains(runnerX),
               runnerY - building.roofY < RooftopPhysics.spikeHeight,
               runnerY - building.roofY >= -0.5 {
                finish(cause: "spike")
                return
            }
            if grounded {
                runnerY = building.roofY
            } else if velocityY <= 0, previousY >= building.roofY, runnerY <= building.roofY {
                // Landing: crossed this roof from above this step.
                runnerY = building.roofY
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
    @State private var lastRunWasRecorded = false
    @State private var lastRunSetBest = false
    /// The 3-recorded-plays-a-day rule (2026-12-04): the slot
    /// the last run took (nil = it was practice), whether it
    /// set a new daily best, and how many of the shown date's
    /// slots are used — the briefing and results status lines
    /// read from these.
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

    /// The recorded-play status for the shown date (3 recorded
    /// plays a day, the day's best is the score — the user's
    /// order, 2026-12-04): which recorded play comes next, or
    /// that the day's slots are used and replays are practice.
    private var attemptsStatusText: String {
        if attemptsUsedToday >= ArcadeAttemptStore.maxRecordedPerDay {
            return "ALL \(ArcadeAttemptStore.maxRecordedPerDay) RECORDED PLAYS USED — REPLAYS ARE PRACTICE"
        }
        return "PLAY \(attemptsUsedToday + 1) OF \(ArcadeAttemptStore.maxRecordedPerDay) COUNTS — BEST OF THE DAY IS YOUR SCORE"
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
                        PremiumAccess.buyProTestPurchase()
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
            MicroLabel(text: "Rooftop_Runner")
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
            Button {
                startRun()
            } label: {
                Text("Run")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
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
            MicroLabel(text: run.endCause == "spike" ? "Run_ended · Spikes" : "Run_ended · Fell")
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
            if lastRun != nil {
                if let attempt = lastRunAttempt {
                    Text("PLAY \(attempt) OF \(ArcadeAttemptStore.maxRecordedPerDay) — RECORDED")
                        .font(AppTheme.mono(12, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.75))
                    if lastRunSetDailyBest {
                        Text("NEW DAILY BEST")
                            .font(AppTheme.mono(12, weight: .bold))
                            .foregroundStyle(AppTheme.red)
                    }
                } else {
                    Text("Practice run — your recorded best for this date stands.")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
            }
            Button {
                startRun()
            } label: {
                Text("Run Again")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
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
        let eng = RooftopRunnerEngine(course: course)
        eng.onFinish = { run in
            finishRun(run)
        }
        engine = eng
        eng.start()
    }

    private func finishRun(_ run: RooftopRun) {
        let previousBest = personalBest
        let outcome = RooftopRunnerProgress.record(run, date: selectedDate)
        lastRunSetBest = false
        lastRunSetDailyBest = false
        switch outcome {
        case .recorded(let attempt, let setDailyBest):
            lastRunWasRecorded = true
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
        case .practice:
            lastRunWasRecorded = false
            lastRunAttempt = nil
        }
        lastRun = run
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .rooftopRunner, date: selectedDate, hasRecord: recorded != nil)
        // EVERY completed run draws the next level from the
        // rotation — recorded or practice alike (the user's
        // order: a new one every time, not the same course
        // always).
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
    // windows, spikes as light triangles on the roof line.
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
