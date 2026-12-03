import SwiftUI
import AuthenticationServices

/// Word Games root: seven games in one app — Odd One, Twin Two,
/// Word Trio, Group Four, Draft Five, Rare Six, Seven Skies (the
/// numeric order, 1-7) — plus Account. Each game screen carries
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
/// Navigation (user-approved fan, 2026-12-02): the classic tab
/// pill is retired and the CoD wheel strip with it. The only
/// navigation is a single round MENU button, bottom-centre, in
/// the layout under the TabView; tapping it blooms the enabled
/// games + Account as icon+name circles on a wide arc around
/// the button (see fanSpots / FanItemView below). Because the
/// closed nav is one small in-layout bar, game content —
/// keyboards included — always ends above it by construction.
///
/// Modern revamp (user-approved, 2026-12-03): the closed bar is
/// now a FLOATING GLASS DOCK (see menuBar) — the MENU orb sits
/// at its centre wearing the accent gradient, flanked LEFT by a
/// chip naming the current game and RIGHT by a chip naming the
/// next enabled game (tap = go there; 1–7 order, wrapping). The
/// fan's mechanics, geometry and spacing guarantees are exactly
/// as approved in 2026-12-02; only its surfaces restyled.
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
/// safe-area top in every game (see SaySplitTests).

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

    static func reset() {
        pagerMinY = nil
        pagerSamples = 0
        keyboardFrame = nil
        keyboardLetterHeight = nil
        keyboardSamples = 0
    }

    static func reportPager(minY: CGFloat) {
        pagerMinY = minY
        pagerSamples += 1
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
    private enum Tab: Hashable {
        case wordTrio, groupFour, draftFive, rareSix, rareSeven, oddOne, twinTwo, account

        var title: String {
            switch self {
            case .wordTrio: return "Word Trio"
            case .groupFour: return "Group Four"
            case .draftFive: return "Draft Five"
            case .rareSix: return "Rare Six"
            case .rareSeven: return "Seven Skies"
            case .oddOne: return "Odd One"
            case .twinTwo: return "Twin Two"
            case .account: return "Account"
            }
        }

        var icon: String {
            switch self {
            case .wordTrio: return "square.grid.3x3.fill"
            case .groupFour: return "square.grid.2x2.fill"
            case .draftFive: return "list.number"
            case .rareSix: return "text.badge.star"
            case .rareSeven: return "airplane"
            case .oddOne: return "eye.fill"
            case .twinTwo: return "person.2.fill"
            case .account: return "person.circle"
            }
        }
    }

    @EnvironmentObject private var auth: AuthManager
    @StateObject private var gamePrefs = GamePreferences()
    @State private var selectedTab: Tab = .wordTrio
    @State private var selectedDate: Date = GameCalendar.today
    @State private var windowTopInset: CGFloat = 0
    @State private var windowBottomInset: CGFloat = 0
    /// The fan menu: closed by default (one round MENU button in
    /// the bar under the TabView); true while the arc of game
    /// circles is open. There is deliberately NO other nav state
    /// — no strip offset, no centred slot: selection is only ever
    /// `selectedTab`, written by a circle tap or a deep link.
    @State private var menuOpen = false

    /// The navigation items in order: Word Trio, the enabled
    /// optional games, Account LAST. A disabled game appears in
    /// neither nav mode (the same rule the tabs always had).
    private var navItems: [Tab] {
        // Numeric order (the user's rule, 2026-12-03): Odd One 1,
        // Twin Two 2, Word Trio 3, Group Four 4, Draft Five 5,
        // Rare Six 6, Seven Skies 7 — Account last, as always.
        var items: [Tab] = []
        if gamePrefs.isEnabled(.oddOne) { items.append(.oddOne) }
        if gamePrefs.isEnabled(.twinTwo) { items.append(.twinTwo) }
        items.append(.wordTrio)
        if gamePrefs.isEnabled(.groupFour) { items.append(.groupFour) }
        if gamePrefs.isEnabled(.draftFive) { items.append(.draftFive) }
        if gamePrefs.isEnabled(.rareSix) { items.append(.rareSix) }
        if gamePrefs.isEnabled(.rareSeven) { items.append(.rareSeven) }
        items.append(.account)
        return items
    }

    /// Maps a tab to its optional game, for the selection guard.
    private func optionalGame(for tab: Tab) -> OptionalGame? {
        switch tab {
        case .groupFour: return .groupFour
        case .draftFive: return .draftFive
        case .rareSix: return .rareSix
        case .rareSeven: return .rareSeven
        case .oddOne: return .oddOne
        case .twinTwo: return .twinTwo
        case .wordTrio, .account: return nil
        }
    }

    /// Widget deep links land on the matching game's tab. A link
    /// to a DISABLED game lands on Profile instead — that's where
    /// the game list lives, so the user can switch it on. Unknown
    /// links land on Word Trio.
    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "wordgames" else { return }
        if url.host == "home" {
            selectedTab = .wordTrio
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
        case "oddOne":
            selectedTab = gamePrefs.isEnabled(.oddOne) ? .oddOne : .account
        case "twinTwo":
            selectedTab = gamePrefs.isEnabled(.twinTwo) ? .twinTwo : .account
        default:
            selectedTab = .account
        }
    }

    private func guardSelectedTab() {
        if let game = optionalGame(for: selectedTab), !gamePrefs.isEnabled(game) {
            selectedTab = .wordTrio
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
            // The open fan DOES overlay, but only while open, and
            // it is a deliberate full-screen menu, not chrome.
            ZStack {
            VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                WordleView(selectedDate: $selectedDate)
                    .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                   bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                    .tag(Tab.wordTrio)
                    .tabItem { Label("Word Trio", systemImage: "square.grid.3x3.fill") }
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
                        .tabItem { Label("Group Four", systemImage: "square.grid.2x2.fill") }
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
                                   bottomInset: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom) + 68)
                        .ignoresSafeArea(edges: [.top, .bottom])
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.rareSeven)
                        .tabItem { Label("Seven Skies", systemImage: "airplane") }
                }
                if gamePrefs.isEnabled(.oddOne) {
                    OddOneView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.oddOne)
                        .tabItem { Label("Odd One", systemImage: "eye.fill") }
                }
                if gamePrefs.isEnabled(.twinTwo) {
                    TwinTwoView(selectedDate: $selectedDate)
                        .gameTabChrome(top: resolvedTopInset(geometryTop: proxy.safeAreaInsets.top),
                                       bottom: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(.hidden, for: .tabBar)
                        .tag(Tab.twinTwo)
                        .tabItem { Label("Twin Two", systemImage: "person.2.fill") }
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
            // However the selection changes (fan tap, deep link,
            // the disabled guard), an open fan closes over the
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

            fanOverlay(size: proxy.size,
                       safeBottom: max(proxy.safeAreaInsets.bottom, windowBottomInset))
            }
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

    // MARK: - Fan menu (the only navigation)

    private func openMenu() {
        withAnimation(.easeOut(duration: 0.32)) { menuOpen = true }
    }

    private func closeMenu() {
        withAnimation(.easeIn(duration: 0.26)) { menuOpen = false }
    }

    /// The closed state (modern revamp, user-approved
    /// 2026-12-03): a FLOATING GLASS DOCK — a rounded bar inset
    /// from the screen edges with a soft shadow — in the bottom
    /// nav slot. It is STILL a layout participant under the
    /// TabView, never an overlay, so game content (keyboards
    /// included) always ends above it by construction. LEFT chip
    /// = the game you're on; CENTRE = the gradient MENU orb
    /// (opens the fan, mechanics unchanged); RIGHT chip = the
    /// next enabled game in the 1–7 order — tap it and you're
    /// there.
    private func menuBar(safeBottom: CGFloat) -> some View {
        ZStack {
            HStack(spacing: 8) {
                dockChipFace(tab: selectedTab, isCurrent: true)
                    .accessibilityLabel("Current game: \(selectedTab.title)")
                Spacer(minLength: 0)
                Button { selectedTab = nextGameTab } label: {
                    dockChipFace(tab: nextGameTab, isCurrent: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next game: \(nextGameTab.title)")
            }
            Button { openMenu() } label: { menuButtonFace }
                .buttonStyle(.plain)
                .accessibilityLabel("Menu")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 999, style: .continuous)
                .fill(Color(red: 0.086, green: 0.102, blue: 0.125).opacity(0.88))
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: 999, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 999, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, safeBottom + 4)
    }

    /// One dock chip's face: the game's icon + name in a glass
    /// capsule — the current game wears the lighter glass
    /// (white 9%), the next game the quieter 5% with an accent
    /// chevron naming where the tap leads.
    private func dockChipFace(tab: Tab, isCurrent: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: tab.icon)
                .font(.system(size: 13, weight: .semibold))
            Text(tab.title)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if !isCurrent {
                Text("›")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(AppTheme.accentLight)
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color.white.opacity(isCurrent ? 0.09 : 0.05), in: Capsule())
    }

    /// The enabled games in nav order (navItems minus Account):
    /// the dock next-chip's cycle.
    private var gameTabsInOrder: [Tab] {
        navItems.filter { $0 != .account }
    }

    /// The next game after the current tab in the canonical 1–7
    /// order, wrapping from the last game back to the first. On
    /// Account (not a game) the next game is the first enabled
    /// one. Word Trio is always enabled, so the cycle is never
    /// empty.
    private var nextGameTab: Tab {
        let games = gameTabsInOrder
        guard let index = games.firstIndex(of: selectedTab) else {
            return games.first ?? .wordTrio
        }
        return games[(index + 1) % games.count]
    }

    /// The gradient MENU orb, shared by the closed dock's centre
    /// button and the open fan's hub (tapping it there closes
    /// the fan).
    private var menuButtonFace: some View {
        ZStack {
            Circle()
                .fill(AppTheme.accentGradient)
                .frame(width: 52, height: 52)
                .shadow(color: AppTheme.accentDeep.opacity(0.45), radius: 10, y: 4)
            VStack(spacing: 1) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text("MENU")
                    .font(.system(size: 8, weight: .heavy))
            }
            .foregroundStyle(Color.white)
        }
    }

    /// One fan item's resting place on the arc.
    private struct FanSpot {
        let angle: Double    // degrees: -171 far left ... -8 far right; -90 is straight up
        let radius: CGFloat
    }

    /// The arc layout, computed from the item COUNT so the
    /// spacing guarantees hold at any count (user-approved spec,
    /// 2026-12-02): a wide, tall arc (spread ≈ -171°...-8°),
    /// circles ~46pt with a name chip under each, ≥ ≈85pt
    /// centre-to-centre between neighbours, a slight alternating
    /// radius stagger as insurance, never overlapping and never
    /// clipping the screen edges — the radius is fitted to the
    /// available width, and if the full spread would crowd the
    /// neighbours at that radius the step widens (up to a cap)
    /// rather than the circles closing up.
    private func fanSpots(count: Int, width: CGFloat) -> [FanSpot] {
        guard count > 1 else { return [FanSpot(angle: -90, radius: 150)] }
        // The end circles sit at |cos 171°| ≈ 0.988 of the radius
        // from centre; reserve 36pt beyond them for the circle +
        // name chip so nothing clips the edge.
        let radius = min(185, max(110, (width / 2 - 36) / 0.988))
        let fullStep = 163.0 / Double(count - 1)
        let minStep = 2 * asin(min(1.0, 85.0 / (2 * Double(radius)))) * 180 / Double.pi
        let step = min(max(fullStep, minStep), 200.0 / Double(count - 1))
        return (0..<count).map { i in
            FanSpot(angle: -89.5 + (Double(i) - Double(count - 1) / 2) * step,
                    radius: radius * (i % 2 == 0 ? 1.0 : 0.86))
        }
    }

    /// The open fan: a dimming scrim (a tap anywhere outside the
    /// circles closes it with no change) and the game circles
    /// blooming around the hub. The items are ALWAYS mounted —
    /// parked invisibly at the hub while closed — so opening and
    /// closing animate the same views along the same arc (the
    /// sweep in, reversed out), never a pop.
    private func fanOverlay(size: CGSize, safeBottom: CGFloat) -> some View {
        // The hub sits exactly on the dock's MENU orb: its centre
        // is the bar's bottom padding (safeBottom + 4) + the
        // dock's vertical padding (6) + the orb's radius (26)
        // above the screen's bottom edge.
        let hub = CGPoint(x: size.width / 2, y: size.height - (safeBottom + 36))
        let spots = fanSpots(count: navItems.count, width: size.width)
        return ZStack {
            Color.black.opacity(menuOpen ? 0.32 : 0)
                .ignoresSafeArea()
                .onTapGesture { closeMenu() }

            // The hub in the open fan: tapping it closes.
            Button { closeMenu() } label: { menuButtonFace }
                .buttonStyle(.plain)
                .position(x: hub.x, y: hub.y)
                .opacity(menuOpen ? 1 : 0)
                .accessibilityLabel("Close menu")

            ForEach(Array(navItems.enumerated()), id: \.element) { index, tab in
                fanItem(tab, spot: spots[index], hub: hub)
                    .animation(.easeOut(duration: 0.36)
                        .delay(fanDelay(index: index)), value: menuOpen)
            }
        }
        .allowsHitTesting(menuOpen)
    }

    /// The ~30ms per-item stagger: in item order on the way out,
    /// reversed on the way back in — closing retraces the sweep.
    private func fanDelay(index: Int) -> Double {
        if menuOpen { return Double(index) * 0.03 }
        return Double(max(0, navItems.count - 1 - index)) * 0.03
    }

    private func fanItem(_ tab: Tab, spot: FanSpot, hub: CGPoint) -> some View {
        FanItemView(title: tab.title,
                    icon: tab.icon,
                    selected: tab == selectedTab,
                    hub: hub,
                    angle: spot.angle,
                    radius: spot.radius,
                    progress: menuOpen ? 1 : 0) {
            selectedTab = tab
            closeMenu()
        }
    }
}

/// One circle of the fan: an icon in a ~46pt circle with the
/// game's name as a small chip underneath. Its position is a
/// POLAR interpolation from the hub — the angle sweeps from
/// straight up (-90°) to the item's resting angle while the
/// radius grows 0 → resting radius — so the item glides up from
/// the MENU button and sweeps along the arc into place: a
/// curved path, never a straight-line flight or a pop. The
/// parent drives `progress` 0↔1 with an ease-out and a ~30ms
/// stagger; closing runs the same interpolation backwards. The
/// current game is accent-filled; tapping a circle writes the
/// same `selectedTab` a tab tap used to write and closes the
/// fan.
private struct FanItemView: View, Animatable {
    let title: String
    let icon: String
    let selected: Bool
    let hub: CGPoint
    let angle: Double
    let radius: CGFloat
    var progress: CGFloat
    let action: () -> Void

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// The circle's centre for the current progress.
    private var centre: CGPoint {
        let p = Double(progress)
        let theta = (-90 + (angle + 90) * p) * Double.pi / 180
        let r = radius * CGFloat(p)
        return CGPoint(x: hub.x + r * CGFloat(cos(theta)),
                       y: hub.y + r * CGFloat(sin(theta)))
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    // Revamp glass: the current game wears the
                    // accent gradient; the rest are dark-glass
                    // circles with a hairline edge.
                    Circle()
                        .fill(selected ? AnyShapeStyle(AppTheme.accentGradient)
                                       : AnyShapeStyle(Color.white.opacity(0.08)))
                        .frame(width: 46, height: 46)
                        .overlay(
                            Circle().strokeBorder(
                                Color.white.opacity(selected ? 0 : 0.12), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(selected ? Color.white : Color.primary)
                }
                Text(title)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
            }
            .frame(width: 78)
        }
        .buttonStyle(.plain)
        .scaleEffect(0.55 + 0.45 * progress)
        .opacity(Double(progress))
        // The stack's centre sits ~9pt below the circle's centre
        // (circle 46 + gap 3 + chip ≈ 15): position the stack so
        // the CIRCLE lands exactly on the arc point.
        .position(x: centre.x, y: centre.y + 9)
        .accessibilityLabel(title)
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
/// Modern revamp (2026-12-03): the pager is a slim GLASS PILL,
/// centred at the very top of every game — chevrons in the accent
/// light, the date semibold, TODAY as a tracked micro-label under
/// it. Its TOP EDGE is unchanged (the layout tests measure it
/// against the safe area exactly as before); only the clothes —
/// and the width, now fitted to the content — changed.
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
                        .foregroundStyle(AppTheme.accentLight)
                        .frame(width: 40, height: 40)
                }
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
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Back to today") {
                            selectedDate = GameCalendar.today
                        }
                        .font(.caption.bold())
                    }
                }
                .padding(.horizontal, 4)

                Button {
                    selectedDate = GameCalendar.adding(days: 1, to: selectedDate)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.accentLight)
                        .frame(width: 40, height: 40)
                }
                .disabled(isToday)
                .opacity(isToday ? 0.3 : 1)
                .accessibilityLabel("Next day")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .glassSurface(cornerRadius: 999)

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
            .font(.caption.bold())
            .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.22))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassSurface(cornerRadius: 999, tint: Color(red: 0.78, green: 0.56, blue: 0.24))
            .frame(maxWidth: .infinity)
    }
}

/// Lock screen shown in place of a game board once the 20 free
/// games are used up and Pro isn't owned. THE model is one
/// fee: Pro is $3/year and unlocks every game (plus the Pro decoy
/// puzzles) — there are no per-game premiums. The Buy button is a
/// clearly-labelled TEST purchase in this build (no charge); real
/// StoreKit purchasing is enabled when the app is published to
/// Apple (see PremiumAccess.buyProTestPurchase).
struct ProLockView: View {
    let gameTitle: String
    let onBuy: () -> Void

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
            Text("$3/year — one fee for everything.")
                .font(.headline)
            Button(action: onBuy) {
                Text("Go Pro — $3/year")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(GradientButtonStyle())
            Text("Test purchase — no charge")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Your progress and history are safe — they're waiting in the Account tab.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .glassSurface(cornerRadius: 20)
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

/// First-run onboarding — four screens, one question at a time,
/// in the suite's calm palette + glass, exactly as approved in
/// the wireframe (2026-12-02):
///   1. Welcome + name (empty name allowed).
///   2. Sign in with Apple (the live flow) with its two benefit
///      bullets, or "Skip for now" to continue as guest. There is
///      NO email field anywhere in this flow — email login was
///      removed from the design.
///   3. Games picker — all seven games, in the approved order
///      (Odd One and Twin Two at the TOP, then Word Trio
///      pre-ticked, Group Four, Draft Five, Rare Six, Seven
///      Skies); picks write into the same per-account enable
///      settings the Profile toggles use.
///   4. All set — the chosen lineup, then Start playing.
/// Finishing (applying picks, saving the name, setting the gate)
/// happens on the way INTO screen 4, so the choices are durable
/// even if the app is closed on the last screen.
struct OnboardingView: View {
    @EnvironmentObject private var auth: AuthManager
    let onFinish: () -> Void

    @State private var step = 0
    @State private var name = ""
    @State private var wordTrioPicked = true
    @State private var picks: [OptionalGame: Bool] = [
        .groupFour: false, .draftFive: false, .rareSix: false, .rareSeven: false,
        .oddOne: false, .twinTwo: false,
    ]

    /// Slate-teal, the suite's calm accent (#4E8098).
    private let accent = Color(red: 0.306, green: 0.502, blue: 0.596)

    var body: some View {
        VStack(spacing: 0) {
            dots
                .padding(.top, 10)
                .padding(.bottom, 18)

            switch step {
            case 0: welcomeScreen
            case 1: appleScreen
            case 2: gamesScreen
            default: allSetScreen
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
            ForEach(0..<4, id: \.self) { i in
                Capsule()
                    .fill(i == step ? accent : (i < step ? accent.opacity(0.45) : Color.secondary.opacity(0.3)))
                    .frame(width: i == step ? 20 : 7, height: 7)
            }
        }
    }

    private func backButton() -> some View {
        Button("‹ Back") { step -= 1 }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
        }
        .background(AppTheme.accentGradient)
        .foregroundStyle(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Screen 1 — welcome + name

    private var welcomeScreen: some View {
        VStack(spacing: 0) {
            Text("👋")
                .font(.system(size: 52))
                .padding(.top, 18)
                .padding(.bottom, 8)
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
                .background(Color(uiColor: .secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))

            Spacer(minLength: 20)
            primaryButton("Let's go") { step = 1 }
        }
    }

    // MARK: Screen 2 — Sign in with Apple

    private var appleScreen: some View {
        VStack(spacing: 0) {
            backButton()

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
                primaryButton("Continue") { step = 2 }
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
                Button("Skip for now") { step = 2 }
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
    /// the Account tab): success signs in and advances to the
    /// games picker; failure or cancellation stays on this screen,
    /// where the skip path remains available.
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
        step = 2
    }

    // MARK: Screen 3 — games picker

    private struct GameRow: Identifiable {
        let id: String
        let emoji: String
        let title: String
        let blurb: String
        let game: OptionalGame?   // nil = Word Trio (always on underneath)
    }

    /// All seven games, in the approved order: Odd One and Twin
    /// Two at the top, then Word Trio (pre-ticked), Group Four,
    /// Draft Five, Rare Six, Seven Skies.
    private let gameRows: [GameRow] = [
        GameRow(id: "oddOne", emoji: "🕵️", title: "Odd One",
                blurb: "5 words — four belong, one is an impostor.",
                game: .oddOne),
        GameRow(id: "twinTwo", emoji: "👯", title: "Twin Two",
                blurb: "One prompt, two answers. Scores add up.",
                game: .twinTwo),
        GameRow(id: "wordTrio", emoji: "🔤", title: "Word Trio",
                blurb: "Three words a day — Easy, Medium and Hard. Six guesses for each.",
                game: nil),
        GameRow(id: "groupFour", emoji: "🧩", title: "Group Four",
                blurb: "Sixteen words hide four secret groups of four. Sort them out.",
                game: .groupFour),
        GameRow(id: "draftFive", emoji: "🏆", title: "Draft Five",
                blurb: "Go pick-for-pick against the House and draft the rarest lineup of five.",
                game: .draftFive),
        GameRow(id: "rareSix", emoji: "💎", title: "Rare Six",
                blurb: "Six prompts, 25 seconds each. The rarer your answer, the bigger the score.",
                game: .rareSix),
        GameRow(id: "rareSeven", emoji: "✈️", title: "Seven Skies",
                blurb: "A calm 60-second flight. Steer the plane and catch the rarest skies.",
                game: .rareSeven),
    ]

    private func isPicked(_ row: GameRow) -> Bool {
        if let game = row.game { return picks[game] ?? false }
        return wordTrioPicked
    }

    private func toggle(_ row: GameRow) {
        if let game = row.game {
            picks[game] = !(picks[game] ?? false)
        } else {
            wordTrioPicked.toggle()
        }
    }

    private var gamesScreen: some View {
        VStack(spacing: 0) {
            backButton()

            Text("What games are you interested in?")
                .font(.title2.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Opt into as many as you like — a game that's on also gets its daily reminders (9 AM · 1 PM · 7 PM). Change them anytime in Profile.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                .padding(.bottom, 16)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(gameRows) { row in
                        gameRowButton(row)
                    }
                }
            }

            primaryButton("Continue") { finishFlow() }
                .padding(.top, 12)
        }
    }

    private func gameRowButton(_ row: GameRow) -> some View {
        let picked = isPicked(row)
        return Button { toggle(row) } label: {
            HStack(alignment: .top, spacing: 11) {
                Text(row.emoji).font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title).font(.subheadline.bold())
                    Text(row.blurb)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(picked ? accent : Color.clear)
                        .frame(width: 22, height: 22)
                        .overlay {
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(Color.secondary.opacity(0.5), lineWidth: picked ? 0 : 1.5)
                        }
                    if picked {
                        Text("✓")
                            .font(.caption.bold())
                            .foregroundStyle(Color.white)
                    }
                }
                .padding(.top, 2)
            }
            .padding(12)
            .glassSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
    }

    // MARK: Screen 4 — all set

    /// The lineup as displayed: picked games in picker order.
    /// Word Trio is always enabled underneath, so it is listed
    /// whenever it was picked — and stands in alone if nothing at
    /// all was picked, because it genuinely is on.
    private var lineupTitles: [String] {
        var titles: [String] = []
        for row in gameRows where isPicked(row) {
            titles.append("\(row.emoji) \(row.title)")
        }
        if titles.isEmpty { titles.append("🔤 Word Trio") }
        return titles
    }

    private var allSetScreen: some View {
        VStack(spacing: 0) {
            Text("🎉")
                .font(.system(size: 52))
                .padding(.top, 18)
                .padding(.bottom, 8)
            Text(allSetTitle)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text("Here's your starting lineup:")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 9) {
                ForEach(lineupTitles, id: \.self) { title in
                    Text(title).font(.body)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glassSurface(cornerRadius: 16)

            Spacer(minLength: 20)
            primaryButton("Start playing") { onFinish() }
        }
    }

    private var allSetTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "You're all set!" : "You're all set, \(trimmed)!"
    }

    // MARK: Finish

    /// Applies the flow: the picker choices become the account's
    /// game-enable settings (the same store the Profile toggles
    /// write), the typed name becomes the active account's display
    /// name, and the once-only gate is set. ContentView is created
    /// fresh after this (the app root swaps to it), so its
    /// GamePreferences reads these flags on first load.
    ///
    /// Picking a game opts into the game AND its daily reminders
    /// together (the reminders merge — there is no separate
    /// reminders switch anywhere), so tapping Continue with at
    /// least one game on is a permission-prime moment: permission
    /// is requested here, and the scheduler syncs with the final
    /// picks once the user answers. With nothing picked, no
    /// request happens — it waits for the first in-app toggle-on.
    private func finishFlow() {
        for row in gameRows {
            if let game = row.game {
                GameAccess.setEnabled(game, picks[game] ?? false)
            }
        }
        auth.setDisplayName(name)
        OnboardingGate.markCompleted()
        if wordTrioPicked || picks.values.contains(true) {
            ReminderScheduler.requestPermissionThenSync()
        } else {
            ReminderScheduler.sync()
        }
        step = 3
    }
}
