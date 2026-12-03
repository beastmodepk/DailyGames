import SwiftUI

// Twin Two — the paired-answer game, in the `twinTwo` slot. ONE
// prompt a day, the same for everyone, and the player locks in TWO
// answers to it, one at a time. Each answer is scored against the
// prompt's pre-scored bank on the suite's six tiers; the day's
// score is the SUM of the two tiers (max 200). There is no
// finish-early: one locked answer leaves the day in progress,
// resumable within the pager window.
//
// The banks are the Rare Six bank set verbatim (TWIN_TWO_PROMPTS
// == RARE_SIX_PROMPTS in the Muse testbed — same prompts, answers,
// tiers and aliases), and the daily prompt is the FIRST prompt of
// the day's Rare Six six under the shared seeded block deal (see
// RareSixData) — so Twin Two inherits the enlarged bank and the
// no-repeat-within-10-days guarantee with it.
//
// Matching is the Muse testbed's matchRareSixAnswer exactly:
// exact/alias first (case, whitespace and punctuation normalised),
// then the guarded fuzzy match (at most 1 edit, the first letter
// never changes, typed answers of 3 letters or fewer never
// fuzzy-match). The three refusals are the testbed's own, and none
// of them consumes a slot:
//   * ambiguous fuzzy — "That could match more than one answer —
//     be a little more specific."
//   * unknown — "Not one of the scored answers — try another."
//   * duplicate of the first locked answer (by canonical form) —
//     "<Answer> is already locked in — pick a different second
//     answer."
// The first locked answer of a date counts Twin Two on this date
// in the shared 20 free games, once per game per date. Progress is
// keyed "twintwo.<yyyy-MM-dd>" per account + date.

enum TwinTwoData {
    static let answersPerDay = 2
    static let maxTotal = 200

    /// The day's prompt index: the FIRST index of the day's
    /// Rare Six deal (RareSixData.dailyPromptIndices) — Twin Two
    /// draws from the same seeded block system, defined as the
    /// day's first dealt prompt, identical on both platforms.
    static func promptIndex(date: Date) -> Int {
        RareSixData.dailyPromptIndices(date: date)[0]
    }

    static func dailyPrompt(date: Date) -> RareSixPrompt {
        RareSixData.all[promptIndex(date: date)]
    }
}

/// The Twin Two matcher: the Muse testbed's matchRareSixAnswer,
/// which — unlike the shared AnswerMatcher — REPORTS the ambiguous
/// fuzzy case instead of folding it into a plain refusal, because
/// the two refusals carry different messages.
enum TwinTwoMatcher {
    enum Outcome: Equatable {
        case matched(BankedAnswer)
        case ambiguous
        case none
    }

    static func match(_ typed: String, in bank: [BankedAnswer]) -> Outcome {
        let target = AnswerMatcher.normalize(typed)
        guard !target.isEmpty else { return .none }
        for entry in bank {
            if AnswerMatcher.normalize(entry.canonical) == target { return .matched(entry) }
            if entry.aliases.contains(where: { AnswerMatcher.normalize($0) == target }) {
                return .matched(entry)
            }
        }
        guard target.count > 3, let first = target.first else { return .none }
        var hits: [BankedAnswer] = []
        for entry in bank {
            let forms = [entry.canonical] + entry.aliases
            let hit = forms.contains { form in
                let candidate = AnswerMatcher.normalize(form)
                return !candidate.isEmpty && candidate.first == first
                    && AnswerMatcher.editDistance(target, candidate) <= 1
            }
            if hit { hits.append(entry) }
        }
        if hits.count == 1, let only = hits.first { return .matched(only) }
        if hits.count > 1 { return .ambiguous }
        return .none
    }
}

/// One locked Twin Two answer: what the player typed, the bank
/// entry it scored as, and that entry's tier points.
struct TwinTwoResult: Codable, Equatable {
    var given: String
    var matched: String
    var tier: Int
}

/// A whole day's Twin Two state, persisted per account + date.
struct TwinTwoDayState: Codable, Equatable {
    var promptIndex: Int = -1
    var results: [TwinTwoResult] = []

    var total: Int { results.reduce(0) { $0 + $1.tier } }
    var finished: Bool { results.count >= TwinTwoData.answersPerDay }
}

/// Per-date Twin Two progress, keyed "twintwo.<yyyy-MM-dd>".
enum TwinTwoProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).twintwo.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> TwinTwoDayState {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              var state = try? JSONDecoder().decode(TwinTwoDayState.self, from: data),
              state.promptIndex == TwinTwoData.promptIndex(date: date)
        else { return TwinTwoDayState(promptIndex: TwinTwoData.promptIndex(date: date)) }
        state.results = Array(state.results.prefix(TwinTwoData.answersPerDay))
        return state
    }
    static func save(_ state: TwinTwoDayState, date: Date) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }
}

struct TwinTwoView: View {
    @Binding var selectedDate: Date

    @State private var dayState = TwinTwoDayState()
    @State private var typed = ""
    @State private var message = ""
    @State private var reveal: TwinTwoResult? = nil
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft

    private var prompt: RareSixPrompt { TwinTwoData.dailyPrompt(date: selectedDate) }

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if canPlay {
                promptCard
                    .padding(.horizontal)

                slotsRow
                    .padding(.horizontal)

                if let reveal {
                    revealCard(reveal)
                        .padding(.horizontal)
                    Spacer(minLength: 0)
                } else if dayState.finished {
                    resultsSection
                        .padding(.horizontal)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 8)
                    entrySection
                        .padding(.horizontal)
                        .padding(.bottom, 4)
                }
            } else {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Twin Two") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                    .padding(.horizontal)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { AppBackdrop() }
        // Same stale-warning rule as the other typed-answer games:
        // any change to the entry text clears the refusal message.
        .onChange(of: typed) { _, _ in
            if !message.isEmpty { message = "" }
        }
        .onAppear {
            loadGame()
            refreshAccess()
        }
    }

    /// The prompt card: the day's one prompt, big and whole.
    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            MicroLabel(text: "Today's prompt")
            // The prompt ALWAYS renders whole (the Rare Six rule):
            // fixedSize forces the full multi-line height.
            Text(prompt.prompt)
                .font(.title3.bold())
                .fixedSize(horizontal: false, vertical: true)
            Text("One prompt, two answers. Lock in a pair — rarer answers score more, and your total is the two added together.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassSurface(cornerRadius: 22)
    }

    /// The two answer slots, side by side: a locked answer shows
    /// its canonical form + tier; an open slot shows its number.
    private var slotsRow: some View {
        HStack(spacing: 8) {
            ForEach(0..<TwinTwoData.answersPerDay, id: \.self) { i in
                slotView(index: i)
            }
        }
    }

    private func slotView(index: Int) -> some View {
        Group {
            if index < dayState.results.count {
                let result = dayState.results[index]
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(index + 1). \(result.matched)")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("\(RarityTier.from(points: result.tier)?.label ?? "") · \(result.tier) pts")
                        .font(.caption.bold())
                        .foregroundStyle(result.tier >= 60
                                         ? Color(red: 0.45, green: 0.62, blue: 0.47) : .secondary)
                }
            } else {
                Text("\(index + 1). …")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassSurface(cornerRadius: 16)
        .overlay {
            // An open slot wears the preview's dashed hairline —
            // an invitation, not a card.
            if index >= dayState.results.count {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.white.opacity(0.18),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
    }

    /// The per-answer reveal: what it locked in as, its tier and
    /// points, and the way on (the Muse flow keeps the reveal up
    /// until the player taps through).
    private func revealCard(_ result: TwinTwoResult) -> some View {
        VStack(spacing: 8) {
            Text(result.given == result.matched ? "Locked in" : "You said “\(result.given)” — that's")
                .font(.caption.bold())
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text(result.matched)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(RarityTier.from(points: result.tier)?.label ?? "")
                .font(.title3.bold())
                .foregroundStyle(result.tier >= 60
                                 ? Color(red: 0.45, green: 0.62, blue: 0.47) : .primary)
            Text("+\(result.tier)")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(result.tier >= 60
                                 ? Color(red: 0.45, green: 0.62, blue: 0.47) : .primary)
            Button { reveal = nil } label: {
                Text(dayState.finished ? "See results" : "One more answer")
                    .font(.headline)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            }
            .buttonStyle(GradientButtonStyle(cornerRadius: 999))
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .glassSurface(cornerRadius: 22)
    }

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Total: \(dayState.total)/\(TwinTwoData.maxTotal)")
                .font(.title3.bold())

            VStack(spacing: 8) {
                ForEach(Array(dayState.results.enumerated()), id: \.offset) { i, result in
                    HStack {
                        Text("\(i + 1). \(result.matched)")
                            .font(.subheadline.bold())
                        Spacer()
                        Text("\(RarityTier.from(points: result.tier)?.label ?? "") · \(result.tier)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .glassSurface(cornerRadius: 16)
                }
            }

            ShareLink(item: shareText) {
                Label("Share results", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(GradientButtonStyle())
        }
        .padding(.vertical, 8)
    }

    /// The answer entry, pinned at the bottom: the refusal message
    /// in a fixed-height slot (the Rare Six rule — a refusal
    /// appearing can never push the keyboard down), the display
    /// bar, and the shared in-app keyboard with its ✓ submit.
    private var entrySection: some View {
        VStack(spacing: 8) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.22))
                .frame(height: 20)
                .opacity(message.isEmpty ? 0 : 1)
            VStack(spacing: 6) {
                AnswerDisplayBar(text: typed, placeholder: "Type your answer")
                AnswerKeyboardView(text: $typed, submitTitle: "✓") { submit() }
            }
        }
    }

    private var shareText: String {
        var lines = ["Twin Two — \(GameCalendar.display(for: selectedDate))", prompt.prompt]
        for (i, result) in dayState.results.enumerated() {
            let label = RarityTier.from(points: result.tier)?.label ?? ""
            lines.append("\(i + 1). \(result.matched) (\(label)) · \(result.tier) pts")
        }
        lines.append("Total: \(dayState.total)/\(TwinTwoData.maxTotal)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Play

    /// Locks one answer into the next open slot — or refuses it,
    /// slot unconsumed, with the Muse testbed's exact messages
    /// (see the file header).
    private func submit() {
        guard canPlay, reveal == nil, !dayState.finished else { return }
        guard !AnswerMatcher.normalize(typed).isEmpty else {
            message = "Type an answer first."
            return
        }
        switch TwinTwoMatcher.match(typed, in: prompt.bank) {
        case .ambiguous:
            message = "That could match more than one answer — be a little more specific."
        case .none:
            message = "Not one of the scored answers — try another."
        case .matched(let entry):
            if dayState.results.contains(where: { $0.matched == entry.canonical }) {
                message = "\(entry.canonical) is already locked in — pick a different second answer."
                return
            }
            let result = TwinTwoResult(given: typed, matched: entry.canonical, tier: entry.tier.points)
            dayState.results.append(result)
            TwinTwoProgress.save(dayState, date: selectedDate)
            // The first locked answer is what counts Twin Two on
            // this date against the shared 20 free games
            // (recordPlayed is idempotent per game+date, so the
            // second lock adds nothing).
            PremiumAccess.recordPlayed(game: .twinTwo, date: selectedDate)
            typed = ""
            message = ""
            refreshAccess()
            reveal = result
            if dayState.finished {
                recordHistoryIfNeeded()
                ReminderScheduler.cancelRemainingToday(for: .twinTwo)
            }
        }
    }

    private func recordHistoryIfNeeded() {
        let key = "acct.\(AuthManager.currentStorageKey).twintwo.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Twin Two",
                           detail: "Scored \(dayState.total) of \(TwinTwoData.maxTotal)",
                           won: dayState.total >= 100)
    }

    private func loadGame() {
        dayState = TwinTwoProgress.load(date: selectedDate)
        typed = ""
        message = ""
        reveal = nil
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .twinTwo, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}
