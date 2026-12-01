import SwiftUI

/// Word Games root: four games in one app — Word Trio, Group Four,
/// Draft Five, Seven Skies — plus Account. Each game screen carries
/// its own header, then the date pager under it — so the pager lives
/// with the game it pages. (Word Trio's header is just its
/// Easy/Medium/Hard selector — it has no title; the tab bar names
/// it. The other three games keep their titles.)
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
/// (the ~64pt floating pill plus a clear gap), mirroring the Muse
/// web app's shared container (max() floor + safe-area insets).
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
        case wordTrio, groupFour, draftFive, rareSix, rareAnswers, rareSeven, account
    }

    @EnvironmentObject private var auth: AuthManager
    @StateObject private var gamePrefs = GamePreferences()
    @State private var selectedTab: Tab = .wordTrio
    @State private var selectedDate: Date = GameCalendar.today
    @State private var windowTopInset: CGFloat = 0
    @State private var windowBottomInset: CGFloat = 0

    /// Maps a tab to its optional game, for the selection guard.
    private func optionalGame(for tab: Tab) -> OptionalGame? {
        switch tab {
        case .groupFour: return .groupFour
        case .draftFive: return .draftFive
        case .rareSix: return .rareSix
        case .rareAnswers: return .rareAnswers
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
        case "rareAnswers":
            selectedTab = gamePrefs.isEnabled(.rareAnswers) ? .rareAnswers : .account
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

    /// Largest trustworthy top inset; 47pt floor when both the
    /// GeometryReader and the window report 0 (see header comment).
    private func resolvedTopInset(geometryTop: CGFloat) -> CGFloat {
        let measured = max(geometryTop, windowTopInset)
        return (measured > 0 ? measured : 47) + 24
    }

    private func resolvedBottomInset(geometryBottom: CGFloat) -> CGFloat {
        max(geometryBottom, windowBottomInset) + 96
    }

    var body: some View {
        GeometryReader { proxy in
            TabView(selection: $selectedTab) {
                WordleView(selectedDate: $selectedDate)
                    .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                    .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                    .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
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
                        .tag(Tab.groupFour)
                        .tabItem { Label("Group Four", systemImage: "square.grid.2x2.fill") }
                }
                if gamePrefs.isEnabled(.draftFive) {
                    DraftFiveView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                        .tag(Tab.draftFive)
                        .tabItem { Label("Draft Five", systemImage: "list.number") }
                }
                if gamePrefs.isEnabled(.rareSix) {
                    RareSixView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                        .tag(Tab.rareSix)
                        .tabItem { Label("Rare Six", systemImage: "scope") }
                }
                if gamePrefs.isEnabled(.rareAnswers) {
                    RareSevenView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                        .tag(Tab.rareAnswers)
                        .tabItem { Label("Rare Seven", systemImage: "text.badge.star") }
                }
                if gamePrefs.isEnabled(.rareSeven) {
                    SevenSkiesView(selectedDate: $selectedDate)
                        .padding(.top, resolvedTopInset(geometryTop: proxy.safeAreaInsets.top))
                        .padding(.bottom, resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom))
                        .id(auth.storageKey + "|" + GameCalendar.key(for: selectedDate))
                        .tag(Tab.rareSeven)
                        .tabItem { Label("Seven Skies", systemImage: "airplane") }
                }
                AccountView()
                    .environmentObject(gamePrefs)
                    .tag(Tab.account)
                    .tabItem { Label("Account", systemImage: "person.circle") }
            }
            // Deep links from the home-screen widget
            // (wordgames://game/<id>, wordgames://home).
            .onOpenURL { url in handleDeepLink(url) }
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
        }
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
                Text(GameCalendar.display(for: selectedDate))
                    .font(.headline)
                    .multilineTextAlignment(.center)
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

/// The last-5-days countdown — the ONLY free-days text a game screen
/// ever shows. During the normal free period game screens show
/// nothing about the allowance at all; the full counter ("Free days
/// used: X of 15 · Y free days left") lives on the Account screen
/// only. Once 5 or fewer free days remain, this warning appears
/// under the pager on every game screen, driven by the same
/// PremiumAccess state the Account screen reads, so they never
/// disagree.
struct FreeDaysCountdownView: View {
    let freeDaysLeft: Int

    var body: some View {
        Text(freeDaysLeft == 1 ? "1 free day left" : "\(freeDaysLeft) free days left")
            .font(.caption.bold())
            .foregroundStyle(Color(red: 0.72, green: 0.52, blue: 0.22))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassSurface(cornerRadius: 999, tint: Color(red: 0.78, green: 0.56, blue: 0.24))
            .frame(maxWidth: .infinity)
    }
}

/// Lock screen shown in place of a game board once the 15 free
/// played days are used up and Pro isn't owned. THE model is one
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
            Text("You've used your 15 free days of play. Pro unlocks every game — unlimited play, plus the Pro decoy puzzles.")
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
