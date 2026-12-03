import SwiftUI

struct WordleView: View {
    @Binding var selectedDate: Date

    @State private var difficulty: WordDifficulty = .easy
    @State private var answer: String
    @State private var guesses: [String] = []
    @State private var current: String = ""
    @State private var message: String = ""
    @State private var finished = false
    @State private var won = false
    @State private var proHard = false
    @State private var access: PremiumSnapshot

    /// The Pro Hard variant is selected (Hard difficulty + the
    /// Pro Hard toggle). The board itself is dealt only to Pro
    /// owners; everyone else gets the Pro gate in its place.
    private var proHardActive: Bool { difficulty == .hard && proHard }
    private var proBoardActive: Bool { proHardActive && access.isPro }

    init(selectedDate: Binding<Date>) {
        self._selectedDate = selectedDate
        _answer = State(initialValue: DailyWordProvider.dailyWord(difficulty: .easy, date: selectedDate.wrappedValue))
        _access = State(initialValue: PremiumAccess.snapshot(game: .wordTrio, on: selectedDate.wrappedValue))
    }

    private var keyboardStates: [Character: LetterState] {
        var map: [Character: LetterState] = [:]
        for guess in guesses {
            let states = WordEvaluator.evaluate(guess: guess, answer: answer)
            for (ch, st) in zip(Array(guess), states) where st > (map[ch] ?? .unknown) {
                map[ch] = st
            }
        }
        return map
    }

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            header

            // No free-days counter on the game screen — the full
            // status lives on the Account screen. Only the last-5-games
            // countdown appears here.
            if access.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: access.freeGamesLeft)
            }

            // Board + keyboard sit as ONE group in the space left
            // under the header. The spacers split 1:2 (one above, two
            // below), which biases the group a little above centre —
            // combined with the slightly smaller board (see grid) the
            // keyboard sits a touch higher on the screen instead of
            // the group hugging the vertical middle with dead space
            // above a bottom-pinned keyboard. Once the free games are
            // used up, the lock screen takes the board's place, placed
            // the same way.
            Spacer(minLength: 0)

            if access.canPlay {
                VStack(spacing: 14) {
                    if difficulty == .hard {
                        hardModeToggle
                    }
                    if proHardActive && !access.isPro {
                        // Item D: Pro Hard is visible but BLOCKED for
                        // non-Pro — perks card ON TOP, the board
                        // rendered underneath, dimmed and
                        // non-interactive. Pro owners play normally.
                        ScrollView {
                            VStack(spacing: 14) {
                                ProPerksCard {
                                    PremiumAccess.buyProTestPurchase()
                                    refreshAccess()
                                    loadGame()
                                }
                                blockedBoard
                            }
                        }
                    } else {
                        gameGroup
                    }
                }
                .padding(.horizontal)
            } else {
                ProLockView(gameTitle: "Word Trio") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                .padding(.horizontal)
            }

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        // No top padding here: ContentView's tab scaffold insets the
        // whole screen by safe-area-top + 24 so the header can never
        // ride up into the status bar.
        // TOP-anchored full-height root, like every game (fix: date
        // headings aligned, 2026-12-02): Word Trio's pager placement
        // is the reference the other games align to, and this frame
        // is what keeps it pinned there.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { loadGame(); refreshAccess() }
    }

    private func refreshAccess() {
        access = PremiumAccess.snapshot(game: .wordTrio, on: selectedDate)
    }

    /// Header block: the Easy / Medium / Hard selector only. There
    /// is deliberately NO "Word Trio" title here — the tab bar
    /// already names the game (the other games keep their titles;
    /// this removal is Word Trio only). The DATE PAGER sits above
    /// the selector (user's order, 2026-12-01: "move the date up
    /// and the levels down") — the pager is the topmost element and
    /// keeps the scaffold's top clearance (safe-area + 24 in
    /// ContentView, unchanged); the selector sits directly under it.
    private var header: some View {
        Picker("Difficulty", selection: $difficulty) {
            ForEach(WordDifficulty.allCases) { d in Text(d.title).tag(d) }
        }
        .pickerStyle(.segmented)
        .onChange(of: difficulty) { _, _ in loadGame() }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
    }

    /// Hard / Pro Hard switch, shown only on the Hard difficulty —
    /// the clearly-labelled "Pro Hard" entry alongside Easy / Medium
    /// / Hard. Pro Hard answers come from the twin-verified Pro bank
    /// (ProGames.swift): every answer has a look-alike twin one
    /// letter off. Pro progress is saved separately from the
    /// standard Hard board. Non-Pro users can open Pro Hard and see
    /// the board, blocked (see blockedBoard); Pro owners play it.
    private var hardModeToggle: some View {
        VStack(spacing: 6) {
            Picker("Hard variant", selection: $proHard) {
                Text("Hard").tag(false)
                Text("Pro Hard").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: proHard) { _, _ in loadGame() }
            if proHard {
                Text("Pro Hard: every answer has a look-alike twin — one letter off.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// The Pro Hard board as a non-Pro user sees it: rendered
    /// visible yet non-interactive — input disabled, dimmed and
    /// softened, with a lock chip over it. The perks card above it
    /// carries the upgrade pitch and the purchase button.
    private var blockedBoard: some View {
        gameGroup
            .disabled(true)
            .opacity(0.5)
            .blur(radius: 1.2)
            .overlay {
                Label("Pro only", systemImage: "lock.fill")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassSurface(cornerRadius: 999)
            }
    }

    private var gameGroup: some View {
        VStack(spacing: 14) {
            grid

            if finished {
                Text(won ? "You got it in \(guesses.count)!" : "Out of guesses — the word was \(answer)")
                    .font(.headline)
                    .foregroundStyle(won ? .green : .red)
            }
            if !message.isEmpty {
                Text(message).font(.subheadline).foregroundStyle(.orange)
            }

            keyboard
        }
    }

    private var grid: some View {
        // Flexible grid items give every cell a definite, equal share of
        // the full available width. The old VStack/HStack layout let
        // SwiftUI size the cells from the letters' intrinsic size inside
        // the ScrollView, which shrank the board to about half width,
        // left-aligned, and collapsed the still-empty last row to tiny
        // squares (Build 111 screenshot). This grid cannot do that: it
        // spans the full content width with five equal columns (so it is
        // centered by construction), and all 30 tiles — empty, being
        // typed, or scored — are the same cell() view with the same
        // sizing modifiers, so an empty box is exactly the size of a
        // filled one.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(0..<30, id: \.self) { idx in
                cell(row: idx / 5, col: idx % 5)
            }
        }
        // The board is capped a touch narrower than the full content
        // width: at a 390pt-wide phone the uncapped board gave
        // (358 − 4×6) / 5 ≈ 66.8pt tiles; capped at 336 the tiles are
        // (336 − 24) / 5 = 62.4pt — a tiny bit off each box, ~26pt
        // off the board's height, which is what lets the keyboard
        // ride a little higher (see the spacer split in body). The
        // grid stays centred (the enclosing VStack centres it) and
        // every tile is still the same cell() at the same size.
        .frame(maxWidth: 336)
        .frame(maxWidth: .infinity)
    }

    private func cell(row: Int, col: Int) -> some View {
        let letter: String
        let state: LetterState
        if row < guesses.count {
            let g = Array(guesses[row])
            letter = col < g.count ? String(g[col]) : ""
            state = WordEvaluator.evaluate(guess: guesses[row], answer: answer)[col]
        } else if row == guesses.count {
            let c = Array(current)
            letter = col < c.count ? String(c[col]) : ""
            state = .unknown
        } else {
            letter = ""
            state = .unknown
        }
        return Text(letter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .font(.system(size: 34, weight: .bold))
            .minimumScaleFactor(0.7)
            .background(color(for: state))
            .foregroundStyle(state == .unknown ? Color.primary : Color.white)
            .border(Color.secondary.opacity(0.4))
            .cornerRadius(10)
            .shadow(color: Color.black.opacity(state == .unknown ? 0 : 0.08), radius: 2, x: 0, y: 1)
    }

    private func color(for state: LetterState) -> Color {
        // Calm palette (Item E): sage / soft sand / soft grey-blue —
        // softer than the stock green/yellow/gray, still clearly
        // distinguishable from each other.
        switch state {
        case .unknown: return Color.clear
        case .absent: return Color(red: 0.62, green: 0.66, blue: 0.70)
        case .present: return Color(red: 0.85, green: 0.72, blue: 0.45)
        case .correct: return Color(red: 0.45, green: 0.62, blue: 0.47)
        }
    }

    /// THE shared keyboard (GameKeyboardView, AnswerGames.swift):
    /// Word Trio renders the same component as Draft Five and
    /// Rare Six — its own ENTER label, its feedback states on the
    /// keys, and no SPACE row (guesses are single words). There is
    /// no per-game keyboard layout anywhere any more.
    private var keyboard: some View {
        GameKeyboardView(
            submitTitle: "ENTER",
            showsSpaceRow: false,
            keyState: { keyboardStates[$0] },
            onKey: { tap($0) },
            onDelete: { deleteLetter() },
            onSubmit: { submit() },
            onSpace: {}
        )
    }

    private func tap(_ ch: Character) {
        guard !finished, current.count < 5 else { return }
        current.append(ch)
        message = ""
    }
    private func deleteLetter() {
        guard !current.isEmpty else { return }
        current.removeLast()
    }
    private func submit() {
        guard !finished else { return }
        guard current.count == 5 else { message = "Enter a 5-letter word"; return }
        guard WordLists.isValidGuess(current) else { message = "Not in word list"; return }
        // Duplicate on this board: refuse without scoring it or consuming
        // a row; the typed word stays in place so it can be edited.
        guard !WordLists.alreadyGuessed(current, guesses: guesses) else { message = "Already guessed"; return }
        // An accepted guess is what counts this game+date toward the
        // 20 free games — record it the moment the guess lands
        // and refresh the counter immediately.
        guard access.canPlay else { message = "Premium required"; return }
        PremiumAccess.recordPlayed(game: .wordTrio, date: selectedDate)
        refreshAccess()
        let guess = current
        guesses.append(guess)
        current = ""
        if proBoardActive {
            ProHardProgress.save(guesses: guesses, date: selectedDate)
        } else {
            WordleProgress.save(guesses: guesses, date: selectedDate, difficulty: difficulty)
        }
        if WordEvaluator.isWin(guess: guess, answer: answer) {
            won = true; finished = true; recordResultIfNeeded(won: true)
        } else if guesses.count >= 6 {
            won = false; finished = true; recordResultIfNeeded(won: false)
        }
    }

    /// Stats are recorded once per date + difficulty, so reopening a
    /// finished past-day board never double-counts it. Pro Hard
    /// boards are NOT recorded here — stats, history and reminders
    /// track the standard boards only (as in the Muse testbed),
    /// and the standard Hard board's once-per-date flag must stay
    /// free for the standard board itself.
    private func recordResultIfNeeded(won: Bool) {
        guard !proBoardActive else { return }
        let key = "acct.\(AuthManager.currentStorageKey).wordle.recorded.\(GameCalendar.key(for: selectedDate)).\(difficulty.rawValue)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        WordStats.record(difficulty: difficulty, won: won)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Word Trio \(difficulty.title)",
                           detail: won ? "Won in \(guesses.count)" : "Lost — word was \(answer)",
                           won: won)
        // When the last unfinished Word Trio level is finished, today's
        // remaining Word Trio reminders are cancelled; either way re-sync
        // so later reminders name only the levels still unfinished.
        if ReminderCompletion.unfinishedWordTrioLevels(on: selectedDate).isEmpty {
            ReminderScheduler.cancelRemainingToday(for: .wordTrio)
        }
        ReminderScheduler.sync()
    }

    /// Loads the board for the selected date + difficulty, restoring any
    /// guesses already made on that date.
    private func loadGame() {
        if proBoardActive {
            answer = ProHardBank.dailyWord(date: selectedDate)
            guesses = ProHardProgress.load(date: selectedDate)
        } else {
            answer = DailyWordProvider.dailyWord(difficulty: difficulty, date: selectedDate)
            guesses = WordleProgress.load(date: selectedDate, difficulty: difficulty)
        }
        current = ""; message = ""
        if let last = guesses.last, WordEvaluator.isWin(guess: last, answer: answer) {
            won = true; finished = true
        } else if guesses.count >= 6 {
            won = false; finished = true
        } else {
            won = false; finished = false
        }
    }
}

/// Per-date Word Trio progress, keyed "wordle.<yyyy-MM-dd>.<difficulty>".
enum WordleProgress {
    private static func key(date: Date, difficulty: WordDifficulty) -> String {
        "acct.\(AuthManager.currentStorageKey).wordle.\(GameCalendar.key(for: date)).\(difficulty.rawValue)"
    }
    static func load(date: Date, difficulty: WordDifficulty) -> [String] {
        let raw = UserDefaults.standard.string(forKey: key(date: date, difficulty: difficulty)) ?? ""
        return raw.isEmpty ? [] : raw.components(separatedBy: ",")
    }
    static func save(guesses: [String], date: Date, difficulty: WordDifficulty) {
        UserDefaults.standard.set(guesses.joined(separator: ","), forKey: key(date: date, difficulty: difficulty))
    }
}

/// One keyboard key, extracted into its own View so the compiler does not
/// have to type-check the whole keyboard expression inline (CI fix).
struct WordleKeyView: View {
    let letter: Character
    let state: LetterState?
    let action: () -> Void

    private var backgroundColor: Color {
        // Calm palette (Item E) — same hues as the board tiles.
        switch state {
        case .correct: return Color(red: 0.45, green: 0.62, blue: 0.47)
        case .present: return Color(red: 0.85, green: 0.72, blue: 0.45)
        case .absent: return Color(red: 0.62, green: 0.66, blue: 0.70)
        case nil, .unknown: return Color.gray.opacity(0.15)
        }
    }
    private var foregroundColor: Color {
        state == nil ? Color.primary : Color.white
    }

    var body: some View {
        let label = String(letter)
        Button(action: action) {
            Text(label)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(backgroundColor)
                .foregroundStyle(foregroundColor)
                .cornerRadius(8)
                .shadow(color: Color.black.opacity(0.06), radius: 2, x: 0, y: 1)
                .font(.title3.bold())
        }
    }
}

/// ENTER / delete keys: same height and style as the letter keys, wider.
struct WordleSpecialKeyView: View {
    let title: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(width: 58, height: 54)
                .background(Color.gray.opacity(0.15))
                .foregroundStyle(tint)
                .cornerRadius(8)
                .shadow(color: Color.black.opacity(0.06), radius: 2, x: 0, y: 1)
                .font(.subheadline.bold())
        }
    }
}
