import SwiftUI

struct ConnectionsGroup: Equatable, Identifiable {
    var id: String { category }
    let category: String
    let words: [String]
    let level: Int // 0 butter, 1 sage, 2 powder blue, 3 lavender (calm palette, Item E)
    var color: Color {
        switch level {
        case 0: return Color(red: 0.93, green: 0.85, blue: 0.60)
        case 1: return Color(red: 0.62, green: 0.76, blue: 0.60)
        case 2: return Color(red: 0.62, green: 0.76, blue: 0.88)
        case 3: return Color(red: 0.78, green: 0.70, blue: 0.88)
        default: return Color.gray
        }
    }
}

struct ConnectionsPuzzle: Equatable {
    let groups: [ConnectionsGroup]
    var allWords: [String] { groups.flatMap { $0.words } }
}

enum ConnectionsLogic {
    static func matchingGroup(selected: Set<String>, in puzzle: ConnectionsPuzzle) -> ConnectionsGroup? {
        puzzle.groups.first { Set($0.words) == selected }
    }
    static func isOneAway(selected: Set<String>, in puzzle: ConnectionsPuzzle) -> Bool {
        puzzle.groups.contains { group in
            Set(group.words).intersection(selected).count == 3
        }
    }
    static func isSolved(puzzle: ConnectionsPuzzle, solved: [ConnectionsGroup]) -> Bool {
        solved.count == puzzle.groups.count
    }
}

/// One documented decoy in a puzzle: the word genuinely
/// belongs to `home` (the final group) and plausibly appears to
/// fit `mimic` (another category in the same puzzle).
struct ConnectionsDecoy: Equatable {
    let word: String
    let home: String
    let mimic: String
}

/// THE Group Four puzzle set — since 2026-12-02 this is the
/// decoy set for everyone (user's order: "Hard becomes the
/// game"). The old standard set and the Normal/Hard selector are
/// retired; there is no Pro gate on Group Four. Every puzzle's
/// final group hides 2 decoys — words that look like they belong
/// to another group in the same puzzle (the audited decoy table
/// below; validate_structure.py and the Group Four stress bed
/// audit both tables).
enum ConnectionsPuzzles {
    // Compact authoring, one string per puzzle: groups separated
    // by "|", each "Category:WORD,WORD,WORD,WORD", in tier order
    // 0,1,2,3. The final (tier 3) group hides the 2 decoys listed
    // in decoyRaw.
private static let raw: [String] = [
        "Fruits:APPLE,MANGO,PEACH,PLUM|Birds:EAGLE,ROBIN,OWL,CROW|___ bell:DOOR,DUMB,TACO,COW|Follow 'black':BERRY,BIRD,BOARD,JACK",
        "Farm animals:COW,PIG,SHEEP,GOAT|Breakfast drinks:COFFEE,TEA,COCOA,MILK|Living-room furniture:SOFA,ARMCHAIR,LAMP,RUG|Words after 'red':BULL,CARPET,HERRING,TAPE",
        "Trees:OAK,MAPLE,BIRCH,ELM|Planets:MARS,VENUS,JUPITER,MERCURY|Desserts:CAKE,COOKIE,BROWNIE,FUDGE|Follow 'apple':PINE,PIE,SAUCE,CIDER",
        "Precious metals:GOLD,SILVER,BRONZE,PLATINUM|Olympic sports:SWIMMING,FENCING,ARCHERY,ROWING|Weather:SNOW,WIND,HAIL,SLEET|Follow 'heavy':METAL,RAIN,DUTY,HEART",
        "Insects:ANT,BEE,WASP,MOTH|Flowers:ROSE,TULIP,DAISY,LILY|Dairy products:MILK,CHEESE,YOGURT,CREAM|___ fly:BUTTER,DRAGON,HOUSE,FIRE",
        "Vegetables:CARROT,ONION,CORN,PEAS|Shapes:CIRCLE,SQUARE,OVAL,TRIANGLE|Gems:RUBY,PEARL,OPAL,JADE|Follow 'sweet':POTATO,HEART,TEA,TOOTH",
        "Ocean animals:SHARK,WHALE,SHRIMP,OCTOPUS|Desserts:CAKE,PIE,COOKIE,BROWNIE|Kitchen items:SPOON,FORK,KNIFE,PLATE|___ cake:PAN,CHEESE,CRAB,RICE",
        "Furniture:SOFA,LAMP,DESK,STOOL|Body parts:HAND,FOOT,HEAD,NOSE|Transport:CAR,BUS,TRAIN,PLANE|Follow 'arm':CHAIR,PIT,BAND,WRESTLE",
        "Breakfast foods:EGG,BACON,TOAST,WAFFLE|Farm animals:COW,PIG,SHEEP,GOAT|Accessories:HAT,SCARF,GLOVES,BELT|___ dog:HOT,CORN,BULL,WATCH",
        "Bodies of water:RIVER,LAKE,OCEAN,POND|Clothing:SHIRT,PANTS,DRESS,HAT|Music genres:ROCK,JAZZ,POP,BLUES|Follow 'rock':BAND,POOL,SALT,BOTTOM",
        "Farm animals:PIG,SHEEP,GOAT,HORSE|Jobs:DOCTOR,TEACHER,CHEF,PILOT|Citrus fruits:LEMON,LIME,ORANGE,GRAPEFRUIT|Follow 'mad':SCIENTIST,COW,HATTER,MAX",
        "Holidays:CHRISTMAS,DIWALI,EASTER,HANUKKAH|Classic elements:FIRE,WATER,EARTH,AIR|Sports:SOCCER,TENNIS,GOLF,RUGBY|Follow 'snow':DAY,BALL,MAN,FLAKE",
        "Kitchen items:FORK,KNIFE,PLATE,MUG|Sports:SOCCER,GOLF,RUGBY,BOXING|Weather:RAIN,SNOW,WIND,HAIL|Follow 'table':SPOON,TENNIS,CLOTH,SALT",
        "Colors:RED,GREEN,BLACK,YELLOW|Body parts:HAND,HEAD,NOSE,ELBOW|In a classroom:DESK,BOOK,PEN,RULER|___ print:BLUE,FOOT,NEWS,VOICE",
    ]

    // One string per puzzle: "WORD~home~mimic|WORD~home~mimic".
private static let decoyRaw: [String] = [
        "BERRY~Follow 'black'~Fruits|BIRD~Follow 'black'~Birds",
        "BULL~Words after 'red'~Farm animals|CARPET~Words after 'red'~Living-room furniture",
        "PINE~Follow 'apple'~Trees|PIE~Follow 'apple'~Desserts",
        "METAL~Follow 'heavy'~Precious metals|RAIN~Follow 'heavy'~Weather",
        "BUTTER~___ fly~Dairy products|HOUSE~___ fly~Insects",
        "POTATO~Follow 'sweet'~Vegetables|HEART~Follow 'sweet'~Shapes",
        "CRAB~___ cake~Ocean animals|PAN~___ cake~Kitchen items",
        "CHAIR~Follow 'arm'~Furniture|PIT~Follow 'arm'~Body parts",
        "BULL~___ dog~Farm animals|WATCH~___ dog~Accessories",
        "BAND~Follow 'rock'~Music genres|POOL~Follow 'rock'~Bodies of water",
        "SCIENTIST~Follow 'mad'~Jobs|COW~Follow 'mad'~Farm animals",
        "DAY~Follow 'snow'~Holidays|BALL~Follow 'snow'~Sports",
        "SPOON~Follow 'table'~Kitchen items|TENNIS~Follow 'table'~Sports",
        "BLUE~___ print~Colors|FOOT~___ print~Body parts",
    ]

    static let all: [ConnectionsPuzzle] = raw.map { line in
        let groups = line.components(separatedBy: "|").enumerated().map { idx, part in
            let kv = part.split(separator: ":", maxSplits: 1)
            return ConnectionsGroup(category: String(kv[0]),
                                    words: kv[1].components(separatedBy: ","),
                                    level: idx)
        }
        return ConnectionsPuzzle(groups: groups)
    }

    static let decoys: [[ConnectionsDecoy]] = decoyRaw.map { line in
        line.components(separatedBy: "|").map { entry in
            let parts = entry.components(separatedBy: "~")
            return ConnectionsDecoy(word: parts[0], home: parts[1], mimic: parts[2])
        }
    }

    static func daily(date: Date = Date()) -> ConnectionsPuzzle {
        let day = Int(date.timeIntervalSince1970 / 86400)
        return all[abs(day) % all.count]
    }
}

struct ConnectionsView: View {
    @Binding var selectedDate: Date

    @State private var puzzle: ConnectionsPuzzle
    @State private var remaining: [String] = []
    @State private var selected: Set<String> = []
    @State private var solved: [ConnectionsGroup] = []
    @State private var mistakes = 0
    @State private var message = ""
    @State private var finished = false
    @State private var won = false
    @State private var access: PremiumSnapshot

    init(selectedDate: Binding<Date>) {
        self._selectedDate = selectedDate
        _puzzle = State(initialValue: ConnectionsPuzzles.daily(date: selectedDate.wrappedValue))
        _access = State(initialValue: PremiumAccess.snapshot(game: .groupFour, on: selectedDate.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            // No free-days counter on the game screen — the full
            // status lives on the Account screen. Only the last-5-days
            // countdown appears here.
            if access.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: access.freeGamesLeft)
            }

            // Tile grid + controls sit as ONE group, centred vertically
            // in the space left under the header (same arrangement as
            // Word Trio) — equal spacers above and below centre it.
            // Once the free games are used up, the lock screen takes
            // the board's place, centred the same way.
            Spacer(minLength: 0)

            if access.canPlay {
                gameGroup
                    .padding(.horizontal)
            } else {
                ProLockView(gameTitle: "Group Four") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                .padding(.horizontal)
            }

            Spacer(minLength: 0)
        }
        // No top padding here: ContentView's tab scaffold insets the
        // whole screen by safe-area-top + 24 so the header can never
        // ride up into the status bar.
        // TOP-anchored full-height root, like every game (fix: date
        // headings aligned, 2026-12-02): without it the host centres
        // a non-filling column vertically and the shared date pager
        // lands at a different height than in the other games.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { loadGame(); refreshAccess() }
    }

    private func refreshAccess() {
        access = PremiumAccess.snapshot(game: .groupFour, on: selectedDate)
    }

    /// Title at the very top (where the date used to be).
    private var gameGroup: some View {
        VStack(spacing: 12) {
            // Dot Matrix chrome lines: the instruction and the
            // mistake count as tracked mono labels, the count
            // drawn as dots (the approved page).
            Text("Create_four_groups_of_four")
                .font(AppTheme.mono(11))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(AppTheme.dimText)
            Text("Mistakes_remaining: \(mistakeDots)")
                .font(AppTheme.mono(11))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(AppTheme.dimText)

            ForEach(solved) { group in
                VStack(spacing: 2) {
                    Text(group.category).font(.headline)
                    Text(group.words.joined(separator: ", ")).font(.headline)
                }
                // The level colours are pastels: their text is a
                // fixed near-black slate (legible on the pastel in
                // the app's dark scheme, where .primary is white).
                .foregroundStyle(Color(red: 0.09, green: 0.10, blue: 0.12))
                .frame(maxWidth: .infinity)
                .padding(12)
                .background {
                    // Dot Matrix: the solved bar is the level
                    // colour FLAT — no gradient, no shadow.
                    RoundedRectangle(cornerRadius: 12)
                        .fill(group.color)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(remaining, id: \.self) { word in
                    Button(word) { toggle(word) }
                        .font(.system(size: 18, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background {
                            // Dot Matrix tiles: bare black in a
                            // dotted outline unselected; a
                            // selected tile INVERTS — solid white
                            // with black text (the design's one
                            // inversion, shared with Word Trio's
                            // selected segment).
                            RoundedRectangle(cornerRadius: 12)
                                .fill(selected.contains(word) ? Color.white : Color.clear)
                        }
                        .overlay {
                            if !selected.contains(word) {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                            }
                        }
                        .foregroundStyle(selected.contains(word) ? Color.black : Color.white)
                }
            }

            if !message.isEmpty { Text(message).font(.subheadline).foregroundStyle(AppTheme.amber) }
            if finished {
                Text(won ? "You solved it!" : "Out of mistakes — groups revealed above.")
                    .font(.headline).foregroundStyle(won ? AppTheme.green : AppTheme.red)
            }

            HStack(spacing: 8) {
                Button("Shuffle") { remaining.shuffle(); saveProgress() }.buttonStyle(DottedPillButtonStyle())
                Button("Deselect") { selected.removeAll() }.buttonStyle(DottedPillButtonStyle())
                Button { submit() } label: {
                    Text("Submit")
                        .font(AppTheme.mono(12, weight: .bold))
                        .tracking(1)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                }
                .buttonStyle(RedButtonStyle(cornerRadius: 999))
                .disabled(selected.count != 4 || finished)
                .opacity(selected.count != 4 || finished ? 0.45 : 1)
            }
        }
    }

    /// The mistakes left as dots: one ● per mistake remaining,
    /// ○ for each spent (4 total, the game's allowance).
    private var mistakeDots: String {
        let left = max(0, 4 - mistakes)
        return (Array(repeating: "●", count: left)
                + Array(repeating: "○", count: 4 - left)).joined(separator: " ")
    }

    private func toggle(_ word: String) {
        guard !finished else { return }
        if selected.contains(word) { selected.remove(word) }
        else if selected.count < 4 { selected.insert(word) }
    }

    private func submit() {
        guard selected.count == 4 else { return }
        guard !finished else { return }
        guard access.canPlay else { message = "Premium required"; return }
        // A submission is this game's accepted guess: it counts this
        // game+date toward the 20 free games (once — the store is
        // idempotent per game+date) and refreshes the counter at once.
        PremiumAccess.recordPlayed(game: .groupFour, date: selectedDate)
        refreshAccess()
        if let group = ConnectionsLogic.matchingGroup(selected: selected, in: puzzle) {
            solved.append(group)
            solved.sort { $0.level < $1.level }
            remaining.removeAll { group.words.contains($0) }
            selected.removeAll()
            message = ""
            if solved.count == 4 { won = true; finished = true }
        } else {
            let oneAway = ConnectionsLogic.isOneAway(selected: selected, in: puzzle)
            mistakes += 1
            message = oneAway ? "One away!" : "Not a group"
            if mistakes >= 4 {
                finished = true; won = false
                // Reveal remaining groups
                for group in puzzle.groups where !solved.contains(group) { solved.append(group) }
                solved.sort { $0.level < $1.level }
                remaining = []
                selected.removeAll()
            }
        }
        saveProgress()
        if finished {
            GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                               game: "Group Four",
                               detail: won ? "Solved" : "Out of mistakes",
                               won: won)
            // Finished: today's remaining Group Four reminders are cancelled.
            ReminderScheduler.cancelRemainingToday(for: .groupFour)
            ReminderScheduler.sync()
        }
    }

    /// Loads the puzzle for the selected date, restoring that date's
    /// solved groups / mistakes if it was already played.
    private func loadGame() {
        puzzle = ConnectionsPuzzles.daily(date: selectedDate)
        let saved = ConnectionsProgress.load(date: selectedDate, puzzle: puzzle)
        if let saved {
            solved = saved.solved
            remaining = saved.remaining
            mistakes = saved.mistakes
            finished = saved.finished
            won = saved.won
        } else {
            remaining = puzzle.allWords.shuffled()
            selected = []; solved = []; mistakes = 0; finished = false; won = false
        }
        selected = []
        message = ""
    }

    private func saveProgress() {
        ConnectionsProgress.save(date: selectedDate, solved: solved, remaining: remaining,
                                 mistakes: mistakes, finished: finished, won: won)
    }
}

/// Per-date Group Four progress, keyed "connections2.<yyyy-MM-dd>.*"
/// (bumped at the decoy fold, 2026-12-02: the old "connections."
/// keys hold retired standard-set state whose remaining words do
/// not belong to these puzzles). Solved groups are stored by
/// category name and re-matched to the date's puzzle.
enum ConnectionsProgress {
    struct Saved {
        let solved: [ConnectionsGroup]
        let remaining: [String]
        let mistakes: Int
        let finished: Bool
        let won: Bool
    }
    private static func key(_ field: String, date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).connections2.\(GameCalendar.key(for: date)).\(field)"
    }
    static func load(date: Date, puzzle: ConnectionsPuzzle) -> Saved? {
        let d = UserDefaults.standard
        guard d.object(forKey: key("mistakes", date: date)) != nil else { return nil }
        let categories = (d.string(forKey: key("solved", date: date)) ?? "")
            .components(separatedBy: "|").filter { !$0.isEmpty }
        let solved = puzzle.groups.filter { categories.contains($0.category) }
            .sorted { $0.level < $1.level }
        let remainingRaw = d.string(forKey: key("remaining", date: date)) ?? ""
        let remaining = remainingRaw.isEmpty ? [] : remainingRaw.components(separatedBy: ",")
        return Saved(solved: solved, remaining: remaining,
                     mistakes: d.integer(forKey: key("mistakes", date: date)),
                     finished: d.bool(forKey: key("finished", date: date)),
                     won: d.bool(forKey: key("won", date: date)))
    }
    static func save(date: Date, solved: [ConnectionsGroup], remaining: [String],
                     mistakes: Int, finished: Bool, won: Bool) {
        let d = UserDefaults.standard
        d.set(solved.map { $0.category }.joined(separator: "|"), forKey: key("solved", date: date))
        d.set(remaining.joined(separator: ","), forKey: key("remaining", date: date))
        d.set(mistakes, forKey: key("mistakes", date: date))
        d.set(finished, forKey: key("finished", date: date))
        d.set(won, forKey: key("won", date: date))
    }
}
