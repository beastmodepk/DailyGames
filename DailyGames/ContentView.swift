import SwiftUI
import AuthenticationServices

/// Word Games root: the games in one app — Word Trio,
/// Group Four, Draft Five, Rare Six, Seven Skies (the numeric
/// order; slots 1 and 2, Odd One and Twin Two, were removed
/// 2026-12-04 — Twin Two parked, Odd One outright) — plus
/// Account. Each game screen carries
/// its own header and date pager. (Word Trio's header is just its
/// Easy/Medium/Hard selector — it has no title; the tab bar names
/// it — and its pager sits ABOVE the selector, per the user's
/// 2026-12-01 order: date up, levels down. The other games keep
/// title, then pager.)
/// TestFlight Test Information: No account needed — open app, the Word Trio
/// tab has 3 daily words Easy/Medium/Hard, the Group Four tab is the
/// grouping game, Draft Five is the draft against the House, and
/// Seven Skies is the 60-second flying game.
/// The ‹ › pager under each game title goes back to yesterday and earlier
/// days — at most 5 days back, never into the future — and a "Back to
/// today" shortcut appears on past days.
///
/// Chrome insets: the iOS 26 TabView lays tab content out full-bleed
/// and floats its tab pill OVER the content, and the game screens are
/// bare VStacks with no navigation bar — so nothing kept the header
/// out of the status bar (Build 181: the clock struck through the
/// "Word Trio" title).
///
/// Build 191 padded each tab by the root GeometryReader's safe-area
/// insets (+24 top / +96 bottom). The BOTTOM fix held on device, the
/// TOP one did not: inside this TabView scaffold the GeometryReader
/// can report a top inset of 0 (the full-bleed tab container consumes
/// the top safe area before the reader measures it), so the header
/// still rode up into the clock/date/Wi-Fi row. This scaffold now
/// resolves the top inset from THREE sources and takes the largest:
///   1. the GeometryReader's insets,
///   2. the UIWindow's own safeAreaInsets, read directly from UIKit
///      by WindowSafeAreaProbe (authoritative — it bypasses whatever
///      the TabView did to the SwiftUI safe area), and
///   3. a hard floor of 47pt when both report 0 — every Face-ID
///      iPhone's status area is at least that tall (notch 47,
///      Dynamic Island 59), so the title can never collide with the
///      status bar even if both inset sources fail.
/// Header = resolved-top + ChromeInsets.topGap (6 — the date
/// pager pinned to the very top, user's order 2026-12-02);
/// content end = resolved-bottom + 10
/// above the fan menu's button bar — the bar is a layout
/// participant under the TabView, so the +10 is a breathing gap,
/// not a clearance allowance — mirroring the Muse web app's
/// shared container (max() floor + safe-area insets).
///
/// Navigation (user-approved fan, 2026-12-02; REPLACED by the
/// Dot Matrix list menu, 2026-12-03): the classic tab pill, the
/// CoD wheel strip and the arc fan are all retired. The only
/// navigation is the flush bottom bar under the TabView (see
/// menuBar): BACK button LEFT (one level up — game to its
/// hub, hub to Home; none on Home), the current game's name
/// CENTRED, red MENU pill RIGHT; tapping
/// MENU slides a bottom-sheet LIST up over a scrim — enabled
/// games in 1–7 order + Account, icon + mono name per row, no
/// numbering — and a row tap writes selectedTab and closes it.
/// Because the closed nav is one small in-layout bar, game
/// content — keyboards included — always ends above it by
/// construction.
///
/// Dot Matrix chrome (user-approved, 2026-12-03): the bar sits
/// FLUSH at the very bottom of the screen — full-width, no
/// floating inset, no gap beneath (its background runs into
/// the home-indicator zone like a system tab bar's). The glass
/// dock, its centre orb and its next-game chip are gone.
///
/// Tab selection lives in explicit @State (Build 211 fix): Draft
/// Five is the only screen
/// with a system TextField, and tapping its answer field raises
/// the keyboard — the window relayout makes WindowSafeAreaProbe
/// report, which writes the inset @State above and re-renders this
/// scaffold. A TabView with NO selection binding keeps its selection
/// as internal view state, and that rebuild dropped it back to the
/// default first tab: the user was kicked to Word Trio the moment
/// they went to type an answer. With the selection held in
/// ContentView's own @State and every tab .tag-ed, the selection is
/// stable state that survives re-renders, keyboard show/hide, and
/// in-game state changes. The probe also now reports only when the
/// insets actually change, so layout churn no longer writes state
/// (and re-renders this scaffold) on every pass.
///
/// MEASURED DIAGNOSIS (2026-12-03, the "dates at the very top"
/// fix that finally held): Build 421's pager still sat at a
/// MEASURED 130pt from the top of the screen on the user's
/// phone (both his Word Trio and Group Four screenshots, pixel-
/// counted: the pager card's top edge is at pixel row 390 of
/// 2868 = 130.0pt on a 440x956 screen) — against a safe-area
/// top of 59pt, that is a 71pt gap, not the intended 6pt. The
/// scaffold's own maths said 65pt (59 + 6), so a whole second
/// safe-area inset (~65pt) was being added UNDERNEATH the
/// scaffold's padding: the tab container insets each tab's
/// content by the safe area before the scaffold's manual
/// padding is applied, so the safe area was counted TWICE —
/// once by the container, once by resolvedTopInset. (The
/// "full-bleed" claim above, dating from the tab-pill era, is
/// wrong on current iOS: with the manual padding removed the
/// content would start at the safe-area top, not the screen
/// top.) Build 421 only shrank the +24 constant to +6, which
/// is why the pager barely moved. THE FIX: every tab's content
/// now IGNORES the safe area (gameTabChrome below), so the
/// container contributes NO inset and the scaffold's manual
/// inset — resolved safe-area top + ChromeInsets.topGap — is
/// the ONE AND ONLY inset; the pager lands at safe-area top +
/// 6pt by construction. Seven Skies' tab ignores the safe area
/// the same way (its internal placement already adds the
/// scaffold's insets itself). This is verified by MEASUREMENT,
/// not by the constants: LayoutMetrics (below) has the pager
/// and the shared keyboard report their real global frames,
/// and unit tests host the real scaffold at a real device size
/// and assert the pager's measured minY sits within 8pt of the
/// safe-area top in every game (see DailyGamesTests).

/// The ONE gap between the safe area and the top of every game
/// screen (user's order, 2026-12-02: "bring the dates all the
/// way up at the heading in all the games" — the old +24 left a
/// band of dead space above the date pager in every game, most
/// visible over the dark backdrop). The scaffold's
/// resolvedTopInset and Seven Skies' overlaid pager BOTH add
/// this constant to the safe-area top, so the shared
/// DatePagerView sits at the identical, minimal distance under
/// the status bar in every game — pinned to the very top, no
/// game leaving a gap above it.
enum ChromeInsets {
    static let topGap: CGFloat = 6
}

/// Layout self-measurement (2026-12-03): the date pager and the
/// shared keyboard report their REAL global frames here as they
/// render, so the layout unit tests can MEASURE the pager's
/// distance below the safe-area top (and Word Trio's grown key
/// height / the keyboard's clearance above the MENU zone) in a
/// real hosting window instead of trusting the inset constants —
/// the constants were "right" in Build 421 while the pager sat
/// 71pt too low. Written on the main thread during layout;
/// tests reset it before each hosting.
enum LayoutMetrics {
    static var pagerMinY: CGFloat?
    static var pagerSamples = 0
    static var keyboardFrame: CGRect?
    static var keyboardLetterHeight: CGFloat?
    static var keyboardSamples = 0
    static var menuBarMaxY: CGFloat?
    static var menuBarSamples = 0
    static var hostFrameMaxY: CGFloat?
    static var hostFrameSamples = 0

    static func reset() {
        pagerMinY = nil
        pagerSamples = 0
        keyboardFrame = nil
        keyboardLetterHeight = nil
        keyboardSamples = 0
        menuBarMaxY = nil
        menuBarSamples = 0
        hostFrameMaxY = nil
        hostFrameSamples = 0
    }

    static func reportPager(minY: CGFloat) {
        pagerMinY = minY
        pagerSamples += 1
    }

    /// The menu bar's real global BOTTOM edge (Dot Matrix
    /// chrome): the flush bar must end exactly at the screen's
    /// bottom edge — the layout tests assert maxY == the
    /// window's height, measured, not assumed from the padding.
    static func reportMenuBar(maxY: CGFloat) {
        menuBarMaxY = maxY
        menuBarSamples += 1
    }

    /// The global BOTTOM edge of whatever view the layout
    /// tests wrap with the host-frame reporter (the pinning
    /// test, pass 3): a hosted game's OWN frame bottom (inside
    /// the scaffold chrome's padding), or the neutral probe's.
    /// The pinning test decomposes each keyboard gap against
    /// this measured edge instead of deriving where a game's
    /// frame "should" end from the replica's constants.
    static func reportHostFrame(maxY: CGFloat) {
        hostFrameMaxY = maxY
        hostFrameSamples += 1
    }

    static func reportKeyboard(frame: CGRect, letterHeight: CGFloat) {
        // Several keyboards can coexist in one hosted surface
        // (every tab the scaffold builds carries one). The sample
        // that matters is the GROWN one — Word Trio's flexible
        // keyboard is the only one whose rows exceed the standard
        // 54 — so keep the largest letter height reported and
        // its frame; a standard keyboard reporting later must
        // not overwrite the grown sample with 54.
        if letterHeight >= (keyboardLetterHeight ?? -1) {
            keyboardFrame = frame
            keyboardLetterHeight = letterHeight
        }
        keyboardSamples += 1
    }
}

extension View {
    /// The scaffold's per-tab chrome (fix: dates at the very
    /// top, 2026-12-03): the tab content IGNORES the safe area —
    /// defeating the container's own safe-area inset of the tab
    /// content, which used to stack UNDER the scaffold's manual
    /// padding and count the safe area twice (see the measured
    /// diagnosis in ContentView's header comment) — and then
    /// takes the scaffold's resolved insets as manual padding,
    /// the ONE AND ONLY inset. Every padded game tab goes
    /// through this single helper so the treatment can never
    /// drift per game; the layout tests measure through it too.
    func gameTabChrome(top: CGFloat, bottom: CGFloat) -> some View {
        // ORDER IS THE FIX (measured in CI, 2026-12-03): the
        // padding must come FIRST and ignoresSafeArea LAST.
        // With the order reversed (ignoresSafeArea inside,
        // padding outside) the outer padding view still respects
        // the safe area, so the content starts at the safe-area
        // top AND THEN takes the full resolved inset as padding
        // — the safe area counted twice, the pager a measured
        // 68pt below the safe-area top instead of 6. With this
        // order the whole padded view extends to the window's
        // edges and the padding (the resolved inset, safe area
        // + topGap) is the ONLY offset: pager gap == topGap.
        self
            .padding(.top, top)
            .padding(.bottom, bottom)
            .ignoresSafeArea(edges: [.top, .bottom])
    }
}

struct ContentView: View {
    /// The tabs; selection is explicit state, never TabView's
    /// internal default (see header comment).
    enum Tab: Hashable {
        case home, wordHub, arcadeHub
        case wordTrio, groupFour, draftFive, rareSix, rareSeven
        case rooftopRunner, stackTower, account

        var title: String {
            switch self {
            case .home: return "Home"
            case .wordHub: return "Word Games"
            case .arcadeHub: return "Arcade"
            case .wordTrio: return "Daily Word"
            case .groupFour: return "In Common"
            case .draftFive: return "Draft Five"
            case .rareSix: return "Rare Six"
            case .rareSeven: return "Seven Skies"
            case .rooftopRunner: return "Rooftop Runner"
            case .stackTower: return "Stack Tower"
            case .account: return "Account"
            }
        }

        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .wordHub: return "textformat.abc"
            case .arcadeHub: return "gamecontroller.fill"
            case .wordTrio: return "square.grid.3x3.fill"
            case .groupFour: return "square.grid.2x2.fill"
            case .draftFive: return "list.number"
            case .rareSix: return "text.badge.star"
            case .rareSeven: return "airplane"
            case .rooftopRunner: return "figure.run"
            case .stackTower: return "rectangle.stack.fill"
            case .account: return "person.circle"
            }
        }

        /// The Dot Matrix chrome name: monospace, uppercase,
        /// SPACED — DAILY WORD, SEVEN SKIES, ACCOUNT. The menu
        /// list's rows speak in this voice; the tab items and
        /// the accessibility labels keep the plain titles. (It
        /// was underscored — DAILY_WORD — until the user's
        /// no-underscores rule, 2026-12-04: no user-facing word
        /// anywhere carries an underscore; internal ids and raw
        /// values are unchanged. The bottom bar's centred name
        /// uses `barTitle`, the same spaced values.)
        var monoTitle: String {
            switch self {
            case .home: return "HOME"
            case .wordHub: return "WORD GAMES"
            case .arcadeHub: return "ARCADE"
            case .wordTrio: return "DAILY WORD"
            case .groupFour: return "IN COMMON"
            case .draftFive: return "DRAFT FIVE"
            case .rareSix: return "RARE SIX"
            case .rareSeven: return "SEVEN SKIES"
            case .rooftopRunner: return "ROOFTOP RUNNER"
            case .stackTower: return "STACK TOWER"
            case .account: return "ACCOUNT"
            }
        }

        /// The hierarchical parent — where the bottom bar's
        /// BACK button goes (the user's navigation order,
        /// 2026-12-04, replacing the bar's HOME button): a game
        /// goes up to its universe's hub, a hub or Account goes
        /// up to Home, and Home has no parent — the bar shows
        /// no BACK there. Deep-linked games follow the same
        /// mapping (a game always lands under its own hub).
        var parent: Tab? {
            switch self {
            case .home: return nil
            case .wordHub, .arcadeHub, .account: return .home
            case .wordTrio, .groupFour, .draftFive, .rareSix: return .wordHub
            case .rareSeven, .rooftopRunner, .stackTower: return .arcadeHub
            }
        }

        /// The bottom bar's centred name (the user's order,
        /// 2026-12-04): the mono name with SPACES instead of
        /// underscores — DAILY WORD, SEVEN SKIES, ACCOUNT.
        /// Since the same-day no-underscores rule, `monoTitle`
        /// speaks this way too; the two properties carry the
        /// same spaced values for their own surfaces, and no
        /// internal id changes.
        var barTitle: String {
            switch self {
            case .home: return "HOME"
            case .wordHub: return "WORD GAMES"
            case .arcadeHub: return "ARCADE"
            case .wordTrio: return "DAILY WORD"
            case .groupFour: return "IN COMMON"
            case .draftFive: return "DRAFT FIVE"
            case .rareSix: return "RARE SIX"
            case .rareSeven: return "SEVEN SKIES"
            case .rooftopRunner: return "ROOFTOP RUNNER"
            case .stackTower: return "STACK TOWER"
            case .account: return "ACCOUNT"
            }
        }
    }

    @EnvironmentObject private var auth: AuthManager
    @StateObject private var gamePrefs = GamePreferences()
    @State private var selectedTab: Tab = .home
    @State private var selectedDate: Date = GameCalendar.today
    @State private var windowTopInset: CGFloat = 0
    @State private var windowBottomInset: CGFloat = 0
    /// The menu sheet: closed by default (the bar under the
    /// TabView carries the BACK button, the centred current
    /// game's name and the MENU pill);
    /// true while the bottom-sheet list is up. There is
    /// deliberately NO other nav state — no strip offset, no
    /// centred slot: selection is only ever `selectedTab`,
    /// written by a row tap or a deep link.
    @State private var menuOpen = false

    /// The WORD GAMES universe's navigation items, in the
    /// canonical numeric order (the user's rule, 2026-12-03):
    /// Daily Word 3, In Common 4, Draft Five 5,
    /// Rare Six 6 (slots 1 and 2, Odd One and Twin Two, removed
    /// 2026-12-04). A disabled game appears nowhere in
    /// navigation (the same rule the tabs always had).
    private var wordMenuItems: [Tab] {
        var items: [Tab] = []
        items.append(.wordTrio)
        if gamePrefs.isEnabled(.groupFour) { items.append(.groupFour) }
        if gamePrefs.isEnabled(.draftFive) { items.append(.draftFive) }
        if gamePrefs.isEnabled(.rareSix) { items.append(.rareSix) }
        return items
    }

    /// The ARCADE universe's navigation items: Seven Skies,
    /// Rooftop Runner, Stack Tower — enabled games only.
    private var arcadeMenuItems: [Tab] {
        var items: [Tab] = []
        if gamePrefs.isEnabled(.rareSeven) { items.append(.rareSeven) }
        if gamePrefs.isEnabled(.rooftopRunner) { items.append(.rooftopRunner) }
        if gamePrefs.isEnabled(.stackTower) { items.append(.stackTower) }
        return items
    }

    /// Every game tab in universe order (word games, then
    /// arcade). The MENU sheet renders the two groups under
    /// their universe headings, with a HOME row above them and
    /// an ACCOUNT row below (the user's reversal, 2026-12-04:
    /// the menu must carry a way home and to Account after all —
    /// his live instruction supersedes the morning's
    /// universes-only order).
    private var navItems: [Tab] { wordMenuItems + arcadeMenuItems }

    /// Maps a tab to its optional game, for the selection guard.
    private func optionalGame(for tab: Tab) -> OptionalGame? {
        switch tab {
        case .groupFour: return .groupFour
        case .draftFive: return .draftFive
        case .rareSix: return .rareSix
        case .rareSeven: return .rareSeven
        case .rooftopRunner: return .rooftopRunner
        case .stackTower: return .stackTower
        case .wordTrio, .account, .home, .wordHub, .arcadeHub: return nil
        }
    }

    /// Widget deep links land on the matching game's tab. A link
    /// to a DISABLED game lands on Profile instead — that's where
    /// the game list lives, so the user can switch it on. Unknown
    /// links land on Word Trio.
    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "wordgames" else { return }
        if url.host == "home" {
            selectedTab = .home
            return
        }
        if url.host == "hub" {
            selectedTab = url.lastPathComponent == "arcade" ? .arcadeHub : .wordHub
            return
        }
        guard url.host == "game" else { return }
        switch url.lastPathComponent {
        case "wordTrio":
            selectedTab = .wordTrio
        case "groupFour":
            selectedTab = gamePrefs.isEnabled(.groupFour) ? .groupFour : .account
        case "draftFive":
            selectedTab = gamePrefs.isEnabled(.draftFive) ? .draftFive : .account
        case "rareSix":
            selectedTab = gamePrefs.isEnabled(.rareSix) ? .rareSix : .account
        case "rareSeven":
            selectedTab = gamePrefs.isEnabled(.rareSeven) ? .rareSeven : .account
        case "rooftopRunner":
            selectedTab = gamePrefs.isEnabled(.rooftopRunner) ? .rooftopRunner : .account
        case "stackTower":
            selectedTab = gamePrefs.isEnabled(.stackTower) ? .stackTower : .account
        default:
            selectedTab = .account
        }
    }

    private func guardSelectedTab() {
        if let game = optionalGame(for: selectedTab), !gamePrefs.isEnabled(game) {
            // Universes: the fallback is Home (the root), which
            // always exists and leads everywhere.
            selectedTab = .home
        }
    }

    /// The device's true top safe-area height: the larger of the
    /// GeometryReader's and the window probe's readings, with the
    /// 47pt Face-ID floor when both report 0 (see header comment).
    private func resolvedSafeTop(geometryTop: CGFloat) -> CGFloat {
        let measured = max(geometryTop, windowTopInset)
        return measured > 0 ? measured : 47
    }

    /// Largest trustworthy top inset; 47pt floor when both the
    /// GeometryReader and the window report 0 (see header comment).
    private func resolvedTopInset(geometryTop: CGFloat) -> CGFloat {
        resolvedSafeTop(geometryTop: geometryTop) + ChromeInsets.topGap
    }

    private func resolvedBottomInset(geometryBottom: CGFloat) -> CGFloat {
        // The MENU button bar is IN THE LAYOUT under the TabView
        // (see body), so the tab area already ends above it —
        // content needs only a 10pt breathing gap, no clearance
        // allowance for any nav surface. (The retired overlay
        // wheel needed +116 and still ghosted over keyboards;
        // layout participation is the fix, not a bigger inset.)
        max(geometryBottom, windowBottomInset) + 10
    }

    var body: some View {
        GeometryReader { proxy in
            // The MENU bar is a LAYOUT PARTICIPANT, not an overlay
            // (user screenshots, 2026-12-02: an overlay nav —
            // first the tab pill, then the wheel dock — floated
            // over content and swallowed the keyboards' bottom
            // rows). The bar sits UNDER the TabView in this
            // column, so tab content ends above it by
            // construction — nothing ever renders beneath it.
            // The open menu sheet DOES overlay, but only while
            // open, and it is a deliberate menu, not chrome.
            ZStack {
            VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                // UNIVERSES root (2026-12-04): the app opens on
                // Home — the universe picker — and each universe
                // has a hub. The game tabs below are unchanged;
                // Home and the hubs are how the user reaches them
                // (the MENU sheet jumps straight to a game).
                HomeView(selectedDate: $selectedDate, gamePrefs: gamePrefs) { tab in
                    selectedTab = tab
                }
                    .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                   bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                    .tag(Tab.home)
                    .tabItem { Label("Home", systemImage: "house.fill") }
                WordGamesHubView(selectedDate: $selectedDate, gamePrefs: gamePrefs) { tab in
                    selectedTab = tab
                }
                    .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                   bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                    .tag(Tab.wordHub)
                    .tabItem { Label("Word Games", systemImage: "textformat.abc") }
                ArcadeHubView(selectedDate: $selectedDate, gamePrefs: gamePrefs) { tab in
                    selectedTab = tab
                }
                    .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                   bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                    .tag(Tab.arcadeHub)
                    .tabItem { Label("Arcade", systemImage: "gamecontroller.fill") }
                WordleView(selectedDate: $selectedDate)
                    .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                   bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                    .tag(Tab.wordTrio)
                    .tabItem { Label("Daily Word", systemImage: "square.grid.3x3.fill") }
                // Optional games exist as tabs ONLY while enabled
                // in Profile (Item 6): a disabled game leaves no
                // placeholder tab. Word Trio and Account always show.
                if gamePrefs.isEnabled(.groupFour) {
                    ConnectionsView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.groupFour)
                        .tabItem { Label("In Common", systemImage: "square.grid.2x2.fill") }
                }
                if gamePrefs.isEnabled(.draftFive) {
                    DraftFiveView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.draftFive)
                        .tabItem { Label("Draft Five", systemImage: "list.number") }
                }
                if gamePrefs.isEnabled(.rareSix) {
                    RareSixView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.rareSix)
                        .tabItem { Label("Rare Six", systemImage: "text.badge.star") }
                }
                if gamePrefs.isEnabled(.rareSeven) {
                    // Seven Skies is FULL-BLEED (user, 2026-12-02):
                    // the scaffold does NOT pad this tab — the sky
                    // runs edge to edge and the view places its own
                    // chrome with the insets handed to it. The tab
                    // content ignores the safe area so the container
                    // cannot push the view's origin down by a second
                    // safe-area inset (the double-inset defect —
                    // see the measured diagnosis in the header).
                    SevenSkiesView(selectedDate: $selectedDate,
                                   safeTopInset: resolvedSafeTop(geometryTop: proxy.safeAreaInsets.top),
                                   bottomInset: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom) + 42)
                        .ignoresSafeArea(edges: [.top, .bottom])
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.rareSeven)
                        .tabItem { Label("Seven Skies", systemImage: "airplane") }
                }
                if gamePrefs.isEnabled(.rooftopRunner) {
                    RooftopRunnerView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.rooftopRunner)
                        .tabItem { Label("Rooftop Runner", systemImage: "figure.run") }
                }
                if gamePrefs.isEnabled(.stackTower) {
                    StackTowerView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.stackTower)
                        .tabItem { Label("Stack Tower", systemImage: "rectangle.stack.fill") }
                }
                AccountView()
                    .environmentObject(gamePrefs)
                    .toolbar(.hidden, for: .tabBar)
                    .tag(Tab.account)
                    .tabItem { Label("Account", systemImage: "person.circle") }
            }
            // The system tab bar is hidden ALWAYS (the fan menu is
            // the only navigation). The hiding is declared on EACH
            // TAB'S CONTENT above, not here: toolbar visibility
            // for .tabBar is honoured from a tab's root view, and
            // the same modifier on the TabView itself was silently
            // ignored on device — the first wheel build shipped
            // BOTH bars (user screenshot, 2026-12-02). Exactly one
            // nav surface exists: the MENU bar below.
            // Deep links from the home-screen widget
            // (wordgames://game/<id>, wordgames://home).
            .onOpenURL { url in handleDeepLink(url) }
            // However the selection changes (row tap, deep link,
            // the disabled guard), an open sheet closes over the
            // new screen.
            .onChange(of: selectedTab) { _, _ in
                if menuOpen { closeMenu() }
            }
            // If the selected tab's game just got disabled in
            // Profile, fall back to Word Trio (the always-on game).
            .onChange(of: gamePrefs.enabled) { _, _ in guardSelectedTab() }
            // Enable flags are per account: reload them when the
            // account (and therefore the storage namespace) changes.
            .onChange(of: auth.storageKey) { _, _ in gamePrefs.reload() }
            .background { AppBackdrop() }
            .background(
                WindowSafeAreaProbe { top, bottom in
                    windowTopInset = top
                    windowBottomInset = bottom
                }
            )

            menuBar(safeBottom: max(proxy.safeAreaInsets.bottom, windowBottomInset))
            }
            .background { AppBackdrop() }

            menuSheetOverlay(safeBottom: max(proxy.safeAreaInsets.bottom, windowBottomInset))
            }
            // The scaffold itself runs INTO the bottom safe
            // area (Dot Matrix flush bar, measured fix
            // 2026-12-03): without this the whole column stops
            // at the safe-area line and the bar's background
            // ends 34pt above the screen's bottom edge — the
            // layout test measured exactly that gap. The bar
            // pads its CONTENT by the safe-area bottom, so the
            // home indicator still clears it; only the black
            // reaches the edge. (Top is untouched: the pager's
            // measured position is a different, older fix.)
            .ignoresSafeArea(edges: .bottom)
        }
        // The modern design is a DARK design (user-approved
        // revamp, 2026-12-03): the whole app pins the dark
        // scheme so the adaptive colours resolve to the design's
        // values — white primary text, glass surfaces over the
        // near-black backdrop — on every device, whatever the
        // system appearance. Seven Skies' sky keeps its own
        // explicit colours.
        .preferredColorScheme(.dark)
    }

    // MARK: - Menu (the only navigation)

    /// The bottom bar's BACK action (2026-12-04): with the
    /// menu sheet open, one press closes the menu and nothing
    /// else; otherwise it goes one level up — to the current
    /// tab's parent (see Tab.parent). On Home there is no
    /// parent and the bar shows no BACK button at all.
    private func goBack() {
        if menuOpen {
            closeMenu()
            return
        }
        if let parent = selectedTab.parent {
            selectedTab = parent
        }
    }

    private func openMenu() {
        withAnimation(.easeOut(duration: 0.32)) { menuOpen = true }
    }

    private func closeMenu() {
        withAnimation(.easeIn(duration: 0.26)) { menuOpen = false }
    }

    /// The closed state (Dot Matrix chrome, user-approved
    /// 2026-12-03): a FLUSH BOTTOM BAR — full-width, sitting at
    /// the very bottom of the screen with NO floating inset and
    /// NO gap beneath it: its background runs to the screen's
    /// bottom edge and its content pads by the safe-area bottom
    /// (the home-indicator zone), exactly like a system tab bar.
    /// It is STILL a layout participant under the TabView, never
    /// an overlay, so game content (keyboards included) always
    /// ends above it by construction. Three zones (the user's
    /// orders, 2026-12-04): LEFT = a BACK button (chevron +
    /// BACK in the bar's mono) that goes ONE LEVEL UP — game
    /// to its universe's hub, hub/Account to Home — replacing
    /// the HOME button that sat here earlier the same day; on
    /// Home itself there is NO back button (the left side is
    /// empty). With the menu sheet open, BACK closes the menu
    /// first (see goBack). CENTRE = the current screen's mono
    /// name, centred in the bar by an overlay so neither
    /// side's width can push it off-centre (on Home it reads
    /// HOME); RIGHT = the red MENU pill, unchanged. There is
    /// no next-game chip (removed at the user's order) and no
    /// centre orb (the fan it opened is gone with it).
    ///
    /// The bar's footprint above the safe area is fixed: 10pt
    /// top padding + a 38pt row = 48 — Seven Skies' hand-placed
    /// bottom inset and the layout tests' replica both reckon
    /// from that figure.
    private func menuBar(safeBottom: CGFloat) -> some View {
        VStack(spacing: 0) {
            DottedRule()
            ZStack {
                HStack(spacing: 8) {
                    // BACK — one level up (Tab.parent); absent
                    // on Home, where the left side stays empty
                    // and the centred name keeps the true centre.
                    if let parent = selectedTab.parent {
                        Button { goBack() } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("BACK")
                                    .font(AppTheme.mono(12.5, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Color.white)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Back to \(parent.title)")
                    }

                    Spacer(minLength: 0)

                    Button { openMenu() } label: {
                        Text("MENU")
                            .font(AppTheme.mono(12.5, weight: .bold))
                            .tracking(2)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 20)
                            .frame(height: 38)
                            .background(AppTheme.red, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Menu")
                }

                // The current screen's name, CENTRED in the bar:
                // a ZStack sibling of the button row, so it sits
                // on the bar's true centre whatever the HOME
                // button's and the MENU pill's widths are. It
                // never takes touches. The name is the SPACED
                // bar title (DAILY WORD, not DAILY_WORD — the
                // user's order, 2026-12-04).
                Text(selectedTab.barTitle)
                    .font(AppTheme.mono(12.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(Color.white)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Current game: \(selectedTab.title)")
            }
            .frame(height: 38)
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
        .padding(.bottom, safeBottom)
        .background {
            // Self-measurement for the layout tests (see
            // LayoutMetrics): the bar's real global bottom edge
            // must land ON the screen's bottom edge.
            GeometryReader { geo in
                Color.black
                    .onAppear { LayoutMetrics.reportMenuBar(maxY: geo.frame(in: .global).maxY) }
                    .onChange(of: geo.frame(in: .global)) { _, frame in
                        LayoutMetrics.reportMenuBar(maxY: frame.maxY)
                    }
            }
        }
    }

    /// The open menu (Dot Matrix chrome, Universes revision
    /// 2026-12-04): a BOTTOM SHEET that slides UP over a dimming
    /// scrim — a plain LIST: a GO TO // group at the TOP with
    /// the HOME row, then the two UNIVERSE groups — WORD GAMES
    /// // (enabled word games in the canonical 1–7 order), then
    /// ARCADE // (enabled arcade games) — and a GO TO // group
    /// at the BOTTOM with the ACCOUNT row. Each row is the
    /// game's icon + mono name ONLY — no numbering, no "1/7"
    /// tags, no extra labels. (Home + Account in the menu are
    /// the user's reversal of the same day: the morning's
    /// universes-only sheet left no way home or to Account from
    /// the menu, and his live instruction — "add that" — wins.)
    /// The current screen is highlighted in the one red. A row
    /// tap writes selectedTab and closes; a scrim tap closes
    /// with no change; any selection change closes an open
    /// sheet.
    private func menuSheetOverlay(safeBottom: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            if menuOpen {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { closeMenu() }

                // Menu layout (the user's order, 2026-12-04 —
                // the reversal): GO TO // HOME on top, the word
                // games under WORD GAMES //, the arcade games
                // under ARCADE //, GO TO // ACCOUNT at the
                // bottom. Home and Account are single rows, not
                // game lists — they reuse the one row face.
                VStack(alignment: .leading, spacing: 0) {
                    DottedRule()
                    MicroLabel(text: "Go To //")
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                    menuNavRow(.home)
                    MicroLabel(text: "Word Games //")
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                    ForEach(wordMenuItems, id: \.self) { tab in
                        Button {
                            selectedTab = tab
                            closeMenu()
                        } label: {
                            menuRowFace(tab: tab)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tab.title)
                    }
                    if !arcadeMenuItems.isEmpty {
                        MicroLabel(text: "Arcade //")
                            .padding(.horizontal, 14)
                            .padding(.top, 10)
                            .padding(.bottom, 6)
                        ForEach(arcadeMenuItems, id: \.self) { tab in
                            Button {
                                selectedTab = tab
                                closeMenu()
                            } label: {
                                menuRowFace(tab: tab)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tab.title)
                        }
                    }
                    MicroLabel(text: "Go To //")
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                    menuNavRow(.account)
                }
                .padding(.top, 6)
                .padding(.bottom, safeBottom + 8)
                .background(Color.black)
                .transition(.move(edge: .bottom))
            }
        }
        .allowsHitTesting(menuOpen)
    }

    /// A GO TO row (Home at the sheet's top, Account at its
    /// bottom): the same button + row face as a game row, for a
    /// fixed destination tab. A tap writes selectedTab and
    /// closes, exactly like a game row.
    private func menuNavRow(_ tab: Tab) -> some View {
        Button {
            selectedTab = tab
            closeMenu()
        } label: {
            menuRowFace(tab: tab)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
    }

    /// One menu row's face: icon + mono name, nothing else.
    /// The current game reads in the one red with a red marker
    /// square; the rest are white on black.
    private func menuRowFace(tab: Tab) -> some View {
        let isCurrent = tab == selectedTab
        return HStack(spacing: 12) {
            Image(systemName: tab.icon)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 24)
            Text(tab.monoTitle)
                .font(AppTheme.mono(14, weight: .bold))
                .tracking(1)
            Spacer(minLength: 0)
            if isCurrent {
                Rectangle()
                    .fill(AppTheme.red)
                    .frame(width: 8, height: 8)
            }
        }
        .foregroundStyle(isCurrent ? AppTheme.red : Color.white)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .contentShape(Rectangle())
    }
}

/// Reads the key window's safe-area insets straight from UIKit and
/// reports them whenever they change. A full-screen probe view's own
/// safe area IS the window's, and UIKit maintains it independently of
/// the SwiftUI layout above it — so this stays correct in the iOS 26
/// TabView, where a SwiftUI GeometryReader at the root can be handed
/// a zeroed top inset.
private struct WindowSafeAreaProbe: UIViewRepresentable {
    let onChange: (CGFloat, CGFloat) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onChange = onChange
        uiView.report()
    }

    final class ProbeView: UIView {
        var onChange: ((CGFloat, CGFloat) -> Void)?
        private var lastReported: (top: CGFloat, bottom: CGFloat)?

        func report() {
            let insets = window?.safeAreaInsets ?? safeAreaInsets
            // Report only real changes: this fires on every layout
            // pass (including keyboard show/hide), and an unchanged
            // report would still write @State in ContentView and
            // re-render the whole tab scaffold for nothing.
            if let last = lastReported, last.top == insets.top, last.bottom == insets.bottom {
                return
            }
            lastReported = (insets.top, insets.bottom)
            onChange?(insets.top, insets.bottom)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }
    }
}

/// ‹ Previous day · "Thursday, November 26, 2026" · Next day ›
/// Back reaches at most 5 days into the past (for everyone); next is
/// disabled on today (no future puzzles). The word "Today" appears
/// ONLY when the viewed date really is today; on past dates the
/// shortcut back is labelled "Back to today" instead.
///
/// Dot Matrix (2026-12-03): the pager is a slim DOTTED PILL,
/// centred at the very top of every game — chevrons in the one
/// red, the date semibold, TODAY as a tracked mono micro-label
/// under it. There is NO separate back button beside it (the
/// Build 511 glass pill rendered its previous-day chevron as a
/// stray circle at its left on device; the chevrons live INSIDE
/// this pill, and the hand-rolled dotted surface has no glass
/// chrome to break out).
///
/// RECURRENCE + THE REAL FIX (2026-12-04, user screenshot from
/// the Universes build): the stray circle CAME BACK — a dark
/// glass disc with a white chevron, floating at the pager's
/// left on game screens, sometimes. The dotted surface was
/// never the vector: the pill's three buttons were the last
/// buttons in the shell chrome still on the DEFAULT button
/// style (every other shell button — menu rows, MENU pill,
/// hub rows, switcher — is .plain), and on iOS 26 the default
/// style gives an image-only button a system glass platter
/// that can break out of its label and render as exactly that
/// detached circle. All three pager buttons are now pinned to
/// .buttonStyle(.plain): no platter exists, so no circle can
/// break out — the chevrons are bare red glyphs inside the
/// pill, by construction. Its TOP EDGE is unchanged (the layout
/// tests measure it against the safe area exactly as before);
/// only the clothes — and the width, fitted to the content —
/// changed.
struct DatePagerView: View {
    @Binding var selectedDate: Date

    private var isToday: Bool { GameCalendar.isToday(selectedDate) }
    private var canGoBack: Bool { GameCalendar.canGoBack(from: selectedDate) }

    var body: some View {
        HStack {
            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Button {
                    selectedDate = GameCalendar.adding(days: -1, to: selectedDate)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.red)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .disabled(!canGoBack)
                .opacity(canGoBack ? 1 : 0.3)
                .accessibilityLabel("Previous day")

                VStack(spacing: 1) {
                    // The full date NEVER truncates (user screenshot,
                    // 2026-12-02: "Wednesday, December…" on one line):
                    // it wraps to two lines and shrinks gracefully —
                    // fixedSize stops the HStack squeezing it into an
                    // ellipsis.
                    Text(GameCalendar.display(for: selectedDate))
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    if isToday {
                        Text("Today")
                            .font(AppTheme.mono(10, weight: .bold))
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(AppTheme.dimText)
                    } else {
                        Button("Back to today") {
                            selectedDate = GameCalendar.today
                        }
                        .buttonStyle(.plain)
                        .font(AppTheme.mono(11, weight: .bold))
                        .foregroundStyle(AppTheme.red)
                    }
                }
                .padding(.horizontal, 4)

                Button {
                    selectedDate = GameCalendar.adding(days: 1, to: selectedDate)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.red)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .disabled(isToday)
                .opacity(isToday ? 0.3 : 1)
                .accessibilityLabel("Next day")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .dottedSurface(cornerRadius: 999)

            Spacer(minLength: 0)
        }
        // Self-measurement for the layout tests (see LayoutMetrics):
        // report the pager's real global top edge on every layout.
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { LayoutMetrics.reportPager(minY: geo.frame(in: .global).minY) }
                    .onChange(of: geo.frame(in: .global)) { _, frame in
                        LayoutMetrics.reportPager(minY: frame.minY)
                    }
            }
        }
    }
}

/// The last-5-games countdown — the ONLY free-games text a game screen
/// ever shows. During the normal free period game screens show
/// nothing about the allowance at all; the full counter ("Free games
/// used: X of 20 · Y free games left") lives on the Account screen
/// only. Once 5 or fewer free games remain, this warning appears
/// under the pager on every game screen, driven by the same
/// PremiumAccess state the Account screen reads, so they never
/// disagree.
struct FreeGamesCountdownView: View {
    let freeGamesLeft: Int

    var body: some View {
        Text(freeGamesLeft == 1 ? "1 free game left" : "\(freeGamesLeft) free games left")
            .font(AppTheme.mono(11, weight: .bold))
            .foregroundStyle(AppTheme.red)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .dottedSurface(cornerRadius: 999)
            .frame(maxWidth: .infinity)
    }
}

/// Lock screen shown in place of a game board once the 20 free
/// games are used up and Pro isn't owned. THE model is one
/// fee: Pro is $2.99/year and unlocks every game (and the Pro
/// Hard variants) — there are no per-game premiums. The Buy
/// button runs the REAL StoreKit purchase through `ProStore`
/// (the price shown is the store's own localized price when
/// the product loads, the printed $2.99/year otherwise);
/// `onUnlocked` fires only once a verified entitlement lands.
struct ProLockView: View {
    let gameTitle: String
    let onUnlocked: () -> Void
    @ObservedObject private var store = ProStore.shared

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("\(gameTitle) is locked")
                .font(.title3.bold())
            Text("You've used your 20 free games. Pro unlocks every game — unlimited play.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("\(store.priceText) — one fee for everything.")
                .font(.headline)
            Button {
                Task {
                    await store.buy()
                    if store.isPro { onUnlocked() }
                }
            } label: {
                Text(store.isBusy ? "Working…" : "Go Pro — \(store.priceText)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
            .disabled(store.isBusy)
            if let note = store.note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text("Your progress and history are safe — they're waiting in the Account tab.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .sleekSurface(cornerRadius: 16)
    }
}

// MARK: - Onboarding (shown once)

/// The once-only gate for the first-run onboarding flow.
/// Persisted flag: "onboarding.completed.v1". UPGRADER RULE: an
/// install where ANY account namespace on this device already
/// holds recorded played dates is an existing player, not a new
/// one — the flag is set silently for them and the flow never
/// appears on update. The flow itself calls markCompleted() when
/// it finishes (including the guest skip path).
enum OnboardingGate {
    private static let flagKey = "onboarding.completed.v1"

    static var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: flagKey)
    }

    static func shouldShow() -> Bool {
        if hasCompleted { return false }
        if hasAnyPlayedDates() {
            markCompleted()
            return false
        }
        return true
    }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: flagKey)
    }

    /// Any account's played-dates pool ("acct.<id>.premium
    /// .playedDates", guest included) holding at least one date.
    private static func hasAnyPlayedDates() -> Bool {
        let defaults = UserDefaults.standard
        return defaults.dictionaryRepresentation().keys.contains { key in
            key.hasSuffix(".premium.playedDates")
                && !(defaults.string(forKey: key) ?? "").isEmpty
        }
    }
}

/// The first-open GAME SETUP gate for Home (the user's order,
/// 2026-12-04: Home is where a first-open user is asked to
/// enable the games they want to play; the separate onboarding
/// games-picker screen is gone). Per-account flag:
/// "acct.<account>.games.setupCompleted.v1".
///
/// CARRY-OVER (upgraders land on the doors, never in setup):
/// the flag is DERIVED for any account that pre-dates it —
/// an account whose enable flags were already written (the old
/// onboarding picker wrote one for every game it listed, and
/// the Account toggles write the same keys) or that already
/// holds recorded played dates is an existing player: the
/// derivation sets the flag silently and setup never shows.
/// Only an account with neither — a genuinely new player —
/// gets Home's setup mode, exactly once, until ALL SET.
enum GameSetupGate {
    private static func flagKey() -> String {
        "acct.\(AuthManager.currentStorageKey).games.setupCompleted.v1"
    }

    private static func enableKeyPrefix() -> String {
        "acct.\(AuthManager.currentStorageKey).games.enabled."
    }

    /// True when Home should render its SETUP mode for the
    /// current account. Deriving completion for an existing
    /// player sets the flag as a side effect (the same silent
    /// carry-over OnboardingGate performs for upgraders).
    static func shouldShowSetup() -> Bool {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: flagKey()) { return false }
        if hasStoredEnableFlags() || !PremiumAccess.playedDateKeys().isEmpty {
            markCompleted()
            return false
        }
        return true
    }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: flagKey())
    }

    /// Any stored enable flag for THIS account (the old picker
    /// and the Account toggles both write through GameAccess,
    /// whose keys share this prefix).
    private static func hasStoredEnableFlags() -> Bool {
        let prefix = enableKeyPrefix()
        return UserDefaults.standard.dictionaryRepresentation().keys
            .contains { $0.hasPrefix(prefix) }
    }
}

/// First-run onboarding — TWO screens, one question at a time,
/// in the suite's calm palette + glass, exactly as approved in
/// the wireframe (2026-12-02):
///   1. Welcome + name (empty name allowed).
///   2. Sign in with Apple (the live flow) with its two benefit
///      bullets, or "Skip for now" to continue as guest. There is
///      NO email field anywhere in this flow — email login was
///      removed from the design.
/// There is NO games picker here any more (the user's order,
/// 2026-12-04): finishing this flow hands straight over to
/// Home, which renders its first-open SETUP mode — the game
/// switches live there now (see GameSetupGate / HomeView).
/// Finishing saves the name and sets the gate, so the flow is
/// durable even if the app is closed right after.
struct OnboardingView: View {
    @EnvironmentObject private var auth: AuthManager
    let onFinish: () -> Void

    @State private var step = 0
    @State private var name = ""

    /// The Dot Matrix accent: the one red, shared with the app
    /// it leads into.
    private let accent = AppTheme.red

    var body: some View {
        VStack(spacing: 0) {
            dots
                .padding(.top, 10)
                .padding(.bottom, 18)

            switch step {
            case 0: welcomeScreen
            default: appleScreen
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AppBackdrop() }
        // Same dark design as the app it leads into (revamp).
        .preferredColorScheme(.dark)
    }

    // MARK: Chrome

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<2, id: \.self) { i in
                Capsule()
                    .fill(i == step ? accent : (i < step ? accent.opacity(0.45) : Color.secondary.opacity(0.3)))
                    .frame(width: i == step ? 20 : 7, height: 7)
            }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
        }
        .background(AppTheme.red)
        .foregroundStyle(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Screen 1 — welcome + name

    private var welcomeScreen: some View {
        VStack(spacing: 0) {
            // The identity mark + mono wordmark (Dot Matrix,
            // 2026-12-03) — the 👋 retired with the glass era.
            DotMatrixMark(size: 62)
                .padding(.top, 18)
                .padding(.bottom, 10)
            Text("DAILY GAMES")
                .font(AppTheme.mono(13, weight: .bold))
                .tracking(3)
                .foregroundStyle(AppTheme.dimText)
                .padding(.bottom, 10)
            Text("Hey, welcome to Daily Games!")
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text("A few quick questions before you jump in — takes about 20 seconds.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)

            Text("What is your name?")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 26)
                .padding(.bottom, 8)
            TextField("Your name", text: $name)
                .font(.title3)
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                )

            Spacer(minLength: 20)
            primaryButton("Let's go") { step = 1 }
        }
    }

    // MARK: Screen 2 — Sign in with Apple

    private var appleScreen: some View {
        VStack(spacing: 0) {
            Text(greeting)
                .font(.title2.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Sign in so your games follow you — or keep playing as a guest; you can sign in anytime from the Account tab.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                .padding(.bottom, 20)

            if auth.isSignedIn {
                Label("You're signed in with Apple", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color(red: 0.45, green: 0.62, blue: 0.47))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 16)
                primaryButton("Continue") { finish() }
            } else {
                SignInWithAppleButton(.signIn) { request in
                    request.requestedScopes = [.fullName, .email]
                } onCompletion: { result in
                    handleApple(result)
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 14) {
                benefitRow(icon: "📚", title: "Keep your history",
                           text: "Every score, streak and played day is saved to your account — never lost.")
                benefitRow(icon: "👥", title: "Share with other players",
                           text: "Send your daily results to friends and compare how everyone did.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 22)

            Spacer(minLength: 20)

            if !auth.isSignedIn {
                Button("Skip for now") { finish() }
                    .font(.headline)
                    .foregroundStyle(accent)
            }
        }
    }

    private var greeting: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Hello, nice to meet you." : "Hello, \(trimmed) — nice to meet you."
    }

    private func benefitRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text(icon).font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.bold())
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The existing live Apple flow (same credential handling as
    /// the Account tab): success signs in and finishes the flow
    /// (Home's setup mode is next); failure or cancellation stays
    /// on this screen, where the skip path remains available.
    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        guard case .success(let authorization) = result,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        else { return }
        var appleName: String?
        if let fullName = credential.fullName {
            let formatted = PersonNameComponentsFormatter().string(from: fullName)
            if !formatted.isEmpty { appleName = formatted }
        }
        auth.signInWithApple(userId: credential.user, name: appleName, email: credential.email)
        finish()
    }

    // MARK: Finish

    /// Saves the typed name as the active account's display
    /// name, sets the once-only gate, and hands over to the app.
    /// The game picks are NOT made here any more: ContentView is
    /// created fresh after this (the app root swaps to it), and
    /// Home renders its first-open SETUP mode for the account —
    /// that is where the enable choices (and the reminders
    /// permission prime that rides on them) now live.
    private func finish() {
        auth.setDisplayName(name)
        OnboardingGate.markCompleted()
        ReminderScheduler.sync()
        onFinish()
    }
}

// MARK: - Universes: Home + hubs (2026-12-04)

/// Done-state for one game tab on a date — the same per-game
/// progress stores the reminders and the widget already read,
/// so Home, the hubs and the notifications can never disagree
/// about what "done today" means.
private func universeGameDone(_ tab: ContentView.Tab, on date: Date) -> Bool {
    switch tab {
    case .wordTrio: return ReminderCompletion.isWordTrioFinished(on: date)
    case .groupFour: return ReminderCompletion.isGroupFourFinished(on: date)
    case .draftFive: return DraftFiveProgress.load(date: date).finished
    case .rareSix: return RareSixProgress.load(date: date).finished
    case .rareSeven: return SevenSkiesProgress.hasRecordedFlight(date: date)
    case .rooftopRunner: return RooftopRunnerProgress.hasRecordedRun(date: date)
    case .stackTower: return StackTowerProgress.hasRecordedRun(date: date)
    case .home, .wordHub, .arcadeHub, .account: return false
    }
}

/// The universe switcher pill (hub chrome): a segmented
/// WORD GAMES | ARCADE control — the current universe filled
/// in the one red, the other quiet; tapping it jumps universes.
private struct UniverseSwitcher: View {
    let current: ContentView.Tab   // .wordHub or .arcadeHub
    let go: (ContentView.Tab) -> Void

    var body: some View {
        HStack(spacing: 6) {
            segment("WORD GAMES", tab: .wordHub)
            segment("ARCADE", tab: .arcadeHub)
        }
        .padding(4)
        .background(AppTheme.panel, in: Capsule())
        .overlay(Capsule().strokeBorder(AppTheme.hairline, lineWidth: 1))
    }

    private func segment(_ title: String, tab: ContentView.Tab) -> some View {
        let isOn = tab == current
        return Button { go(tab) } label: {
            Text(title)
                .font(AppTheme.mono(11, weight: .bold))
                .tracking(2)
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(isOn ? AppTheme.red : Color.clear, in: Capsule())
                .shadow(color: isOn ? AppTheme.redGlow : .clear, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .opacity(isOn ? 1 : 0.55)
        .accessibilityLabel(title)
    }
}

/// One hub game row (sleek finish): name + blurb on the left,
/// the state on the right — DONE ✓ in green or PLAY in grey
/// for word games; BEST <score> for arcade games.
private struct HubGameRow: View {
    let title: String
    let blurb: String
    let stateText: String
    let done: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(blurb)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 0)
                Text(stateText)
                    .font(AppTheme.mono(10.5, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(done ? AppTheme.green : AppTheme.dimText)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .sleekSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// HOME (new root, Universes 2026-12-04): the shared date
/// pager on top, the DAILY GAMES mark, then the two universe
/// doors with their live status — WORD GAMES (with "N of M
/// done today") and ARCADE (with its live games count) — each
/// with its ENTER. The bottom bar names this tab HOME.
///
/// FIRST-OPEN SETUP MODE (the user's order, 2026-12-04): for
/// an account that has never made its game-enable choices,
/// Home renders SETUP instead of the doors — "ENABLE THE
/// GAMES YOU WANT TO PLAY", the switches grouped by universe
/// (built from the OptionalGame registry, never a hardcoded
/// list), and ALL SET, which writes the picks to the same
/// GameAccess store the Account toggles use and flips Home
/// to the doors for good. GameSetupGate decides who sees it;
/// existing players are carried over silently and never do.
struct HomeView: View {
    @Binding var selectedDate: Date
    @ObservedObject var gamePrefs: GamePreferences
    let go: (ContentView.Tab) -> Void

    /// Setup-mode state: `needsSetup` is evaluated once per
    /// Home lifetime (Home is re-created per account via the
    /// scaffold's .id, so a new account re-evaluates), and the
    /// picks are LOCAL until ALL SET — the same contract the
    /// old onboarding picker had (Continue wrote the store).
    @State private var needsSetup: Bool
    @State private var picks: [OptionalGame: Bool]

    init(selectedDate: Binding<Date>, gamePrefs: GamePreferences,
         go: @escaping (ContentView.Tab) -> Void) {
        _selectedDate = selectedDate
        _gamePrefs = ObservedObject(wrappedValue: gamePrefs)
        self.go = go
        _needsSetup = State(initialValue: GameSetupGate.shouldShowSetup())
        var initialPicks: [OptionalGame: Bool] = [:]
        for game in OptionalGame.allCases where game.appearsOnEnableSurfaces {
            initialPicks[game] = GameAccess.isEnabled(game)
        }
        _picks = State(initialValue: initialPicks)
    }

    private var wordTabs: [ContentView.Tab] {
        var tabs: [ContentView.Tab] = []
        tabs.append(.wordTrio)
        if gamePrefs.isEnabled(.groupFour) { tabs.append(.groupFour) }
        if gamePrefs.isEnabled(.draftFive) { tabs.append(.draftFive) }
        if gamePrefs.isEnabled(.rareSix) { tabs.append(.rareSix) }
        return tabs
    }

    private var arcadeTabs: [ContentView.Tab] {
        var tabs: [ContentView.Tab] = []
        if gamePrefs.isEnabled(.rareSeven) { tabs.append(.rareSeven) }
        if gamePrefs.isEnabled(.rooftopRunner) { tabs.append(.rooftopRunner) }
        if gamePrefs.isEnabled(.stackTower) { tabs.append(.stackTower) }
        return tabs
    }

    var body: some View {
        if needsSetup {
            setupBody
        } else {
            doorsBody
        }
    }

    private var doorsBody: some View {
        VStack(spacing: 0) {
            DatePagerView(selectedDate: $selectedDate)

            DotMatrixMark(size: 52)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
            Text("DAILY GAMES")
                .font(AppTheme.mono(17, weight: .bold))
                .tracking(3)
                .padding(.top, 8)
            Text("PICK YOUR UNIVERSE")
                .font(AppTheme.mono(10))
                .tracking(2.5)
                .foregroundStyle(AppTheme.dimText)
                .padding(.top, 4)
                .padding(.bottom, 14)

            wordDoor
            arcadeDoor

            Spacer(minLength: 12)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Setup mode (first open)

    /// One setup row: an optional game from the registry, or
    /// Daily Word — the always-on core game, which is not an
    /// OptionalGame and is slotted in by hand at its canonical
    /// position (see wordSetupRows).
    private enum SetupRow: Identifiable {
        case dailyWord
        case game(OptionalGame)

        var id: String {
            switch self {
            case .dailyWord: return "dailyWord"
            case .game(let game): return game.rawValue
            }
        }
    }

    /// The WORD GAMES group, built from the registry: every
    /// listed word game in registry order, with Daily Word
    /// (canonical #3) inserted immediately before the first
    /// listed post-Trio game — i.e. before In Common (#4);
    /// slots 1 and 2 (Odd One, Twin Two) were removed
    /// 2026-12-04 and their tombstones never pass the
    /// appearsOnEnableSurfaces filter — exactly where Account's
    /// Games card puts it.
    private var wordSetupRows: [SetupRow] {
        var rows: [SetupRow] = []
        var dailyWordPlaced = false
        for game in OptionalGame.allCases
        where game.universe == .word && game.appearsOnEnableSurfaces {
            if !dailyWordPlaced {
                rows.append(.dailyWord)
                dailyWordPlaced = true
            }
            rows.append(.game(game))
        }
        if !dailyWordPlaced { rows.append(.dailyWord) }
        return rows
    }

    /// The ARCADE group, straight from the registry.
    private var arcadeSetupRows: [SetupRow] {
        OptionalGame.allCases
            .filter { $0.universe == .arcade && $0.appearsOnEnableSurfaces }
            .map { .game($0) }
    }

    private var setupBody: some View {
        VStack(spacing: 0) {
            DatePagerView(selectedDate: $selectedDate)

            DotMatrixMark(size: 52)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
            Text("DAILY GAMES")
                .font(AppTheme.mono(17, weight: .bold))
                .tracking(3)
                .padding(.top, 8)
            Text("ENABLE THE GAMES YOU WANT TO PLAY")
                .font(AppTheme.mono(10))
                .tracking(2.5)
                .foregroundStyle(AppTheme.dimText)
                .padding(.top, 4)
            Text("A game that's on also gets its daily reminders (9 AM · 1 PM · 7 PM). Change them anytime in Account.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    MicroLabel(text: "Word Games //")
                        .padding(.top, 2)
                    ForEach(wordSetupRows) { row in
                        setupRowView(row)
                    }
                    MicroLabel(text: "Arcade //")
                        .padding(.top, 10)
                    ForEach(arcadeSetupRows) { row in
                        setupRowView(row)
                    }
                }
            }

            Button { finishSetup() } label: {
                Text("ALL SET")
                    .font(AppTheme.mono(11, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.red, in: Capsule())
                    .shadow(color: AppTheme.redGlow, radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            .accessibilityLabel("All set")
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            // Re-derive on every appearance while in setup: if
            // the account made its choices another way in the
            // meantime (an Account toggle, a first recorded
            // game), the gate now reads completed and the doors
            // take over — setup never traps a decided account.
            if needsSetup {
                needsSetup = GameSetupGate.shouldShowSetup()
            }
        }
    }

    @ViewBuilder
    private func setupRowView(_ row: SetupRow) -> some View {
        switch row {
        case .dailyWord:
            setupRow(title: "Daily Word",
                     summary: "Always playable — reminders included.",
                     on: true, locked: true) { }
        case .game(let game):
            let on = picks[game] ?? game.defaultEnabled
            setupRow(title: game.title, summary: game.summary,
                     on: on, locked: false) {
                picks[game] = !on
            }
        }
    }

    /// One setup switch row — the Account switch's face and
    /// semantics (filled green circle with a tick when ON,
    /// hollow when OFF; on also means its reminders are on),
    /// with the whole row as the tap target. Daily Word's is
    /// locked on: it can never be turned off.
    private func setupRow(title: String, summary: String, on: Bool,
                          locked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle()
                        .fill(on ? AppTheme.green : Color.clear)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Circle().stroke(on ? AppTheme.green : Color.secondary, lineWidth: 2)
                        )
                    if on {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }
            }
            .padding(12)
            .sleekSurface(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
        .disabled(locked)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
    }

    /// ALL SET: the picks become the account's game-enable
    /// settings (the same GameAccess store the Account toggles
    /// write), the scaffold's preferences reload, and the
    /// setup gate is set — Home shows the doors from now on.
    ///
    /// Enabling a game opts into the game AND its daily
    /// reminders together (the reminders merge — there is no
    /// separate reminders switch anywhere), so ALL SET with at
    /// least one optional game on is a permission-prime
    /// moment: permission is requested here, and the scheduler
    /// syncs with the final picks once the user answers. With
    /// every optional game off, no request happens — it waits
    /// for the first in-app toggle-on, as before.
    private func finishSetup() {
        for game in OptionalGame.allCases where game.appearsOnEnableSurfaces {
            GameAccess.setEnabled(game, picks[game] ?? game.defaultEnabled)
        }
        gamePrefs.reload()
        GameSetupGate.markCompleted()
        if picks.values.contains(true) {
            ReminderScheduler.requestPermissionThenSync()
        } else {
            ReminderScheduler.sync()
        }
        needsSetup = false
    }

    private var wordDoor: some View {
        let done = wordTabs.filter { universeGameDone($0, on: selectedDate) }.count
        return door(
            title: Text("WORD ") + Text("GAMES").foregroundColor(AppTheme.red),
            blurb: "The daily word puzzles. One set a day, every day.",
            gamesList: "DAILY WORD · IN COMMON\nDRAFT FIVE · RARE SIX",
            tag: "\(done) OF \(wordTabs.count) DONE TODAY",
            tagRed: false,
            tab: .wordHub)
    }

    private var arcadeDoor: some View {
        door(
            title: Text("ARCADE"),
            blurb: "Fast hands, high scores. Play any time, chase the board.",
            gamesList: "SEVEN SKIES · ROOFTOP RUNNER\nSTACK TOWER",
            tag: arcadeTabs.isEmpty ? "ALL OFF — TURN ON IN ACCOUNT" : "\(arcadeTabs.count) GAME\(arcadeTabs.count == 1 ? "" : "S") LIVE",
            tagRed: true,
            tab: .arcadeHub)
    }

    private func door(title: Text, blurb: String, gamesList: String, tag: String,
                      tagRed: Bool, tab: ContentView.Tab) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title
                .font(.system(size: 17, weight: .bold))
                .tracking(1.5)
            Text(blurb)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .padding(.top, 5)
            Text(gamesList)
                .font(AppTheme.mono(10.5))
                .tracking(1.2)
                .lineSpacing(5)
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.top, 9)
            Text(tag)
                .font(AppTheme.mono(9.5, weight: .bold))
                .tracking(2)
                .foregroundStyle(tagRed ? AppTheme.red : AppTheme.dimText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .overlay(
                    Capsule().strokeBorder(tagRed ? AppTheme.red.opacity(0.6) : AppTheme.dotted,
                                           style: AppTheme.dottedStroke)
                )
                .padding(.top, 11)
            // ONE enter-button design for both doors (the
            // user's order, 2026-12-04): the Arcade door's —
            // red mono label on a faint red tint, red outline,
            // no fill, no glow. (Word Games previously used a
            // filled-red variant; it now matches Arcade exactly.
            // Both doors keep their own "ENTER" label.)
            Button { go(tab) } label: {
                Text("ENTER")
                    .font(AppTheme.mono(11, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(AppTheme.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.red.opacity(0.08), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(AppTheme.red.opacity(0.65), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            .accessibilityLabel("Enter \(tab.title)")
        }
        .padding(15)
        .sleekSurface(cornerRadius: 20)
        .padding(.bottom, 12)
    }
}

/// The WORD GAMES hub: universe switcher on top, then the
/// enabled word games as rows with done/play state for the
/// shared date. Disabled games simply aren't listed (the rule
/// every nav surface follows).
struct WordGamesHubView: View {
    @Binding var selectedDate: Date
    @ObservedObject var gamePrefs: GamePreferences
    let go: (ContentView.Tab) -> Void

    private struct RowSpec {
        let tab: ContentView.Tab
        let game: OptionalGame?
        let blurb: String
    }

    private var rows: [RowSpec] {
        var specs: [RowSpec] = []
        specs.append(RowSpec(tab: .wordTrio, game: nil, blurb: "Today's word, three levels"))
        if gamePrefs.isEnabled(.groupFour) {
            specs.append(RowSpec(tab: .groupFour, game: .groupFour, blurb: "Sort the sixteen words"))
        }
        if gamePrefs.isEnabled(.draftFive) {
            specs.append(RowSpec(tab: .draftFive, game: .draftFive, blurb: "Draft against the House"))
        }
        if gamePrefs.isEnabled(.rareSix) {
            specs.append(RowSpec(tab: .rareSix, game: .rareSix, blurb: "Rare answers pay more"))
        }
        return specs
    }

    var body: some View {
        VStack(spacing: 0) {
            DatePagerView(selectedDate: $selectedDate)
            MicroLabel(text: "Universe //")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
                .padding(.bottom, 8)
            UniverseSwitcher(current: .wordHub, go: go)
                .padding(.bottom, 12)
            ForEach(rows, id: \.tab) { spec in
                let done = universeGameDone(spec.tab, on: selectedDate)
                HubGameRow(title: spec.tab.title, blurb: spec.blurb,
                           stateText: done ? "DONE ✓" : "PLAY", done: done) {
                    go(spec.tab)
                }
                .padding(.bottom, 9)
            }
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The ARCADE hub: universe switcher on top, Seven Skies as
/// the hero card (best / today's recorded flight + TAKE OFF),
/// then Rooftop Runner and Stack Tower rows with their bests.
struct ArcadeHubView: View {
    @Binding var selectedDate: Date
    @ObservedObject var gamePrefs: GamePreferences
    let go: (ContentView.Tab) -> Void

    var body: some View {
        VStack(spacing: 0) {
            DatePagerView(selectedDate: $selectedDate)
            MicroLabel(text: "Universe //")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
                .padding(.bottom, 8)
            UniverseSwitcher(current: .arcadeHub, go: go)
                .padding(.bottom, 12)

            if gamePrefs.isEnabled(.rareSeven) {
                skiesHero.padding(.bottom, 12)
            }
            if gamePrefs.isEnabled(.rooftopRunner) {
                HubGameRow(title: "Rooftop Runner", blurb: "Run, jump, grab the red dots",
                           stateText: bestText(RooftopRunnerProgress.personalBest()),
                           done: false) { go(.rooftopRunner) }
                    .padding(.bottom, 9)
            }
            if gamePrefs.isEnabled(.stackTower) {
                HubGameRow(title: "Stack Tower", blurb: "One tap. Don't miss the tower",
                           stateText: bestText(StackTowerProgress.personalBest()),
                           done: false) { go(.stackTower) }
                    .padding(.bottom, 9)
            }
            if !gamePrefs.isEnabled(.rareSeven), !gamePrefs.isEnabled(.rooftopRunner),
               !gamePrefs.isEnabled(.stackTower) {
                Text("No arcade games are on. Turn one on in Account — it takes one tap.")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .padding(15)
                    .sleekSurface(cornerRadius: 16)
                    .padding(.bottom, 12)
            }

            Spacer(minLength: 12)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func bestText(_ best: Int) -> String {
        best > 0 ? "BEST \(best)" : "PLAY"
    }

    private var skiesHero: some View {
        let best = SevenSkiesProgress.personalBest()
        let recorded = SevenSkiesProgress.load(date: selectedDate)
        let todayTotal = recorded.map {
            $0.total(schedule: SevenSkiesGenerator.schedule(for: selectedDate))
        }
        return VStack(alignment: .leading, spacing: 0) {
            Text("· ✦ · \(Text("✈").foregroundColor(AppTheme.red)) · ✦ ·")
                .font(.system(size: 14))
                .tracking(6)
                .foregroundStyle(AppTheme.dimText)
                .frame(maxWidth: .infinity)
            Text("SEVEN SKIES")
                .font(.system(size: 17, weight: .bold))
                .tracking(1.5)
                .padding(.top, 8)
            Text("Sixty seconds in the night sky. Catch the rare clouds, dodge the storms.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .padding(.top, 5)
            Text(todayTotal != nil ? "BEST: \(best) · TODAY: \(todayTotal!)" : (best > 0 ? "BEST: \(best)" : "NOT FLOWN YET"))
                .font(AppTheme.mono(9.5, weight: .bold))
                .tracking(2)
                .foregroundStyle(AppTheme.dimText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .overlay(
                    Capsule().strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                )
                .padding(.top, 11)
            Button { go(.rareSeven) } label: {
                Text("TAKE OFF")
                    .font(AppTheme.mono(11, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.red, in: Capsule())
                    .shadow(color: AppTheme.redGlow, radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            .accessibilityLabel("Play Seven Skies")
        }
        .padding(15)
        .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(AppTheme.red.opacity(0.5), lineWidth: 1)
        )
    }
}
