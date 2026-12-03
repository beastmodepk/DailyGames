import SwiftUI

// Rare Six — the rare-answer guessing game (Krillion-style), in the
// `rareSix` slot. (Design settled 2026-12-01: Rare Seven was
// removed for good, and Rare Six took over its FORMAT — timed
// prompts against pre-scored rarity banks — with six prompts a
// day instead of seven. The earlier hunt-six-answers design was
// scrapped before it ever shipped.) Six open prompts a day, the
// same six for everyone, 25 seconds per prompt, one typed answer
// each, scored ONLY against the pre-scored bank for that prompt:
// 10 Common, 25 Uncommon, 40 Rare, 60 Deep Cut, 85 Buried,
// 100 One in a Million, 600 max per day. Matching is the suite's
// shared AnswerMatcher (aliases first, then the guarded fuzzy
// rule). The banks are the audited set (14 prompts x 36 answers,
// 6 per tier, Cat @10 / Nachos @25 fixes included), embedded
// verbatim from Muse's exported bank file
// (~/workspace/word-games-banks/rare-six-bank.json). Daily
// selection mirrors the Muse testbed: start = dayNumber % 14,
// then six consecutive prompts, wrapping. Progress is keyed
// "raresix.<yyyy-MM-dd>" per account + date.

struct RareSixPrompt: Equatable {
    let prompt: String
    let bank: [BankedAnswer]
}

enum RareSixData {
    static let promptsPerDay = 6
    static let secondsPerPrompt = 25
    static let maxTotal = 600

    private static let raw: [(String, String)] = [
        ("Name a country where cars drive on the left-hand side of the road", "United Kingdom~10~UK,Britain|Ireland~10|Australia~10|Japan~10|India~10|New Zealand~10|South Africa~25|Thailand~25|Malaysia~25|Indonesia~25|Kenya~25|Pakistan~25|Bangladesh~40|Sri Lanka~40|Singapore~40|Jamaica~40|Cyprus~40|Malta~40|Nepal~60|Barbados~60|Bahamas~60|Trinidad and Tobago~60|Guyana~60|Botswana~60|Bhutan~85|Zambia~85|Zimbabwe~85|Fiji~85|Mauritius~85|Maldives~85|Tuvalu~100|Nauru~100|Kiribati~100|Lesotho~100|Eswatini~100~Swaziland|Seychelles~100"),
        ("Name a musical instrument that uses strings to make its sound", "Guitar~10|Violin~10|Piano~10|Harp~10|Cello~10|Banjo~10|Ukulele~25|Mandolin~25|Double Bass~25~Bass|Viola~25|Dulcimer~25|Sitar~25|Lute~40|Lyre~40|Zither~40|Harpsichord~40|Clavichord~40|Autoharp~40|Balalaika~60|Erhu~60|Koto~60|Oud~60|Shamisen~60|Guzheng~60|Hurdy-Gurdy~85~Hurdy Gurdy|Pipa~85|Bouzouki~85|Charango~85|Rebab~85|Theorbo~85|Psaltery~100|Cimbalom~100|Viol~100|Yangqin~100|Veena~100|Nyckelharpa~100"),
        ("Name a play written by William Shakespeare", "Romeo and Juliet~10|Hamlet~10|Macbeth~10|Othello~10|A Midsummer Night's Dream~10~Midsummer Night's Dream|Julius Caesar~10|King Lear~25|The Tempest~25~Tempest|Twelfth Night~25|Much Ado About Nothing~25|As You Like It~25|The Merchant of Venice~25~Merchant of Venice|Richard III~40|Henry V~40|Antony and Cleopatra~40|The Winter's Tale~40~Winter's Tale|Titus Andronicus~40|Coriolanus~40|Cymbeline~60|Troilus and Cressida~60|Measure for Measure~60|All's Well That Ends Well~60|The Comedy of Errors~60~Comedy of Errors|The Taming of the Shrew~60~Taming of the Shrew|Pericles~85|Timon of Athens~85|Love's Labour's Lost~85~Love's Labours Lost|The Merry Wives of Windsor~85~Merry Wives of Windsor|The Two Gentlemen of Verona~85~Two Gentlemen of Verona|King John~85|Henry VI Part One~100~Henry VI Part 1|Henry VI Part Two~100~Henry VI Part 2|Henry VI Part Three~100~Henry VI Part 3|Henry IV Part One~100~Henry IV Part 1|Henry IV Part Two~100~Henry IV Part 2|Henry VIII~100"),
        ("Name a board game that is played with dice", "Monopoly~10|Snakes and Ladders~10~Chutes and Ladders|Backgammon~10|The Game of Life~10~Game of Life,Life|Risk~10|Yahtzee~10|Ludo~25|Clue~25~Cluedo|Sorry~25~Sorry!|Trouble~25|Catan~25~Settlers of Catan|Parcheesi~25|Bunco~40|Farkle~40|Shut the Box~40|King of Tokyo~40|Qwixx~40|Liar's Dice~40~Perudo|Balut~60|Sic Bo~60|Cee-lo~60~Cee Lo|Hazard~60|Chicago~60|Pig~60|Mia~85|Crown and Anchor~85|Tenzi~85|Klondike~85|Midshipman~85|Cho-han~85~Cho Han|Chuck-a-luck~100~Chuck a Luck|Grand Hazard~100|Passe-dix~100~Passe Dix|Kismet~100|Cosmic Wimpout~100|Left Center Right~100~LCR"),
        ("Name a food that is made from corn", "Popcorn~10|Corn on the Cob~10|Cornbread~10|Tortilla~10|Corn Chips~10~Tortilla Chips|Polenta~10|Grits~25|Tamales~25|Corn Flakes~25~Cornflakes|Corn Chowder~25|Creamed Corn~25|Nachos~25|Hush Puppies~40|Corn Fritters~40|Elote~40|Corn Pudding~40|Johnnycakes~40~Johnny Cakes|Succotash~40|Hominy~60|Pozole~60|Corn Nuts~60|Spoon Bread~60|Corn Dodgers~60|Masa~60|Kettle Corn~85|Caramel Corn~85|Cornmeal Mush~85~Mush|Esquites~85|Pupusas~85|Atole~85|Pinole~100|Tejuino~100|Chicos~100|Huitlacoche~100|Samp~100|Ashcakes~100~Ash Cakes"),
        ("Name an animal that eats fish", "Bear~10|Penguin~10|Cat~10|Seal~10|Dolphin~10|Shark~10|Osprey~25|Heron~25|Kingfisher~25|Otter~25|Pelican~25|Sea Lion~25|Cormorant~40|Puffin~40|Mink~40|Crocodile~40|Alligator~40|Orca~40~Killer Whale|Merganser~60|Gannet~60|Loon~60|Egret~60|Stork~60|Barracuda~60|Grebe~85|Skua~85|Anhinga~85|Water Snake~85|Piranha~85|Tern~85|Dipper~100~American Dipper|Frigatebird~100|Jaeger~100~Parasitic Jaeger|Fishing Cat~100|Crab Plover~100~Crab-plover|Shoebill~100"),
        ("Name an everyday object that contains a lens", "Glasses~10~Eyeglasses,Spectacles|Camera~10|Sunglasses~10|Telescope~10|Microscope~10|Binoculars~10|Magnifying Glass~25|Contact Lens~25~Contact Lenses|Projector~25|Smartphone~25~Phone|Webcam~25|Flashlight~25~Torch|Kaleidoscope~40|Periscope~40|Monocular~40|Peephole~40|Lighthouse~40|Headlamp~40|Endoscope~60|Opera Glasses~60|Camcorder~60|Doorbell Camera~60|Dashcam~60|Action Camera~60~GoPro|Jeweler's Loupe~85~Loupe|Magnifying Lamp~85|Borescope~85|Film Projector~85|VR Headset~85|Reading Glasses~85|Overhead Projector~100|Slide Projector~100|Photographic Enlarger~100~Enlarger|Ophthalmoscope~100|Otoscope~100|Retinoscope~100"),
        ("Name a capital city in Europe", "London~10|Paris~10|Rome~10|Madrid~10|Berlin~10|Amsterdam~10|Vienna~25|Dublin~25|Lisbon~25|Athens~25|Brussels~25|Stockholm~25|Oslo~40|Copenhagen~40|Helsinki~40|Warsaw~40|Prague~40|Budapest~40|Bucharest~60|Sofia~60|Zagreb~60|Bratislava~60|Ljubljana~60|Reykjavik~60|Tallinn~85|Riga~85|Vilnius~85|Valletta~85|Nicosia~85|Podgorica~85|Vaduz~100|Andorra la Vella~100|San Marino~100|Monaco~100|Skopje~100|Chisinau~100"),
        ("Name a fruit that grows on a tree", "Apple~10|Pear~10|Peach~10|Plum~10|Cherry~10|Lemon~10|Orange~25|Mango~25|Avocado~25|Fig~25|Olive~25|Apricot~25|Nectarine~40|Persimmon~40|Pomegranate~40|Guava~40|Coconut~40|Date~40|Quince~60|Loquat~60|Mulberry~60|Lychee~60|Rambutan~60|Breadfruit~60|Jackfruit~85|Durian~85|Mangosteen~85|Longan~85|Tamarind~85|Starfruit~85~Carambola|Jabuticaba~100|Medlar~100|Sapodilla~100|Pawpaw~100|Ackee~100|Serviceberry~100"),
        ("Name something you might find inside a kitchen drawer", "Fork~10|Knife~10|Spoon~10|Scissors~10|Bottle Opener~10|Can Opener~10|Spatula~25|Whisk~25|Corkscrew~25|Tongs~25|Peeler~25~Potato Peeler|Measuring Cups~25|Measuring Spoons~40|Chopsticks~40|Straws~40|Rubber Bands~40|Matches~40|Tape~40|Garlic Press~60|Zester~60|Skewers~60|Toothpicks~60|Funnel~60|Chip Clips~60~Bag Clips|Melon Baller~85|Egg Slicer~85|Meat Thermometer~85|Trivet~85|Twist Ties~85|Takeout Menus~85|Cherry Pitter~100|Butter Curler~100|Egg Topper~100|Grapefruit Spoon~100|Lobster Pick~100|Corn Holders~100"),
        ("Name a sport that is played without a ball", "Running~10|Swimming~10|Cycling~10|Boxing~10|Skiing~10|Ice Skating~10|Wrestling~25|Judo~25|Karate~25|Fencing~25|Archery~25|Rowing~25|Surfing~40|Snowboarding~40|Gymnastics~40|Weightlifting~40|Rock Climbing~40~Climbing|Kayaking~40|Canoeing~60|Sailing~60|Diving~60|Taekwondo~60|Figure Skating~60|Horse Racing~60|Curling~85|Darts~85|Luge~85|Bobsleigh~85~Bobsled|Ski Jumping~85|Speed Skating~85|Sumo~100|Aikido~100|Modern Pentathlon~100|Artistic Swimming~100~Synchronized Swimming|Skeleton~100|Skijoring~100"),
        ("Name a colour someone might paint a bedroom wall", "White~10|Black~10|Grey~10~Gray|Blue~10|Green~10|Pink~10|Beige~25|Navy~25|Teal~25|Red~25|Cream~25|Charcoal~25|Sage~40|Blush~40|Burgundy~40|Mustard~40|Lavender~40|Taupe~40|Coral~60|Turquoise~60|Mint~60|Olive~60|Peach~60|Ivory~60|Periwinkle~85|Chartreuse~85|Cerulean~85|Maroon~85|Khaki~85|Salmon~85|Vermilion~100|Ochre~100|Umber~100|Sienna~100|Greige~100|Fuchsia~100"),
        ("Name an animal that lives in the desert", "Camel~10|Scorpion~10|Coyote~10|Rattlesnake~10|Meerkat~10|Roadrunner~10|Fennec Fox~25|Kangaroo Rat~25|Jackrabbit~25|Desert Tortoise~25|Vulture~25|Tarantula~25|Gila Monster~40|Sidewinder~40|Horned Lizard~40|Sand Cat~40|Jerboa~40|Oryx~40|Addax~60|Caracal~60|Kit Fox~60|Burrowing Owl~60|Elf Owl~60|Spadefoot Toad~60|Thorny Devil~85|Bilby~85|Dunnart~85|Camel Spider~85|Darkling Beetle~85|Deathstalker~85~Deathstalker Scorpion|Saharan Silver Ant~100~Silver Ant|Fogstand Beetle~100~Namib Desert Beetle|Cartwheeling Spider~100~Flic-flac Spider,Flic Flac Spider|Golden Mole~100|Rock Hyrax~100|Web-footed Gecko~100~Web Footed Gecko"),
        ("Name a famous river anywhere in the world", "Nile~10|Amazon~10|Mississippi~10|Thames~10|Danube~10|Seine~10|Rhine~25|Volga~25|Yangtze~25|Ganges~25|Mekong~25|Rio Grande~25|Yellow River~40~Huang He|Euphrates~40|Tigris~40|Congo~40|Niger~40|Colorado River~40~Colorado|Brahmaputra~60|Indus~60|Zambezi~60|Yukon~60|Hudson~60|Missouri River~60~Missouri|Lena~85|Ob~85|Orinoco~85|Irrawaddy~85|St Lawrence~85~Saint Lawrence|Mackenzie~85|Salween~100|Tocantins~100|Essequibo~100|Blue Nile~100|White Nile~100|Orange River~100"),
    ]

    static let all: [RareSixPrompt] = raw.map {
        RareSixPrompt(prompt: $0.0, bank: BankParser.parse($0.1))
    }

    /// The day's six prompts: start at dayNumber % count and take
    /// six in a row, wrapping to the start of the set.
    static func dailyPrompts(date: Date) -> [RareSixPrompt] {
        let day = Int(date.timeIntervalSince1970 / 86400)
        let start = abs(day) % all.count
        return (0..<promptsPerDay).map { all[(start + $0) % all.count] }
    }
}

/// One prompt's outcome: a matched answer and its points, or a
/// timeout (no answer, 0 points).
struct RareSixResult: Codable, Equatable {
    var answer: String?
    var points: Int
    var timedOut: Bool
}

/// The moment right after a prompt resolves: the matched answer and
/// the rarity tier it landed in, shown big before the next prompt —
/// the tier reveal that makes answering feel like a game moment
/// rather than submitting a form. Also covers timeouts (no answer,
/// 0 points). Purely presentational: the result itself is recorded
/// and persisted exactly as before.
struct RareSixReveal: Equatable {
    var answer: String?
    var tierLabel: String
    var points: Int
    var timedOut: Bool
}

/// A whole day's Rare Six state, persisted per account + date.
struct RareSixDayState: Codable, Equatable {
    var results: [RareSixResult?] = Array(repeating: nil, count: RareSixData.promptsPerDay)

    var total: Int { results.reduce(0) { $0 + ($1?.points ?? 0) } }
    var finished: Bool { results.allSatisfy { $0 != nil } }
    /// Index of the prompt currently in play (== promptsPerDay when done).
    var currentIndex: Int { results.firstIndex { $0 == nil } ?? RareSixData.promptsPerDay }
}

/// Per-date Rare Six progress, keyed "raresix.<yyyy-MM-dd>" (new id — see header).
enum RareSixProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).raresix.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> RareSixDayState {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let state = try? JSONDecoder().decode(RareSixDayState.self, from: data),
              state.results.count == RareSixData.promptsPerDay
        else { return RareSixDayState() }
        return state
    }
    static func save(_ state: RareSixDayState, date: Date) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }
}

/// Reports the prompt card's measured height up to the stage,
/// which sizes the resolved-rows strip against it (see
/// RareSixView.promptStage).
private struct RareSixPromptCardHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct RareSixView: View {
    @Binding var selectedDate: Date

    @State private var dayState = RareSixDayState()
    @State private var typed = ""
    @State private var message = ""
    @State private var reveal: RareSixReveal?
    @State private var secondsLeft = RareSixData.secondsPerPrompt
    @State private var isActive = false
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft
    // Item F animation pass (restoration): prompt-card transitions,
    // a smoothly draining + pulsing countdown, count-up reveal
    // points, a celebration beat for the top tiers, animated dots.
    @State private var pulseOn = false
    @State private var displayedPoints = 0
    @State private var celebrate = false
    /// The prompt card's measured height, reported by the card
    /// itself (see promptStage): the resolved-rows strip is
    /// sized against it, so the strip — never the keyboard —
    /// absorbs whatever space the card leaves.
    @State private var promptCardHeight: CGFloat = 190
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var prompts: [RareSixPrompt] { RareSixData.dailyPrompts(date: selectedDate) }

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            // No free-games counter on the game screen — only the
            // last-5-games countdown (full status lives in Account).
            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if canPlay {
                // playContent is NOT wrapped in a ScrollView at
                // this level: the prompt stage is a fixed column
                // (prompt card / resolved rows with an explicit
                // greedy height / pinned custom-keyboard entry —
                // see promptStage), and the reveal/results keep
                // their own ScrollViews. No system TextField exists
                // anywhere in this game (2026-12-02 custom-keyboard
                // rebuild), so the focus-scrolling and
                // keyboard-avoidance collapses of the earlier
                // builds have no trigger left.
                playContent
                    .padding(.horizontal)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85),
                               value: dayState.currentIndex)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85),
                               value: reveal != nil)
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
        // Explicit full-screen background (Item 4 fix, extended to
        // Rare Six at the user's order — same defect as Draft
        // Five, same shared pattern: both typed-answer games painted
        // NO background of their own, so when the layout shrank,
        // the unpainted area showed through as BLACK). The system
        // background now fills the entire screen — ignoring the
        // safe area, so it also covers the region the tab scaffold
        // insets. (The later black/void defects were layout
        // collapses, not paint — focus scrolling, then the flexible
        // middle squeezed by the system keyboard's avoidance; both
        // triggers are gone with the fixed column + custom keyboard
        // rebuild; see the body and promptStage.)
        // TOP-anchored (fix: date headings aligned, 2026-12-02):
        // this frame used to centre the column vertically (the
        // frame's default alignment), so on a short stage the
        // whole game — date pager included — floated far below
        // where Word Trio's pager sits, with a dead band under
        // the keyboard to match. Every game root now claims the
        // full height and pins its content to the TOP, so the
        // shared pager lands at the identical position in every
        // game and the stage's flexible elements (here, the
        // stretching keyboard) absorb all the slack at the bottom.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        // Same stale-warning rule as Draft Five: a refusal belongs
        // to the answer that earned it — any change to the entry
        // text clears it immediately.
        .onChange(of: typed) { _, _ in
            if !message.isEmpty { message = "" }
        }
        .onAppear {
            loadGame()
            refreshAccess()
            isActive = true
        }
        .onDisappear { isActive = false }
        .onReceive(timer) { _ in tick() }
    }

    @ViewBuilder
    private var playContent: some View {
        if let reveal {
            ScrollView { revealContent(reveal) }
        } else if dayState.finished {
            ScrollView { resultsContent }
        } else {
            promptStage
                .id(dayState.currentIndex)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)))
        }
    }

    /// The answering moment, staged like a game rather than a
    /// form: one card holding the prompt big and centred, the 25
    /// seconds as a draining ring around the countdown number, and
    /// the in-app custom keyboard for the answer.
    /// The stage is one fixed column (2026-12-02 rebuild, same
    /// defect family as Draft Five): the prompt card is pinned at
    /// the top and ALWAYS visible, the already-resolved rows sit
    /// in a content-CAPPED strip in the middle, and the answer
    /// entry — display bar + custom keyboard — is pinned at the
    /// bottom. There is no system TextField anywhere in this game
    /// any more, so the system keyboard's avoidance can never
    /// shrink the column or push the fixed rows off screen, which
    /// is what left the title and pager over a black void in the
    /// earlier builds.
    ///
    /// Height budget (fix: the dead band, 2026-12-02): the
    /// resolved strip used to claim ALL the slack with a greedy
    /// maxHeight frame while the keyboard kept its natural
    /// height — on a fresh stage the strip was empty and
    /// invisible, the column centred itself, and a band of dead
    /// black sat between the SPACE row and the nav in the user's
    /// screenshot. Now the strip takes only its content's height
    /// (zero on the first prompt) and the KEYBOARD takes the
    /// slack: the shared keyboard runs in flexible-height mode
    /// and stretches to fill everything down to the nav.
    ///
    /// Keyboard NEVER clipped (user screenshot, 2026-12-02,
    /// Build 411): with the prompt card + three resolved rows +
    /// display bar all up, the fixed-height strip (180) plus the
    /// card ate the stage and the keyboard — which never shrinks
    /// below its natural 231 — overflowed past the stage's
    /// bottom edge, its third row disappearing under the MENU
    /// zone. The stage now MEASURES itself and the prompt card,
    /// and the strip is sized from what remains AFTER the entry
    /// section's full minimum is reserved: the strip is the only
    /// flexible element, it gives way first (down to zero, its
    /// rows scrolling internally), and the keyboard is whole at
    /// all times.
    private var promptStage: some View {
        let idx = min(dayState.currentIndex, prompts.count - 1)
        return GeometryReader { geo in
            VStack(spacing: 12) {
                promptCard(idx: idx)
                    .background(GeometryReader { cardGeo in
                        Color.clear.preference(
                            key: RareSixPromptCardHeightKey.self,
                            value: cardGeo.size.height)
                    })

                ScrollView {
                    resolvedList(upTo: idx)
                }
                .frame(height: resolvedListHeight(upTo: idx, stageHeight: geo.size.height))

                entrySection
            }
            .padding(.vertical, 8)
        }
        .onPreferenceChange(RareSixPromptCardHeightKey.self) { height in
            if height > 0 { promptCardHeight = height }
        }
    }

    /// Height of the resolved-rows strip: its content height
    /// (~60pt per resolved row, capped at three rows — beyond
    /// that it scrolls), AND no more than the stage leaves after
    /// the fixed budget is paid: the stage's vertical padding
    /// (16), the two 12pt column spacings (24), the measured
    /// prompt card, and the entry section at its minimum —
    /// message slot 20 + gaps 8 + 6 + display bar 52 + the
    /// keyboard's NATURAL height 231 (3 letter rows × 54 + the
    /// 7pt gaps + the 48 SPACE row; the flexible keyboard never
    /// goes below natural, so the reservation is exact). The
    /// strip shrinks to zero before the keyboard loses a point.
    private func resolvedListHeight(upTo idx: Int, stageHeight: CGFloat) -> CGFloat {
        let rows = dayState.results.prefix(idx).compactMap { $0 }.count
        let content = min(CGFloat(rows) * 60, 180)
        let entryReserve: CGFloat = 20 + 8 + 6 + 52 + 231
        let available = stageHeight - 16 - 24 - promptCardHeight - entryReserve
        return min(content, max(0, available))
    }

    /// The prompt card: which prompt this is, the progress dots,
    /// the running score, the draining countdown ring and the
    /// prompt itself — always on screen while answering.
    private func promptCard(idx: Int) -> some View {
        let prompt = prompts[idx]
        return VStack(spacing: 14) {
            HStack {
                Text("Prompt \(idx + 1) of \(RareSixData.promptsPerDay)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                progressDots(current: idx)
                Spacer()
                Text("Score: \(dayState.total)")
                    .font(.subheadline.bold())
            }

            timerRing

            // The prompt ALWAYS renders whole (user screenshot,
            // 2026-12-02: "Name a country where cars drive o…"):
            // fixedSize forces the full multi-line height at the
            // card's width — in this flexing column the label was
            // squeezed to one truncated line — and the card holds
            // layout priority over the flexible resolved list, so
            // the list yields, never the prompt. A timed game
            // cannot afford an unreadable prompt.
            Text(prompt.prompt)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassSurface(cornerRadius: 16)
        .layoutPriority(1)
    }

    /// The answer entry, pinned at the bottom of the stage: any
    /// refusal message, the typed answer in a display bar, and the
    /// in-app custom keyboard (AnswerKeyboardView — its submit key
    /// is a ✓). No system TextField, no focus, no system keyboard:
    /// nothing here can shrink or scroll the game away (see
    /// promptStage).
    private var entrySection: some View {
        VStack(spacing: 8) {
            // The refusal message lives in a FIXED-height slot:
            // the stage's height budget reserves exactly these
            // 20pt whether a message is showing or not, so a
            // refusal appearing can never push the keyboard down
            // (or the layout jump when it clears).
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.22))
                .frame(height: 20)
                .opacity(message.isEmpty ? 0 : 1)
            // Display bar + keyboard are ONE unit: the bar sits
            // directly on the keyboard at the keyboard's own tight
            // rhythm (6pt), nothing floating between them, so the
            // input area reads as a single piece pinned to the
            // bottom of the stage.
            VStack(spacing: 6) {
                AnswerDisplayBar(text: typed, placeholder: "Type your answer")
                AnswerKeyboardView(text: $typed, submitTitle: "✓", flexibleHeight: true) { submit() }
            }
        }
    }

    /// The countdown as a ring that drains as the 25 seconds run
    /// out, number in the middle; turns red for the last 5 seconds.
    private var timerRing: some View {
        ZStack {
            Circle()
                .stroke(Color.gray.opacity(0.15), lineWidth: 6)
            Circle()
                .trim(from: 0, to: Double(secondsLeft) / Double(RareSixData.secondsPerPrompt))
                .stroke(secondsLeft <= 5 ? Color.red : Color.accentColor,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(secondsLeft)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(secondsLeft <= 5 ? .red : .primary)
        }
        .frame(width: 56, height: 56)
        .animation(.linear(duration: 1), value: secondsLeft)
        // Pulse (scale + fade) through the last 5 seconds; tick()
        // toggles pulseOn once a second down there.
        .scaleEffect(!reduceMotion && secondsLeft <= 5 && pulseOn ? 1.1 : 1.0)
        .opacity(!reduceMotion && secondsLeft <= 5 && pulseOn ? 0.75 : 1.0)
        .animation(.easeInOut(duration: 0.45), value: pulseOn)
    }

    /// One dot per prompt: filled for resolved (green when it
    /// scored, gray when it didn't), ringed for the current prompt,
    /// faint for the ones still to come.
    private func progressDots(current: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<RareSixData.promptsPerDay, id: \.self) { i in
                Circle()
                    .fill(dotColor(for: i, current: current))
                    .frame(width: 8, height: 8)
                    .scaleEffect(i == current && !reduceMotion ? 1.3 : 1.0)
                    .overlay {
                        if i == current {
                            Circle().stroke(Color.accentColor, lineWidth: 1.5)
                                .frame(width: 13, height: 13)
                        }
                    }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: current)
    }

    private func dotColor(for index: Int, current: Int) -> Color {
        if let result = dayState.results[index] {
            return result.points > 0 ? Color(red: 0.45, green: 0.62, blue: 0.47) : .gray
        }
        return index == current ? .accentColor : Color.gray.opacity(0.25)
    }

    /// The tier reveal: the answer, its rarity tier and the points,
    /// sprung in big before the next prompt appears. The next
    /// prompt's timer stays paused while this is up (see tick()), so
    /// the reveal never eats into the player's 25 seconds.
    private func revealContent(_ reveal: RareSixReveal) -> some View {
        VStack(spacing: 10) {
            if reveal.timedOut {
                Text("Out of time")
                    .font(.title.bold())
                Text("No points for that one — on to the next prompt.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(reveal.answer ?? "")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                Text(reveal.tierLabel)
                    .font(.title3.bold())
                    .foregroundStyle(reveal.points >= 60 ? Color(red: 0.45, green: 0.62, blue: 0.47) : .primary)
                Text("+\(displayedPoints)")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .foregroundStyle(reveal.points >= 60 ? Color(red: 0.45, green: 0.62, blue: 0.47) : .primary)
                    .contentTransition(.numericText(countsDown: false))
                if reveal.points >= 85 {
                    Label("Rare air", systemImage: "sparkles")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.accentColor)
                        .scaleEffect(celebrate && !reduceMotion ? 1.12 : 1.0)
                        .animation(.spring(response: 0.45, dampingFraction: 0.55).repeatCount(3, autoreverses: true),
                                   value: celebrate)
                }
            }
            Text("Score: \(dayState.total)")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .glassSurface(cornerRadius: 16)
        .padding(.vertical, 8)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
        .onAppear {
            displayedPoints = 0
            celebrate = false
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) {
                displayedPoints = reveal.points
            }
            if reveal.points >= 85 { celebrate = true }
        }
    }

    private var resultsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You scored \(dayState.total) of \(RareSixData.maxTotal)")
                .font(.title3.bold())

            resolvedList(upTo: prompts.count)

            ShareLink(item: shareText) {
                Label("Share results", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 8)
    }

    /// Compact rows for the prompts already resolved (0..<count).
    private func resolvedList(upTo count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                if let result = dayState.results[i] {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(prompts[i].prompt)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(result.answer ?? "No answer")
                                .font(.subheadline.bold())
                        }
                        Spacer()
                        Text("\(result.points)")
                            .font(.headline)
                            .foregroundStyle(result.points >= 60 ? Color(red: 0.45, green: 0.62, blue: 0.47) : .primary)
                    }
                    .padding(10)
                    .glassSurface(cornerRadius: 12)
                }
            }
        }
    }

    private var shareText: String {
        var lines = ["Rare Six — \(GameCalendar.display(for: selectedDate))"]
        for i in prompts.indices {
            if let result = dayState.results[i] {
                let tier = RarityTier.from(points: result.points)?.label ?? ""
                lines.append("\(prompts[i].prompt): \(result.answer ?? "No answer") — \(result.points) (\(tier))")
            }
        }
        lines.append("Total: \(dayState.total) of \(RareSixData.maxTotal)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Play

    private func tick() {
        // The countdown pauses while a tier reveal is on screen, so
        // the reveal never eats into the next prompt's 25 seconds.
        guard isActive, canPlay, reveal == nil, !dayState.finished else { return }
        if secondsLeft <= 5 { pulseOn.toggle() }
        if secondsLeft > 0 { secondsLeft -= 1 }
        if secondsLeft == 0 { resolveTimeout() }
    }

    private func submit() {
        guard canPlay, reveal == nil, !dayState.finished else { return }
        let idx = dayState.currentIndex
        guard idx < prompts.count else { return }
        guard let matched = AnswerMatcher.match(typed, in: prompts[idx].bank) else {
            message = "Not a known answer for this prompt — try again"
            return
        }
        dayState.results[idx] = RareSixResult(answer: matched.canonical,
                                                points: matched.tier.points,
                                                timedOut: false)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            reveal = RareSixReveal(answer: matched.canonical,
                                     tierLabel: matched.tier.label,
                                     points: matched.tier.points,
                                     timedOut: false)
        }
        afterResolve()
    }

    private func resolveTimeout() {
        let idx = dayState.currentIndex
        guard idx < prompts.count else { return }
        dayState.results[idx] = RareSixResult(answer: nil, points: 0, timedOut: true)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            reveal = RareSixReveal(answer: nil, tierLabel: "", points: 0, timedOut: true)
        }
        afterResolve()
    }

    /// A resolved prompt is real play: it counts this game+date
    /// toward the shared 20 free games (once — the store is
    /// idempotent per game+date), persists the day, and resets the
    /// timer for the next prompt. The tier reveal stays up briefly,
    /// then clears to make way for that next prompt (or the results).
    private func afterResolve() {
        PremiumAccess.recordPlayed(game: .rareSix, date: selectedDate)
        typed = ""
        message = ""
        secondsLeft = RareSixData.secondsPerPrompt
        RareSixProgress.save(dayState, date: selectedDate)
        refreshAccess()
        if dayState.finished {
            recordHistoryIfNeeded()
            ReminderScheduler.cancelRemainingToday(for: .rareSix)
        }
        if reveal != nil {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    reveal = nil
                }
            }
        }
    }

    private func recordHistoryIfNeeded() {
        let key = "acct.\(AuthManager.currentStorageKey).raresix.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Rare Six",
                           detail: "Scored \(dayState.total) of \(RareSixData.maxTotal)",
                           won: dayState.total >= 350)
    }

    private func loadGame() {
        dayState = RareSixProgress.load(date: selectedDate)
        typed = ""
        message = ""
        reveal = nil
        secondsLeft = RareSixData.secondsPerPrompt
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .rareSix, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}
