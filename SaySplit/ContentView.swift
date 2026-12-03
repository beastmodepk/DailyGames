import SwiftUI
import AuthenticationServices

/// Word Games root: four games in one app — Word Trio, Group Four,
/// Draft Five, Seven Skies — plus Account. Each game screen carries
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
/// Header = resolved-top + 24; content end = resolved-bottom + 96
/// in tab mode (the ~64pt floating pill plus a clear gap) or + 116
/// in wheel mode (the taller wheel dock, same clear gap),
/// mirroring the Muse web app's shared container (max() floor +
/// safe-area insets).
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
struct ContentView: View {
    /// The tabs; selection is explicit state, never TabView's
    /// internal default (see header comment).
    private enum Tab: Hashable {
        case wordTrio, groupFour, draftFive, rareSix, rareSeven, account

        var title: String {
            switch self {
            case .wordTrio: return "Word Trio"
            case .groupFour: return "Group Four"
            case .draftFive: return "Draft Five"
            case .rareSix: return "Rare Six"
            case .rareSeven: return "Seven Skies"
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
    /// The wheel's centred slot (wheel mode only). It tracks the
    /// swipe; `selectedTab` follows it once the scroll settles.
    @State private var wheelPosition: Tab?
    @State private var wheelSettleItem: DispatchWorkItem?
    /// The wheel strip's live horizontal content offset, fed by a
    /// preference key on the strip (classic offset tracking — the
    /// wheel deliberately uses no scroll-position APIs).
    @State private var wheelOffset: CGFloat = 0

    private static var wheelSlotSize: CGFloat { 52 }
    private static var wheelSlotSpacing: CGFloat { 14 }
    private static var wheelStride: CGFloat { wheelSlotSize + wheelSlotSpacing }

    /// The navigation items in order: Word Trio, the enabled
    /// optional games, Account LAST. A disabled game appears in
    /// neither nav mode (the same rule the tabs always had).
    private var navItems: [Tab] {
        var items: [Tab] = [.wordTrio]
        if gamePrefs.isEnabled(.groupFour) { items.append(.groupFour) }
        if gamePrefs.isEnabled(.draftFive) { items.append(.draftFive) }
        if gamePrefs.isEnabled(.rareSix) { items.append(.rareSix) }
        if gamePrefs.isEnabled(.rareSeven) { items.append(.rareSeven) }
        items.append(.account)
        return items
    }

    /// Overflow rule (user-approved wheel, 2026-12-02): the classic
    /// tab pill shows while the items fit comfortably — up to 5
    /// items. At 6 items (all five games + Account) the pill would
    /// crowd, so the wheel replaces it in the same bottom slot.
    private var useWheel: Bool { navItems.count > 5 }

    /// Maps a tab to its optional game, for the selection guard.
    private func optionalGame(for tab: Tab) -> OptionalGame? {
        switch tab {
        case .groupFour: return .groupFour
        case .draftFive: return .draftFive
        case .rareSix: return .rareSix
        case .rareSeven: return .rareSeven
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
        resolvedSafeTop(geometryTop: geometryTop) + 24
    }

    private func resolvedBottomInset(geometryBottom: CGFloat) -> CGFloat {
        // Tabs mode: +96 clears the ~64pt floating pill (proven on
        // device). Wheel mode: the dock is IN THE LAYOUT under the
        // TabView (see body), so the tab area already ends above
        // it — content needs only a 10pt breathing gap, no
        // clearance allowance. (As an overlay it needed +116, and
        // still ghosted over content; layout participation is the
        // fix, not a bigger inset.)
        max(geometryBottom, windowBottomInset) + (useWheel ? 10 : 96)
    }

    var body: some View {
        GeometryReader { proxy in
            // The wheel is a LAYOUT PARTICIPANT, not an overlay
            // (user screenshots, 2026-12-02: as a ZStack overlay
            // it floated over scrolling content with a ghosted
            // double edge and swallowed the keyboards' bottom
            // rows). In wheel mode the dock sits UNDER the TabView
            // in this column, so tab content ends above it by
            // construction — nothing ever renders beneath it.
            VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                WordleView(selectedDate: $selectedDate)
                    .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                    .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(useWheel ? .hidden : .visible, for: .tabBar)
                    .tag(Tab.wordTrio)
                    .tabItem { Label("Word Trio", systemImage: "square.grid.3x3.fill") }
                // Optional games exist as tabs ONLY while enabled
                // in Profile (Item 6): a disabled game leaves no
                // placeholder tab. Word Trio and Account always show.
                if gamePrefs.isEnabled(.groupFour) {
                    ConnectionsView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(useWheel ? .hidden : .visible, for: .tabBar)
                        .tag(Tab.groupFour)
                        .tabItem { Label("Group Four", systemImage: "square.grid.2x2.fill") }
                }
                if gamePrefs.isEnabled(.draftFive) {
                    DraftFiveView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(useWheel ? .hidden : .visible, for: .tabBar)
                        .tag(Tab.draftFive)
                        .tabItem { Label("Draft Five", systemImage: "list.number") }
                }
                if gamePrefs.isEnabled(.rareSix) {
                    RareSixView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(useWheel ? .hidden : .visible, for: .tabBar)
                        .tag(Tab.rareSix)
                        .tabItem { Label("Rare Six", systemImage: "text.badge.star") }
                }
                if gamePrefs.isEnabled(.rareSeven) {
                    // Seven Skies is FULL-BLEED (user, 2026-12-02):
                    // the scaffold does NOT pad this tab — the sky
                    // runs edge to edge and the view places its own
                    // chrome with the insets handed to it.
                    SevenSkiesView(selectedDate: $selectedDate,
                                   safeTopInset: resolvedSafeTop(geometryTop: proxy.safeAreaInsets.top),
                                   bottomInset: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom) + (useWheel ? 92 : 0))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                    .toolbar(useWheel ? .hidden : .visible, for: .tabBar)
                        .tag(Tab.rareSeven)
                        .tabItem { Label("Seven Skies", systemImage: "airplane") }
                }
                AccountView()
                    .environmentObject(gamePrefs)
                    .toolbar(useWheel ? .hidden : .visible, for: .tabBar)
                    .tag(Tab.account)
                    .tabItem { Label("Account", systemImage: "person.circle") }
            }
            // In wheel mode the system tab bar hides and the wheel
            // (below, same bottom slot) takes its place. The hiding
            // is declared on EACH TAB'S CONTENT above, not here:
            // toolbar visibility for .tabBar is honoured from a
            // tab's root view, and the same modifier on the TabView
            // itself was silently ignored on device — the first
            // wheel build shipped BOTH bars, the wheel dock floating
            // over the still-visible tab pill (user screenshot,
            // 2026-12-02). Exactly one nav surface exists per mode.
            // Deep links from the home-screen widget
            // (wordgames://game/<id>, wordgames://home).
            .onOpenURL { url in handleDeepLink(url) }
            // Whatever sets the selection (deep link, the disabled
            // guard, a tab tap), the wheel follows it — deep links
            // resolve identically in both nav modes.
            .onChange(of: selectedTab) { _, new in
                if useWheel, wheelPosition != new { wheelPosition = new }
            }
            .onChange(of: useWheel) { _, wheel in
                if wheel { wheelPosition = selectedTab }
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

            if useWheel {
                wheelBar
                    .padding(.bottom, max(proxy.safeAreaInsets.bottom, windowBottomInset) + 4)
            }
            }
            .background { AppBackdrop() }
        }
    }

    // MARK: - Overflow wheel (replaces the tab pill when crowded)

    /// The CoD-style weapon wheel: a snap-scrolling strip of
    /// circular slots in the SAME bottom slot the tab pill occupies.
    /// The user swipes; the slot in the centre is enlarged/accented
    /// and becomes the current game when the scroll SETTLES (a
    /// short quiet period after the last centre change), so passing
    /// over a game mid-swipe never equips it. Equipping writes the
    /// very same `selectedTab` state a tab tap writes — there is no
    /// second selection state. The current game's plain name shows
    /// above the strip (name only, no extra words). Tapping a slot
    /// equips it immediately.
    private var wheelBar: some View {
        VStack(spacing: 2) {
            Text((wheelPosition ?? selectedTab).title)
                .font(.subheadline.bold())
            GeometryReader { geo in
                // Side padding centres the first/last slot: with
                // P = W/2 - slot/2, slot i is centred exactly when
                // the content offset equals i * stride.
                let sidePadding = max(0, geo.size.width / 2 - Self.wheelSlotSize / 2)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Self.wheelSlotSpacing) {
                            ForEach(navItems, id: \.self) { tab in
                                wheelSlot(tab, proxy: proxy)
                            }
                        }
                        .padding(.horizontal, sidePadding)
                        .background(
                            GeometryReader { strip in
                                Color.clear.preference(
                                    key: WheelOffsetKey.self,
                                    value: strip.frame(in: .named("wheelStrip")).minX)
                            }
                        )
                    }
                    .coordinateSpace(name: "wheelStrip")
                    .simultaneousGesture(wheelDragGesture(proxy: proxy))
                    .onPreferenceChange(WheelOffsetKey.self) { minX in
                        onWheelOffsetChanged(offset: -minX)
                    }
                    .onAppear {
                        if wheelPosition == nil { wheelPosition = selectedTab }
                        proxy.scrollTo(selectedTab, anchor: .center)
                    }
                    .onChange(of: selectedTab) { _, new in
                        if useWheel { proxy.scrollTo(new, anchor: .center) }
                    }
                }
            }
            .frame(height: 62)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 4)
        .glassSurface(cornerRadius: 24)
        .padding(.horizontal, 12)
        .onChange(of: wheelPosition) { _, new in onWheelPositionChanged(new) }
    }

    private func wheelSlot(_ tab: Tab, proxy: ScrollViewProxy) -> some View {
        let centred = (wheelPosition ?? selectedTab) == tab
        return Button {
            wheelPosition = tab
            selectedTab = tab
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                proxy.scrollTo(tab, anchor: .center)
            }
        } label: {
            ZStack {
                Circle()
                    .fill(centred ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(width: Self.wheelSlotSize, height: Self.wheelSlotSize)
                Image(systemName: tab.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(centred ? Color.white : Color.primary)
            }
            .scaleEffect(centred ? 1.18 : 0.92)
            .opacity(centred ? 1 : 0.75)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: centred)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        // ScrollViewReader targets the .id() modifier — without
        // it every scrollTo (on appear, on selection change) was
        // a silent no-op and the strip sat at offset 0 with the
        // current slot half off-screen (user screenshots).
        .id(tab)
    }

    /// The index of the slot nearest the centre for a content
    /// offset (see the padding maths in wheelBar).
    private func wheelIndex(forOffset offset: CGFloat) -> Int {
        let raw = Int((offset / Self.wheelStride).rounded())
        return min(max(raw, 0), navItems.count - 1)
    }

    /// Live centre tracking: as the strip scrolls, whichever slot
    /// is nearest the centre becomes the wheel position (enlarged/
    /// accented); equipping itself waits for the settle (below).
    private func onWheelOffsetChanged(offset: CGFloat) {
        wheelOffset = offset
        guard useWheel else { return }
        let tab = navItems[wheelIndex(forOffset: offset)]
        if wheelPosition != tab { wheelPosition = tab }
    }

    /// Snap on release: project where the flick would land, then
    /// scroll that slot to the centre. The settle timer (below)
    /// does the actual equipping once the motion quiets.
    private func wheelDragGesture(proxy: ScrollViewProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onEnded { value in
                let projected = wheelOffset - value.predictedEndTranslation.width
                let target = navItems[wheelIndex(forOffset: projected)]
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
    }

    /// Equip-on-settle: a centre change starts a short quiet timer;
    /// only if the wheel is still centred on the same slot when it
    /// fires does that slot become the current game.
    private func onWheelPositionChanged(_ tab: Tab?) {
        guard useWheel, let tab else { return }
        wheelSettleItem?.cancel()
        let item = DispatchWorkItem {
            if selectedTab != tab { selectedTab = tab }
        }
        wheelSettleItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: item)
    }
}

/// Preference key carrying the wheel strip's leading-edge position
/// in the strip's own coordinate space (its negative is the
/// horizontal content offset).
private struct WheelOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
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
/// shortcut back is labelled "Back to today" instead. The pager
/// buttons are a generous 64×44 tap target; the chevron glyphs
/// themselves are unchanged.
struct DatePagerView: View {
    @Binding var selectedDate: Date

    private var isToday: Bool { GameCalendar.isToday(selectedDate) }
    private var canGoBack: Bool { GameCalendar.canGoBack(from: selectedDate) }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                selectedDate = GameCalendar.adding(days: -1, to: selectedDate)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 64, height: 44)
            }
            .disabled(!canGoBack)
            .opacity(canGoBack ? 1 : 0.3)
            .accessibilityLabel("Previous day")

            Spacer()

            VStack(spacing: 1) {
                // The full date NEVER truncates (user screenshot,
                // 2026-12-02: "Wednesday, December…" on one line):
                // it wraps to two lines and shrinks gracefully —
                // fixedSize stops the HStack squeezing it into an
                // ellipsis.
                Text(GameCalendar.display(for: selectedDate))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                if isToday {
                    Text("Today")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                } else {
                    Button("Back to today") {
                        selectedDate = GameCalendar.today
                    }
                    .font(.caption.bold())
                }
            }

            Spacer()

            Button {
                selectedDate = GameCalendar.adding(days: 1, to: selectedDate)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.headline)
                    .frame(width: 64, height: 44)
            }
            .disabled(isToday)
            .opacity(isToday ? 0.3 : 1)
            .accessibilityLabel("Next day")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassSurface(cornerRadius: 14)
        .padding(.horizontal, 12)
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
/// fee: Pro is $3/month and unlocks every game (plus the Pro decoy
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
            Text("$3/month — one fee for everything.")
                .font(.headline)
            Button(action: onBuy) {
                Text("Go Pro — $3/month")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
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
///   3. Games picker — only the games that exist on iOS, in the
///      approved order (Odd One and Twin Two are Muse-only
///      prototypes and are NOT listed here). Word Trio pre-ticked;
///      picks write into the same per-account enable settings the
///      Profile toggles use.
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
        .background(accent)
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

    /// iOS lists only its five games, in the approved order.
    private let gameRows: [GameRow] = [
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
