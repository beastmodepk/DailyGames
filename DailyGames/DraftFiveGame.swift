import SwiftUI

// Draft Five — the draft game. One category a day, the same for
// everyone, drafted turn-by-turn against the House. The House picks
// FIRST and visibly takes the most obvious answer off the board;
// the player drafts one typed answer (validated with the same
// matching rules as Rare Six — see AnswerGames.swift); the House
// takes the next most obvious remaining answer; and so on —
// H, P, H, P, H, P, H, P, H, P — until the player's five-answer
// lineup is complete. Scoring: the PLAYER scores rarity (the
// printed tiers, max 500) — the House keeps stealing the cheap
// obvious answers, so the player's total rewards the rare picks
// it leaves behind. The HOUSE no longer scores the printed
// tier of its pick: it ESCALATES (the user's order, 2026-12-03)
// — its pick in round r scores 10 × r (10 / 20 / 30 / 40 / 50,
// max 150), so the longer the draft runs, the more its obvious
// steals are worth.
//
// The day's category rotates exactly as in the Muse testbed:
// bank[dayNumber % 14]. Banks are ordered most-obvious first. The expanded banks
// (42 answers per category, Item 8) are authored here and exported
// to ~/workspace/word-games-banks/draft-five-bank.json, which the
// Muse testbed embeds verbatim — one source, both platforms deal
// and score identically.

struct DraftFiveCategory: Equatable {
    let name: String
    let bank: [BankedAnswer]
}

enum DraftFiveData {
    static let lineupSize = 5
    static let maxTotal = 500
    /// Sentinel canonical for a PASSED round. A pass is stored in
    /// the same picks list as a real pick (canonical "Passed",
    /// 0 points), so persistence stays one uniform list and old
    /// saves decode unchanged; no bank in any category contains an
    /// answer called "Passed", so it can never collide with a pick.
    static let passMarker = "Passed"

    private static let raw: [(String, String)] = [
        ("Countries in Europe", "France~10|Germany~10|Italy~10|Spain~10|United Kingdom~10~UK|Portugal~10|Netherlands~10|Belgium~10|Greece~25|Austria~25|Switzerland~25|Poland~25|Sweden~25|Norway~25|Denmark~25|Ireland~25|Finland~40|Croatia~40|Hungary~40|Romania~40|Ukraine~40|Czechia~40~Czech Republic|Iceland~40|Russia~40|Bulgaria~60|Luxembourg~60|Lithuania~60|Serbia~60|Slovakia~60|Malta~60|Slovenia~60|Estonia~85|Latvia~85|Albania~85|Bosnia and Herzegovina~85~Bosnia|North Macedonia~85~Macedonia|Montenegro~85|Liechtenstein~100|Andorra~100|Monaco~100|Vatican City~100|San Marino~100"),
        ("Fruits", "Apple~10|Banana~10|Orange~10|Strawberry~10|Grape~10|Mango~10|Pineapple~10|Watermelon~10|Peach~25|Pear~25|Kiwi~25|Lemon~25|Plum~25|Cherry~25|Blueberry~25|Lime~25|Raspberry~40|Coconut~40|Fig~40|Papaya~40|Blackberry~40|Grapefruit~40|Nectarine~40|Avocado~40|Pomegranate~60|Apricot~60|Dragon Fruit~60|Passion Fruit~60|Guava~60|Lychee~60|Persimmon~60|Rambutan~85|Mangosteen~85|Star Fruit~85~Carambola|Tamarind~85|Quince~85|Longan~85|Durian~100|Ackee~100|Salak~100~Snake Fruit|Cloudberry~100|Miracle Fruit~100"),
        ("Colours", "Red~10|Blue~10|Green~10|Yellow~10|Orange~10|Purple~10|Pink~10|Black~10|White~25|Brown~25|Grey~25~Gray|Turquoise~25|Navy~25|Gold~25|Silver~25|Violet~25|Beige~40|Maroon~40|Teal~40|Lavender~40|Coral~40|Mint~40|Magenta~40|Indigo~40|Crimson~60|Scarlet~60|Olive~60|Emerald~60|Ruby~60|Sapphire~60|Amber~60|Chartreuse~85|Vermilion~85|Fuchsia~85|Periwinkle~85|Mauve~85|Burgundy~85|Puce~100|Ochre~100|Sienna~100|Celadon~100|Aureolin~100"),
        ("Animals with four legs", "Dog~10|Cat~10|Horse~10|Cow~10|Lion~10|Elephant~10|Tiger~10|Pig~10|Bear~25|Sheep~25|Goat~25|Deer~25|Fox~25|Wolf~25|Rabbit~25|Mouse~25|Giraffe~40|Zebra~40|Kangaroo~40|Donkey~40|Camel~40|Buffalo~40|Moose~40|Squirrel~40|Hippo~60~Hippopotamus|Rhino~60~Rhinoceros|Leopard~60|Cheetah~60|Hyena~60|Beaver~60|Otter~60|Armadillo~85|Wombat~85|Pangolin~85|Aardvark~85|Capybara~85|Lynx~85|Okapi~100|Quokka~100|Fossa~100|Binturong~100|Saola~100"),
        ("Things found in a kitchen", "Knife~10|Fork~10|Spoon~10|Plate~10|Cup~10|Pan~10|Pot~10|Bowl~10|Mug~25|Kettle~25|Toaster~25|Oven~25|Fridge~25~Refrigerator|Microwave~25|Sink~25|Dishwasher~25|Blender~40|Chopping Board~40~Cutting Board|Spatula~40|Whisk~40|Freezer~40|Coffee Maker~40~Coffee Machine|Air Fryer~40|Bin~40~Trash Can|Colander~60|Grater~60|Ladle~60|Rolling Pin~60|Measuring Jug~60|Peeler~60|Tongs~60|Garlic Press~85|Zester~85|Mandoline~85|Food Processor~85|Stand Mixer~85|Slow Cooker~85|Tagine~100|Mortar and Pestle~100|Fondue Pot~100|Dehydrator~100|Sous Vide~100"),
        ("Sports played with a ball", "Soccer~10~Football|Basketball~10|Tennis~10|Baseball~10|Golf~10|Volleyball~10|Rugby~10|Cricket~10|American Football~25|Bowling~25|Squash~25|Hockey~25|Table Tennis~25~Ping Pong|Lacrosse~25|Billiards~25|Polo~25|Water Polo~40|Handball~40|Softball~40|Netball~40|Dodgeball~40|Snooker~40|Pool~40|Padel~40|Futsal~60|Gaelic Football~60|Hurling~60|Racquetball~60|Tchoukball~60|Sepak Takraw~60|Aussie Rules~60~Australian Rules Football|Bossaball~85|Kin-Ball~85~Kin Ball|Footvolley~85|Teqball~85|Jai Alai~85|Rounders~85|Korfball~100|Floorball~100|Broomball~100|Pelota~100|Pesäpallo~100~Finnish Baseball"),
        ("US states", "California~10|Texas~10|Florida~10|New York~10|Hawaii~10|Colorado~10|Arizona~10|Nevada~10|Oregon~25|Washington~25|Georgia~25|Illinois~25|Montana~25|Wyoming~25|Alaska~25|Maine~25|Vermont~40|Utah~40|Idaho~40|Kansas~40|Nebraska~40|Ohio~40|Michigan~40|Pennsylvania~40|Delaware~60|North Carolina~60|South Carolina~60|Virginia~60|Maryland~60|New Jersey~60|Massachusetts~60|Rhode Island~85|Connecticut~85|New Hampshire~85|New Mexico~85|Oklahoma~85|Arkansas~85|North Dakota~100|South Dakota~100|West Virginia~100|Mississippi~100|Iowa~100"),
        ("Vegetables", "Carrot~10|Potato~10|Tomato~10|Onion~10|Broccoli~10|Cucumber~10|Bell Pepper~10~Pepper|Lettuce~10|Spinach~25|Corn~25|Peas~25|Garlic~25|Cabbage~25|Cauliflower~25|Celery~25|Sweet Potato~25|Courgette~40~Zucchini|Aubergine~40~Eggplant|Beetroot~40~Beet|Leek~40|Green Beans~40|Mushroom~40|Pumpkin~40|Radish~40|Parsnip~60|Turnip~60|Brussels Sprouts~60|Asparagus~60|Artichoke~60|Kale~60|Swiss Chard~60~Chard|Kohlrabi~85|Celeriac~85|Salsify~85|Romanesco~85|Fennel~85|Okra~85|Samphire~100|Scorzonera~100|Cardoon~100|Crosne~100|Oca~100"),
        ("Musical instruments", "Piano~10|Guitar~10|Violin~10|Drums~10|Flute~10|Trumpet~10|Saxophone~10|Clarinet~10|Cello~25|Harp~25|Trombone~25|Banjo~25|French Horn~25|Oboe~25|Ukulele~25|Harmonica~25|Bassoon~40|Accordion~40|Xylophone~40|Mandolin~40|Tuba~40|Viola~40|Maracas~40|Tambourine~40|Bagpipes~60|Organ~60|Double Bass~60|Bass Guitar~60|Didgeridoo~60|Sitar~60|Steel Drum~60~Steelpan|Theremin~85|Hurdy-Gurdy~85~Hurdy Gurdy|Ocarina~85|Kalimba~85|Lute~85|Dulcimer~85|Ondes Martenot~100|Serpent~100|Sackbut~100|Rauschpfeife~100|Nyckelharpa~100"),
        ("Things that fly", "Bird~10|Plane~10~Airplane,Aeroplane|Bee~10|Butterfly~10|Kite~10|Helicopter~10|Eagle~10|Rocket~10|Bat~25|Dragonfly~25|Pigeon~25|Hot Air Balloon~25|Owl~25|Frisbee~25|Drone~25|Seagull~25|Glider~40|Blimp~40|Flying Squirrel~40|Hummingbird~40|Paper Plane~40|Boomerang~40|Jet~40|Firefly~40|Moth~60|Flying Fish~60|Sugar Glider~60|Ladybird~60~Ladybug|Albatross~60|Falcon~60|Hang Glider~60|Colugo~85~Flying Lemur|Draco Lizard~85~Flying Dragon|Flying Snake~85|Flying Frog~85|Pterodactyl~85|Flying Ant~85|Flying Squid~100|Flying Gurnard~100|Flying Spider~100|Argentavis~100|Quetzalcoatlus~100"),
        ("Drinks", "Water~10|Coffee~10|Tea~10|Orange Juice~10|Milk~10|Cola~10~Coke|Lemonade~10|Beer~10|Wine~25|Hot Chocolate~25|Smoothie~25|Apple Juice~25|Espresso~25|Latte~25|Cappuccino~25|Milkshake~25|Iced Tea~40|Champagne~40|Soda~40|Energy Drink~40|Margarita~40|Whisky~40~Whiskey|Vodka~40|Kombucha~40|Eggnog~60|Mojito~60|Horchata~60|Lassi~60|Bubble Tea~60~Boba|Matcha~60|Chai~60|Kvass~85|Chicha~85|Sake~85|Mead~85|Absinthe~85|Grappa~85|Pulque~100|Baijiu~100|Rakia~100|Pálinka~100|Arak~100"),
        ("Board games", "Monopoly~10|Chess~10|Scrabble~10|Cluedo~10~Clue|Risk~10|Trivial Pursuit~10|Uno~10|Connect Four~10|Backgammon~25|Checkers~25~Draughts|Battleship~25|The Game of Life~25~Game of Life|Jenga~25|Sequence~25|Exploding Kittens~25|Yahtzee~25|Snakes and Ladders~40~Chutes and Ladders|Guess Who~40~Guess Who?|Pictionary~40|Catan~40~Settlers of Catan|Ticket to Ride~40|Carcassonne~40|Candy Land~40|Hungry Hungry Hippos~40|Pandemic~60|Ludo~60|Dominoes~60|Azul~60|Codenames~60|Sorry~60|Taboo~60|Mahjong~85|Dixit~85|7 Wonders~85|Wingspan~85|Terraforming Mars~85|Balderdash~85|Go~100|Gloomhaven~100|Spirit Island~100|Brass~100|Everdell~100"),
        ("Flowers", "Rose~10|Tulip~10|Sunflower~10|Daisy~10|Lily~10|Daffodil~10|Orchid~10|Lavender~10|Poppy~25|Violet~25|Iris~25|Peony~25|Chrysanthemum~25|Hydrangea~25|Carnation~25|Dahlia~25|Bluebell~40|Snowdrop~40|Foxglove~40|Sweet Pea~40|Anemone~40|Marigold~40|Jasmine~40|Buttercup~40|Freesia~60|Ranunculus~60|Edelweiss~60|Hibiscus~60|Gardenia~60|Magnolia~60|Camellia~60|Ghost Orchid~85|Forget-Me-Not~85|Primrose~85|Heather~85|Lupin~85~Lupine|Delphinium~85|Corpse Flower~100|Jade Vine~100|Chocolate Cosmos~100|Kadupul~100|Rothschild's Slipper Orchid~100"),
        ("Professions", "Doctor~10|Teacher~10|Nurse~10|Police Officer~10|Chef~10|Firefighter~10|Lawyer~10|Pilot~10|Engineer~25|Dentist~25|Farmer~25|Plumber~25|Electrician~25|Surgeon~25|Vet~25~Veterinarian|Soldier~25|Architect~40|Carpenter~40|Mechanic~40|Midwife~40|Paramedic~40|Librarian~40|Scientist~40|Judge~40|Pharmacist~60|Accountant~60|Journalist~60|Translator~60|Therapist~60|Cartographer~60|Beekeeper~60|Sommelier~85|Farrier~85|Blacksmith~85|Watchmaker~85|Taxidermist~85|Undertaker~85~Funeral Director|Chandler~100|Cooper~100|Milliner~100|Fletcher~100|Haberdasher~100"),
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

    /// A passed round (player picks only — the House never passes).
    var isPass: Bool { canonical == DraftFiveData.passMarker }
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

    /// The House's score for its pick in round r (1-based): the
    /// escalation (the user's order, 2026-12-03) — 10 × r, so
    /// its five picks score 10 / 20 / 30 / 40 / 50 (House max
    /// 150), NOT the answer's printed tier. The PLAYER's scoring
    /// is unchanged (the printed rarity tiers).
    static func housePoints(round: Int) -> Int { 10 * round }

    /// The House's next pick as a DraftPick carrying its
    /// escalated round points (round = the pick's 1-based
    /// position in the House's lineup). The board, the House
    /// total, the end-of-game result, the share text and the
    /// history all read these stored points, so they all show
    /// the scaled values.
    static func nextHouseDraftPick(category: DraftFiveCategory, taken: Set<String>, round: Int) -> DraftPick? {
        nextHousePick(category: category, taken: taken).map {
            DraftPick(canonical: $0.canonical, points: housePoints(round: round))
        }
    }

    /// The board's slots for one side: exactly lineupSize
    /// entries — the picks made so far, then nil placeholders.
    /// The persistent board renders all of them at every draft
    /// step, so what each side holds is always on screen.
    static func slots(picks: [DraftPick]) -> [DraftPick?] {
        (0..<DraftFiveData.lineupSize).map { $0 < picks.count ? picks[$0] : nil }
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
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft

    private var category: DraftFiveCategory { DraftFiveData.daily(date: selectedDate) }

    var body: some View {
        // PASS 4 (2026-12-04): the column now sits in a
        // GeometryReader region, framed to the region's size
        // — Word Trio's construction (WordleView's board
        // region). Before this, the root's full-height claim
        // rested SOLELY on the column's pinning Spacer: of
        // the four views the pinning test measures, Draft
        // Five was the only one with no GeometryReader (the
        // probe fills via its flexible frame, Word Trio and
        // Rare Six interpose GeometryReader regions), and it
        // was the only one whose frame came up short in the
        // tab container — a measured 13.333pt above the
        // neutral probe's frame bottom, with its internal
        // accounting (entry .padding(.bottom, 4)) exact
        // (CI run 47360675855). A GeometryReader's size IS
        // the height it is offered, so the frame bottom is
        // now the region's bottom by construction, on the
        // device exactly as in the test replica.
        GeometryReader { geo in
            VStack(spacing: 6) {
                DatePagerView(selectedDate: $selectedDate)

                // No free-games counter on the game screen — only the
                // last-5-games countdown (full status lives in Account).
                if canPlay && PremiumAccess.showCountdownWarning {
                    FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
                }

                if canPlay {
                    // One fixed column, NO scrolling (2026-12-02 board
                    // redesign): category card pinned at the top and
                    // ALWAYS visible, the persistent draft board under
                    // it — both lineups, all ten slots, at all times —
                    // and the answer entry (display bar + the shared
                    // keyboard) pinned at the bottom. The old board was
                    // a ScrollView of two stacked card lists: with the
                    // keyboard up, most picks scrolled out of sight
                    // and the user could not see his own or the
                    // House's earlier picks ("It's hard to play with
                    // this format"). The board is fixed-height by
                    // construction (always exactly 5 slots per side),
                    // so the whole draft state fits the column with
                    // the keyboard up — no scrolling, ever.
                    // HEIGHT BUDGET (measured, 2026-12-04): that fit
                    // was lost as the card and board grew — the fixed
                    // column (pager + category card + board + entry)
                    // ran ~35pt taller than the interior the scaffold
                    // leaves, so the top-anchored column overflowed
                    // and pushed the keyboard ~35pt BELOW its pinned
                    // position (the pinning test measured the deficit
                    // exactly). The column's constants now pay the
                    // budget back: root spacing 10→6, category card
                    // padding 14→10, board padding 10→8, board column
                    // spacing 3→2, slot rows 19→17 — ~43pt reclaimed,
                    // so the pinning spacer again has real leftover
                    // to absorb and the entry lands at the column's
                    // bottom by construction, like the other games.
                    categoryCard
                        .padding(.horizontal)

                    draftBoard
                        .padding(.horizontal)

                    if dayState.finished {
                        finishedSection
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
                    ProLockView(gameTitle: "Draft Five") {
                        PremiumAccess.buyProTestPurchase()
                        refreshAccess()
                    }
                        .padding(.horizontal)
                    Spacer(minLength: 0)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        // Explicit full-screen background (Item 4 fix): this screen
        // previously painted NO background of its own, so when the
        // layout shrank, the unpainted area showed through as BLACK
        // instead of the game. The system background now fills the
        // entire screen — ignoring the safe area, so it also covers
        // the region the tab scaffold insets. (The later black/void
        // defects were layout collapses, not paint: focus scrolling
        // in 2026-12-01's first report, then the board ScrollView
        // squeezed to zero height by the system keyboard's
        // avoidance — both are gone with the fixed column + custom
        // keyboard rebuild; see the body.)
        // TOP-anchored, like every game root (fix: date headings
        // aligned, 2026-12-02): the frame's default centre
        // alignment let short content drift down the screen, so
        // the shared date pager sat at a different height in
        // every game. Full height + .top pins the pager to the
        // identical top position everywhere.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { AppBackdrop() }
        // A refusal message belongs to the answer that earned it:
        // the moment the entry text changes, the message clears —
        // a warning about a previous answer must never sit above
        // a fresh entry (user screenshot, 2026-12-02: "Already
        // taken" still showing over a retyped TEACHER).
        .onChange(of: typed) { _, _ in
            if !message.isEmpty { message = "" }
        }
        .onAppear {
            loadGame()
            refreshAccess()
        }
    }

    /// The category card: pinned at the top of the column, above
    /// the persistent board, so the player can always see what
    /// they are drafting and whose pick it is — the Build 291
    /// screenshot showed a player asked to "Draft an answer" with
    /// the category nowhere on screen.
    private var categoryCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Revamp type: the eyebrow is a tracked micro-label,
            // the category itself a big confident title.
            MicroLabel(text: "Today's category")
            Text(category.name)
                .font(.title2.bold())
            Text(turnText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .dottedSurface(cornerRadius: 14)
    }

    /// Whose turn it is, in words: turns resolve instantly (the
    /// House answers the moment you pick), so during play it is
    /// always the player's pick; the line also carries the
    /// how-scoring-works note that used to sit under the entry
    /// field.
    private var turnText: String {
        if dayState.finished {
            return "Draft complete — the final lineups are on the board."
        }
        let left = DraftFiveData.lineupSize - dayState.playerPicks.count
        return "Your pick — \(left) to go. The House takes the most obvious answer after every pick — and scores more each round: 10, 20, 30, 40, 50."
    }

    /// THE persistent draft board (2026-12-02 redesign): both
    /// lineups side by side, ALWAYS fully visible — "You" and
    /// "The House", five compact slots each. A slot shows the
    /// pick's answer + tier points the moment it lands (a pass
    /// shows "Passed"); unfilled slots are faint numbered
    /// placeholders. Fixed height by construction, so it fits
    /// the fixed column with the keyboard up and never scrolls.
    /// At the end of the draft this same board IS the final
    /// lineup (the share card reads the same dayState). House
    /// slots show the ESCALATED round points (10 × round), the
    /// player's slots their rarity tiers.
    private var draftBoard: some View {
        HStack(alignment: .top, spacing: 10) {
            boardColumn(title: "You", picks: dayState.playerPicks,
                        total: dayState.playerTotal, tint: AppTheme.green)
            Divider()
            boardColumn(title: "The House", picks: dayState.housePicks,
                        total: dayState.houseTotal, tint: AppTheme.red)
        }
        .padding(8)
        .dottedSurface(cornerRadius: 14)
    }

    private func boardColumn(title: String, picks: [DraftPick], total: Int, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint.opacity(0.8))
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.subheadline.bold())
                Spacer(minLength: 2)
                // Dot Matrix type: the running total is a big
                // mono numeral, not a caption.
                Text("\(total) pts")
                    .font(AppTheme.mono(16, weight: .bold))
                    .foregroundStyle(.primary)
            }
            ForEach(Array(DraftFiveEngine.slots(picks: picks).enumerated()), id: \.offset) { index, slot in
                slotRow(index: index, pick: slot, tint: tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func slotRow(index: Int, pick: DraftPick?, tint: Color) -> some View {
        HStack(spacing: 6) {
            Text("\(index + 1)")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
                .frame(width: 12)
            if let pick {
                if pick.isPass {
                    Text("Passed")
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                } else {
                    Text(pick.canonical)
                        .font(.caption.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 2)
                if !pick.isPass {
                    Text("\(pick.points)")
                        .font(.caption.bold())
                }
            } else {
                Text("—")
                    .font(.caption)
                    .foregroundStyle(.secondary.opacity(0.45))
                Spacer(minLength: 2)
            }
        }
        .frame(height: 17)
        .padding(.horizontal, 6)
        .background(tint.opacity(pick == nil ? 0.04 : 0.10),
                    in: RoundedRectangle(cornerRadius: 10))
    }

    /// The answer entry, pinned at the bottom of the column: the
    /// typed answer in a display bar with the ✓ SUBMIT button
    /// beside it, any refusal message, and the in-app custom
    /// keyboard — whose wide bottom-left key is PASS in this
    /// game (the Pass/Enter swap, user's order, 2026-12-02:
    /// the ✓ moved UP beside the display bar where the Pass
    /// pill used to sit, and Pass took the wide key's place).
    /// Pass consumes this round's pick while the House still
    /// takes its scheduled pick, leaves a "Passed" slot in the
    /// lineup, and has no limit. Rare Six is unchanged: its ✓
    /// stays on the keyboard.
    /// No system TextField, no focus, no system keyboard: nothing
    /// here can shrink or scroll the game away (see the body).
    private var entrySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !message.isEmpty {
                Text(message).font(.subheadline).foregroundStyle(AppTheme.amber)
            }
            // Display bar + keyboard are ONE unit: the bar sits
            // directly on the keyboard at the keyboard's own tight
            // rhythm (6pt), nothing floating between them, so the
            // input area reads as a single piece pinned to the
            // bottom of the column.
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    AnswerDisplayBar(text: typed, placeholder: "Draft an answer")
                    Button { submitPick() } label: {
                        Image(systemName: "checkmark")
                            .font(.title3.bold())
                            .frame(width: 48, height: 48)
                    }
                    .buttonStyle(RedButtonStyle(cornerRadius: 12))
                    .accessibilityLabel("Submit pick")
                }
                // The wide bottom-left key IS Pass here: the
                // adapter's submit slot carries the pass action.
                AnswerKeyboardView(text: $typed, submitTitle: "Pass") { passRound() }
            }
        }
    }

    private var finishedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(dayState.playerTotal > dayState.houseTotal
                 ? "You out-drafted the House, \(dayState.playerTotal)–\(dayState.houseTotal)!"
                 : "Final lineup: \(dayState.playerTotal) of \(DraftFiveData.maxTotal)")
                .font(.headline)
                .foregroundStyle(dayState.playerTotal > dayState.houseTotal ? AppTheme.green : .primary)

            ShareLink(item: shareText) {
                Label("Share lineup", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
        }
    }

    private var shareText: String {
        var lines = ["Draft Five — \(category.name) — \(GameCalendar.display(for: selectedDate))"]
        lines.append("My lineup (\(dayState.playerTotal) pts):")
        for pick in dayState.playerPicks {
            if pick.isPass {
                lines.append("• Passed")
            } else {
                let tier = RarityTier.from(points: pick.points)?.label ?? ""
                lines.append("• \(pick.canonical) — \(pick.points) (\(tier))")
            }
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
        afterPlayerAction(taken: taken)
    }

    /// Pass this round: the player's slot for the round is spent
    /// (recorded as a "Passed" pick, exactly like a real pick in
    /// persistence), and the House still makes its scheduled pick.
    /// Passing all five rounds is allowed — an empty lineup, 0 pts.
    private func passRound() {
        guard canPlay, !dayState.finished else { return }
        dayState.playerPicks.append(DraftPick(canonical: DraftFiveData.passMarker, points: 0))
        afterPlayerAction(taken: DraftFiveEngine.takenCanonicals(dayState))
    }

    /// Shared tail of a pick or a pass: record the played date, let
    /// the House answer (it answers every action except the one
    /// that completes the lineup — the draft ends the moment the
    /// 5th player slot lands, so a full draft has exactly 5 House
    /// picks), persist, and log history on completion.
    private func afterPlayerAction(taken: Set<String>) {
        // A pick or a pass is real play: it counts this game+date
        // toward the shared 20 free games (idempotent per game+date).
        PremiumAccess.recordPlayed(game: .draftFive, date: selectedDate)
        typed = ""
        message = ""
        if !dayState.finished,
           let house = DraftFiveEngine.nextHouseDraftPick(category: category, taken: taken,
                                                          round: dayState.housePicks.count + 1) {
            dayState.housePicks.append(house)
        }
        DraftFiveProgress.save(dayState, date: selectedDate)
        refreshAccess()
        if dayState.finished {
            recordHistoryIfNeeded()
            ReminderScheduler.cancelRemainingToday(for: .draftFive)
        }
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
    /// A draft saved before the House escalation (2026-12-03)
    /// stored its House picks at their printed tiers: they are
    /// re-scored to the escalated round points on load (canonical
    /// answers untouched, the mapping is by lineup position, and
    /// re-scoring an already-escalated save is a no-op), so the
    /// board, totals, result and share text all speak the scaled
    /// values for every draft, old or new.
    private func loadGame() {
        var state = DraftFiveProgress.load(date: selectedDate)
        let rescored = state.housePicks.enumerated().map {
            DraftPick(canonical: $0.element.canonical,
                      points: DraftFiveEngine.housePoints(round: $0.offset + 1))
        }
        if rescored != state.housePicks {
            state.housePicks = rescored
            DraftFiveProgress.save(state, date: selectedDate)
        }
        if state.playerPicks.isEmpty && state.housePicks.isEmpty,
           let house = DraftFiveEngine.nextHouseDraftPick(category: category, taken: [], round: 1) {
            state.housePicks.append(house)
            DraftFiveProgress.save(state, date: selectedDate)
        }
        dayState = state
        typed = ""
        message = ""
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .draftFive, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}
