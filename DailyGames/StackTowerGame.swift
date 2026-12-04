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
// SCORING & RECORDING (mirrors Seven Skies exactly): the FIRST
// completed run of a date is the recorded one — it counts the
// game+date once in the shared 20-free-games pool via
// PremiumAccess, and later runs the same day are practice: they
// never overwrite the recorded run or the personal best. The
// personal best is the best RECORDED score, recomputed from the
// per-date records in the per-account store. A run "wins" its
// history row at 10+ floors (StackTowerProgress.wonBar).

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
    /// per-floor increase: floor 0 slides at 0.90 u/s (crossing
    /// the tower in ~1.1 s), each stacked floor adds 0.12 u/s,
    /// capped at 3.0 u/s.
    static let baseSpeed = 0.90
    static let speedPerFloor = 0.12
    static let maxSpeed = 3.0

    static func speed(forFloor floor: Int) -> Double {
        min(baseSpeed + speedPerFloor * Double(max(floor, 0)), maxSpeed)
    }

    /// The tower, base first. Never empty: element 0 is the base.
    private(set) var tower: [StackBlock] = [StackBlock(offset: 0, width: 1.0)]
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
    var currentSpeed: Double { Self.speed(forFloor: floors) }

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
/// (same pattern as SevenSkiesProgress). Only the FIRST
/// completed run of a date is stored.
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

    /// Stores the run ONLY if none is recorded for the date.
    /// Returns true when this run became the recorded one.
    @discardableResult
    static func record(_ run: StackTowerRun, date: Date) -> Bool {
        guard load(date: date) == nil else { return false }
        if let data = try? JSONEncoder().encode(run) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
        return true
    }

    /// The personal best: the highest floors among ALL recorded
    /// (first-of-date) runs in this account's store, across every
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

    @State private var phase: Phase = .ready
    @State private var logic = StackTowerLogic()
    @State private var recorded: StackTowerRun? = nil
    @State private var lastRun: StackTowerRun? = nil
    @State private var lastRunWasRecorded = false
    @State private var lastRunSetBest = false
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
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if !canPlay {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Stack Tower") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
            } else {
                switch phase {
                case .ready: readyView
                case .playing: playingView
                case .gameOver: gameOverView
                }
            }
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { AppBackdrop() }
        .onAppear { loadDay() }
        .onChange(of: selectedDate) { _, _ in loadDay() }
    }

    // MARK: States

    private var readyView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            MicroLabel(text: "STACK_TOWER // ARCADE")
            Text("A block slides back and forth above the tower. Tap DROP to drop it — whatever hangs over the edge falls away, so every sloppy drop makes the tower narrower. Land it dead-on for a PERFECT: full width kept. Miss completely and the run ends. The slide gets faster every floor.")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            if personalBest > 0 {
                Text("Your best tower: \(personalBest) floors")
                    .font(.headline)
                    .foregroundStyle(Color.white)
            }
            miniTowerPreview
            Button {
                startRun()
            } label: {
                Text("Start stacking")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
            if recorded != nil {
                Text("You've already stacked this date — replays are for fun and never change your recorded run.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
        }
    }

    /// A static dotted preview of a small tower on the ready
    /// state — scenery only; the real scene is in playingView.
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

    private var playingView: some View {
        VStack(spacing: 12) {
            hud
            scene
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
            Text("or tap the tower to drop")
                .font(AppTheme.mono(11))
                .foregroundStyle(AppTheme.dimText)
        }
    }

    /// The mono HUD: FLOORS / PERFECT ×n / BEST.
    private var hud: some View {
        HStack(spacing: 8) {
            hudChip("FLOORS \(logic.floors)")
            hudChip("PERFECT ×\(logic.perfects)")
            Spacer(minLength: 0)
            hudChip("BEST \(max(personalBest, logic.floors))")
        }
    }

    private func hudChip(_ text: String) -> some View {
        Text(text)
            .font(AppTheme.mono(12, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .dottedSurface(cornerRadius: 999)
    }

    /// The tower scene. TimelineView drives the slide in the
    /// VIEW layer only — every frame it asks the pure logic
    /// where the moving block is at this instant; the logic
    /// type itself never sees a clock.
    private var scene: some View {
        TimelineView(.animation) { timeline in
            GeometryReader { geo in
                sceneContents(size: geo.size, now: timeline.date)
            }
        }
        .frame(height: 430)
        .dottedSurface(cornerRadius: 14)
        .contentShape(Rectangle())
        .onTapGesture { dropNow() }
    }

    private func sceneContents(size: CGSize, now: Date) -> some View {
        // Normalized -> points: the base block (width 1.0) spans
        // 62% of the scene width, centred.
        let pointsPerUnit = size.width * 0.62
        let centreX = size.width / 2
        let blockHeight: CGFloat = 21
        let blockGap: CGFloat = 3
        // Only the top stretch of the tower is drawn — the most
        // recent blocks, with the moving block above the top one.
        let visible = Array(logic.tower.suffix(11))
        let baseY = size.height - 26          // bottom of the lowest drawn block
        let elapsed = now.timeIntervalSince(floorStartedAt)
        let movingPos = logic.movingPosition(atTime: elapsed)
        let flashing = now < perfectFlashUntil
        return ZStack(alignment: .topLeading) {
            // The moving block, sliding above the tower's top.
            let movingY = baseY - CGFloat(visible.count) * (blockHeight + blockGap) - 30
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
            MicroLabel(text: "TOWER_DOWN")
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
            if lastRun != nil && !lastRunWasRecorded {
                Text("Practice run — this date's recorded tower stands.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            Button {
                startRun()
            } label: {
                Text("Play Again")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
            Spacer(minLength: 0)
        }
    }

    // MARK: - Flow

    private func loadDay() {
        phase = .ready
        logic = StackTowerLogic()
        lastRun = nil
        lastRunWasRecorded = false
        lastRunSetBest = false
        recorded = StackTowerProgress.load(date: selectedDate)
        personalBest = StackTowerProgress.personalBest()
        refreshAccess()
    }

    private func startRun() {
        logic = StackTowerLogic()
        lastRun = nil
        lastRunWasRecorded = false
        lastRunSetBest = false
        floorStartedAt = Date()
        perfectFlashUntil = Date.distantPast
        phase = .playing
    }

    /// One tap: read the moving block's position off the floor
    /// clock and hand it to the pure logic. A placed block starts
    /// a new floor (clock reset, faster slide); a perfect also
    /// arms the red flash; a miss ends the run and records it.
    private func dropNow() {
        guard phase == .playing else { return }
        let pos = logic.movingPosition(atTime: Date().timeIntervalSince(floorStartedAt))
        switch logic.drop(atPosition: pos) {
        case .perfect:
            perfectFlashUntil = Date().addingTimeInterval(0.35)
            floorStartedAt = Date()
        case .placed:
            floorStartedAt = Date()
        case .missed:
            finishRun()
        }
    }

    /// Game over — the Seven Skies recording flow, step for
    /// step: the first completed run of the date is recorded
    /// (free-games pool, once-per-date history row, personal
    /// best refresh + its own history row when beaten, today's
    /// remaining reminders cancelled, widget status refreshed);
    /// later runs the same day are practice and touch nothing.
    private func finishRun() {
        let run = StackTowerRun(floors: logic.floors, perfects: logic.perfects)
        let previousBest = personalBest
        let wasRecorded = StackTowerProgress.record(run, date: selectedDate)
        lastRunSetBest = false
        if wasRecorded {
            // A completed first run is real play: it counts this
            // game+date toward the shared 20 free games
            // (idempotent per game+date).
            PremiumAccess.recordPlayed(game: .stackTower, date: selectedDate)
            recorded = run
            recordHistoryIfNeeded(run)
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
        lastRunWasRecorded = wasRecorded
        phase = .gameOver
        DailyStatusStore.refresh()
        refreshAccess()
    }

    private func recordHistoryIfNeeded(_ run: StackTowerRun) {
        let key = "acct.\(AuthManager.currentStorageKey).stacktower.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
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
