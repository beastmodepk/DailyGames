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

            if !access.canPlay {
                // Once the free games are used up, the lock screen
                // takes the board's place, centred in the space left
                // under the header.
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Daily Word") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
            } else if proHardActive && !access.isPro {
                // Item D: Pro Hard is visible but BLOCKED for
                // non-Pro — perks card ON TOP, the board rendered
                // underneath, dimmed and non-interactive. Pro
                // owners play normally. The whole branch lives in
                // a bounded ScrollView: it can scroll, never spill.
                if difficulty == .hard {
                    hardModeToggle
                        .padding(.horizontal)
                }
                ScrollView {
                    VStack(spacing: 14) {
                        ProPerksCard {
                            PremiumAccess.buyProTestPurchase()
                            refreshAccess()
                            loadGame()
                        }
                        blockedBoard
                    }
                    .padding(.horizontal)
                }
                .frame(maxHeight: .infinity)
            } else {
                if difficulty == .hard {
                    hardModeToggle
                        .padding(.horizontal)
                }
                // Board + status + keyboard as ONE group in a
                // HEIGHT-BOUNDED region (fix: the nav over the
                // keyboard, 2026-12-02). The region takes exactly
                // the space left under the header; inside it the
                // layout is computed FROM that height (boardLayout)
                // and the group is bottom-anchored, so the
                // keyboard's bottom edge is the region's bottom
                // edge — the group fits its box by construction
                // and no nav surface can ever cover a key. Since
                // the 2026-12-03 pager fix reclaimed the doubled
                // safe-area inset, the layout spends the room on
                // SIZE: the keyboard grows past its natural metrics
                // first, the tiles take what remains (see
                // boardLayout).
                GeometryReader { geo in
                    let layout = boardLayout(availableWidth: geo.size.width,
                                             availableHeight: geo.size.height)
                    gameGroup(tileSide: layout.tileSide,
                              keyboardHeight: layout.keyboardHeight)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                .frame(maxHeight: .infinity)
                .padding(.horizontal)
            }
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
        // The Dot Matrix segmented control: a dotted capsule
        // track, the selected level a SOLID WHITE pill with
        // black text inside it (the design's one inversion).
        // Same state, same onChange — only the clothes changed
        // from the system segmented picker.
        HStack(spacing: 0) {
            ForEach(WordDifficulty.allCases) { d in
                Button { difficulty = d } label: {
                    Text(d.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(difficulty == d ? Color.black : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if difficulty == d {
                                Capsule().fill(Color.white)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.title)
            }
        }
        .padding(3)
        .dottedSurface(cornerRadius: 999)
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
            // The same Dot Matrix segmented control as the level
            // selector — two segments, Hard / Pro Hard.
            HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { pro in
                    Button { proHard = pro } label: {
                        Text(pro ? "Pro Hard" : "Hard")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(proHard == pro ? Color.black : Color.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background {
                                if proHard == pro {
                                    Capsule().fill(Color.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .dottedSurface(cornerRadius: 999)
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
        gameGroup(tileSide: defaultTileSide, keyboardHeight: 3 * 68 + 14)
            .disabled(true)
            .opacity(0.5)
            .blur(radius: 1.2)
            .overlay {
                Label("Pro only", systemImage: "lock.fill")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .dottedSurface(cornerRadius: 999)
            }
    }

    /// The board + keyboard layout for the bounded region,
    /// computed FROM its height (fix: the nav over the keyboard,
    /// 2026-12-02; keyboard growth, 2026-12-03). The old board
    /// sized its tiles from the width alone: (336 − 24) / 5 =
    /// 62.4pt tiles, a ~404pt board; pager + selector + status +
    /// keyboard + board came to ≈740pt into a ≈640pt content box,
    /// the body's spacers bottomed out, and the fixed column
    /// spilled past its frame UNDER the bottom nav — ENTER
    /// half-buried in the user's screenshot.
    ///
    /// The split (the user's order, 2026-12-03: the pager moving
    /// to the very top "should allow making the keyboard a little
    /// bigger"): the KEYBOARD grows first — from its natural
    /// The keyboard is the UNIFIED one (2026-12-03): a fixed
    /// 218pt (3 rows × 68 + 2 × 7) — the grown metrics are now
    /// the single standard for every game, so boardLayout no
    /// longer budgets a variable keyboard: the TILES take the
    /// room left after the fixed keyboard, up to their width
    /// cap, floored at 26 (smaller tiles on a short screen,
    /// never overlap — the old degradation, unchanged).
    private func boardLayout(availableWidth: CGFloat, availableHeight: CGFloat) -> (tileSide: CGFloat, keyboardHeight: CGFloat) {
        let widthCap = (availableWidth - 24) / 5
        // The group's fixed parts besides tiles and keyboard:
        // grid spacing 5 × 6 = 30, ALL THREE 14pt group
        // spacings (Spacer–grid, grid–status, status–keyboard —
        // gameGroup's VStack(spacing: 14) has four children,
        // hence three gaps), and the reserved 24pt status slot.
        // PASS 4 (2026-12-04): this accounting used to count
        // only TWO group spacings, so the group stood 14pt
        // taller than its region and gameGroup's .frame —
        // centre-aligned by default — split the excess 7 above
        // and 7 below the region: the keyboard landed a
        // measured 7pt BELOW the region's bottom edge (the
        // pinning test's internal gap read −7 against the
        // accounted 0, CI run 47360675855). With all three
        // spacings counted the group fits its region exactly
        // and the keyboard's bottom edge IS the region's
        // bottom edge, as gameGroup's comment claims.
        let fixedParts: CGFloat = 30 + 14 + 14 + 14 + 24
        let room = availableHeight - fixedParts
        let keyboardHeight: CGFloat = 3 * 68 + 14
        let tileSide = max(26, min(widthCap, (room - keyboardHeight) / 6))
        return (tileSide, keyboardHeight)
    }

    /// The classic width-only tile size, for the blocked Pro
    /// Hard board: it lives in a ScrollView, which is bounded by
    /// construction, so the familiar size is safe there.
    private var defaultTileSide: CGFloat { (336 - 24) / 5 }

    private func gameGroup(tileSide: CGFloat, keyboardHeight: CGFloat) -> some View {
        VStack(spacing: 14) {
            // Any slack (tall screen, width-capped tiles) collects
            // ABOVE the board: the group is bottom-anchored inside
            // its bounded region, so the keyboard's bottom edge IS
            // the region's bottom edge.
            Spacer(minLength: 0)

            grid(tileSide: tileSide)

            statusLine

            // The unified keyboard at its one fixed height —
            // boardLayout's keyboardHeight IS the component's
            // own total (3 × 68 + 14), so the frame and the
            // keyboard agree by construction.
            keyboardView()
                .frame(height: keyboardHeight)
        }
    }

    /// The result / feedback line in a RESERVED 24pt slot: win
    /// line, refusal, or nothing — the height never changes, so
    /// a message appearing can never push the keyboard down, and
    /// boardLayout reserves exactly this much.
    private var statusLine: some View {
        Group {
            if finished {
                Text(won ? "You got it in \(guesses.count)!" : "Out of guesses — the word was \(answer)")
                    .font(.headline)
                    .foregroundStyle(won ? AppTheme.green : AppTheme.red)
            } else if !message.isEmpty {
                Text(message).font(.subheadline).foregroundStyle(AppTheme.amber)
            } else {
                Text(" ")
                    .font(.headline)
            }
        }
        .frame(height: 24)
    }

    private func grid(tileSide: CGFloat) -> some View {
        // Fixed-size tiles in a manual 6 × 5 stack: the tile size
        // comes from boardLayout (height-aware), so the board's
        // height is a chosen value, never an accident of the
        // width. All 30 tiles — empty, being typed, or scored —
        // are the same cell() at the same size, and the stack is
        // centred by the enclosing VStack.
        VStack(spacing: 6) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(0..<5, id: \.self) { col in
                        cell(row: row, col: col, tileSide: tileSide)
                    }
                }
            }
        }
    }

    private func cell(row: Int, col: Int, tileSide: CGFloat) -> some View {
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
            .frame(width: tileSide, height: tileSide)
            .font(.system(size: min(34, tileSide * 0.55), weight: .bold))
            .minimumScaleFactor(0.7)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(fill(for: state))
            }
            .overlay {
                if state == .unknown {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                }
            }
            .foregroundStyle(state == .unknown ? Color.primary : Color.white)
    }

    /// Tile fills (Dot Matrix): FLAT SOLID state colours —
    /// correct in the flat green, present in the flat amber,
    /// absent in the flat tile grey #262626; an unscored tile
    /// is bare black inside its dotted border. Same states,
    /// same meaning — no gradients, no shadows.
    private func fill(for state: LetterState) -> AnyShapeStyle {
        switch state {
        case .unknown: return AnyShapeStyle(Color.clear)
        case .absent: return AnyShapeStyle(AppTheme.absentTile)
        case .present: return AnyShapeStyle(AppTheme.amber)
        case .correct: return AnyShapeStyle(AppTheme.green)
        }
    }

    /// THE shared keyboard (GameKeyboardView, AnswerGames.swift):
    /// Word Trio renders the same component as Draft Five, Rare
    /// Six and Twin Two — its own ENTER label, its feedback
    /// states on the keys, and no SPACE row (guesses are single
    /// words). There is no per-game keyboard layout anywhere any
    /// more, and since the unification (2026-12-03) no per-game
    /// SIZE either: the component's 68pt rows are the one
    /// standard on the live board and the blocked board alike.
    private func keyboardView() -> some View {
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
    /// Row height: 54 at natural size (Word Trio's metric); the
    /// shared keyboard's flexible-height mode passes taller rows
    /// (see GameKeyboardView).
    var height: CGFloat = 68
    let action: () -> Void

    private var keyFill: AnyShapeStyle {
        // The board tiles' FLAT state colours, shared (Dot
        // Matrix): a scored key fills solid with its state's
        // colour — the absent key in the key grey #333333; a
        // plain key is bare black inside its dotted border.
        switch state {
        case .correct: return AnyShapeStyle(AppTheme.green)
        case .present: return AnyShapeStyle(AppTheme.amber)
        case .absent: return AnyShapeStyle(AppTheme.absentKey)
        case nil, .unknown: return AnyShapeStyle(Color.clear)
        }
    }
    private var foregroundColor: Color {
        state == nil ? Color.white : Color.white
    }

    var body: some View {
        let label = String(letter)
        Button(action: action) {
            Text(label)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(keyFill)
                        .overlay {
                            // The dotted outline belongs to the
                            // UNFILLED key; a state-filled key is
                            // solid, edge to edge.
                            if state == nil || state == .unknown {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                            }
                        }
                }
                .foregroundStyle(foregroundColor)
                .font(.system(size: 17, weight: .bold, design: .monospaced))
        }
    }
}

/// ENTER / delete keys: same height and style as the letter keys, wider.
struct WordleSpecialKeyView: View {
    let title: String
    let tint: Color
    /// The OK-key treatment (Dot Matrix): the submit keys —
    /// ENTER, ✓ — are ACTIONS, so they wear the one red as a
    /// solid fill. Draft Five's PASS key is the exception: it
    /// keeps the dotted outline and wears red as its LABEL
    /// (the spec's "PASS label"), so redFill stays false there.
    var redFill: Bool = false
    /// Row height: 54 at natural size, matching WordleKeyView;
    /// the flexible-height mode grows it with the letter rows.
    var height: CGFloat = 68
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(width: 58, height: height)
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(redFill ? AppTheme.red : Color.clear)
                        .overlay {
                            if !redFill {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                            }
                        }
                }
                .foregroundStyle(redFill ? Color.white : tint)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
        }
    }
}
