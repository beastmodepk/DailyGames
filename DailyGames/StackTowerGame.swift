import SwiftUI

// Stack Tower — the Arcade timing game (new game; integration
// adds the `.stackTower` cases to PlayedGame and ReminderGame,
// the OptionalGame / tab / DailyStatus / reminder-planner
// wiring — this file is self-contained apart from those cases).
//
// Pure timing, one tap. A block slides back and forth above the
// tower; tapping DROP (or tapping the scene) drops it. The part
// hanging over the edge of the block below falls away — the
// tower's new top width is exactly the overlap. A PERFECT drop
// (the moving block's centre within `perfectEpsilon` of the top
// block's centre) keeps the full width, flashes red and counts
// a perfect. A complete miss (zero overlap) ends the run.
// Score = floors stacked (blocks successfully placed above the
// base). The slide speeds up with every floor.
//
// The game maths lives in ONE pure, Foundation-only type
// (StackTowerLogic): no SwiftUI, no timers, no randomness — the
// view layer only animates a clock and feeds positions in, and
// validation/stress_stack_tower.py mirrors the trim / perfect /
// miss maths exactly over 5,000 random drop sequences.
//
// SCORING & RECORDING (mirrors Seven Skies exactly): exactly
// 3 runs of a date can be played (the shared ArcadeAttemptStore
// HARD CAP, 2026-12-04) — a run may only start by claiming one
// of the day's 3 slots, every completed run is recorded, and
// the day's BEST recorded run is the stored one — it counts
// the game+date once in the shared 20-free-games pool via
// PremiumAccess however many of the 3 slots are used. When
// the 3 are used the day is done: no fourth run can start.
// The personal best is the best RECORDED score, recomputed
// from the per-date records in the per-account store. A run
// "wins" its history row at 10+ floors
// (StackTowerProgress.wonBar).
//
// LEVEL BANKS (2026-12-04, the user's order): a run no longer
// always plays the one fixed configuration — it plays a BANK
// LEVEL's config (ArcadeLevels.stackTowerLevel: starting
// width, base speed, speed ramp; level 1 IS the original
// configuration), dealt fresh every game by the per-account
// rotation (ArcadeLevelStore). The logic takes the config at
// init (StackTowerLogic.Config); the maths is untouched.
//
// FULL SCREEN (2026-12-04, the user's order, same round as
// Rooftop Runner): the playing scene used to sit in a 430pt
// dotted box with dead screen around it. While playing, the
// scene is now FULL-BLEED — it fills the whole screen area
// edge to edge, the date pager / HUD / DROP button float over
// it, and a tap anywhere on the scene drops the block. The
// scene paints on an oversized, offset layer whose overflow
// covers the scaffold's inset zones (under the status bar,
// behind the bottom bar) while the tower anchors to the tab
// frame's own coordinates, so the picture is identical whether
// or not the overflow is clipped by the tab container. The
// trim / perfect / miss logic is UNCHANGED.
//
// BRIEFING FIRST (2026-12-04, the user's order): Stack Tower
// opens on a BRIEFING screen — Seven Skies' briefing pattern
// in this game's own words (name, drawn motif, how-to, best,
// LEVEL, the PLAY n OF 3 status, one big red start button) —
// and NEVER starts on its own. Only the briefing's START
// STACKING button (or Play Again on the game-over state)
// starts a run; leaving the tab mid-run abandons the run back
// to the briefing.
//
// REDESIGN (2026-12-04, the user's approved preview): the
// block sweeps 30% slower at every level (StackTowerLogic
// .speedScale — the raw speed curve is unchanged, the
// effective speed is the curve × 0.7); the in-game HUD is a
// big centred floor count with a PERFECT streak pill and a
// transient feedback word, dotted guide lines mark the stack
// zone's edges, and a WIDTH readout tracks the moving block's
// width; the briefing's best / level / play lines are a row
// of dotted stat chips. Everything else — briefing first, tap
// anywhere to drop, the hard cap, the level rotation — is as
// it was.

// MARK: - Pure logic

/// One block of the tower, in normalized space: the base block
/// has width 1.0 centred at 0, so the whole game lives on the
/// interval [-0.5, 0.5]. `offset` is the block's centre.
struct StackBlock: Codable, Equatable {
    var offset: Double
    var width: Double

    var left: Double { offset - width / 2 }
    var right: Double { offset + width / 2 }
}

/// The result of one drop. `placed` carries the trimmed block's
/// geometry; `perfect` keeps the block below's geometry exactly;
/// `missed` ends the run (no block is added).
enum DropOutcome: Equatable {
    case placed(newWidth: Double, newOffset: Double)
    case perfect
    case missed
}

/// The Stack Tower engine: the tower, the moving block's motion
/// and the trim maths. Deterministic — the same position
/// sequence always produces the same tower.
struct StackTowerLogic: Equatable {
    /// A drop whose centre lands within this distance of the top
    /// block's centre (normalized units; the base is 1.0 wide)
    /// is PERFECT: 4% of the base width — forgiving enough to
    /// chase, tight enough to matter once the tower narrows.
    static let perfectEpsilon = 0.04

    /// The moving block's centre oscillates in
    /// [-slideAmplitude, +slideAmplitude] — deliberately WIDER
    /// than the base ([-0.5, 0.5]), so a late tap can miss the
    /// tower entirely.
    static let slideAmplitude = 1.1

    /// Slide speed in normalized units per second, and its
    /// per-floor increase — the RAW curve: floor 0 slides at
    /// 0.90 u/s (crossing the tower in ~1.1 s), each stacked
    /// floor adds 0.12 u/s, capped at 3.0 u/s. The EFFECTIVE
    /// speed is always this curve × `speedScale` (below).
    static let baseSpeed = 0.90
    static let speedPerFloor = 0.12
    static let maxSpeed = 3.0

    /// The redesign's slower block (the user's approved order,
    /// 2026-12-04): the moving block sweeps 30% slower than the
    /// original build at EVERY level and floor — the whole raw
    /// curve (bank base, per-floor ramp and the cap alike) is
    /// scaled by this one factor where speeds are computed, so
    /// the effective speed is exactly the old curve × 0.7
    /// everywhere. Difficulty still rises the way it always
    /// did: the bank's narrower starting widths as levels rise.
    static let speedScale = 0.7

    static func speed(forFloor floor: Int) -> Double {
        speedScale * min(baseSpeed + speedPerFloor * Double(max(floor, 0)), maxSpeed)
    }

    /// A run configuration (level banks, 2026-12-04): the base
    /// block's starting width and the slide-speed ramp for one
    /// run. The STANDARD config is the game's original setup —
    /// and exactly bank level 1; higher levels narrow the base
    /// and quicken the slide (ArcadeLevels.stackTowerLevel).
    /// The trim / perfect / miss maths never sees the config
    /// except through the base width it starts from and the
    /// speed the view's clock runs at.
    struct Config: Equatable {
        var startWidth: Double
        var baseSpeed: Double
        var speedPerFloor: Double
        var maxSpeed: Double

        static let standard = Config(startWidth: 1.0, baseSpeed: 0.90,
                                     speedPerFloor: 0.12, maxSpeed: 3.0)

        /// The effective sweep speed: the config's raw curve
        /// (capped at maxSpeed) × the redesign's speedScale —
        /// 30% slower than the original build at every floor.
        func speed(forFloor floor: Int) -> Double {
            StackTowerLogic.speedScale
                * min(baseSpeed + speedPerFloor * Double(max(floor, 0)), maxSpeed)
        }
    }

    /// This run's configuration (`.standard` unless a bank
    /// level dealt otherwise).
    let config: Config

    init(config: Config = .standard) {
        self.config = config
        self.tower = [StackBlock(offset: 0, width: config.startWidth)]
    }

    /// The tower, base first. Never empty: element 0 is the base.
    private(set) var tower: [StackBlock]
    /// Perfect drops so far this run.
    private(set) var perfects = 0
    /// True once a drop has missed completely — the run is over
    /// and further drops are refused (they return `.missed`
    /// without changing the tower).
    private(set) var isOver = false

    /// Score: floors stacked above the base.
    var floors: Int { tower.count - 1 }
    var topBlock: StackBlock { tower[tower.count - 1] }
    /// The moving block always starts a floor at the top block's
    /// width — what falls away is never regained.
    var movingWidth: Double { topBlock.width }
    var currentSpeed: Double { config.speed(forFloor: floors) }

    /// The WIDTH readout (the redesign, 2026-12-04): the moving
    /// block's width as a fraction of the run's STARTING width
    /// (1.0 on the first floor, shrinking as overhangs trim the
    /// block), and the readout's number — that fraction in
    /// sixteenths, so a block at 75% of its start reads
    /// "WIDTH 12" beside a bar filled to 75%.
    var widthFraction: Double {
        config.startWidth > 0 ? movingWidth / config.startWidth : 0
    }
    var widthUnits: Int {
        max(1, Int((16 * widthFraction).rounded()))
    }

    /// The moving block's centre at `time` seconds into the
    /// CURRENT floor (the view restarts the floor clock after
    /// every placed block, so a speed-up never teleports the
    /// block mid-flight). A triangle wave: the block starts at
    /// -slideAmplitude moving right at `currentSpeed`, bounces
    /// at +slideAmplitude, and so on.
    func movingPosition(atTime time: Double) -> Double {
        let amplitude = Self.slideAmplitude
        let cycle = 4 * amplitude               // out and back, in units
        var phase = (max(time, 0) * currentSpeed)
            .truncatingRemainder(dividingBy: cycle)
        if phase < 0 { phase += cycle }
        if phase <= 2 * amplitude {
            return -amplitude + phase
        }
        return amplitude - (phase - 2 * amplitude)
    }

    /// Drops the moving block from centre position `pos` and
    /// applies the trim maths exactly:
    ///   overlap interval = [max(lefts), min(rights)] of the
    ///   moving block against the top block;
    ///   overlap <= 0            -> missed, the run ends;
    ///   centre within epsilon   -> perfect, full width kept;
    ///   otherwise               -> placed, the tower's new top
    ///   is the overlap interval itself.
    @discardableResult
    mutating func drop(atPosition pos: Double) -> DropOutcome {
        guard !isOver else { return .missed }
        let top = topBlock
        let moving = StackBlock(offset: pos, width: movingWidth)
        let overlapLeft = max(moving.left, top.left)
        let overlapRight = min(moving.right, top.right)
        let overlap = overlapRight - overlapLeft
        guard overlap > 0 else {
            isOver = true
            return .missed
        }
        if abs(pos - top.offset) <= Self.perfectEpsilon {
            tower.append(top)
            perfects += 1
            return .perfect
        }
        let block = StackBlock(offset: (overlapLeft + overlapRight) / 2,
                               width: overlap)
        tower.append(block)
        return .placed(newWidth: block.width, newOffset: block.offset)
    }
}

// MARK: - Recording

/// One completed run's record: floors stacked and perfects hit.
struct StackTowerRun: Codable, Equatable {
    var floors: Int
    var perfects: Int
}

/// Per-date Stack Tower recordings, keyed
/// "stacktower.<yyyy-MM-dd>" inside the per-account namespace
/// (same pattern as SevenSkiesProgress). The stored run is the
/// day's BEST recorded run: 3 runs a day, each claimed at its
/// start (ArcadeAttemptStore's hard cap), and a recorded run
/// replaces the stored one only when it stacks more floors
/// (the user's order, 2026-12-04).
enum StackTowerProgress {
    /// The history "won" bar: a recorded run at or above this
    /// many floors records a win.
    static let wonBar = 10

    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).stacktower.\(GameCalendar.key(for: date))"
    }

    static func load(date: Date) -> StackTowerRun? {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let run = try? JSONDecoder().decode(StackTowerRun.self, from: data)
        else { return nil }
        return run
    }

    static func hasRecordedRun(date: Date) -> Bool { load(date: date) != nil }

    private static func save(_ run: StackTowerRun, date: Date) {
        if let data = try? JSONEncoder().encode(run) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }

    /// Records a completed run in the slot it claimed at its
    /// start (`attempt`, from ArcadeAttemptStore.claimAttempt
    /// — the hard cap means a run only ever completes with a
    /// slot in hand, so every completed run is recorded); the
    /// run is stored when it is the day's first recorded run or
    /// it beats the stored best (more floors — the game's
    /// score).
    @discardableResult
    static func record(_ run: StackTowerRun, date: Date, attempt: Int) -> ArcadeRecordOutcome {
        let existing = load(date: date)
        let setBest = existing.map { run.floors > $0.floors } ?? false
        if existing == nil || setBest { save(run, date: date) }
        return .recorded(attempt: attempt, setDailyBest: setBest)
    }

    /// The personal best: the highest floors among ALL recorded
    /// (best-of-date) runs in this account's store, across every
    /// date. Recomputed from the stored runs, so it can never
    /// drift from the recordings it summarises (the Seven Skies
    /// pattern). The per-date keys end in the date itself; the
    /// "….recorded.<date>" once-only history flags share the
    /// prefix but their suffix is not a bare date, so they are
    /// skipped.
    static func personalBest() -> Int {
        let prefix = "acct.\(AuthManager.currentStorageKey).stacktower."
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var best = 0
        for storedKey in UserDefaults.standard.dictionaryRepresentation().keys {
            guard storedKey.hasPrefix(prefix) else { continue }
            let suffix = String(storedKey.dropFirst(prefix.count))
            guard suffix.count == 10, let date = f.date(from: suffix),
                  let run = load(date: date) else { continue }
            best = max(best, run.floors)
        }
        return best
    }
}

// MARK: - View

struct StackTowerView: View {
    @Binding var selectedDate: Date

    private enum Phase { case ready, playing, gameOver }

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

    /// The used-up block shown where the game-over screen's
    /// Play Again control would be when the day's plays are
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

    @State private var phase: Phase = .ready
    @State private var logic = StackTowerLogic()
    @State private var recorded: StackTowerRun? = nil
    @State private var lastRun: StackTowerRun? = nil
    @State private var lastRunSetBest = false
    /// The 3-plays-a-day HARD CAP (2026-12-04): the slot the
    /// last run took, whether it set a new daily best, and how
    /// many of the shown date's slots are used — the briefing
    /// and game-over status lines read from these.
    @State private var lastRunAttempt: Int? = nil
    /// The slot the run in progress claimed at its start
    /// (startRun's hard-cap claim): finishRun records the run
    /// in exactly this slot. Only ever read after startRun has
    /// claimed — a run can only be in progress with a claim.
    @State private var claimedAttempt: Int = 0
    @State private var lastRunSetDailyBest = false
    @State private var attemptsUsedToday = 0
    @State private var personalBest = 0
    /// The wall-clock start of the current floor: the moving
    /// block's position is a pure function of the time since
    /// this instant (see StackTowerLogic.movingPosition), reset
    /// after every placed block so a speed-up starts the new
    /// floor cleanly from the left edge.
    @State private var floorStartedAt = Date()
    /// While the clock is before this instant, the tower's top
    /// block flashes red — the perfect-drop celebration.
    @State private var perfectFlashUntil = Date.distantPast
    /// The redesign's PERFECT streak (2026-12-04): consecutive
    /// perfect drops this run — the score header's pill shows
    /// it while it lives; a trimmed drop resets it to zero.
    @State private var perfectStreak = 0
    /// The redesign's feedback word: "PERFECT!" or "GOOD",
    /// flashed above the moving block on each drop while the
    /// clock is before `feedbackUntil`.
    @State private var feedbackWord = ""
    @State private var feedbackUntil = Date.distantPast
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft
    /// Level banks (2026-12-04): the level the NEXT run will
    /// play (peeked from the per-account rotation — peeking
    /// never consumes) and the level the run in progress was
    /// dealt. The draw happens when a run ends (finishRun).
    @State private var dealtLevel: Int = 1
    @State private var activeLevel: Int = 1

    var body: some View {
        ZStack(alignment: .top) {
            // Layer 1: while playing, the full-bleed tower scene
            // — edge to edge, no box, no border (see the header
            // note). The ready / game-over states have no scene
            // layer; the AppBackdrop behind the ZStack is theirs.
            if canPlay && phase == .playing {
                scene
            }

            // Layer 2: the chrome column — the shared date
            // pager, the free-games countdown, and the state
            // content, floating over the scene. Only its real
            // controls are hit-testable, so while playing a tap
            // anywhere else falls through to the scene and
            // drops the block (the pager keeps its own taps).
            VStack(spacing: 12) {
                DatePagerView(selectedDate: $selectedDate)

                if canPlay && PremiumAccess.showCountdownWarning {
                    FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
                }

                if !canPlay {
                    Spacer(minLength: 0)
                    ProLockView(gameTitle: "Stack Tower") {
                        refreshAccess()
                    }
                    .padding(.horizontal)
                    Spacer(minLength: 0)
                } else {
                    switch phase {
                    case .ready: briefingView
                    case .playing: playingChrome
                    case .gameOver: gameOverView
                    }
                }
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AppBackdrop() }
        .onAppear { loadDay() }
        .onChange(of: selectedDate) { _, _ in loadDay() }
        // Opening this screen NEVER starts a run (the user's
        // order, 2026-12-04): the phase starts at .ready and
        // loadDay resets to it, and leaving the tab mid-run
        // abandons the run back to the briefing — an abandoned
        // run stores no score (a run records only when it ends
        // on a miss), but it WAS started, so it has used one of
        // the day's 3 plays: the hard cap claims a play when it
        // begins. Only the briefing's button starts a run.
        .onDisappear {
            if phase == .playing {
                phase = .ready
                logic = StackTowerLogic()
            }
        }
    }

    // MARK: States

    /// The BRIEFING — Seven Skies' briefing pattern, component
    /// for component, in Stack Tower's own words: the game
    /// name, the drawn motif (the mini tower), the how-to, the
    /// stat chips (BEST / LEVEL / PLAY n OF 3 — the redesign's
    /// polish, 2026-12-04), and the one big red start button.
    /// The run starts ONLY from that button.
    private var briefingView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            MicroLabel(text: "STACK TOWER // ARCADE")
            miniTowerPreview
            Text("Tap to drop the sliding block onto the tower. Whatever hangs over the edge falls away. Land a PERFECT drop to keep your full width and build your streak. Miss completely and the run ends. Your score is your floors.")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            briefingStatChips
            if playsExhausted {
                Text(attemptsStatusText)
                    .font(AppTheme.mono(11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            } else {
                Text("Best of the day is your score. A new tower every game — each game deals the next of 15 setups.")
                    .font(AppTheme.mono(11))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
            if !playsExhausted {
                Button {
                    startRun()
                } label: {
                    Text("START STACKING")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(RedButtonStyle())
            }
            Spacer(minLength: 0)
        }
    }

    /// The briefing's stat chips (the redesign, 2026-12-04 —
    /// the approved preview): BEST n FLOORS · LEVEL n · PLAY
    /// n OF 3 as a row of dotted chips, replacing the loose
    /// best / level / status text lines. PLAY reads the NEXT
    /// play's number, capped at the day's 3.
    private var briefingStatChips: some View {
        HStack(spacing: 8) {
            statChip("BEST", "\(personalBest) FLOORS")
            statChip("LEVEL", "\(dealtLevel)")
            statChip("PLAY", "\(min(attemptsUsedToday + 1, ArcadeAttemptStore.maxRecordedPerDay)) OF \(ArcadeAttemptStore.maxRecordedPerDay)")
        }
    }

    private func statChip(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(AppTheme.mono(9, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.5))
            Text(value)
                .font(AppTheme.mono(13, weight: .bold))
                .foregroundStyle(Color.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .dottedSurface(cornerRadius: 10)
    }

    /// A static dotted preview of a small tower on the briefing
    /// — the briefing's drawn motif; scenery only, the real scene is the `scene` layer.
    private var miniTowerPreview: some View {
        VStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3)
                    .fill(i == 0 ? AppTheme.red : Color.white.opacity(0.22))
                    .frame(width: 150 - CGFloat(i) * 22, height: 13)
            }
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white.opacity(0.45))
                .frame(width: 172, height: 13)
        }
        .padding(14)
        .dottedSurface(cornerRadius: 14)
    }

    /// The playing-state chrome, floating over the full-bleed
    /// scene (the redesign, 2026-12-04 — the approved preview):
    /// the big centred score under the pager, and at the
    /// bottom the WIDTH readout over the DROP button + hint.
    /// The old corner-chip HUD (FLOORS / PERFECT / LEVEL /
    /// BEST) is gone — the level and best live on the briefing
    /// now, the streak pill rides under the score.
    private var playingChrome: some View {
        VStack(spacing: 12) {
            scoreHeader
            Spacer(minLength: 0)
            widthReadout
            Button {
                dropNow()
            } label: {
                Text("DROP")
                    .font(.headline)
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
            Text("or tap anywhere to drop")
                .font(AppTheme.mono(11))
                .foregroundStyle(AppTheme.dimText)
        }
    }

    /// The big centred score: the floor count, large, with its
    /// FLOORS label — and, while a perfect streak lives, the
    /// red PERFECT ×n pill under it.
    private var scoreHeader: some View {
        VStack(spacing: 4) {
            Text("\(logic.floors)")
                .font(.system(size: 52, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white)
            Text("FLOORS")
                .font(AppTheme.mono(12, weight: .bold))
                .tracking(3)
                .foregroundStyle(Color.white.opacity(0.6))
            if perfectStreak > 0 {
                Text("PERFECT ×\(perfectStreak)")
                    .font(AppTheme.mono(12, weight: .bold))
                    .foregroundStyle(AppTheme.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .dottedSurface(cornerRadius: 999)
                    .padding(.top, 4)
            }
        }
        .allowsHitTesting(false)
    }

    /// The WIDTH readout, above the DROP button (in the
    /// preview it sits above the bottom bar): "WIDTH n" — the
    /// moving block's width in sixteenths of the run's starting
    /// width — with a slim bar filled to the same fraction,
    /// shrinking as overhangs trim the block.
    private var widthReadout: some View {
        HStack(spacing: 10) {
            Text("WIDTH \(logic.widthUnits)")
                .font(AppTheme.mono(12, weight: .bold))
                .foregroundStyle(Color.white)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .stroke(Color.white.opacity(0.35),
                                style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    Capsule()
                        .fill(AppTheme.red)
                        .frame(width: max(3, geo.size.width
                                            * CGFloat(logic.widthFraction)))
                }
            }
            .frame(height: 7)
        }
        .allowsHitTesting(false)
    }

    /// The tower scene, FULL-BLEED. TimelineView drives the
    /// slide in the VIEW layer only — every frame it asks the
    /// pure logic where the moving block is at this instant;
    /// the logic type itself never sees a clock. The
    /// GeometryReader's frame (the tab's whole frame) is the
    /// tap layer's hit area — a tap anywhere drops the block —
    /// while the painting layer inside is oversized and offset
    /// so its overflow covers the scaffold's inset zones above
    /// and below the frame (see the header note); the tower
    /// anchors to the frame's own coordinates, so the picture
    /// is identical whether or not the overflow paints.
    private var scene: some View {
        GeometryReader { geo in
            let topOverflow = geo.frame(in: .global).minY
            TimelineView(.animation) { timeline in
                sceneContents(size: geo.size, topOverflow: topOverflow,
                              now: timeline.date)
                    .frame(width: geo.size.width,
                           height: geo.size.height + topOverflow + 220)
                    .offset(y: -topOverflow)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { dropNow() }
    }

    private func sceneContents(size: CGSize, topOverflow: CGFloat, now: Date) -> some View {
        // Normalized -> points: the base block (width 1.0) spans
        // 62% of the scene width, centred.
        let pointsPerUnit = size.width * 0.62
        let centreX = size.width / 2
        let blockHeight: CGFloat = 21
        let blockGap: CGFloat = 3
        // Only the top stretch of the tower is drawn — the most
        // recent blocks, with the moving block above the top one.
        // The full-screen scene is much taller than the old box,
        // so it shows as many blocks as fit between the HUD zone
        // and the ground (never fewer than the old box's 11).
        let visibleCount = min(logic.tower.count,
                               max(11, Int((size.height - 320) / (blockHeight + blockGap))))
        let visible = Array(logic.tower.suffix(visibleCount))
        // The tower stands on the bottom of the TAB FRAME (in
        // oversized-layer coordinates: the frame's top sits at
        // topOverflow), its ground line clearing the floating
        // WIDTH readout + DROP button + hint at the frame's
        // bottom edge.
        let baseY = topOverflow + size.height - 148   // bottom of the lowest drawn block
        let elapsed = now.timeIntervalSince(floorStartedAt)
        let movingPos = logic.movingPosition(atTime: elapsed)
        let flashing = now < perfectFlashUntil
        return ZStack(alignment: .topLeading) {
            // The true-black ground, wall to wall across the
            // whole (oversized) layer.
            Rectangle()
                .fill(AppTheme.background)
                .frame(width: size.width,
                       height: size.height + topOverflow + 220)
            // The stack-zone guides (the redesign, 2026-12-04):
            // dotted verticals on the BASE block's edges — the
            // span every block must land inside — so alignment
            // is readable at a glance before the tap.
            let base = logic.tower[0]
            ForEach([base.left, base.right], id: \.self) { edge in
                Path { path in
                    let x = centreX + CGFloat(edge) * pointsPerUnit
                    path.move(to: CGPoint(x: x, y: topOverflow + 176))
                    path.addLine(to: CGPoint(x: x, y: baseY + 8))
                }
                .stroke(Color.white.opacity(0.30),
                        style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
            // The moving block, sliding above the tower's top.
            let movingY = baseY - CGFloat(visible.count) * (blockHeight + blockGap) - 30
            // The feedback word (the redesign): PERFECT! / GOOD,
            // flashed in red just above the moving block after
            // each drop, gone once its instant passes.
            if now < feedbackUntil && !feedbackWord.isEmpty {
                Text(feedbackWord)
                    .font(AppTheme.mono(17, weight: .bold))
                    .foregroundStyle(AppTheme.red)
                    .frame(width: size.width)
                    .offset(y: movingY - 38)
            }
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.white)
                .frame(width: CGFloat(logic.movingWidth) * pointsPerUnit,
                       height: blockHeight)
                .offset(x: centreX + CGFloat(movingPos) * pointsPerUnit
                            - CGFloat(logic.movingWidth) * pointsPerUnit / 2,
                        y: movingY)
            // The stacked blocks, top block flashing red right
            // after a perfect drop.
            ForEach(Array(visible.enumerated()), id: \.offset) { index, block in
                let isTop = index == visible.count - 1
                RoundedRectangle(cornerRadius: 4)
                    .fill(isTop && flashing ? AppTheme.red : Color.white.opacity(isTop ? 0.92 : 0.55))
                    .frame(width: CGFloat(block.width) * pointsPerUnit,
                           height: blockHeight)
                    .offset(x: centreX + CGFloat(block.offset) * pointsPerUnit
                                - CGFloat(block.width) * pointsPerUnit / 2,
                            y: baseY - CGFloat(visible.count - index) * (blockHeight + blockGap))
            }
            // The ground line: a dotted rule under the tower.
            DottedRule()
                .offset(y: baseY + 8)
        }
    }

    private var gameOverView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            MicroLabel(text: "TOWER DOWN")
            VStack(spacing: 6) {
                Text("Floors")
                    .font(AppTheme.mono(13, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(Color.white.opacity(0.6))
                Text("\(lastRun?.floors ?? 0)")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.white)
            }
            if let run = lastRun {
                Text("Perfect drops: \(run.perfects)")
                    .font(.headline)
                    .foregroundStyle(Color.white)
            }
            Text("Best tower: \(max(personalBest, lastRun?.floors ?? 0)) floors"
                    + (lastRunSetBest ? " — new personal best! 🎉" : ""))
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
                    Text("Play Again")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(RedButtonStyle())
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Flow

    private func loadDay() {
        phase = .ready
        logic = StackTowerLogic()
        perfectStreak = 0
        feedbackWord = ""
        feedbackUntil = Date.distantPast
        lastRun = nil
        lastRunSetBest = false
        lastRunAttempt = nil
        lastRunSetDailyBest = false
        recorded = StackTowerProgress.load(date: selectedDate)
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .stackTower, date: selectedDate, hasRecord: recorded != nil)
        personalBest = StackTowerProgress.personalBest()
        dealtLevel = ArcadeLevelStore.currentLevel(for: .stackTower)
        refreshAccess()
    }

    private func startRun() {
        // THE HARD CAP GATE (the user's order, 2026-12-04): a
        // run may only BEGIN by claiming one of the day's 3
        // recorded slots — the claim IS the start permission,
        // taken before the phase can change. A refused claim
        // (all 3 used) starts nothing: the screen stays on the
        // briefing / game-over in their used-up state. There is
        // no unrecorded run.
        guard let attempt = ArcadeAttemptStore.claimAttempt(
            game: .stackTower, date: selectedDate, hasRecord: recorded != nil)
        else {
            attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
                game: .stackTower, date: selectedDate, hasRecord: recorded != nil)
            return
        }
        claimedAttempt = attempt
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .stackTower, date: selectedDate, hasRecord: recorded != nil)
        // The run plays the rotation's CURRENT level config —
        // peeked, not drawn: the draw happens when the run ends
        // (finishRun), so the level on the HUD is the level
        // being played.
        activeLevel = ArcadeLevelStore.currentLevel(for: .stackTower)
        dealtLevel = activeLevel
        let spec = ArcadeLevels.stackTowerLevel(activeLevel)
        logic = StackTowerLogic(config: .init(startWidth: spec.startWidth,
                                              baseSpeed: spec.baseSpeed,
                                              speedPerFloor: spec.speedPerFloor,
                                              maxSpeed: StackTowerLogic.maxSpeed))
        lastRun = nil
        lastRunSetBest = false
        lastRunAttempt = nil
        lastRunSetDailyBest = false
        floorStartedAt = Date()
        perfectFlashUntil = Date.distantPast
        perfectStreak = 0
        feedbackWord = ""
        feedbackUntil = Date.distantPast
        phase = .playing
    }

    /// One tap: read the moving block's position off the floor
    /// clock and hand it to the pure logic. A placed block starts
    /// a new floor (clock reset, faster slide); a perfect also
    /// arms the red flash; a miss ends the run and records it.
    /// The redesign rides along: a perfect grows the streak and
    /// flashes PERFECT!, a trimmed drop clears the streak and
    /// flashes GOOD.
    private func dropNow() {
        guard phase == .playing else { return }
        let pos = logic.movingPosition(atTime: Date().timeIntervalSince(floorStartedAt))
        switch logic.drop(atPosition: pos) {
        case .perfect:
            perfectStreak += 1
            feedbackWord = "PERFECT!"
            feedbackUntil = Date().addingTimeInterval(0.6)
            perfectFlashUntil = Date().addingTimeInterval(0.35)
            floorStartedAt = Date()
        case .placed:
            perfectStreak = 0
            feedbackWord = "GOOD"
            feedbackUntil = Date().addingTimeInterval(0.6)
            floorStartedAt = Date()
        case .missed:
            finishRun()
        }
    }

    /// Game over — the Seven Skies recording flow, step for
    /// step: the completed run is recorded in the slot it
    /// claimed at its start (free-games pool — counted once
    /// per game+date however many slots are used, the
    /// once-per-day history row carrying the day's best,
    /// personal best refresh + its own history row when beaten,
    /// today's remaining reminders cancelled, widget status
    /// refreshed). Every completed run is recorded — the hard
    /// cap leaves no other kind.
    private func finishRun() {
        let run = StackTowerRun(floors: logic.floors, perfects: logic.perfects)
        let previousBest = personalBest
        let outcome = StackTowerProgress.record(run, date: selectedDate, attempt: claimedAttempt)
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
            PremiumAccess.recordPlayed(game: .stackTower, date: selectedDate)
            recorded = StackTowerProgress.load(date: selectedDate)
            // History carries ONE row per game per day, holding
            // the day's best: written for the first recorded
            // run, rewritten whenever a recorded run sets a new
            // daily best (the run passed IS that best).
            if attempt == 1 || setDailyBest {
                recordHistory(run)
            }
            // Personal best: refresh from the store (this run
            // included); a new best earns its own history row.
            personalBest = StackTowerProgress.personalBest()
            if run.floors > previousBest {
                lastRunSetBest = true
                GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                                   game: "Stack Tower",
                                   detail: "New personal best — \(run.floors) floors",
                                   won: true)
            }
            ReminderScheduler.cancelRemainingToday(for: .stackTower)
        }
        lastRun = run
        attemptsUsedToday = ArcadeAttemptStore.attemptsUsed(
            game: .stackTower, date: selectedDate, hasRecord: recorded != nil)
        phase = .gameOver
        // EVERY completed game draws the next level from the
        // rotation (the user's order: a new one every time).
        ArcadeLevelStore.drawNext(for: .stackTower)
        dealtLevel = ArcadeLevelStore.currentLevel(for: .stackTower)
        DailyStatusStore.refresh()
        refreshAccess()
    }

    /// The day's history row: ONE entry per game per day,
    /// carrying the day's best run. Called for the first
    /// recorded run and again whenever a recorded run sets a
    /// new daily best — GameHistory.record replaces the same
    /// (date, game) entry, so the row always shows the best.
    /// The "stacktower.recorded.<date>" flag is set on the way
    /// through (the free-games migration reads those flags as
    /// proof of play).
    private func recordHistory(_ run: StackTowerRun) {
        let key = "acct.\(AuthManager.currentStorageKey).stacktower.recorded.\(GameCalendar.key(for: selectedDate))"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
        }
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Stack Tower",
                           detail: "\(run.floors) floors · \(run.perfects) perfect",
                           won: run.floors >= StackTowerProgress.wonBar)
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .stackTower, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}
