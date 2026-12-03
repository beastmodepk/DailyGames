import SwiftUI

// Odd One — the impostor game, in the `oddOne` slot. Five words a
// day, the same for everyone: four belong to one hidden group, one
// is an impostor that PLAUSIBLY fits (a near-miss with a documented
// fake connection) but does NOT satisfy the real connection. One
// pick decides the day: correct = 100 points, wrong = 0. The day's
// puzzle is puzzles[abs(dayNumber) % 14]; the five words are shown
// in a deterministic per-date order (FNV-1a hash of
// "<yyyy-MM-dd>|oddOne" seeding a mulberry32 Fisher-Yates shuffle)
// and the reveal (impostor, group, the real connection and the
// impostor's fake connection) stays hidden until the pick is
// locked in, so the answer never leaks while the day is in play.
//
// The puzzles are ported verbatim from the Muse testbed
// (server/src/newgames.ts ODD_ONE_PUZZLES — the reference
// implementation; both platforms deal and score identically).
// Every real connection is a crisp membership test (the IAU planet
// list, the periodic table, the 31-day-month calendar, primality,
// the four cardinal points, EU membership, …) and the impostor was
// checked against that exact test and FAILS it; its fakeConnection
// names a different, shallower resemblance that makes it look like
// it belongs. Progress is keyed "oddone.<yyyy-MM-dd>" per
// account + date.

struct OddOnePuzzle: Equatable {
    /// The four words that belong together.
    let group: [String]
    /// The named connection the four group words share.
    let connection: String
    /// The one word that does not belong.
    let impostor: String
    /// Why the impostor plausibly looked like it belonged.
    let fakeConnection: String

    /// The five words in play order: group + impostor, shuffled
    /// deterministically per date (see the file header).
    func words(for date: Date) -> [String] {
        SeededShuffle.shuffle(group + [impostor],
                              seed: SeededShuffle.fnv1a("\(GameCalendar.key(for: date))|oddOne"))
    }
}

/// FNV-1a string hash + mulberry32 PRNG + Fisher-Yates shuffle —
/// byte-for-byte the Muse testbed's hashString / mulberry32 /
/// seededShuffle (server/src/games.ts), so the Odd One word order
/// is identical on both platforms for every date. (The seed string
/// is pure ASCII, so UTF-16 code units and bytes agree.)
enum SeededShuffle {
    static func fnv1a(_ s: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for unit in s.utf16 {
            h ^= UInt32(unit)
            h = h &* 16777619
        }
        return h
    }

    static func shuffle<T>(_ items: [T], seed: UInt32) -> [T] {
        var a = seed
        var arr = items
        guard arr.count > 1 else { return arr }
        for i in stride(from: arr.count - 1, through: 1, by: -1) {
            a = a &+ 0x6D2B79F5
            var t = a
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            let rand = Double(t ^ (t >> 14)) / 4294967296.0
            let j = Int(rand * Double(i + 1))
            arr.swapAt(i, j)
        }
        return arr
    }
}

enum OddOneData {
    static let points = 100

    static let puzzles: [OddOnePuzzle] = [
        OddOnePuzzle(group: ["Mercury", "Venus", "Mars", "Jupiter"],
                     connection: "Planets in our solar system",
                     impostor: "Pluto",
                     fakeConnection: "A dwarf planet in the same solar system — it was counted as the ninth planet until 2006"),
        OddOnePuzzle(group: ["Violin", "Viola", "Cello", "Double Bass"],
                     connection: "Bowed instruments of the orchestra's string section",
                     impostor: "Guitar",
                     fakeConnection: "Also a stringed instrument — but it is plucked, not bowed, and sits outside the string section"),
        OddOnePuzzle(group: ["Paris", "London", "Berlin", "Madrid"],
                     connection: "Capital cities of European countries",
                     impostor: "Barcelona",
                     fakeConnection: "One of Spain's biggest and most famous cities — big enough to be mistaken for its capital"),
        OddOnePuzzle(group: ["Hamlet", "Macbeth", "Othello", "King Lear"],
                     connection: "Title characters of Shakespeare tragedies",
                     impostor: "Falstaff",
                     fakeConnection: "Also a famous Shakespeare character — but he appears in comedies and histories, never as a tragedy's title character"),
        OddOnePuzzle(group: ["Gold", "Silver", "Copper", "Iron"],
                     connection: "Chemical elements — metals on the periodic table",
                     impostor: "Bronze",
                     fakeConnection: "Also a metal — but it is an alloy of copper and tin, not an element"),
        OddOnePuzzle(group: ["January", "March", "May", "July"],
                     connection: "Months of the year with 31 days",
                     impostor: "June",
                     fakeConnection: "Also a month beginning with J, next to May and July — but June has only 30 days"),
        OddOnePuzzle(group: ["Circle", "Square", "Triangle", "Rectangle"],
                     connection: "Two-dimensional geometric shapes",
                     impostor: "Cube",
                     fakeConnection: "Also a basic shape taught in school — but a cube is three-dimensional"),
        OddOnePuzzle(group: ["Eagle", "Hawk", "Falcon", "Owl"],
                     connection: "Birds of prey (raptors)",
                     impostor: "Bat",
                     fakeConnection: "Also a flying hunter that catches prey on the wing — but a bat is a mammal, not a bird"),
        OddOnePuzzle(group: ["France", "Germany", "Italy", "Spain"],
                     connection: "Member countries of the European Union",
                     impostor: "Switzerland",
                     fakeConnection: "Also in the heart of Europe and in the Schengen area — but Switzerland is not an EU member"),
        OddOnePuzzle(group: ["Two", "Three", "Five", "Seven"],
                     connection: "The first four prime numbers",
                     impostor: "One",
                     fakeConnection: "Also a small counting number at the start of the sequence — but 1 is not prime by definition"),
        OddOnePuzzle(group: ["North", "South", "East", "West"],
                     connection: "The four cardinal compass points",
                     impostor: "Northwest",
                     fakeConnection: "Also a compass direction — but it is a diagonal (intercardinal) point, not a cardinal one"),
        OddOnePuzzle(group: ["Spring", "Summer", "Autumn", "Winter"],
                     connection: "The four temperate seasons",
                     impostor: "Monsoon",
                     fakeConnection: "Also a seasonal weather word — but a monsoon is a rainy season, not one of the four temperate seasons"),
        OddOnePuzzle(group: ["Oak", "Maple", "Pine", "Birch"],
                     connection: "Trees",
                     impostor: "Bamboo",
                     fakeConnection: "Grows tall and woody like a tree — but bamboo is a grass"),
        OddOnePuzzle(group: ["California", "Texas", "Florida", "Alaska"],
                     connection: "US states with an ocean coastline",
                     impostor: "Arizona",
                     fakeConnection: "Also a large western US state — but Arizona is landlocked"),
    ]

    /// The day's puzzle index: abs(dayNumber) % 14 (the Muse
    /// testbed's oddOneIndexFor).
    static func puzzleIndex(date: Date) -> Int {
        let day = Int(date.timeIntervalSince1970 / 86400)
        return abs(day) % puzzles.count
    }

    static func daily(date: Date) -> OddOnePuzzle {
        puzzles[puzzleIndex(date: date)]
    }
}

/// A whole day's Odd One state, persisted per account + date: the
/// puzzle index it belongs to (a state whose index disagrees with
/// the date's puzzle is not valid play) and the locked pick.
struct OddOneDayState: Codable, Equatable {
    var puzzleIndex: Int = -1
    var picked: String? = nil
    var solved: Bool = false

    var decided: Bool { picked != nil }
    var points: Int { solved ? OddOneData.points : 0 }
}

/// Per-date Odd One progress, keyed "oddone.<yyyy-MM-dd>".
enum OddOneProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).oddone.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> OddOneDayState {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let state = try? JSONDecoder().decode(OddOneDayState.self, from: data),
              state.puzzleIndex == OddOneData.puzzleIndex(date: date)
        else { return OddOneDayState(puzzleIndex: OddOneData.puzzleIndex(date: date)) }
        return state
    }
    static func save(_ state: OddOneDayState, date: Date) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }
}

struct OddOneView: View {
    @Binding var selectedDate: Date

    @State private var dayState = OddOneDayState()
    @State private var selected: String? = nil
    @State private var message = ""
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft

    private var puzzle: OddOnePuzzle { OddOneData.daily(date: selectedDate) }
    private var words: [String] { puzzle.words(for: selectedDate) }

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if canPlay {
                ScrollView {
                    playContent
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                }
            } else {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Odd One") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                    .padding(.horizontal)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { AppBackdrop() }
        .onAppear {
            loadGame()
            refreshAccess()
        }
    }

    private var playContent: some View {
        VStack(spacing: 14) {
            Text("Five words. Four belong together — one is an impostor. Tap your suspect, then lock it in. One pick decides the day.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                ForEach(words, id: \.self) { word in
                    wordRow(word)
                }
            }

            if dayState.decided {
                revealCard
            } else {
                Button { lockIn() } label: {
                    Text(selected.map { "Lock it in — \($0)" } ?? "Lock it in")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(RedButtonStyle())
                if !message.isEmpty {
                    Text(message)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    /// One of the five words: a selectable card while the day is
    /// in play; on the reveal the four group words gather in the
    /// suite's sage and the impostor fades, each tagged.
    private func wordRow(_ word: String) -> some View {
        let isImpostor = word == puzzle.impostor
        return HStack {
            Text(word)
                .font(.title3.bold())
            Spacer()
            if dayState.decided {
                Text(isImpostor ? "Impostor" : "In the group")
                    .font(.caption.bold())
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground(word, isImpostor: isImpostor),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if !dayState.decided {
                // Live rows wear the dotted outline (Dot
                // Matrix); the selected row's ring is solid
                // white over it.
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                if selected == word {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.white, lineWidth: 2)
                }
            }
            if dayState.decided && isImpostor && !dayState.solved {
                // The missed impostor: the design's alert — a
                // red outline, no fill.
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(AppTheme.red, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture {
            if !dayState.decided { selected = word }
        }
        .accessibilityLabel("Word \(word)")
    }

    /// Row fills (Dot Matrix): on the reveal the group words
    /// wear the FLAT green and a found impostor with them; a
    /// missed impostor stays bare under its red outline (see
    /// wordRow); in play a selected row tints faintly, the
    /// rest are bare black in the dotted outline.
    private func rowBackground(_ word: String, isImpostor: Bool) -> AnyShapeStyle {
        if dayState.decided {
            return isImpostor && !dayState.solved
                ? AnyShapeStyle(Color.clear)
                : AnyShapeStyle(AppTheme.green)
        }
        return selected == word
            ? AnyShapeStyle(Color.white.opacity(0.10))
            : AnyShapeStyle(Color.clear)
    }

    /// The reveal: outcome + points, the real connection, and the
    /// impostor's alibi (its fake connection).
    private var revealCard: some View {
        VStack(spacing: 8) {
            Text(dayState.solved ? "Solved!" : "Missed")
                .font(.caption.bold())
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text("\(dayState.points) pts")
                .font(.largeTitle.bold())
            if !dayState.solved, let picked = dayState.picked {
                Text("So close — the impostor was \(puzzle.impostor). You picked \(picked).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("The connection")
                    .font(.subheadline.bold())
                Text("\(puzzle.group.joined(separator: ", ")) — \(puzzle.connection).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("The impostor's alibi")
                    .font(.subheadline.bold())
                Text("\(puzzle.impostor): \(puzzle.fakeConnection).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ShareLink(item: shareText) {
                Label("Share results", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
        }
        .padding(16)
        .dottedSurface(cornerRadius: 14)
    }

    private var shareText: String {
        var lines = ["Odd One — \(GameCalendar.display(for: selectedDate))"]
        if dayState.solved {
            lines.append("Solved! The impostor was \(puzzle.impostor). · 100 pts")
        } else {
            lines.append("Missed — I picked \(dayState.picked ?? ""); the impostor was \(puzzle.impostor). · 0 pts")
        }
        lines.append("Connection: \(puzzle.group.joined(separator: ", ")) — \(puzzle.connection)")
        lines.append("The impostor's alibi: \(puzzle.fakeConnection)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Play

    /// Select-then-confirm: a tap only selects; "Lock it in"
    /// decides the day. Either way the day is decided and cannot
    /// be re-picked. Locking the pick counts Odd One on this date
    /// in the shared 20 free games, once per game per date.
    private func lockIn() {
        guard canPlay, !dayState.decided else { return }
        guard let word = selected else {
            message = "Tap the word you think is the impostor first."
            return
        }
        guard words.contains(word) else {
            message = "That word isn't in today's five."
            return
        }
        dayState.picked = word
        dayState.solved = word == puzzle.impostor
        OddOneProgress.save(dayState, date: selectedDate)
        PremiumAccess.recordPlayed(game: .oddOne, date: selectedDate)
        refreshAccess()
        recordHistoryIfNeeded()
        ReminderScheduler.cancelRemainingToday(for: .oddOne)
    }

    private func recordHistoryIfNeeded() {
        let key = "acct.\(AuthManager.currentStorageKey).oddone.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Odd One",
                           detail: dayState.solved ? "Solved · 100 pts" : "Missed · 0 pts",
                           won: dayState.solved)
    }

    private func loadGame() {
        dayState = OddOneProgress.load(date: selectedDate)
        selected = nil
        message = ""
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .oddOne, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}
