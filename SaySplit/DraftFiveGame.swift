import SwiftUI

// Draft Five — the draft game. One category a day, the same for
// everyone, drafted turn-by-turn against the House. The House picks
// FIRST and visibly takes the most obvious answer off the board;
// the player drafts one typed answer (validated with the same
// matching rules as Rare Seven — see AnswerGames.swift); the House
// takes the next most obvious remaining answer; and so on —
// H, P, H, P, H, P, H, P, H, P — until the player's five-answer
// lineup is complete. Scoring is rarity: the House keeps stealing
// the cheap obvious answers, so the player's total (max 500) rewards
// the rare picks it leaves behind.
//
// The day's category rotates exactly as in the Muse testbed:
// bank[dayNumber % 14]. Banks are ordered most-obvious first and
// embedded verbatim from Muse's exported bank file, so both
// platforms deal and score identically.

struct DraftFiveCategory: Equatable {
    let name: String
    let bank: [BankedAnswer]
}

enum DraftFiveData {
    static let lineupSize = 5
    static let maxTotal = 500

    private static let raw: [(String, String)] = [
        ("Countries in Europe", "France~10|Germany~10|Italy~10|Spain~10|United Kingdom~10~UK|Portugal~10|Netherlands~25|Belgium~25|Greece~25|Austria~25|Switzerland~25|Poland~25|Sweden~40|Norway~40|Denmark~40|Ireland~40|Finland~40|Croatia~40|Hungary~60|Romania~60|Bulgaria~60|Estonia~85|Latvia~85|Liechtenstein~100|Andorra~100"),
        ("Fruits", "Apple~10|Banana~10|Orange~10|Strawberry~10|Grape~10|Mango~10|Pineapple~25|Peach~25|Pear~25|Watermelon~25|Kiwi~25|Lemon~25|Plum~40|Cherry~40|Blueberry~40|Raspberry~40|Coconut~40|Fig~40|Papaya~60|Pomegranate~60|Apricot~60|Dragon Fruit~85|Passion Fruit~85|Durian~100|Rambutan~100"),
        ("Colours", "Red~10|Blue~10|Green~10|Yellow~10|Orange~10|Purple~10|Pink~25|Black~25|White~25|Brown~25|Grey~25~Gray|Turquoise~25|Navy~40|Beige~40|Maroon~40|Teal~40|Lavender~40|Gold~40|Silver~60|Coral~60|Mint~60|Magenta~85|Indigo~85|Chartreuse~100|Vermilion~100"),
        ("Animals with four legs", "Dog~10|Cat~10|Horse~10|Cow~10|Lion~10|Elephant~10|Tiger~25|Bear~25|Pig~25|Sheep~25|Goat~25|Deer~25|Fox~40|Wolf~40|Rabbit~40|Giraffe~40|Zebra~40|Kangaroo~40|Donkey~60|Camel~60|Hippo~60~Hippopotamus|Armadillo~85|Wombat~85|Pangolin~100|Aardvark~100"),
        ("Things found in a kitchen", "Knife~10|Fork~10|Spoon~10|Plate~10|Cup~10|Pan~10|Pot~25|Bowl~25|Mug~25|Kettle~25|Toaster~25|Oven~25|Fridge~40~Refrigerator|Microwave~40|Blender~40|Chopping Board~40~Cutting Board|Spatula~40|Whisk~40|Colander~60|Grater~60|Ladle~60|Garlic Press~85|Zester~85|Mandoline~100|Tagine~100"),
        ("Sports played with a ball", "Soccer~10~Football|Basketball~10|Tennis~10|Baseball~10|Golf~10|Volleyball~10|Rugby~25|Cricket~25|American Football~25|Bowling~25|Squash~25|Hockey~25|Lacrosse~40|Water Polo~40|Handball~40|Softball~40|Netball~40|Dodgeball~40|Snooker~60|Pool~60|Padel~60|Tchoukball~85|Sepak Takraw~85|Bossaball~100|Kin-Ball~100~Kin Ball"),
        ("US states", "California~10|Texas~10|Florida~10|New York~10|Hawaii~10|Colorado~10|Arizona~25|Nevada~25|Oregon~25|Washington~25|Georgia~25|Illinois~25|Montana~40|Wyoming~40|Alaska~40|Maine~40|Vermont~40|Utah~40|Idaho~60|Kansas~60|Nebraska~60|Delaware~85|Rhode Island~85|North Dakota~100|South Dakota~100"),
        ("Vegetables", "Carrot~10|Potato~10|Tomato~10|Onion~10|Broccoli~10|Cucumber~10|Bell Pepper~25~Pepper|Lettuce~25|Spinach~25|Corn~25|Peas~25|Garlic~25|Cabbage~40|Cauliflower~40|Courgette~40~Zucchini|Aubergine~40~Eggplant|Celery~40|Beetroot~40~Beet|Leek~60|Parsnip~60|Turnip~60|Kohlrabi~85|Celeriac~85|Salsify~100|Romanesco~100"),
        ("Musical instruments", "Piano~10|Guitar~10|Violin~10|Drums~10|Flute~10|Trumpet~10|Saxophone~25|Clarinet~25|Cello~25|Harp~25|Trombone~25|Banjo~25|French Horn~40|Oboe~40|Bassoon~40|Ukulele~40|Accordion~40|Xylophone~40|Mandolin~60|Tuba~60|Viola~60|Cor Anglais~85~English Horn|Dulcimer~85|Theremin~100|Hurdy-Gurdy~100~Hurdy Gurdy"),
        ("Things that fly", "Bird~10|Plane~10~Airplane,Aeroplane|Bee~10|Butterfly~10|Kite~10|Helicopter~10|Eagle~25|Bat~25|Dragonfly~25|Pigeon~25|Hot Air Balloon~25|Rocket~25|Owl~40|Frisbee~40|Drone~40|Glider~40|Blimp~40|Seagull~40|Flying Squirrel~60|Hummingbird~60|Moth~60|Flying Fish~85|Sugar Glider~85|Colugo~100~Flying Lemur|Draco Lizard~100~Flying Dragon"),
        ("Drinks", "Water~10|Coffee~10|Tea~10|Orange Juice~10|Milk~10|Cola~10~Coke|Lemonade~25|Beer~25|Wine~25|Hot Chocolate~25|Smoothie~25|Apple Juice~25|Espresso~40|Latte~40|Cappuccino~40|Milkshake~40|Iced Tea~40|Champagne~40|Kombucha~60|Eggnog~60|Mojito~60|Horchata~85|Lassi~85|Kvass~100|Chicha~100"),
        ("Board games", "Monopoly~10|Chess~10|Scrabble~10|Cluedo~10~Clue|Risk~10|Trivial Pursuit~10|Backgammon~25|Checkers~25~Draughts|Battleship~25|The Game of Life~25~Game of Life|Connect Four~25|Jenga~25|Snakes and Ladders~40~Chutes and Ladders|Guess Who~40~Guess Who?|Pictionary~40|Catan~40~Settlers of Catan|Ticket to Ride~40|Carcassonne~40|Pandemic~60|Ludo~60|Dominoes~60|Azul~85|Codenames~85|Go~100|Mahjong~100"),
        ("Flowers", "Rose~10|Tulip~10|Sunflower~10|Daisy~10|Lily~10|Daffodil~10|Orchid~25|Lavender~25|Poppy~25|Violet~25|Iris~25|Peony~25|Chrysanthemum~40|Hydrangea~40|Carnation~40|Dahlia~40|Bluebell~40|Snowdrop~40|Foxglove~60|Sweet Pea~60|Anemone~60|Freesia~85|Ranunculus~85|Edelweiss~100|Ghost Orchid~100"),
        ("Professions", "Doctor~10|Teacher~10|Nurse~10|Police Officer~10|Chef~10|Firefighter~10|Lawyer~25|Engineer~25|Pilot~25|Dentist~25|Farmer~25|Plumber~25|Electrician~40|Architect~40|Surgeon~40|Vet~40~Veterinarian|Carpenter~40|Mechanic~40|Midwife~60|Paramedic~60|Librarian~60|Cartographer~85|Beekeeper~85|Sommelier~100|Farrier~100"),
    ]

    static let all: [DraftFiveCategory] = raw.map {
        DraftFiveCategory(name: $0.0, bank: BankParser.parse($0.1))
    }

    static func daily(date: Date) -> DraftFiveCategory {
        let day = Int(date.timeIntervalSince1970 / 86400)
        return all[abs(day) % all.count]
    }
}

/// One drafted answer (the player's or the House's) with its points.
struct DraftPick: Codable, Equatable {
    var canonical: String
    var points: Int
}

/// A whole day's draft state, persisted per account + date.
struct DraftFiveDayState: Codable, Equatable {
    var playerPicks: [DraftPick] = []
    var housePicks: [DraftPick] = []

    var finished: Bool { playerPicks.count >= DraftFiveData.lineupSize }
    var playerTotal: Int { playerPicks.reduce(0) { $0 + $1.points } }
    var houseTotal: Int { housePicks.reduce(0) { $0 + $1.points } }
}

enum DraftFiveEngine {
    /// Canonical answers (normalised) already off the board.
    static func takenCanonicals(_ state: DraftFiveDayState) -> Set<String> {
        Set((state.playerPicks + state.housePicks).map { AnswerMatcher.normalize($0.canonical) })
    }

    /// The House always takes the most obvious remaining answer:
    /// the first bank entry, in bank order, that nobody has taken.
    static func nextHousePick(category: DraftFiveCategory, taken: Set<String>) -> BankedAnswer? {
        category.bank.first { !taken.contains(AnswerMatcher.normalize($0.canonical)) }
    }
}

/// Per-date Draft Five progress, keyed "draftfive.<yyyy-MM-dd>".
enum DraftFiveProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).draftfive.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> DraftFiveDayState {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let state = try? JSONDecoder().decode(DraftFiveDayState.self, from: data)
        else { return DraftFiveDayState() }
        return state
    }
    static func save(_ state: DraftFiveDayState, date: Date) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }
}

struct DraftFiveView: View {
    @Binding var selectedDate: Date

    @State private var dayState = DraftFiveDayState()
    @State private var typed = ""
    @State private var message = ""
    @State private var canPlay = true
    @State private var freeDaysLeft = PremiumAccess.freeDaysLeft

    private var category: DraftFiveCategory { DraftFiveData.daily(date: selectedDate) }

    var body: some View {
        VStack(spacing: 12) {
            header

            DatePagerView(selectedDate: $selectedDate)

            // No free-days counter on the game screen — only the
            // last-5-days countdown (full status lives in Account).
            if canPlay && PremiumAccess.showCountdownWarning {
                FreeDaysCountdownView(freeDaysLeft: freeDaysLeft)
            }

            if canPlay {
                ScrollView {
                    draftContent
                        .padding(.horizontal)
                }
            } else {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Draft Five") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                    .padding(.horizontal)
                Spacer(minLength: 0)
            }
        }
        // Explicit full-screen background (Item 4 fix): this screen
        // previously painted NO background of its own, so when the
        // keyboard opens for the answer field and the layout shrinks,
        // the unpainted area above the keyboard showed through as
        // BLACK instead of the game. The system background now fills
        // the entire screen — ignoring the safe area, so it also
        // covers the region the tab scaffold insets — and the game
        // (category, House picks, lineup) stays visible above the
        // answer field while typing.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .onAppear {
            loadGame()
            refreshAccess()
        }
    }

    private var header: some View {
        Text("Draft Five")
            .font(.largeTitle.bold())
            .tracking(-0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }

    private var draftContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today's category")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(category.name)
                    .font(.title3.bold())
            }

            houseSection

            lineupSection

            if dayState.finished {
                finishedSection
            } else {
                inputSection
            }
        }
        .padding(.vertical, 8)
    }

    private var houseSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Taken by the House")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
            if dayState.housePicks.isEmpty {
                Text("—")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(dayState.housePicks.enumerated()), id: \.offset) { _, pick in
                    pickRow(pick, tint: .red)
                }
            }
        }
    }

    private var lineupSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Your lineup")
                    .font(.subheadline.bold())
                Spacer()
                Text("\(dayState.playerTotal) pts")
                    .font(.subheadline.bold())
            }
            if dayState.playerPicks.isEmpty {
                Text("No picks yet — the House has first pick, then it's yours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(dayState.playerPicks.enumerated()), id: \.offset) { _, pick in
                    pickRow(pick, tint: .green)
                }
            }
            if !dayState.finished {
                Text("\(DraftFiveData.lineupSize - dayState.playerPicks.count) picks to go")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pickRow(_ pick: DraftPick, tint: Color) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tint.opacity(0.7))
                .frame(width: 8, height: 8)
            Text(pick.canonical)
                .font(.subheadline.bold())
            Spacer()
            Text(RarityTier.from(points: pick.points)?.label ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(pick.points)")
                .font(.headline)
        }
        .padding(10)
        .glassSurface(cornerRadius: 12)
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Draft an answer", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submitPick() }
                Button("Draft") { submitPick() }
                    .buttonStyle(.borderedProminent)
            }
            if !message.isEmpty {
                Text(message).font(.subheadline).foregroundStyle(.orange)
            }
            Text("The House takes the most obvious answer after every pick — rarer picks score more.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        // The answer entry is a glass panel over the live game
        // screen (Items 4+5): the draft above stays visible through
        // and around it while typing — never a black void.
        .padding(12)
        .glassSurface(cornerRadius: 16)
    }

    private var finishedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(dayState.playerTotal > dayState.houseTotal
                 ? "You out-drafted the House, \(dayState.playerTotal)–\(dayState.houseTotal)!"
                 : "Final lineup: \(dayState.playerTotal) of \(DraftFiveData.maxTotal)")
                .font(.headline)
                .foregroundStyle(dayState.playerTotal > dayState.houseTotal ? .green : .primary)

            ShareLink(item: shareText) {
                Label("Share lineup", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var shareText: String {
        var lines = ["Draft Five — \(category.name) — \(GameCalendar.display(for: selectedDate))"]
        lines.append("My lineup (\(dayState.playerTotal) pts):")
        for pick in dayState.playerPicks {
            let tier = RarityTier.from(points: pick.points)?.label ?? ""
            lines.append("• \(pick.canonical) — \(pick.points) (\(tier))")
        }
        lines.append("The House took (\(dayState.houseTotal) pts):")
        for pick in dayState.housePicks {
            lines.append("• \(pick.canonical) — \(pick.points)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Play

    private func submitPick() {
        guard canPlay, !dayState.finished else { return }
        guard let matched = AnswerMatcher.match(typed, in: category.bank) else {
            message = "Not a known answer in this category — try again"
            return
        }
        var taken = DraftFiveEngine.takenCanonicals(dayState)
        guard !taken.contains(AnswerMatcher.normalize(matched.canonical)) else {
            message = "Already taken — pick another"
            return
        }
        dayState.playerPicks.append(DraftPick(canonical: matched.canonical, points: matched.tier.points))
        taken.insert(AnswerMatcher.normalize(matched.canonical))
        // An accepted pick is real play: it counts this board date
        // toward the shared 15 free played days (idempotent per date).
        PremiumAccess.recordPlayed(date: selectedDate)
        typed = ""
        message = ""
        // The House answers every pick except the one that completes
        // the lineup — the draft ends the moment the 5th pick lands.
        if !dayState.finished,
           let house = DraftFiveEngine.nextHousePick(category: category, taken: taken) {
            dayState.housePicks.append(DraftPick(canonical: house.canonical, points: house.tier.points))
        }
        DraftFiveProgress.save(dayState, date: selectedDate)
        refreshAccess()
        if dayState.finished { recordHistoryIfNeeded() }
    }

    private func recordHistoryIfNeeded() {
        let key = "acct.\(AuthManager.currentStorageKey).draftfive.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Draft Five",
                           detail: "Lineup \(dayState.playerTotal) – House \(dayState.houseTotal)",
                           won: dayState.playerTotal > dayState.houseTotal)
    }

    /// Loads the day's draft, restoring saved picks. A fresh board
    /// opens with the House's first pick already taken, visibly.
    private func loadGame() {
        var state = DraftFiveProgress.load(date: selectedDate)
        if state.playerPicks.isEmpty && state.housePicks.isEmpty,
           let house = DraftFiveEngine.nextHousePick(category: category, taken: []) {
            state.housePicks.append(DraftPick(canonical: house.canonical, points: house.tier.points))
            DraftFiveProgress.save(state, date: selectedDate)
        }
        dayState = state
        typed = ""
        message = ""
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(on: selectedDate)
        freeDaysLeft = PremiumAccess.freeDaysLeft
    }
}
