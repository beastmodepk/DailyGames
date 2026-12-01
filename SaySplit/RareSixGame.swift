import SwiftUI

// Rare Six — the hunting game (fills the family's Six slot). One
// category per day, the same for everyone, rotating through its own
// 14-category bank set (dayNumber % 14, like Draft Five). The player
// hunts SIX answers to that one category: type an answer, it is
// validated against the category's pre-scored bank (AnswerMatcher:
// aliases first, then the guarded fuzzy — max 1 edit, first letter
// never changes), and an accepted answer locks into one of the six
// slots showing its rarity tier + points (10 Common … 100 One in a
// Million). Score = the sum of the six slots, max 600.
//
// Refusals cost nothing: a not-in-bank answer is refused with the
// slot NOT consumed, and an answer already sitting in a slot is
// refused as a duplicate. There is NO per-answer timer — the hunt is
// the game (the deliberate contrast with Rare Seven's 25 seconds).
// The player may Finish whenever they like, ending the day with
// however many slots are filled (empty slots score 0 and show "—");
// filling all six ends the day automatically.
//
// Banks: 14 categories x 30 answers (5 per tier), embedded verbatim
// from ~/workspace/word-games-banks/rare-six-bank.json — Muse, iOS
// and the JSON are token-identical, audited by the validator.
// Persistence is per account + date under the "raresix" key, and a
// day counts in the shared playedDates pool on the first ACCEPTED
// answer (the suite convention), once per date across all games.

struct RareSixCategory: Equatable {
    let name: String
    let bank: [BankedAnswer]
}

enum RareSixData {
    static let slotsPerDay = 6
    static let maxTotal = 600

    private static let raw: [(String, String)] = [
        ("Dog breeds", "Labrador Retriever~10~Lab,Labrador|Golden Retriever~10|German Shepherd~10|French Bulldog~10|Beagle~10|Poodle~25|Dachshund~25|Siberian Husky~25~Husky|Boxer~25|Corgi~25|Border Collie~40|Rottweiler~40|Doberman~40~Doberman Pinscher|Australian Shepherd~40|Shih Tzu~40|Akita~60|Chow Chow~60|Dalmatian~60|Great Dane~60|Samoyed~60|Basenji~85|Shiba Inu~85|Leonberger~85|Newfoundland~85|Bernese Mountain Dog~85|Azawakh~100|Otterhound~100|Chinook~100|Kooikerhondje~100|Xoloitzcuintli~100~Xolo"),
        ("Countries in Asia", "Japan~10|China~10|India~10|Thailand~10|Vietnam~10|South Korea~25~Korea|Indonesia~25|Malaysia~25|Philippines~25|Singapore~25|Nepal~40|Sri Lanka~40|Cambodia~40|Myanmar~40~Burma|Bangladesh~40|Bhutan~60|Mongolia~60|Laos~60|Brunei~60|Maldives~60|Kazakhstan~85|Uzbekistan~85|Kyrgyzstan~85|Tajikistan~85|Turkmenistan~85|Timor-Leste~100~East Timor|Yemen~100|Bahrain~100|Kuwait~100|Jordan~100"),
        ("Disney animated movies", "Frozen~10|Moana~10|The Lion King~10~Lion King|Toy Story~10|Finding Nemo~10|Aladdin~25|Beauty and the Beast~25|Tangled~25|Encanto~25|Zootopia~25|Mulan~40|Tarzan~40|The Little Mermaid~40~Little Mermaid|Cinderella~40|Snow White~40~Snow White and the Seven Dwarfs|Ratatouille~60|Coco~60|Brave~60|Hercules~60|Pocahontas~60|The Jungle Book~85~Jungle Book|Pinocchio~85|Dumbo~85|Bambi~85|Lady and the Tramp~85|Fantasia~100|The Black Cauldron~100~Black Cauldron|Atlantis: The Lost Empire~100~Atlantis|Treasure Planet~100|Home on the Range~100"),
        ("Superheroes", "Spider-Man~10~Spiderman|Batman~10|Superman~10|Iron Man~10|Wonder Woman~10|Captain America~25|Hulk~25~The Hulk|Thor~25|Black Panther~25|Flash~25~The Flash|Aquaman~40|Green Lantern~40|Doctor Strange~40|Ant-Man~40|Hawkeye~40|Wolverine~60|Deadpool~60|Daredevil~60|Black Widow~60|Shazam~60|Cyborg~85|Martian Manhunter~85|Booster Gold~85|Blue Beetle~85|Namor~85|Sentry~100|Hyperion~100|Gladiator~100|Blue Marvel~100|Captain Atom~100"),
        ("Car brands", "Toyota~10|Ford~10|Honda~10|Tesla~10|BMW~10|Mercedes-Benz~25~Mercedes|Audi~25|Volkswagen~25~VW|Nissan~25|Hyundai~25|Kia~40|Mazda~40|Subaru~40|Volvo~40|Porsche~40|Ferrari~60|Lamborghini~60|Maserati~60|Alfa Romeo~60|Land Rover~60|Bentley~85|Rolls-Royce~85~Rolls Royce|McLaren~85|Aston Martin~85|Bugatti~85|Koenigsegg~100|Pagani~100|Rimac~100|Spyker~100|Morgan~100"),
        ("Types of pasta", "Spaghetti~10|Penne~10|Macaroni~10|Fusilli~10|Rigatoni~10|Fettuccine~25|Linguine~25|Farfalle~25|Rotini~25|Ziti~25|Tagliatelle~40|Pappardelle~40|Orecchiette~40|Conchiglie~40~Shells|Angel Hair~40~Capellini|Bucatini~60|Gemelli~60|Campanelle~60|Radiatori~60|Cavatappi~60|Strozzapreti~85|Trofie~85|Casarecce~85|Mafaldine~85|Paccheri~85|Anellini~100|Ditalini~100|Fregola~100|Lorighittas~100|Filindeu~100"),
        ("Gemstones", "Diamond~10|Ruby~10|Emerald~10|Sapphire~10|Amethyst~10|Opal~25|Topaz~25|Turquoise~25|Garnet~25|Pearl~25|Aquamarine~40|Citrine~40|Peridot~40|Onyx~40|Jade~40|Tanzanite~60|Morganite~60|Tourmaline~60|Spinel~60|Zircon~60|Alexandrite~85|Lapis Lazuli~85|Moonstone~85|Sunstone~85|Iolite~85|Benitoite~100|Painite~100|Grandidierite~100|Jeremejevite~100|Red Beryl~100~Bixbite"),
        ("Famous mountains", "Mount Everest~10~Everest|Kilimanjaro~10|Mount Fuji~10~Fuji|Matterhorn~10|Mont Blanc~10|K2~25|Denali~25|Aconcagua~25|Mount Rainier~25|Table Mountain~25|Kangchenjunga~40|Lhotse~40|Makalu~40|Mount Etna~40|Mount Vesuvius~40|Annapurna~60|Nanga Parbat~60|Manaslu~60|Mount Whitney~60|Broad Peak~60|Dhaulagiri~85|Shishapangma~85|Rakaposhi~85|Mount Athos~85|Mount Roraima~85|Baintha Brakk~100~The Ogre|Cerro Torre~100|Mount Thor~100|Kamet~100|Saltoro Kangri~100"),
        ("Pizza toppings", "Pepperoni~10|Mushrooms~10|Extra Cheese~10~Cheese|Sausage~10|Green Peppers~10~Peppers|Onions~25|Bacon~25|Ham~25|Chicken~25|Black Olives~25~Olives|Pineapple~40|Spinach~40|Jalapeños~40~Jalapenos|Meatballs~40|Salami~40|Anchovies~60|Artichoke Hearts~60~Artichoke|Sun-Dried Tomatoes~60|Prosciutto~60|Capers~60|Arugula~85|Burrata~85|Truffle Oil~85~Truffle|Figs~85|Gorgonzola~85|Caviar~100|Squid Ink~100|Gold Leaf~100|Lobster~100|Wagyu Beef~100~Wagyu"),
        ("Types of dance", "Ballet~10|Hip Hop~10|Salsa~10|Tango~10|Waltz~10|Jazz~25|Tap~25|Swing~25|Flamenco~25|Breakdancing~25~Breaking|Foxtrot~40|Quickstep~40|Rumba~40|Cha-Cha~40~Cha Cha|Samba~40|Paso Doble~60|Viennese Waltz~60|Argentine Tango~60|Bolero~60|Polka~60|Morris Dancing~85~Morris|Kathak~85|Bharatanatyam~85|Haka~85|Fandango~85|Sevillanas~100|Schuhplattler~100|Kecak~100|Topeng~100|Căluș~100~Calus"),
        ("Oceans and seas", "Pacific Ocean~10~Pacific|Atlantic Ocean~10~Atlantic|Indian Ocean~10|Arctic Ocean~10|Mediterranean Sea~10~Mediterranean|Caribbean Sea~25~Caribbean|South China Sea~25|Red Sea~25|North Sea~25|Baltic Sea~25|Arabian Sea~40|Coral Sea~40|Bering Sea~40|Sea of Japan~40|Black Sea~40|Caspian Sea~60|Dead Sea~60|Tasman Sea~60|Philippine Sea~60|Irish Sea~60|Labrador Sea~85|Barents Sea~85|Beaufort Sea~85|Sargasso Sea~85|Ionian Sea~85|Wandel Sea~100|Lincoln Sea~100|Laptev Sea~100|Kara Sea~100|Scotia Sea~100"),
        ("Famous painters", "Leonardo da Vinci~10~Da Vinci|Vincent van Gogh~10~Van Gogh|Pablo Picasso~10~Picasso|Claude Monet~10~Monet|Michelangelo~10|Rembrandt~25|Salvador Dalí~25~Dali|Andy Warhol~25~Warhol|Frida Kahlo~25|Johannes Vermeer~25~Vermeer|Edvard Munch~40~Munch|Gustav Klimt~40~Klimt|Wassily Kandinsky~40~Kandinsky|Jackson Pollock~40~Pollock|Georgia O'Keeffe~40~O'Keeffe|Caravaggio~60|Sandro Botticelli~60~Botticelli|Édouard Manet~60~Manet|Paul Cézanne~60~Cezanne|Henri Matisse~60~Matisse|Jan van Eyck~85~Van Eyck|Pieter Bruegel~85~Bruegel|El Greco~85|Artemisia Gentileschi~85|Caspar David Friedrich~85|Cimabue~100|Giotto~100|Duccio~100|Masaccio~100|Piero della Francesca~100"),
        ("Breakfast foods", "Eggs~10|Bacon~10|Toast~10|Pancakes~10|Cereal~10|Waffles~25|Sausage~25|Hash Browns~25|Oatmeal~25|Fresh Fruit~25~Fruit|Bagel~40|Croissant~40|Muffin~40|Yogurt~40|Granola~40|French Toast~60|Eggs Benedict~60|Frittata~60|Quiche~60|Smoothie~60|Shakshuka~85|Congee~85|Huevos Rancheros~85|Biscuits and Gravy~85|Kedgeree~85|Loco Moco~100|Menemen~100|Ful Medames~100|Tamagoyaki~100|Smørrebrød~100~Smorrebrod"),
        ("Things that are yellow", "Banana~10|Sun~10|Lemon~10|School Bus~10|Taxi~10|Pineapple~25|Corn~25|Cheese~25|Rubber Duck~25|Minion~25|Daffodil~40|Canary~40|Gold~40|Butter~40|SpongeBob~40~SpongeBob SquarePants|Turmeric~60|Amber~60|Saffron~60|Baby Chick~60~Chick|Tennis Ball~60|Marigold~85|Jonquil~85|Sulfur~85~Sulphur|Quince~85|Yellowhammer~85|Xanthophyll~100|Gamboge~100|Orpiment~100|Aureolin~100|Yellow Ochre~100~Ochre"),
    ]

    static let all: [RareSixCategory] = raw.map {
        RareSixCategory(name: $0.0, bank: BankParser.parse($0.1))
    }

    /// Today's category: dayNumber % count, as in Draft Five.
    static func dailyCategory(date: Date) -> RareSixCategory {
        let day = Int(date.timeIntervalSince1970 / 86400)
        return all[abs(day) % all.count]
    }
}

/// One locked-in slot: the canonical answer and its points.
struct RareSixPick: Codable, Equatable {
    var answer: String
    var points: Int
}

/// A whole day's Rare Six state, persisted per account + date.
/// In-progress hunts resume; a finished day stays finished.
struct RareSixDayState: Codable, Equatable {
    var picks: [RareSixPick] = []
    var finished: Bool = false

    var total: Int { picks.reduce(0) { $0 + $1.points } }
    var isFull: Bool { picks.count >= RareSixData.slotsPerDay }
}

/// Per-date Rare Six progress, keyed "raresix.<yyyy-MM-dd>".
enum RareSixProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).raresix.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> RareSixDayState {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let state = try? JSONDecoder().decode(RareSixDayState.self, from: data)
        else { return RareSixDayState() }
        return state
    }
    static func save(_ state: RareSixDayState, date: Date) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }
}

/// The moment right after an answer locks in: what landed, its tier
/// and its points — shown as a spring-in banner before the hunt
/// continues. Purely presentational.
struct RareSixReveal: Equatable {
    var answer: String
    var tierLabel: String
    var points: Int
}

struct RareSixView: View {
    @Binding var selectedDate: Date

    @State private var dayState = RareSixDayState()
    @State private var typed = ""
    @State private var message = ""
    @State private var reveal: RareSixReveal?
    @State private var displayedPoints = 0
    @State private var canPlay = true
    @State private var freeDaysLeft = PremiumAccess.freeDaysLeft
    @State private var submitBounce = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var category: RareSixCategory { RareSixData.dailyCategory(date: selectedDate) }

    var body: some View {
        VStack(spacing: 12) {
            header

            DatePagerView(selectedDate: $selectedDate)

            if canPlay && PremiumAccess.showCountdownWarning {
                FreeDaysCountdownView(freeDaysLeft: freeDaysLeft)
            }

            if canPlay {
                ScrollView {
                    playContent
                        .padding(.horizontal)
                }
            } else {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Rare Six") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                    .padding(.horizontal)
                Spacer(minLength: 0)
            }
        }
        // Explicit full-screen background (the Item 4 pattern, shared
        // with the other typed-answer games): the view paints its own
        // background over the whole screen so the keyboard opening
        // for the answer field can never expose a black area above it.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .onAppear {
            loadGame()
            refreshAccess()
        }
    }

    private var header: some View {
        Text("Rare Six")
            .font(.largeTitle.bold())
            .tracking(-0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }

    @ViewBuilder
    private var playContent: some View {
        VStack(spacing: 14) {
            categoryCard

            if let reveal {
                revealBanner(reveal)
            }

            slotsGrid

            if dayState.finished {
                resultsContent
            } else {
                entryControls
            }
        }
        .padding(.vertical, 8)
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85),
                   value: dayState.finished)
    }

    /// The day's category, presented as the hunt's target.
    private var categoryCard: some View {
        VStack(spacing: 6) {
            Text("Today's category")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
            Text(category.name)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("Hunt six answers — the rarer, the more they score. No timer: the hunt is the game.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .glassSurface(cornerRadius: 16)
    }

    /// The six slots: filled ones pop in with their answer, tier and
    /// points; empty ones wait as quiet placeholders.
    private var slotsGrid: some View {
        VStack(spacing: 8) {
            ForEach(0..<RareSixData.slotsPerDay, id: \.self) { i in
                if i < dayState.picks.count {
                    let pick = dayState.picks[i]
                    HStack(spacing: 8) {
                        Text(pick.answer)
                            .font(.subheadline.bold())
                        Spacer()
                        Text(RarityTier.from(points: pick.points)?.label ?? "")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Text("\(pick.points)")
                            .font(.headline)
                            .foregroundStyle(pick.points >= 60
                                ? Color(red: 0.45, green: 0.62, blue: 0.47) : .primary)
                    }
                    .padding(10)
                    .glassSurface(cornerRadius: 12)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else {
                    HStack(spacing: 8) {
                        Text("Slot \(i + 1)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("—")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color(uiColor: .secondarySystemBackground).opacity(0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75),
                   value: dayState.picks.count)
    }

    /// The per-pick tier reveal: springs in above the slots, points
    /// count up, then it clears and the hunt goes on.
    private func revealBanner(_ reveal: RareSixReveal) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color(red: 0.45, green: 0.62, blue: 0.47))
            Text(reveal.answer)
                .font(.headline)
            Text(reveal.tierLabel)
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
            Spacer()
            Text("+\(displayedPoints)")
                .font(.title3.bold())
                .contentTransition(.numericText(countsDown: false))
            if reveal.points >= 85 {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(12)
        .glassSurface(cornerRadius: 12)
        .transition(.move(edge: .top).combined(with: .opacity))
        .onAppear {
            displayedPoints = 0
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) {
                displayedPoints = reveal.points
            }
        }
    }

    private var entryControls: some View {
        VStack(spacing: 10) {
            TextField("Type an answer", text: $typed)
                .font(.title3)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(uiColor: .secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .submitLabel(.done)
                .onSubmit { submit() }

            Button {
                submit()
            } label: {
                Text("Add Answer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .scaleEffect(submitBounce && !reduceMotion ? 0.95 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: submitBounce)

            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.22))
            }

            Button {
                finish()
            } label: {
                Text(dayState.picks.isEmpty
                     ? "Finish with an empty card"
                     : "Finish with \(dayState.picks.count) of \(RareSixData.slotsPerDay)")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
        }
    }

    private var resultsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You scored \(dayState.total) of \(RareSixData.maxTotal)")
                .font(.title3.bold())

            if dayState.isFull {
                Label("Full six — every slot filled", systemImage: "sparkles")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.accentColor)
            }

            ShareLink(item: shareText) {
                Label("Share results", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var shareText: String {
        var lines = ["Rare Six — \(GameCalendar.display(for: selectedDate))",
                     "Category: \(category.name)"]
        for i in 0..<RareSixData.slotsPerDay {
            if i < dayState.picks.count {
                let pick = dayState.picks[i]
                let tier = RarityTier.from(points: pick.points)?.label ?? ""
                lines.append("\(pick.answer) — \(pick.points) (\(tier))")
            } else {
                lines.append("—")
            }
        }
        lines.append("Total: \(dayState.total) of \(RareSixData.maxTotal)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Play

    private func submit() {
        guard canPlay, !dayState.finished else { return }
        submitBounce = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 160_000_000)
            submitBounce = false
        }
        guard let matched = AnswerMatcher.match(typed, in: category.bank) else {
            message = "Not a known answer for this category — try again"
            return
        }
        guard !dayState.picks.contains(where: { $0.answer == matched.canonical }) else {
            message = "Already in your six — pick another"
            return
        }
        dayState.picks.append(RareSixPick(answer: matched.canonical, points: matched.tier.points))
        typed = ""
        message = ""
        // An accepted answer is real play: it counts this board date
        // toward the shared 15 free played days (once — the store is
        // idempotent per date) and persists the hunt.
        PremiumAccess.recordPlayed(date: selectedDate)
        RareSixProgress.save(dayState, date: selectedDate)
        refreshAccess()
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
            reveal = RareSixReveal(answer: matched.canonical,
                                   tierLabel: matched.tier.label,
                                   points: matched.tier.points)
        }
        if dayState.isFull {
            finish()
        } else {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    reveal = nil
                }
            }
        }
    }

    /// Ends the day with however many slots are filled (possibly
    /// none). Filling all six calls this automatically.
    private func finish() {
        guard !dayState.finished else { return }
        dayState.finished = true
        RareSixProgress.save(dayState, date: selectedDate)
        recordHistoryIfNeeded()
    }

    private func recordHistoryIfNeeded() {
        let key = "acct.\(AuthManager.currentStorageKey).raresix.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Rare Six",
                           detail: "\(category.name): scored \(dayState.total) of \(RareSixData.maxTotal)",
                           won: dayState.total >= 300)
    }

    private func loadGame() {
        dayState = RareSixProgress.load(date: selectedDate)
        typed = ""
        message = ""
        reveal = nil
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(on: selectedDate)
        freeDaysLeft = PremiumAccess.freeDaysLeft
    }
}
