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
// towers, 60 storm cells (catching one pays 60 and shakes the plane
// briefly — turbulence, no lives, no game over), 85 lenticular
// discs (rare, brief window), 100 noctilucent clouds (very rare).
// Exactly 7 special (40+) phenomena are seeded per flight — the
// Seven.
//
// SAME SKY FOR EVERYONE: the spawn schedule is deterministic from
// the date via ONE seeded generator, implemented identically in the
// Muse testbed (TS), here (Swift), and the Python reference in
// validation/stress_seven_skies.py; the unit tests pin this
// implementation to the reference schedules for fixed dates.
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
// SCORING & RECORDING: score = sum of caught tiers. The FIRST
// completed flight of a date is the recorded one — it counts the
// game+date once in the shared 20-free-games pool via
// PremiumAccess, and replays never overwrite it. Past dates in
// the pager window show the recorded flight.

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
        var state: UInt32 = UInt32(truncatingIfNeeded: dayNumber)
        func randBelow(_ n: Int) -> Int {
            state = state &* 1664525 &+ 1013904223
            return Int(state % UInt32(n))
        }
        var tiers = specialTiers
        var i = tiers.count - 1
        while i >= 1 {
            let j = randBelow(i + 1)
            tiers.swapAt(i, j)
            i -= 1
        }
        var specials: [SkyPhenomenon] = []
        for k in 0..<7 {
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
}

/// A completed flight: the schedule indices that were caught. The
/// schedule is deterministic, so totals and per-tier counts are
/// always recomputed from the indices — one source of truth.
struct SevenSkiesFlight: Codable, Equatable {
    var caughtIndices: [Int]

    func total(schedule: [SkyPhenomenon]) -> Int {
        caughtIndices.reduce(0) { $0 + schedule[$1].tier }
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
/// games). Only the FIRST completed flight of a date is stored.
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

    /// Stores the flight ONLY if none is recorded for the date.
    /// Returns true when this flight became the recorded one.
    @discardableResult
    static func record(_ flight: SevenSkiesFlight, date: Date) -> Bool {
        guard load(date: date) == nil else { return false }
        if let data = try? JSONEncoder().encode(flight) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
        return true
    }
}

// MARK: - Flight engine

/// Runs one flight: a 60 fps timer advances elapsed deciseconds,
/// the plane's altitude eases toward the drag target, crossings are
/// resolved against the schedule, and storm catches trigger a brief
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
    @Published private(set) var labels: [FloatLabel] = []
    @Published private(set) var turbulenceUntilDs: Double = -1
    @Published private(set) var finished = false

    private var resolved: Set<Int> = []
    private var timer: Timer?
    private var lastTick: Date?
    var onFinish: ((SevenSkiesFlight) -> Void)?

    init(schedule: [SkyPhenomenon]) {
        self.schedule = schedule
    }

    var score: Int { caught.reduce(0) { $0 + schedule[$1].tier } }
    var inTurbulence: Bool { elapsedDs < turbulenceUntilDs }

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
        elapsedDs += dt * 10
        // Gentle physics: the plane eases toward the target altitude.
        planeY += (targetY - planeY) * min(1, dt * 7)
        // Resolve crossings.
        for (idx, p) in schedule.enumerated() {
            guard !resolved.contains(idx), Double(p.crossingDs) <= elapsedDs else { continue }
            resolved.insert(idx)
            let laneCenter = (Double(p.lane) + 0.5) / 5.0
            if abs(planeY - laneCenter) < 0.1 {
                caught.append(idx)
                labels.append(FloatLabel(index: idx, bornDs: elapsedDs))
                if p.tier == 60 {
                    turbulenceUntilDs = elapsedDs + 6  // ~0.6 s wobble
                }
            }
        }
        labels.removeAll { elapsedDs - $0.bornDs > 9 }
        if elapsedDs >= Double(SevenSkiesGenerator.flightDs) {
            finished = true
            stop()
            onFinish?(SevenSkiesFlight(caughtIndices: caught.sorted()))
        }
    }
}

// MARK: - View

struct SevenSkiesView: View {
    @Binding var selectedDate: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var recorded: SevenSkiesFlight? = nil
    @State private var lastFlight: SevenSkiesFlight? = nil
    @State private var lastFlightWasRecorded = false
    @State private var engine: SevenSkiesEngine? = nil
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft

    private var schedule: [SkyPhenomenon] { SevenSkiesGenerator.schedule(for: selectedDate) }
    private var flying: Bool { engine != nil && !(engine?.finished ?? true) }

    var body: some View {
        VStack(spacing: 8) {
            header
            DatePagerView(selectedDate: $selectedDate)

            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if canPlay {
                content
            } else {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Seven Skies") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .onAppear { loadDay() }
        .onChange(of: selectedDate) { _, _ in loadDay() }
        .onDisappear { engine?.stop() }
    }

    private var header: some View {
        Text("Seven Skies")
            .font(.largeTitle.bold())
            .tracking(-0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }

    @ViewBuilder
    private var content: some View {
        if let engine, !engine.finished {
            SevenSkiesFlightView(engine: engine, reduceMotion: reduceMotion)
        } else if let flight = lastFlight ?? recorded {
            resultsView(flight: flight,
                        wasRecorded: lastFlight != nil ? lastFlightWasRecorded : true,
                        isReplay: lastFlight != nil && !lastFlightWasRecorded)
        } else {
            briefingView
        }
    }

    private var briefingView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text("✈️")
                .font(.system(size: 56))
            Text("A calm 60-second flight. Drag to steer up and down — fly into clouds and storms to catch them. The rarer the sky, the more it scores. Seven special skies (40+) hide in every flight.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            tierLegend
            Button {
                startFlight()
            } label: {
                Text("Take off")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            if recorded != nil {
                Text("You've already flown this date — replays are for fun and never change your recorded flight.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private var tierLegend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([10, 25, 40, 60, 85, 100], id: \.self) { tier in
                HStack {
                    Text(SkyPhenomenon(timeDs: 0, tier: tier, lane: 0, special: tier >= 40).tierName)
                        .font(.caption.bold())
                    Spacer()
                    Text("\(tier) pts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .glassSurface(cornerRadius: 14)
    }

    private func resultsView(flight: SevenSkiesFlight, wasRecorded: Bool, isReplay: Bool) -> some View {
        let sched = schedule
        let total = flight.total(schedule: sched)
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text("Flight complete")
                .font(.title3.bold())
            Text("\(total) pts")
                .font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 4) {
                ForEach([100, 85, 60, 40, 25, 10], id: \.self) { tier in
                    let n = flight.count(tier: tier, schedule: sched)
                    if n > 0 {
                        HStack {
                            Text(SkyPhenomenon(timeDs: 0, tier: tier, lane: 0,
                                               special: tier >= 40).tierName)
                                .font(.subheadline.bold())
                            Spacer()
                            Text("× \(n) — \(n * tier) pts")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if let best = flight.bestTier(schedule: sched) {
                    HStack {
                        Text("Best catch")
                            .font(.subheadline.bold())
                        Spacer()
                        Text("\(SkyPhenomenon(timeDs: 0, tier: best, lane: 0, special: best >= 40).tierName) — \(best) pts")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .glassSurface(cornerRadius: 14)

            if isReplay {
                Text("That flight was for fun — your first flight of the day is the recorded one, and it still stands.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if wasRecorded {
                Text("This is your recorded flight for \(GameCalendar.display(for: selectedDate)).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            ShareLink(item: shareText(flight: flight, total: total)) {
                Label("Share flight", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)

            Button("Fly again") { startFlight() }
                .buttonStyle(.bordered)
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
    }

    private func shareText(flight: SevenSkiesFlight, total: Int) -> String {
        let sched = schedule
        var lines = ["Seven Skies — \(GameCalendar.display(for: selectedDate))",
                     "Score: \(total) pts"]
        for tier in [100, 85, 60, 40, 25, 10] {
            let n = flight.count(tier: tier, schedule: sched)
            if n > 0 {
                lines.append("• \(SkyPhenomenon(timeDs: 0, tier: tier, lane: 0, special: tier >= 40).tierName) × \(n)")
            }
        }
        if let best = flight.bestTier(schedule: sched) {
            lines.append("Best catch: \(best) pts")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Flow

    private func loadDay() {
        engine?.stop()
        engine = nil
        lastFlight = nil
        recorded = SevenSkiesProgress.load(date: selectedDate)
        refreshAccess()
    }

    private func startFlight() {
        let eng = SevenSkiesEngine(schedule: schedule)
        eng.onFinish = { flight in
            finishFlight(flight)
        }
        engine = eng
        eng.start()
    }

    private func finishFlight(_ flight: SevenSkiesFlight) {
        let wasRecorded = SevenSkiesProgress.record(flight, date: selectedDate)
        if wasRecorded {
            // A completed first flight is real play: it counts this
            // game+date toward the shared 20 free games
            // (idempotent per game+date).
            PremiumAccess.recordPlayed(game: .rareSeven, date: selectedDate)
            recorded = flight
            recordHistoryIfNeeded(flight)
            ReminderScheduler.cancelRemainingToday(for: .rareSeven)
        }
        lastFlight = flight
        lastFlightWasRecorded = wasRecorded
        DailyStatusStore.refresh()
        refreshAccess()
    }

    private func recordHistoryIfNeeded(_ flight: SevenSkiesFlight) {
        let key = "acct.\(AuthManager.currentStorageKey).sevenskies.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let total = flight.total(schedule: schedule)
        let specials = flight.caughtIndices.filter { schedule[$0].special }.count
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Seven Skies",
                           detail: "Flight \(total) pts · \(specials) of 7 specials",
                           won: specials >= 4)
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .rareSeven, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}

// MARK: - Flight view

/// The live flight. This is a separate view that OBSERVES the
/// engine (@ObservedObject): the engine is an ObservableObject held
/// in the parent's plain @State, and @Published updates do not
/// invalidate a view that merely reads them through a stored
/// property — the first build rendered exactly one frame (timer
/// pinned at 60s, plane frozen) even though the engine ticked and
/// the drag gesture updated targetY underneath. Observing the
/// engine here makes every tick re-render the canvas, so the drag
/// visibly steers and the countdown runs. The drag gesture is
/// attached to the canvas itself with a full-rectangle content
/// shape, so a drag anywhere on the sky steers the plane.
struct SevenSkiesFlightView: View {
    @ObservedObject var engine: SevenSkiesEngine
    let reduceMotion: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Score \(engine.score)")
                    .font(.headline)
                Spacer()
                Text("\(max(0, 60 - Int(engine.elapsedDs / 10)))s")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            GeometryReader { geo in
                skyCanvas(size: geo.size)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                engine.targetY = min(0.96, max(0.04,
                                    value.location.y / max(geo.size.height, 1)))
                            }
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal)

            Text("Drag to steer — catch the rare skies")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxHeight: .infinity)
    }

    private func skyCanvas(size: CGSize) -> some View {
        Canvas { context, canvasSize in
            // Calm sky gradient.
            let rect = CGRect(origin: .zero, size: canvasSize)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [Color(red: 0.62, green: 0.78, blue: 0.90),
                                  Color(red: 0.83, green: 0.90, blue: 0.96)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: canvasSize.height)))

            let planeX = canvasSize.width * 0.15
            let now = engine.elapsedDs
            // Parallax drift: two layers of faint distant puffs,
            // scrolling at different rates (still with reduced motion).
            if !reduceMotion {
                for layer in 0..<2 {
                    let speed = layer == 0 ? 12.0 : 26.0
                    let yBase = layer == 0 ? 0.22 : 0.68
                    for k in 0..<4 {
                        let phase = (now * speed / 10 + Double(k) * 190 + Double(layer) * 90)
                            .truncatingRemainder(dividingBy: canvasSize.width + 160)
                        let x = canvasSize.width + 80 - phase
                        let y = canvasSize.height * (yBase + 0.09 * Double((k % 3) - 1))
                        drawPuff(&context, center: CGPoint(x: x, y: y),
                                 scale: layer == 0 ? 0.7 : 1.0,
                                 color: .white.opacity(0.35))
                    }
                }
            }

            // Phenomena: x runs from the right edge (at spawn) to the
            // plane (at crossing); y is the lane centre.
            for (idx, p) in engine.schedule.enumerated() {
                if engine.caught.contains(idx) { continue }
                let spawnX = canvasSize.width + 40
                let progress = (now - Double(p.timeDs)) / Double(p.crossingDs - p.timeDs)
                guard progress >= -0.05, progress <= 1.15 else { continue }
                let x = spawnX + (planeX - spawnX) * progress
                let y = canvasSize.height * (Double(p.lane) + 0.5) / 5.0
                drawPhenomenon(&context, p, center: CGPoint(x: x, y: y))
            }

            // Catch labels: "+tier" floats up from the plane.
            for label in engine.labels {
                let p = engine.schedule[label.index]
                let age = (now - label.bornDs) / 9.0
                let y = canvasSize.height * CGFloat(engine.planeY) - CGFloat(age) * 34
                context.draw(
                    Text("+\(p.tier)").font(.headline.bold())
                        .foregroundColor(.primary.opacity(1 - age * 0.7)),
                    at: CGPoint(x: planeX + 34, y: y))
            }

            // The plane, with a gentle bob and a turbulence shake.
            var shake: CGFloat = 0
            if engine.inTurbulence && !reduceMotion {
                shake = CGFloat(sin(now * 9)) * 5
            }
            let bob = reduceMotion ? 0 : CGFloat(sin(now / 3.5)) * 2.5
            let planePoint = CGPoint(x: planeX,
                                     y: canvasSize.height * CGFloat(engine.planeY) + shake + bob)
            context.draw(Text("✈️").font(.system(size: 30)), at: planePoint)
        }
        .background(Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.5)))
    }

    private func drawPuff(_ context: inout GraphicsContext, center: CGPoint,
                          scale: CGFloat, color: Color) {
        for (dx, dy, r) in [(0.0, 0.0, 16.0), (-13.0, 3.0, 11.0), (13.0, 3.0, 12.0)] {
            let rect = CGRect(x: center.x + dx * scale - r * scale,
                              y: center.y + dy * scale - r * scale * 0.7,
                              width: r * scale * 2, height: r * scale * 1.4)
            context.fill(Path(ellipseIn: rect), with: .color(color))
        }
    }

    private func drawPhenomenon(_ context: inout GraphicsContext,
                                _ p: SkyPhenomenon, center: CGPoint) {
        switch p.tier {
        case 10:  // cumulus puff
            drawPuff(&context, center: center, scale: 1.0, color: .white.opacity(0.95))
        case 25:  // cirrus streak
            let rect = CGRect(x: center.x - 30, y: center.y - 3, width: 60, height: 6)
            context.fill(Path(roundedRect: rect, cornerRadius: 3),
                         with: .color(.white.opacity(0.8)))
            let rect2 = CGRect(x: center.x - 20, y: center.y + 5, width: 40, height: 4)
            context.fill(Path(roundedRect: rect2, cornerRadius: 2),
                         with: .color(.white.opacity(0.6)))
        case 40:  // cumulonimbus tower
            drawPuff(&context, center: CGPoint(x: center.x, y: center.y - 12),
                     scale: 1.25, color: .white)
            drawPuff(&context, center: CGPoint(x: center.x, y: center.y + 8),
                     scale: 1.1, color: Color(white: 0.92))
        case 60:  // storm cell: dark cloud + bolt
            drawPuff(&context, center: center, scale: 1.2,
                     color: Color(red: 0.36, green: 0.42, blue: 0.52))
            var bolt = Path()
            bolt.move(to: CGPoint(x: center.x + 2, y: center.y + 10))
            bolt.addLine(to: CGPoint(x: center.x - 5, y: center.y + 22))
            bolt.addLine(to: CGPoint(x: center.x + 1, y: center.y + 22))
            bolt.addLine(to: CGPoint(x: center.x - 3, y: center.y + 34))
            bolt.addLine(to: CGPoint(x: center.x + 7, y: center.y + 19))
            bolt.addLine(to: CGPoint(x: center.x + 1, y: center.y + 19))
            context.fill(bolt, with: .color(.yellow))
        case 85:  // lenticular disc: stacked smooth ellipses
            for (dy, w) in [(-7.0, 30.0), (0.0, 42.0), (7.0, 30.0)] {
                let rect = CGRect(x: center.x - w, y: center.y + dy - 4,
                                  width: w * 2, height: 8)
                context.fill(Path(ellipseIn: rect),
                             with: .color(Color(red: 0.98, green: 0.90, blue: 0.82).opacity(0.95)))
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
            drawPuff(&context, center: center, scale: 1.0, color: .white)
        }
    }
}
