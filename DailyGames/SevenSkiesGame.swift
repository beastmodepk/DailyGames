import SwiftUI

// Seven Skies — the flying game (replaces Rare Seven in the Seven
// slot; the internal id stays "rareSeven" everywhere — OptionalGame
// case, DailyStatus id, deep links, storage namespacing — so opt-in
// defaults, the widget and history don't churn. Only the display
// name and the game itself changed.)
//
// A calm 60-second side-scrolling flight: the plane auto-flies, the
// player steers up/down by dragging. Sky phenomena drift toward the
// plane; fly into one to catch it. Rarity tiers are the suite's:
// 10 cumulus puffs (frequent), 25 cirrus streaks, 40 cumulonimbus
// towers, 60 storm cells (a HAZARD since 2026-12-02: flying
// through one SUBTRACTS 25 points, floored at 0, and shakes the
// plane briefly — turbulence, no lives, no game over; a storm is
// never a catch), 85 lenticular discs (rare, brief window), 100
// noctilucent clouds (very rare). Exactly 7 special (40+)
// phenomena are seeded per flight — five catchable rares plus
// the two storm cells.
//
// SAME SKY FOR EVERYONE — RETIRED 2026-12-04 (the user's level
// bank order): the spawn schedule used to be deterministic from
// the date via ONE seeded generator. A flight now flies a BANK
// LEVEL's sky (ArcadeLevels): the level's fixed seed and its
// ramped special-tier multiset through the SAME generator core,
// dealt fresh every play by the per-account rotation — a new
// sky every flight instead of the same one all day. The date
// path survives untouched below: it is what pre-bank recorded
// flights were flown on (their totals still recompute from it),
// and the generator — implemented identically in the Muse
// testbed (TS), here (Swift), and the Python reference in
// validation/stress_seven_skies.py — is still pinned by the unit
// tests to the reference schedules for fixed dates.
//
// GENERATOR SPEC: PRNG LCG, state = (1664525*state + 1013904223)
// mod 2^32, seeded with dayNumber; randBelow(n) advances once and
// returns state % n. Times are integer deciseconds; the flight is
// 600 ds; lanes 0 (top) ... 4 (bottom). Specials: tier multiset
// [40,40,60,60,85,85,100] shuffled Fisher-Yates (i = 6...1,
// j = randBelow(i+1)); special i spawns at 60 + i*75 + randBelow(60)
// in lane randBelow(5) (offset rolled before lane). Commons: t from
// 10 while t < 590 — tier 25 if randBelow(4) == 0 else 10, lane
// randBelow(5), then t += 8 + randBelow(9). A common sharing a
// special's exact (time, lane) is nudged to lane (lane+1) % 5.
// Output sorted by time, specials before commons at equal times.
// A phenomenon crosses the plane's x 40 ds after spawning (the
// 100-tier crosses faster, 25 ds) and is caught when the plane's
// altitude is in its lane at that moment.
//
// SCORING & RECORDING: score = sum of caught tiers − 25 per
// storm hit, floored at 0. Exactly 3 flights of a date can be
// played (the shared ArcadeAttemptStore HARD CAP, 2026-12-04):
// a flight may only take off by claiming one of the day's 3
// slots, every completed flight is recorded, and the day's
// BEST recorded flight is the stored one — the game+date
// counts once in the shared 20-free-games pool via
// PremiumAccess however many of the 3 slots are used. When
// the 3 are used the day is done: no fourth flight can start.
// Past dates in the pager window show the recorded flight.
//
// PROGRESSION (2026-12-02): every 100 POINTS steps the plane
// up a 6-stage ladder (SevenSkiesProgression) — the flight runs
// faster and the drawn plane gains a contrail, the slate-teal
// livery, twin contrails, a glow, then gold jets, with a brief
// stage-up flourish at each threshold. Per-flight only; the
// seeded schedule, crossings and scoring never change.
//
// PERSONAL BEST: the highest total among all recorded flights
// (SevenSkiesProgress.personalBest) rides the screen as a HUD
// chip in flight and a line on the ready/results states.
//
// FULL SCREEN (2026-12-02, the user's third ask): the sky is
// full-bleed in EVERY state — edge to edge, no rounded card, no
// black frame. The tab scaffold does NOT pad this tab; the view
// receives the scaffold's insets and places its own chrome:
// title + pager overlaid high on the sky in the ready/results
// states, HUD chips overlaid on the sky in flight, and the
// bottom nav (pill or wheel — both translucent glass) floats
// over the sky's bottom edge.

struct SkyPhenomenon: Equatable {
    let timeDs: Int
    let tier: Int
    let lane: Int
    let special: Bool

    /// When the phenomenon reaches the plane's x position.
    var crossingDs: Int { timeDs + (tier == 100 ? 25 : 40) }

    var tierName: String {
        switch tier {
        case 10: return "Cumulus"
        case 25: return "Cirrus"
        case 40: return "Cumulonimbus"
        case 60: return "Storm cell"
        case 85: return "Lenticular"
        case 100: return "Noctilucent"
        default: return "Cloud"
        }
    }
}

enum SevenSkiesGenerator {
    static let flightDs = 600
    static let specialTiers = [40, 40, 60, 60, 85, 85, 100]

    static func schedule(dayNumber: Int) -> [SkyPhenomenon] {
        schedule(seed: dayNumber, specialTiers: specialTiers)
    }

    /// The generator core: one seeded LCG sky for an arbitrary
    /// seed and special-tier multiset. The date path above is
    /// this with the classic multiset; the LEVEL path below is
    /// this with a bank level's seed + ramped multiset
    /// (ArcadeLevels) — same maths, same invariants.
    static func schedule(seed: Int, specialTiers tiersIn: [Int]) -> [SkyPhenomenon] {
        var state: UInt32 = UInt32(truncatingIfNeeded: seed)
        func randBelow(_ n: Int) -> Int {
            state = state &* 1664525 &+ 1013904223
            return Int(state % UInt32(n))
        }
        var tiers = tiersIn
        var i = tiers.count - 1
        while i >= 1 {
            let j = randBelow(i + 1)
            tiers.swapAt(i, j)
            i -= 1
        }
        var specials: [SkyPhenomenon] = []
        for k in 0..<tiers.count {
            let spawn = 60 + k * 75 + randBelow(60)
            let lane = randBelow(5)
            specials.append(SkyPhenomenon(timeDs: spawn, tier: tiers[k],
                                          lane: lane, special: true))
        }
        var commons: [SkyPhenomenon] = []
        var t = 10
        while t < 590 {
            let tier = randBelow(4) == 0 ? 25 : 10
            let lane = randBelow(5)
            commons.append(SkyPhenomenon(timeDs: t, tier: tier,
                                         lane: lane, special: false))
            t += 8 + randBelow(9)
        }
        let specialKeys = Set(specials.map { $0.timeDs * 10 + $0.lane })
        var out = specials
        for c in commons {
            var lane = c.lane
            if specialKeys.contains(c.timeDs * 10 + c.lane) {
                lane = (lane + 1) % 5
            }
            out.append(SkyPhenomenon(timeDs: c.timeDs, tier: c.tier,
                                     lane: lane, special: false))
        }
        return out.sorted {
            if $0.timeDs != $1.timeDs { return $0.timeDs < $1.timeDs }
            return $0.special && !$1.special
        }
    }

    static func schedule(for date: Date) -> [SkyPhenomenon] {
        schedule(dayNumber: DailyWordProvider.dayNumber(for: date))
    }

    /// A bank level's sky (ArcadeLevels): the level's fixed seed
    /// and its ramped special-tier multiset through the same
    /// generator core the date skies use.
    static func schedule(level: Int) -> [SkyPhenomenon] {
        let spec = ArcadeLevels.sevenSkiesLevel(level)
        return schedule(seed: spec.seed, specialTiers: spec.specialTiers)
    }
}

/// Per-flight progression (user, 2026-12-02: "have planes get
/// better after each 100 points" — this REPLACED the original
/// per-grab ladder the same day). Every 100 points steps the
/// plane up the 6-stage ladder — stage = score / 100, capped at
/// 5 — and the stage drives BOTH the flight speed and the
/// plane's look:
///   stage 0 — plain plane, speed ×1.0
///   stage 1 — a soft contrail streams behind it, ×1.1
///   stage 2 — slate-teal livery (fin + wing + stripe), ×1.2
///   stage 3 — twin contrails, ×1.3
///   stage 4 — a soft glow halo around the plane, ×1.4
///   stage 5 — glow + gold jet flames at the tail, ×1.5
/// The score is the live hazard-rule score (catches minus storm
/// penalties, floored at 0), so a storm hit can cost the plane a
/// stage as well as points. The ladder is per-flight: it resets
/// when the next flight starts. Speed is the ENGINE CLOCK only
/// — how fast elapsed deciseconds accumulate in wall-clock
/// time — so the seeded schedule, crossing deciseconds and
/// scoring are untouched (the parity fixtures still pin the
/// generator alone), and the storm-cell turbulence window is
/// unchanged in flight time. The identical ladder runs in the
/// Muse testbed.
enum SevenSkiesProgression {
    static let maxStage = 5

    static func stage(forScore score: Int) -> Int {
        min(max(score / 100, 0), maxStage)
    }

    static func speedMultiplier(forScore score: Int) -> Double {
        1.0 + 0.1 * Double(stage(forScore: score))
    }
}

/// A completed flight: the schedule indices that were caught,
/// plus how many storm cells were hit. The schedule is
/// deterministic, so totals and per-tier counts are always
/// recomputed from the record — one source of truth.
struct SevenSkiesFlight: Codable, Equatable {
    var caughtIndices: [Int]
    /// Storm-cell HITS this flight (hazard rule, user's order
    /// 2026-12-02): each hit SUBTRACTS `stormPenalty` points.
    /// Storms are never in caughtIndices — a hit is not a catch.
    /// Flights recorded before the hazard rule carry no
    /// stormHits key and decode as 0 (see init(from:)).
    var stormHits: Int = 0
    /// The bank level this flight was flown on (level banks,
    /// 2026-12-04): the schedule a flight's totals recompute
    /// from is its LEVEL's sky. Flights recorded before the
    /// banks carry no level key and decode as nil — their
    /// totals recompute from their DATE's sky, exactly as
    /// before.
    var level: Int? = nil

    /// Points one storm-cell hit costs.
    static let stormPenalty = 25

    init(caughtIndices: [Int], stormHits: Int = 0, level: Int? = nil) {
        self.caughtIndices = caughtIndices
        self.stormHits = stormHits
        self.level = level
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        caughtIndices = try container.decode([Int].self, forKey: .caughtIndices)
        stormHits = try container.decodeIfPresent(Int.self, forKey: .stormHits) ?? 0
        level = try container.decodeIfPresent(Int.self, forKey: .level) ?? nil
    }

    /// The flight's score: caught tiers summed, minus the storm
    /// penalty, never below zero.
    func total(schedule: [SkyPhenomenon]) -> Int {
        let gross = caughtIndices.reduce(0) { $0 + schedule[$1].tier }
        return max(0, gross - Self.stormPenalty * stormHits)
    }

    func count(tier: Int, schedule: [SkyPhenomenon]) -> Int {
        caughtIndices.filter { schedule[$0].tier == tier }.count
    }

    func bestTier(schedule: [SkyPhenomenon]) -> Int? {
        caughtIndices.map { schedule[$0].tier }.max()
    }
}

/// Per-date Seven Skies recordings, keyed "sevenskies.<yyyy-MM-dd>"
/// inside the per-account namespace (same pattern as the other
/// games). The stored flight is the day's BEST recorded flight:
/// 3 flights a day, each claimed at takeoff (ArcadeAttemptStore's
/// hard cap), and a recorded flight replaces the stored one
/// only when it scores higher (the user's order, 2026-12-04).
enum SevenSkiesProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).sevenskies.\(GameCalendar.key(for: date))"
    }

    static func load(date: Date) -> SevenSkiesFlight? {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let flight = try? JSONDecoder().decode(SevenSkiesFlight.self, from: data)
        else { return nil }
        return flight
    }

    static func hasRecordedFlight(date: Date) -> Bool { load(date: date) != nil }

    /// A flight's score, recomputed from ITS OWN sky: its bank
    /// level's schedule, or its date's schedule for pre-bank
    /// recordings. The one scoring path for stored flights —
    /// personalBest() and the daily-best comparison both use it.
    static func score(of flight: SevenSkiesFlight, date: Date) -> Int {
        let sched = flight.level.map { SevenSkiesGenerator.schedule(level: $0) }
            ?? SevenSkiesGenerator.schedule(for: date)
        return flight.total(schedule: sched)
    }

    private static func save(_ flight: SevenSkiesFlight, date: Date) {
        if let data = try? JSONEncoder().encode(flight) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }

    /// Records a completed flight in the slot it claimed at
    /// takeoff (`attempt`, from ArcadeAttemptStore.claimAttempt
    /// — the hard cap means a flight only ever completes with
    /// a slot in hand, so every completed flight is recorded);
    /// the flight is stored when it is the day's first recorded
    /// flight or it beats the stored best.
    @discardableResult
    static func record(_ flight: SevenSkiesFlight, date: Date, attempt: Int) -> ArcadeRecordOutcome {
        let existing = load(date: date)
        let setBest = existing.map { score(of: flight, date: date) > score(of: $0, date: date) } ?? false
        if existing == nil || setBest { save(flight, date: date) }
        return .recorded(attempt: attempt, setDailyBest: setBest)
    }

    /// The personal best: the highest total among ALL recorded
    /// (best-of-date) flights in this account's store, across
    /// every date. Recomputed from the stored flights and their
    /// dates' deterministic schedules, so it can never drift
    /// from the recordings it summarises. The per-date keys end
    /// in the date itself; the "….recorded.<date>" once-only
    /// history flags share the prefix but their suffix is not a
    /// bare date, so they are skipped.
    static func personalBest() -> Int {
        let prefix = "acct.\(AuthManager.currentStorageKey).sevenskies."
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var best = 0
        for storedKey in UserDefaults.standard.dictionaryRepresentation().keys {
            guard storedKey.hasPrefix(prefix) else { continue }
            let suffix = String(storedKey.dropFirst(prefix.count))
            guard suffix.count == 10, let date = f.date(from: suffix),
                  let flight = load(date: date) else { continue }
            // A bank-era flight's total recomputes from its
            // LEVEL's sky; a pre-bank flight's from its date's.
            best = max(best, score(of: flight, date: date))
        }
        return best
    }
}

// MARK: - Flight engine

/// Runs one flight: a 60 fps timer advances elapsed deciseconds,
/// the plane's altitude eases toward the drag target, crossings are
/// resolved against the schedule, and storm HITS trigger a brief
/// turbulence window. Presentation-only state (sparkles, floating
/// labels) lives here too, keyed by phenomenon index.
final class SevenSkiesEngine: ObservableObject {
    struct FloatLabel: Equatable {
        let index: Int
        let bornDs: Double
    }

    let schedule: [SkyPhenomenon]
    @Published private(set) var elapsedDs: Double = 0
    @Published private(set) var planeY: Double = 0.5   // 0 = top, 1 = bottom
    @Published var targetY: Double = 0.5
    @Published private(set) var caught: [Int] = []
    /// Storm-cell hits (schedule indices): hazards, NOT catches
    /// — each costs stormPenalty points (see score).
    @Published private(set) var stormHits: [Int] = []
    @Published private(set) var labels: [FloatLabel] = []
    @Published private(set) var turbulenceUntilDs: Double = -1
    /// The stage-up celebration window: while elapsedDs is below
    /// this, the flight view draws the flourish around the plane
    /// (set for ~0.9 s of flight time when a 100-point threshold
    /// is crossed).
    @Published private(set) var stageUpUntilDs: Double = -1
    @Published private(set) var finished = false

    private var resolved: Set<Int> = []
    private var timer: Timer?
    private var lastTick: Date?
    var onFinish: ((SevenSkiesFlight) -> Void)?

    init(schedule: [SkyPhenomenon]) {
        self.schedule = schedule
    }

    /// The live score: caught tiers summed, minus 25 per storm
    /// hit, floored at 0 — the same formula the recorded
    /// flight's total() applies, so HUD and record never differ.
    var score: Int {
        max(0, caught.reduce(0) { $0 + schedule[$1].tier }
            - SevenSkiesFlight.stormPenalty * stormHits.count)
    }
    var inTurbulence: Bool { elapsedDs < turbulenceUntilDs }

    /// Progression, read off the SCORE (see
    /// SevenSkiesProgression): the current 100-point stage, and
    /// the speed the flight clock currently runs at.
    var stage: Int { SevenSkiesProgression.stage(forScore: score) }
    var speedMultiplier: Double {
        SevenSkiesProgression.speedMultiplier(forScore: score)
    }

    func start() {
        guard timer == nil, !finished else { return }
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard !finished else { stop(); return }
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick ?? now), 0.1)
        lastTick = now
        // The clock runs at the progression speed: each grab so
        // far makes the whole sky (crossings, labels, turbulence
        // — all measured in flight deciseconds) run a notch
        // faster in wall-clock time. Schedule maths is untouched.
        elapsedDs += dt * 10 * speedMultiplier
        // Gentle physics: the plane eases toward the target altitude.
        planeY += (targetY - planeY) * min(1, dt * 7)
        let stageAtTickStart = stage
        // Resolve crossings.
        for (idx, p) in schedule.enumerated() {
            guard !resolved.contains(idx), Double(p.crossingDs) <= elapsedDs else { continue }
            resolved.insert(idx)
            let laneCenter = (Double(p.lane) + 0.5) / 5.0
            if abs(planeY - laneCenter) < 0.1 {
                if p.tier == 60 {
                    // Storm cell = HAZARD (user's order,
                    // 2026-12-02: "make the storm cloud lose
                    // points not add"): flying through one costs
                    // stormPenalty points and shakes the plane —
                    // it is NOT a catch, so it never enters
                    // `caught` or the recorded flight's catches.
                    stormHits.append(idx)
                    labels.append(FloatLabel(index: idx, bornDs: elapsedDs))
                    turbulenceUntilDs = elapsedDs + 6  // ~0.6 s wobble
                } else {
                    caught.append(idx)
                    labels.append(FloatLabel(index: idx, bornDs: elapsedDs))
                }
            }
        }
        // Stage-up: crossing a 100-point threshold mid-flight
        // celebrates briefly (the flight view draws the burst
        // while the window is open).
        if stage > stageAtTickStart {
            stageUpUntilDs = elapsedDs + 9
        }
        labels.removeAll { elapsedDs - $0.bornDs > 9 }
        if elapsedDs >= Double(SevenSkiesGenerator.flightDs) {
            finished = true
            stop()
            onFinish?(SevenSkiesFlight(caughtIndices: caught.sorted(),
                                       stormHits: stormHits.count))
        }
    }
}

// MARK: - Plane sprite

/// The plane, drawn in code (user, 2026-12-02 — the ✈️ emoji was
/// "small and flat"): a side-on vector plane, ~87pt long since
/// the Dot Matrix scene upgrade (2026-12-03 — drawn at 1.55×,
/// with the design's RED on the tail fin from the first stage
/// and the livery stripe joining it at stage 2). It
/// BANKS as it steers (the flight view passes the tilt toward the
/// drag target) and levels up with the progression ladder
/// (SevenSkiesProgression): contrail → livery → twin
/// contrails → glow → gold jets. Drawn around `center`; `bank`
/// is radians, positive = nose down (diving to a lower lane).
///
/// VISIBILITY (user, Build 411: "bring back the plane"): the
/// sprite WAS drawn every frame — but a white fuselage with
/// pale sky-toned metal over a pale sky gradient has almost no
/// contrast at stage 0 (no contrail, glow or livery yet), so on
/// the phone it read as GONE. The sprite now carries a soft
/// drop shadow, a deepened metal and a full-strength outline,
/// and is drawn a touch larger — it cannot wash out against
/// the sky at any stage. testSevenSkiesPlaneActuallyRenders
/// rasterises it and counts real non-sky pixels to prove it.
enum PlaneSprite {
    static func draw(_ context: inout GraphicsContext, center: CGPoint,
                     stage: Int, bank: Double, now: Double, reduceMotion: Bool) {
        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: .radians(bank))
        ctx.scaleBy(x: 1.55, y: 1.55)

        let slate = Color(red: 0.31, green: 0.50, blue: 0.60)   // #4E8098
        let plainMetal = Color(red: 0.42, green: 0.55, blue: 0.66)

        // The fuselage path, built once: the drop shadow below
        // fills it first, the body fill further down reuses it.
        var fuselage = Path()
        fuselage.move(to: CGPoint(x: -27, y: -1))
        fuselage.addQuadCurve(to: CGPoint(x: 24, y: -4), control: CGPoint(x: 2, y: -9))
        fuselage.addQuadCurve(to: CGPoint(x: 28, y: 1), control: CGPoint(x: 28, y: -3))
        fuselage.addQuadCurve(to: CGPoint(x: -27, y: 4), control: CGPoint(x: 0, y: 8))
        fuselage.closeSubpath()

        // Drop shadow: the fuselage silhouette in slate, offset
        // down-right — the edge that keeps the white body
        // readable against the pale sky at every stage.
        var shadow = ctx
        shadow.translateBy(x: 2, y: 3)
        shadow.fill(fuselage, with: .color(slate.opacity(0.22)))

        // Glow (stage 4+): a soft halo behind everything.
        if stage >= 4 {
            let glowRect = CGRect(x: -46, y: -30, width: 92, height: 60)
            ctx.fill(Path(ellipseIn: glowRect), with: .radialGradient(
                Gradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0)]),
                center: CGPoint(x: 0, y: 0), startRadius: 2, endRadius: 46))
        }

        // Contrails (stage 1+: one; stage 3+: twin), streaming
        // from the tail and fading — a gentle sine wobble keeps
        // them alive (still with reduced motion).
        if stage >= 1 {
            let wobble: CGFloat = reduceMotion ? 0 : CGFloat(sin(now / 2.2)) * 1.5
            let length: CGFloat = stage >= 3 ? 74 : 56
            let offsets: [CGFloat] = stage >= 3 ? [-4, 4] : [1]
            for off in offsets {
                var trail = Path()
                trail.move(to: CGPoint(x: -25, y: off))
                trail.addLine(to: CGPoint(x: -25 - length, y: off + wobble))
                ctx.stroke(trail, with: .color(.white.opacity(0.25)),
                           style: StrokeStyle(lineWidth: 7, lineCap: .round))
                ctx.stroke(trail, with: .color(.white.opacity(0.55)),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }

        // Jet flames (stage 5): two gold flickers at the tail.
        if stage >= 5 {
            let flick: CGFloat = reduceMotion ? 6 : 6 + CGFloat(sin(now * 6)) * 2.5
            for off: CGFloat in [-2.5, 2.5] {
                var flame = Path()
                flame.move(to: CGPoint(x: -27, y: off - 2))
                flame.addLine(to: CGPoint(x: -31 - flick, y: off))
                flame.addLine(to: CGPoint(x: -27, y: off + 2))
                flame.closeSubpath()
                ctx.fill(flame, with: .color(Color(red: 0.98, green: 0.75, blue: 0.30)))
            }
        }

        // Tail fin: the Dot Matrix RED at every stage — the
        // plane carries the suite's one accent from take-off.
        var fin = Path()
        fin.move(to: CGPoint(x: -18, y: -4))
        fin.addLine(to: CGPoint(x: -27, y: -15))
        fin.addLine(to: CGPoint(x: -20, y: -15))
        fin.addLine(to: CGPoint(x: -11, y: -5))
        fin.closeSubpath()
        ctx.fill(fin, with: .color(AppTheme.red))

        // Fuselage: the smooth side-on teardrop built above,
        // nose at +x — white fill, FULL-strength slate outline
        // (the washed-out 0.65 outline was part of the
        // invisibility problem).
        ctx.fill(fuselage, with: .color(.white))
        ctx.stroke(fuselage, with: .color(slate), lineWidth: 1.6)

        // Livery stripe (stage 2+): the red joins the fin.
        if stage >= 2 {
            let stripe = CGRect(x: -22, y: 0.5, width: 40, height: 2.4)
            ctx.fill(Path(roundedRect: stripe, cornerRadius: 1.2), with: .color(AppTheme.red))
        }

        // Cockpit window.
        let cockpit = CGRect(x: 14, y: -5.5, width: 10, height: 5)
        ctx.fill(Path(ellipseIn: cockpit), with: .color(slate))

        // Main wing, swept under the fuselage (livery from stage 2).
        var wing = Path()
        wing.move(to: CGPoint(x: 4, y: 3))
        wing.addLine(to: CGPoint(x: -9, y: 14))
        wing.addLine(to: CGPoint(x: -2, y: 14))
        wing.addLine(to: CGPoint(x: 10, y: 4))
        wing.closeSubpath()
        ctx.fill(wing, with: .color(stage >= 2 ? slate : plainMetal))

        // Tailplane.
        var stab = Path()
        stab.move(to: CGPoint(x: -19, y: 3))
        stab.addLine(to: CGPoint(x: -28, y: 9))
        stab.addLine(to: CGPoint(x: -22, y: 9))
        stab.addLine(to: CGPoint(x: -13, y: 4))
        stab.closeSubpath()
        ctx.fill(stab, with: .color(plainMetal))
    }
}

// MARK: - View

struct SevenSkiesView: View {
    @Binding var selectedDate: Date
    /// Scaffold insets handed down by ContentView. This tab is
    /// NOT padded by the scaffold — the sky is full-bleed — so
    /// the view places its own chrome with them: the title and
    /// pager overlay the sky just under the status bar
    /// (`safeTopInset`), the ready/results content clears the
    /// bottom nav by `bottomInset`, and the flight HUD uses both.
    let safeTopInset: CGFloat
    let bottomInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var recorded: SevenSkiesFlight? = nil
    @State private var lastFlight: SevenSkiesFlight? = nil
    @State private var lastFlightSetBest = false
    /// The 3-plays-a-day HARD CAP (2026-12-04): the slot the
    /// last flight took, whether it set a new daily best, and
    /// how many of the shown date's slots are used — the
    /// briefing and results status lines read from these.
    @State private var lastFlightAttempt: Int? = nil
    @State private var lastFlightSetDailyBest = false
    @State private var attemptsUsedToday = 0
    @State private var personalBest = 0
    @State private var engine: SevenSkiesEngine? = nil
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft
    /// Level banks (2026-12-04): the level the NEXT flight will
    /// fly (peeked from the per-account rotation — peeking never
    /// consumes) and the level the flight in progress / just
    /// finished was flown on.
    @State private var dealtLevel: Int = 1
    @State private var activeLevel: Int = 1

    /// The schedule the RESULTS and totals on screen refer to:
    /// the shown flight's own level sky (bank era) or its date
    /// sky (pre-bank recordings); with no flight to show, the
    /// next flight's dealt level sky.
    private var schedule: [SkyPhenomenon] {
        if let flight = lastFlight ?? recorded {
            if let level = flight.level {
                return SevenSkiesGenerator.schedule(level: level)
            }
            return SevenSkiesGenerator.schedule(for: selectedDate)
        }
        return SevenSkiesGenerator.schedule(level: dealtLevel)
    }
    private var flying: Bool { engine != nil && !(engine?.finished ?? true) }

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
    /// used — no flight can take off again on this date.
    private var playsExhausted: Bool {
        attemptsUsedToday >= ArcadeAttemptStore.maxRecordedPerDay
    }

    /// The used-up block shown where the results screen's Play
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
            // The sky fills the ENTIRE screen in every state —
            // full-bleed, edge to edge: no rounded card, no black
            // frame, no band reserved under it. The bottom nav
            // (tab pill or wheel — both translucent glass) floats
            // over the sky's bottom edge.
            skyBackdrop
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { loadDay() }
        .onChange(of: selectedDate) { _, _ in loadDay() }
        .onDisappear { engine?.stop() }
    }

    /// The NIGHT sky (Dot Matrix): a radial in the ground's
    /// own family — deep blue-black at the top dissolving into
    /// the true black #0B0B0B — wall to wall, the same sky the
    /// flight canvas paints, so the states flow into the
    /// flight without a seam. (The pale daytime sky retired
    /// with the glass look.) Over it, the DOTTED STARFIELD
    /// (scene upgrade, 2026-12-03): a fixed constellation of
    /// small white dots, denser and brighter toward the top.
    private var skyBackdrop: some View {
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.106, green: 0.157, blue: 0.212),
                         AppTheme.background],
                center: .top, startRadius: 0, endRadius: 560)
            Canvas { context, size in
                drawStarfield(&context, size: size)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var content: some View {
        if let engine, !engine.finished {
            SevenSkiesFlightView(engine: engine, personalBest: personalBest, level: activeLevel,
                                 safeTopInset: safeTopInset, bottomInset: bottomInset,
                                 reduceMotion: reduceMotion)
        } else {
            stateColumn
        }
    }

    /// The non-flight states share one overlaid column: the
    /// shared date pager at the very top over the sky (no game
    /// title heading anywhere — the nav names the game), then
    /// the state's content — the lock card, the briefing, or
    /// the results.
    private var stateColumn: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if !canPlay {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Seven Skies") {
                    refreshAccess()
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
            } else if let flight = lastFlight ?? recorded {
                resultsView(flight: flight)
            } else {
                briefingView
            }
        }
        // The pager sits at the SAME top position as every other
        // game's — the very top (user's order, 2026-12-02: dates
        // all the way up at the heading): the tab scaffold insets
        // the other games by safe-area + ChromeInsets.topGap, so
        // the overlaid column adds the SAME shared gap to its
        // safe-area top. One constant, one position, every game.
        .padding(.top, safeTopInset + ChromeInsets.topGap)
        .padding(.bottom, bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The title, overlaid on the sky at the top of the screen —
    /// deep slate against the pale sky, with a soft white shadow
    /// to keep it legible over the brightest part of the gradient.
    private var briefingView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            // The drawn plane (stage-2 livery), not the emoji.
            Canvas { ctx, size in
                PlaneSprite.draw(&ctx, center: CGPoint(x: size.width / 2, y: size.height / 2),
                                 stage: 2, bank: -0.06, now: 0, reduceMotion: true)
            }
            .frame(height: 76)
            Text("A calm 60-second flight. Drag to steer up and down — fly into clouds to catch them, but DODGE the dark storm cells: each one costs 25 points and shakes the plane. The rarer the sky, the more it scores. Five rare skies hide in every flight. Every 100 points, your plane levels up — faster, and finer.")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            if personalBest > 0 {
                Text("Your best flight: \(personalBest) pts")
                    .font(.headline)
                    .foregroundStyle(Color.white)
            }
            Text("LEVEL \(dealtLevel) — a new sky every flight")
                .font(AppTheme.mono(11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.6))
            Text(attemptsStatusText)
                .font(AppTheme.mono(11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.6))
                .multilineTextAlignment(.center)
            tierLegend
            if !playsExhausted {
                Button {
                    startFlight()
                } label: {
                    Text("Take off")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(RedButtonStyle())
            }
            Spacer(minLength: 0)
            steerHint
        }
        .padding(.horizontal)
    }

    /// The steer hint: a small chip at the bottom of the sky on
    /// the ready state (it also flashes at the start of a flight
    /// and fades — see SevenSkiesFlightView).
    private var steerHint: some View {
        Text("Drag to steer — catch the rare skies")
            .font(AppTheme.mono(11, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.55), in: Capsule())
            .overlay(
                Capsule().strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
            )
    }

    private var tierLegend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([10, 25, 40, 60, 85, 100], id: \.self) { tier in
                HStack {
                    Text(SkyPhenomenon(timeDs: 0, tier: tier, lane: 0, special: tier >= 40).tierName)
                        .font(.caption.bold())
                    Spacer()
                    Text(tier == 60 ? "−\(SevenSkiesFlight.stormPenalty) pts — dodge!" : "\(tier) pts")
                        .font(.caption)
                        .foregroundStyle(tier == 60 ? AppTheme.red : .secondary)
                }
            }
        }
        .padding(12)
        .dottedSurface(cornerRadius: 14)
    }

    /// The end-of-flight screen, SIMPLIFIED (user's order,
    /// 2026-12-02): Score, High score, % of rare catches, Play
    /// Again — nothing else. The per-tier breakdown, best-catch
    /// row, share button and recorded/replay notes are gone.
    /// "Rare" = the catchable 40+ tiers (40 / 85 / 100) — storm
    /// cells are excluded from both sides of the % (hazards, not
    /// catches); the % is the share of the rare phenomena that
    /// APPEARED in this flight's seeded schedule that the player
    /// caught.
    private func resultsView(flight: SevenSkiesFlight) -> some View {
        let sched = schedule
        let total = flight.total(schedule: sched)
        let best = max(personalBest, total)
        // "Rare" excludes the storm cells from BOTH sides
        // (hazard rule, 2026-12-02): storms are dangers to
        // dodge, not rare catches to collect.
        let rareAppeared = sched.filter { $0.tier >= 40 && $0.tier != 60 }.count
        let rareCaught = flight.caughtIndices.filter { sched[$0].tier >= 40 && sched[$0].tier != 60 }.count
        let rarePct = rareAppeared > 0
            ? "\(Int((100.0 * Double(rareCaught) / Double(rareAppeared)).rounded()))%"
            : "—"
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                Text("Score")
                    .font(AppTheme.mono(13, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(Color.white.opacity(0.6))
                Text("\(total) pts")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.white)
            }
            Text("High score: \(best) pts" + (lastFlight != nil && lastFlightSetBest ? " — new best! 🎉" : ""))
                .font(.headline)
                .foregroundStyle(Color.white)
            Text("Rare catches: \(rarePct)")
                .font(.headline)
                .foregroundStyle(Color.white)
            if lastFlight != nil, let attempt = lastFlightAttempt {
                Text("PLAY \(attempt) OF \(ArcadeAttemptStore.maxRecordedPerDay) — RECORDED")
                    .font(AppTheme.mono(12, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.75))
                if lastFlightSetDailyBest {
                    Text("NEW DAILY BEST")
                        .font(AppTheme.mono(12, weight: .bold))
                        .foregroundStyle(AppTheme.red)
                }
            }
            // The rare-catch meter (Dot Matrix scene upgrade):
            // 10 blocks, the caught share in the one red —
            // Account's meter language, on the end screen.
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i < rareBlocks(caught: rareCaught, appeared: rareAppeared)
                              ? AppTheme.red : Color.white.opacity(0.12))
                        .frame(height: 10)
                }
            }
            .frame(width: 190)
            if playsExhausted {
                playsUsedUpView
            } else {
                Button {
                    startFlight()
                } label: {
                    Text("Play Again")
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

    /// The rare-catch share as meter blocks (of 10), rounded.
    private func rareBlocks(caught: Int, appeared: Int) -> Int {
        guard appeared > 0 else { return 0 }
        return Int((Double(caught) / Double(appeared) * 10).rounded())
    }

    // MARK: - Flow

    private func loadDay() {
        engine?.stop()
        engine = nil
        lastFlight = nil
        lastFlightSetBest = false
        lastFlightAttempt = nil
        lastFlightSetDailyBest = false
        recorded = SevenSkiesProgress.load(date: selectedDate)
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .sevenSkies, date: selectedDate, hasRecord: recorded != nil)
        personalBest = SevenSkiesProgress.personalBest()
        dealtLevel = ArcadeLevelStore.currentLevel(for: .sevenSkies)
        refreshAccess()
    }

    private func startFlight() {
        // THE HARD CAP GATE (the user's order, 2026-12-04): a
        // flight may only BEGIN by claiming one of the day's 3
        // recorded slots — the claim IS the start permission,
        // taken before any engine exists. A refused claim (all
        // 3 used) starts nothing: the screen stays on the
        // briefing / results in their used-up state. There is
        // no unrecorded flight.
        guard let attempt = ArcadeAttemptStore.claimAttempt(
            game: .sevenSkies, date: selectedDate, hasRecord: recorded != nil)
        else {
            attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
                game: .sevenSkies, date: selectedDate, hasRecord: recorded != nil)
            return
        }
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .sevenSkies, date: selectedDate, hasRecord: recorded != nil)
        // The flight flies the rotation's CURRENT level sky —
        // peeked, not drawn: the draw happens when the flight
        // completes (finishFlight), so an abandoned flight never
        // consumes a level.
        activeLevel = ArcadeLevelStore.currentLevel(for: .sevenSkies)
        dealtLevel = activeLevel
        let eng = SevenSkiesEngine(schedule: SevenSkiesGenerator.schedule(level: activeLevel))
        eng.onFinish = { flight in
            finishFlight(flight, attempt: attempt)
        }
        engine = eng
        eng.start()
    }

    private func finishFlight(_ flightIn: SevenSkiesFlight, attempt: Int) {
        // Tag the flight with the level it was flown on — its
        // totals forever recompute from that level's sky.
        var flight = flightIn
        if flight.level == nil { flight.level = activeLevel }
        let previousBest = personalBest
        let outcome = SevenSkiesProgress.record(flight, date: selectedDate, attempt: attempt)
        lastFlightSetBest = false
        lastFlightSetDailyBest = false
        switch outcome {
        case .recorded(let attempt, let setDailyBest):
            lastFlightAttempt = attempt
            lastFlightSetDailyBest = setDailyBest
            // A recorded flight is real play: it counts this
            // game+date toward the shared 20 free games — ONCE:
            // recordPlayed is idempotent per game+date, so
            // recorded flights 2 and 3 never recount.
            PremiumAccess.recordPlayed(game: .rareSeven, date: selectedDate)
            recorded = SevenSkiesProgress.load(date: selectedDate)
            // History carries ONE row per game per day, holding
            // the day's best: written for the first recorded
            // flight, rewritten whenever a recorded flight sets
            // a new daily best (the flight passed IS that best).
            if attempt == 1 || setDailyBest {
                recordHistory(flight)
            }
            // Personal best: refresh from the store (this flight
            // included); a new best earns its own history row.
            personalBest = SevenSkiesProgress.personalBest()
            let total = SevenSkiesProgress.score(of: flight, date: selectedDate)
            if total > previousBest {
                lastFlightSetBest = true
                GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                                   game: "Seven Skies",
                                   detail: "New personal best — \(total) pts",
                                   won: true)
            }
            ReminderScheduler.cancelRemainingToday(for: .rareSeven)
        }
        lastFlight = flight
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .sevenSkies, date: selectedDate, hasRecord: recorded != nil)
        // EVERY completed flight draws the next level from the
        // rotation (the user's order: a new one every time, not
        // the same sky always).
        ArcadeLevelStore.drawNext(for: .sevenSkies)
        dealtLevel = ArcadeLevelStore.currentLevel(for: .sevenSkies)
        DailyStatusStore.refresh()
        refreshAccess()
    }

    /// The day's history row: ONE entry per game per day,
    /// carrying the day's best flight. Called for the first
    /// recorded flight and again whenever a recorded flight
    /// sets a new daily best — GameHistory.record replaces the
    /// same (date, game) entry, so the row always shows the
    /// best. The "sevenskies.recorded.<date>" flag is set on
    /// the way through (the free-games migration reads those
    /// flags as proof of play).
    private func recordHistory(_ flight: SevenSkiesFlight) {
        let key = "acct.\(AuthManager.currentStorageKey).sevenskies.recorded.\(GameCalendar.key(for: selectedDate))"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
        }
        // Totals and rare counts recompute from the FLIGHT's
        // own sky (its bank level's schedule, or its date's).
        let sched = flight.level.map { SevenSkiesGenerator.schedule(level: $0) }
            ?? SevenSkiesGenerator.schedule(for: selectedDate)
        let total = flight.total(schedule: sched)
        let rares = flight.caughtIndices.filter { sched[$0].tier >= 40 && sched[$0].tier != 60 }.count
        // The catchable-rare count varies by bank level now
        // (storms take a bigger share of the 7 specials as
        // levels rise), so the denominator is the schedule's
        // own count, not a fixed 5.
        let raresAppeared = sched.filter { $0.tier >= 40 && $0.tier != 60 }.count
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Seven Skies",
                           detail: "Flight \(total) pts · \(rares) of \(raresAppeared) rare skies",
                           won: rares >= 3)
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .rareSeven, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}

private func drawStarfield(_ context: inout GraphicsContext, size: CGSize) {
    var state: UInt32 = 0x2545F491
    func next() -> Double {
        state = state &* 1664525 &+ 1013904223
        return Double(state >> 8) / Double(1 << 24)
    }
    for _ in 0..<80 {
        let x = next() * size.width
        let y = next() * size.height * 0.72
        let r = 0.7 + next() * 0.9
        let opacity = 0.18 + 0.5 * (1 - y / max(1, size.height))
        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r,
                                            width: r * 2, height: r * 2)),
                     with: .color(.white.opacity(opacity)))
    }
}

/// The horizon grid (flight canvas only): three faint
/// DOTTED lines across the lower sky — the scene's quiet
/// geometry under the lanes, plus a slightly firmer dotted
/// horizon at the band's base.
private func drawHorizonGrid(_ context: inout GraphicsContext, size: CGSize) {
    for (frac, opacity) in [(0.58, 0.10), (0.74, 0.12), (0.90, 0.16)] {
        let y = size.height * frac
        var line = Path()
        line.move(to: CGPoint(x: 0, y: y))
        line.addLine(to: CGPoint(x: size.width, y: y))
        context.stroke(line, with: .color(.white.opacity(opacity)),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                          dash: [0.01, 7]))
    }
}

// MARK: - Flight view

/// The live flight, FULL-BLEED: the sky canvas runs edge to edge
/// (this view ignores the safe area; the scaffold does not pad
/// this tab), the score / best / countdown are HUD chips overlaid
/// on the sky's top corners, and the steer hint floats at the
/// sky's bottom for the first seconds of flight, then fades. The
/// bottom nav floats over the sky's bottom edge — no band of
/// dead space is reserved under the sky for it.
///
/// This is a separate view that OBSERVES the engine
/// (@ObservedObject): the engine is an ObservableObject held in
/// the parent's plain @State, and @Published updates do not
/// invalidate a view that merely reads them through a stored
/// property — the first build rendered exactly one frame (timer
/// pinned at 60s, plane frozen) even though the engine ticked and
/// the drag gesture updated targetY underneath. Observing the
/// engine here makes every tick re-render the canvas, so the drag
/// visibly steers and the countdown runs. The drag gesture is
/// attached to the canvas itself with a full-rectangle content
/// shape, so a drag anywhere on the sky steers the plane.
/// The starfield, shared by the backdrop and the flight
/// canvas: ~80 stars placed by a FIXED local hash (never
/// the schedule's seed — the stars are scenery, and the
/// seeded sky must stay bit-identical). Each star is a
/// 1–2pt white dot; opacity fades with depth so the top of
/// the sky sparkles and the horizon stays calm.
struct SevenSkiesFlightView: View {
    @ObservedObject var engine: SevenSkiesEngine
    /// The recorded personal best when the flight began; the HUD
    /// shows the live max of it and the current score.
    let personalBest: Int
    /// The bank level being flown (level banks, 2026-12-04),
    /// shown as a HUD chip like every other readout.
    let level: Int
    let safeTopInset: CGFloat
    let bottomInset: CGFloat
    let reduceMotion: Bool

    // MARK: Exclusion bands (user's order, 2026-12-02)

    /// Cloud-free zones, top and bottom: the sky PAINTS the full
    /// screen, but no phenomenon (and no decorative puff) may
    /// enter the top band — where the Score / Best / countdown
    /// HUD sits — or the bottom band — where the tab pill / CoD
    /// wheel floats. The projection between the engine's abstract
    /// fractions and pixels lives entirely in this view: bandTop
    /// is the first playable pixel row, bandBottomInset the
    /// height of the bottom exclusion measured from the screen's
    /// bottom edge, and bandY maps a flight fraction into the
    /// band between them. The ENGINE is untouched — it still
    /// works in full-height fractions, lane centres at
    /// (lane + 0.5) / 5, catch tolerance 0.1 — so the seeded
    /// schedule, the WHAT and WHEN of every phenomenon, and the
    /// parity fixtures are exactly as they were; only where a
    /// lane lands on screen moved, into the allowed band. The
    /// drag gesture projects through the same mapping in
    /// reverse, so catches resolve identically.
    private var bandTop: CGFloat { safeTopInset + 58 }
    private var bandBottomInset: CGFloat { bottomInset + 10 }

    private func bandY(_ frac: Double, height: CGFloat) -> CGFloat {
        let bandHeight = max(height - bandTop - bandBottomInset, 1)
        return bandTop + CGFloat(frac) * bandHeight
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                skyCanvas(size: geo.size)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                // Drag y is projected through the
                                // SAME band mapping the canvas draws
                                // with, so the plane tracks the
                                // finger inside the play band.
                                let top = bandTop
                                let height = max(geo.size.height - top - bandBottomInset, 1)
                                engine.targetY = min(0.96, max(0.04,
                                    (value.location.y - top) / height))
                            }
                    )

                hud

                // The steer hint, floating at the bottom of the
                // sky (above the nav the sky runs under): present
                // as the flight starts, gone once the player has
                // had a few seconds at the controls.
                VStack {
                    Spacer()
                    Text("Drag to steer — catch the rare skies")
                        .font(.caption.bold())
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .padding(.bottom, bottomInset + 6)
                        .opacity(engine.elapsedDs < 30 ? 1 : 0)
                        .animation(.easeOut(duration: 0.6), value: engine.elapsedDs < 30)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    /// HUD chips overlaid on the sky (Dot Matrix): mono
    /// readouts in dotted capsules — SCORE + STAGE at the top
    /// left, TIME (counting down, m:ss) + BEST at the top
    /// right.
    private var hud: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                hudChip("SCORE \(engine.score)")
                hudChip("LEVEL \(level)")
                hudChip("STAGE \(engine.stage + 1)")
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                hudChip("TIME \(timeLeftString)")
                hudChip("BEST \(max(personalBest, engine.score))")
            }
        }
        .padding(.top, safeTopInset + 8)
        .padding(.horizontal, 12)
    }

    /// The countdown as m:ss (0:47 at 47 seconds left).
    private var timeLeftString: String {
        let secs = max(0, 60 - Int(engine.elapsedDs / 10))
        return "\(secs / 60):\(String(format: "%02d", secs % 60))"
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

    private func skyCanvas(size: CGSize) -> some View {
        Canvas { context, canvasSize in
            // The night sky (Dot Matrix), painted wall to
            // wall: deep blue-black at the top dissolving
            // into the app's true black — the same radial the
            // briefing backdrop uses, so there is no seam.
            let rect = CGRect(origin: .zero, size: canvasSize)
            context.fill(Path(rect), with: .radialGradient(
                Gradient(colors: [Color(red: 0.106, green: 0.157, blue: 0.212),
                                  AppTheme.background]),
                center: CGPoint(x: canvasSize.width / 2, y: 0),
                startRadius: 0,
                endRadius: canvasSize.height * 0.9))

            // Scenery (Dot Matrix scene upgrade): the dotted
            // starfield over the whole sky, then the horizon
            // grid's faint dotted lines across the lower sky —
            // both pure decoration, drawn before anything that
            // flies.
            drawStarfield(&context, size: canvasSize)
            drawHorizonGrid(&context, size: canvasSize)

            let planeX = canvasSize.width * 0.15
            let now = engine.elapsedDs
            // Parallax drift: two layers of faint distant puffs,
            // scrolling at different rates (still with reduced
            // motion) — and at the flight's progression speed, so
            // the world visibly hurries as the plane levels up.
            if !reduceMotion {
                for layer in 0..<2 {
                    let speed = (layer == 0 ? 12.0 : 26.0) * engine.speedMultiplier
                    let yBase = layer == 0 ? 0.22 : 0.68
                    for k in 0..<4 {
                        let phase = (now * speed / 10 + Double(k) * 190 + Double(layer) * 90)
                            .truncatingRemainder(dividingBy: canvasSize.width + 160)
                        let x = canvasSize.width + 80 - phase
                        let y = bandY(yBase + 0.09 * Double((k % 3) - 1), height: canvasSize.height)
                        drawPuff(&context, center: CGPoint(x: x, y: y),
                                 scale: layer == 0 ? 0.7 : 1.0,
                                 color: .white.opacity(0.10))
                    }
                }
            }

            // Phenomena: x runs from the right edge (at spawn) to the
            // plane (at crossing); y is the lane centre. Caught
            // phenomena — and HIT storm cells — are gone.
            for (idx, p) in engine.schedule.enumerated() {
                if engine.caught.contains(idx) || engine.stormHits.contains(idx) { continue }
                let spawnX = canvasSize.width + 40
                let progress = (now - Double(p.timeDs)) / Double(p.crossingDs - p.timeDs)
                guard progress >= -0.05, progress <= 1.15 else { continue }
                let x = spawnX + (planeX - spawnX) * progress
                let y = bandY((Double(p.lane) + 0.5) / 5.0, height: canvasSize.height)
                drawPhenomenon(&context, p, center: CGPoint(x: x, y: y))
            }

            // Catch labels: "+tier" floats up from the plane —
            // and a storm hit floats a red "−25" instead (the
            // hazard making its cost felt, not a reward).
            for label in engine.labels {
                let p = engine.schedule[label.index]
                let age = (now - label.bornDs) / 9.0
                let y = bandY(engine.planeY, height: canvasSize.height) - CGFloat(age) * 34
                let isStorm = p.tier == 60
                context.draw(
                    Text(isStorm ? "−\(SevenSkiesFlight.stormPenalty)" : "+\(p.tier)")
                        .font(.headline.bold())
                        .foregroundColor(isStorm
                            ? Color.red.opacity(1 - age * 0.7)
                            : .primary.opacity(1 - age * 0.7)),
                    at: CGPoint(x: planeX + 34, y: y))
            }

            // The plane — drawn sprite, banking toward the drag
            // target, with a gentle bob and a turbulence shake.
            var shake: CGFloat = 0
            if engine.inTurbulence && !reduceMotion {
                shake = CGFloat(sin(now * 9)) * 5
            }
            let bob = reduceMotion ? 0 : CGFloat(sin(now / 3.5)) * 2.5
            let planePoint = CGPoint(x: planeX,
                                     y: bandY(engine.planeY, height: canvasSize.height) + shake + bob)
            let bank = max(-0.4, min(0.4, (engine.targetY - engine.planeY) * 1.2))

            // The plane's DOTTED WAKE (scene upgrade): a short
            // trail of shrinking dots streaming behind the tail
            // along a gentle sine — the Dot Matrix echo of a
            // contrail, present at every stage (the sprite's own
            // contrails remain the ladder's flourish on top).
            if !reduceMotion {
                for k in 1...12 {
                    let t = Double(k) / 12.0
                    let wx = planePoint.x - 34 - CGFloat(k) * 9
                    let wy = planePoint.y + CGFloat(sin(now / 2.2 - t * 3.2)) * 3 * CGFloat(t)
                        + shake * CGFloat(1 - t)
                    let r = 2.4 * (1 - t) + 0.5
                    context.fill(Path(ellipseIn: CGRect(x: wx - r, y: wy - r,
                                                        width: r * 2, height: r * 2)),
                                 with: .color(.white.opacity(0.38 * (1 - t))))
                }
            }

            PlaneSprite.draw(&context, center: planePoint, stage: engine.stage,
                             bank: bank, now: now, reduceMotion: reduceMotion)

            // Stage-up flourish: for ~0.9 s of flight time after a
            // 100-point threshold is crossed, an expanding ring
            // bursts around the plane under a "STAGE UP!" tag —
            // the level-up is a moment, not just a faster clock.
            if now < engine.stageUpUntilDs {
                let remain = (engine.stageUpUntilDs - now) / 9.0   // 1 → 0
                let r = 22 + CGFloat(1 - remain) * 30
                let ring = CGRect(x: planePoint.x - r, y: planePoint.y - r * 0.7,
                                  width: r * 2, height: r * 1.4)
                // Dot Matrix flourish: the ring is DOTTED and
                // the tag is red mono — the one accent marks
                // the moment.
                context.stroke(Path(ellipseIn: ring),
                               with: .color(AppTheme.red.opacity(remain * 0.9)),
                               style: StrokeStyle(lineWidth: 2.5, lineCap: .round,
                                                  dash: [0.01, 6]))
                context.draw(
                    Text("STAGE UP!")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.red.opacity(remain)),
                    at: CGPoint(x: planeX, y: planePoint.y - 52))
            }
        }
    }

    /// One cloud puff (three overlapping ellipses). With an
    /// `outlineColor` (Dot Matrix), each ellipse ALSO wears the
    /// dotted outline in that colour over its fill — the way
    /// clouds read on the night sky; without one it is the
    /// plain filled puff the parallax layers use.
    private func drawPuff(_ context: inout GraphicsContext, center: CGPoint,
                          scale: CGFloat, color: Color,
                          outlineColor: Color? = nil) {
        for (dx, dy, r) in [(0.0, 0.0, 16.0), (-13.0, 3.0, 11.0), (13.0, 3.0, 12.0)] {
            let rect = CGRect(x: center.x + dx * scale - r * scale,
                              y: center.y + dy * scale - r * scale * 0.7,
                              width: r * scale * 2, height: r * scale * 1.4)
            let path = Path(ellipseIn: rect)
            context.fill(path, with: .color(color))
            if let outlineColor {
                context.stroke(path, with: .color(outlineColor),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                                  dash: [0.01, 5]))
            }
        }
    }

    private func drawPhenomenon(_ context: inout GraphicsContext,
                                _ p: SkyPhenomenon, center: CGPoint) {
        switch p.tier {
        case 10:  // cumulus puff — Dot Matrix: a faint fill in a
            // dotted white outline on the night sky
            drawPuff(&context, center: center, scale: 1.0,
                     color: .white.opacity(0.07), outlineColor: .white.opacity(0.75))
        case 25:  // cirrus streak — dotted strokes now
            let rect = CGRect(x: center.x - 30, y: center.y - 3, width: 60, height: 6)
            context.stroke(Path(roundedRect: rect, cornerRadius: 3),
                           with: .color(.white.opacity(0.7)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                              dash: [0.01, 5]))
            let rect2 = CGRect(x: center.x - 20, y: center.y + 5, width: 40, height: 4)
            context.stroke(Path(roundedRect: rect2, cornerRadius: 2),
                           with: .color(.white.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                              dash: [0.01, 5]))
        case 40:  // cumulonimbus tower — dotted outlines, a
            // touch more presence than the cumulus
            drawPuff(&context, center: CGPoint(x: center.x, y: center.y - 12),
                     scale: 1.25, color: .white.opacity(0.10),
                     outlineColor: .white.opacity(0.9))
            drawPuff(&context, center: CGPoint(x: center.x, y: center.y + 8),
                     scale: 1.1, color: .white.opacity(0.08),
                     outlineColor: .white.opacity(0.8))
        case 60:  // storm cell: a HAZARD — big, dark, menacing
            // charcoal cloud with twin bolts, unmistakably not a
            // friendly white cloud: it costs 25 points, so it has
            // to read as danger at a glance (2026-12-02). Dot
            // Matrix adds the design's alert: the RED outline.
            drawPuff(&context, center: center, scale: 1.3,
                     color: Color(red: 0.16, green: 0.19, blue: 0.26),
                     outlineColor: AppTheme.red)
            drawPuff(&context, center: CGPoint(x: center.x, y: center.y + 7), scale: 1.15,
                     color: Color(red: 0.23, green: 0.27, blue: 0.36),
                     outlineColor: AppTheme.red.opacity(0.8))
            for dx in [2.0, -11.0] {
                var bolt = Path()
                bolt.move(to: CGPoint(x: center.x + dx + 2, y: center.y + 10))
                bolt.addLine(to: CGPoint(x: center.x + dx - 5, y: center.y + 22))
                bolt.addLine(to: CGPoint(x: center.x + dx + 1, y: center.y + 22))
                bolt.addLine(to: CGPoint(x: center.x + dx - 3, y: center.y + 34))
                bolt.addLine(to: CGPoint(x: center.x + dx + 7, y: center.y + 19))
                bolt.addLine(to: CGPoint(x: center.x + dx + 1, y: center.y + 19))
                context.fill(bolt, with: .color(.yellow))
            }
        case 85:  // lenticular disc: stacked smooth ellipses,
            // dimmed for the night sky
            for (dy, w) in [(-7.0, 30.0), (0.0, 42.0), (7.0, 30.0)] {
                let rect = CGRect(x: center.x - w, y: center.y + dy - 4,
                                  width: w * 2, height: 8)
                context.fill(Path(ellipseIn: rect),
                             with: .color(Color(red: 0.98, green: 0.90, blue: 0.82).opacity(0.8)))
            }
        case 100: // noctilucent: glowing wavy band
            var wave = Path()
            wave.move(to: CGPoint(x: center.x - 34, y: center.y))
            for k in 0...6 {
                wave.addLine(to: CGPoint(x: center.x - 34 + Double(k) * 11.3,
                                         y: center.y + (k % 2 == 0 ? -4 : 4)))
            }
            context.stroke(wave, with: .color(Color(red: 0.45, green: 0.95, blue: 1.0)),
                           lineWidth: 3)
            context.stroke(wave, with: .color(Color(red: 0.45, green: 0.95, blue: 1.0).opacity(0.35)),
                           lineWidth: 8)
        default:
            drawPuff(&context, center: center, scale: 1.0,
                     color: .white.opacity(0.07), outlineColor: .white.opacity(0.75))
        }

        // Mono tier label riding above the cloud (scene
        // upgrade): every phenomenon announces its value in
        // the chrome voice; the storm announces its cost.
        let isStorm = p.tier == 60
        context.draw(
            Text(isStorm ? "⚡ −\(SevenSkiesFlight.stormPenalty)" : "\(p.tier)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(isStorm ? AppTheme.red : Color.white.opacity(0.8)),
            at: CGPoint(x: center.x, y: center.y - 32))
        if isStorm {
            // The storm's red ring: a dotted red ellipse
            // around the cell — danger, circled.
            let ringRect = CGRect(x: center.x - 42, y: center.y - 27,
                                  width: 84, height: 54)
            context.stroke(Path(ellipseIn: ringRect),
                           with: .color(AppTheme.red.opacity(0.85)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                              dash: [0.01, 5.5]))
        }
    }
}
