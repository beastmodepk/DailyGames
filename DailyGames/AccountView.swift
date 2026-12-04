import SwiftUI
import AuthenticationServices

/// Account tab: sign in to keep your history across all seven games
/// under your account. Playing is NEVER blocked by sign-in — signed-out
/// play is stored as guest, on this device.
struct AccountView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var gamePrefs: GamePreferences
    @State private var history: [GameHistoryEntry] = []
    @State private var gamesExpanded = false
    @State private var historyExpanded = false
    @State private var showClearHistoryConfirm = false
    @State private var premiumCounter = ""
    @State private var premiumFraction: Double = 0
    @State private var proOwned = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if auth.isSignedIn {
                        SignedInSection(auth: auth) {
                            auth.signOut()
                            refreshHistory()
                        }
                    } else {
                        signedOutSection
                    }

                    premiumSection

                    gamesSection

                    historySection
                }
                .padding(16)
            }
            .navigationTitle("Account")
            // Small and centred (the confirmed layout): the
            // inline display mode keeps the title a modest
            // centred label, never a large headline.
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                refreshHistory()
                refreshPremium()
            }
        }
    }

    // MARK: - Signed out

    private var signedOutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Sign in with Apple is the ONLY sign-in button
            // (user's standing decision, 2026-12-02): email login
            // is removed from the product, and Google stays out
            // until it is genuinely configured — no stub buttons.
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                handleApple(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 54)
            .clipShape(Capsule())
        }
    }

    // MARK: - Premium

    /// The free-games meter's used count (0–20), from the same
    /// fraction the counter text is built from.
    private var usedBlocks: Int {
        min(20, max(0, Int((premiumFraction * 20).rounded())))
    }

    private var premiumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Dot Matrix type: the section eyebrow is the red
            // mono micro-label.
            MicroLabel(text: "Pro // Status")
            // The free-games counter + meter exist only for
            // free players (the user's order, 2026-12-04): a
            // Pro player has no allowance to count against, so
            // ALL free-games usage writing hides for them —
            // PremiumAccess.showsFreeGamesCounter follows the
            // Pro state (StoreKit entitlement or legacy grant)
            // automatically.
            if PremiumAccess.showsFreeGamesCounter {
                Text(premiumCounter)
                    .font(AppTheme.mono(13))
                    .foregroundStyle(Color.secondary)
                // The free-games meter (Dot Matrix, approved
                // 2026-12-03): a row of 20 small blocks under the
                // counter — used blocks in the one red, the rest
                // faint. No extra text.
                HStack(spacing: 3) {
                    ForEach(0..<20, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(i < usedBlocks ? AppTheme.red : Color.white.opacity(0.12))
                            .frame(height: 10)
                    }
                }
                Text("First 20 games free. Then Pro covers every game, unlimited — $2.99/year.")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }

            // The Pro card (Dot Matrix): a plain dotted surface.
            ProRow(owned: proOwned) {
                refreshPremium()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .sleekSurface(cornerRadius: 16)

            // Restore Purchases (App Review expects it beside
            // the purchase): syncs with the store through
            // ProStore and re-derives the entitlement.
            if !proOwned {
                RestorePurchasesRow {
                    refreshPremium()
                }
            }
        }
    }

    // MARK: - Games (opt-in)

    /// The Games card (collapsible, closed by default — the
    /// user's confirmed Account layout, 2026-12-03): the games
    /// are enabled here, per account, in the 1-7 numeric order
    /// (Word Trio, Group Four, Draft Five, Rare Six, Seven
    /// Skies — slots 1 and 2, Odd One and Twin Two, were both
    /// removed 2026-12-04); a disabled game leaves the fan
    /// menu entirely and its progress waits untouched until it's
    /// switched back on. Enabling is free — Pro is separate.
    ///
    /// Reminders are merged into this list (2026-12-02): the ONE
    /// control per game is a circle button — filled green with a
    /// tick when ON, hollow/grey outline when OFF — and the bell
    /// beside it is an indicator riding the same state (active
    /// when on, muted when off), never a second control. A game
    /// that is on also gets its daily reminders; there is no
    /// separate Reminders section anymore.
    private var gamesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Games")
                    .font(.title3.bold())
                Spacer()
                Button(gamesExpanded ? "Hide" : "Show") {
                    withAnimation { gamesExpanded.toggle() }
                }
                .font(.subheadline.bold())
            }

            if gamesExpanded {
                // UNIVERSES grouping (2026-12-04): the toggles
                // are grouped by universe — WORD GAMES // (Daily
                // Word locked-on, In Common, Draft Five, Rare
                // Six), then ARCADE // (Seven Skies, Rooftop
                // Runner, Stack Tower). One Pro still covers
                // both universes (the Pro section above is
                // stated once).
                VStack(spacing: 0) {
                    MicroLabel(text: "Word Games //")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 10)
                        .padding(.bottom, 2)
                    wordTrioRow
                    Divider()
                    optionalGameRow(.groupFour)
                    Divider()
                    optionalGameRow(.draftFive)
                    Divider()
                    optionalGameRow(.rareSix)
                    MicroLabel(text: "Arcade //")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                        .padding(.bottom, 2)
                    optionalGameRow(.rareSeven)
                    Divider()
                    optionalGameRow(.rooftopRunner)
                    Divider()
                    optionalGameRow(.stackTower)
                }
                .padding(.horizontal, 12)
                .sleekSurface(cornerRadius: 16)
            }
        }
    }

    /// Word Trio's row: always playable, locked on — its
    /// reminders ride along like everyone's. It sits at position
    /// 3 in the numeric order, heading the word games list
    /// (slots 1 and 2 were removed with their games).
    private var wordTrioRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Daily Word").font(.headline)
                Text("Always playable — reminders included.")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            bellIndicator(on: true)
            gameCircle(on: true, locked: true) { }
        }
        .padding(.vertical, 10)
    }

    /// One optional game's row in the collapsible Games card.
    private func optionalGameRow(_ game: OptionalGame) -> some View {
        let on = gamePrefs.isEnabled(game)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title).font(.headline)
                Text(game.summary)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            bellIndicator(on: on)
            gameCircle(on: on, locked: false) {
                gamePrefs.setEnabled(game, !on)
            }
        }
        .padding(.vertical, 10)
    }

    /// Bell indicator riding the game switch's state — coloured
    /// when the game (and its reminders) is on, muted when off.
    /// Display only: it is not a control.
    private func bellIndicator(on: Bool) -> some View {
        Image(systemName: on ? "bell.fill" : "bell")
            .foregroundStyle(on ? AppTheme.red : Color.secondary)
            .accessibilityHidden(true)
    }

    /// The one control per game: a round button, filled green with
    /// a tick when ON, hollow/grey outline when OFF. Word Trio's is
    /// locked on.
    private func gameCircle(on: Bool, locked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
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
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityLabel(on ? "On" : "Off")
    }

    private func refreshPremium() {
        premiumCounter = PremiumAccess.counterText
        premiumFraction = Double(PremiumAccess.usedGames) / Double(PremiumAccess.freeGameLimit)
        proOwned = PremiumAccess.isProOwned
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your History")
                    .font(.title3.bold())
                Spacer()
                Button(historyExpanded ? "Hide" : "Show") {
                    withAnimation { historyExpanded.toggle() }
                }
                .font(.subheadline.bold())
            }

            if historyExpanded {
                if history.isEmpty {
                    Text("No finished games yet for this account. Finish any game's board and it will be logged here.")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(history) { entry in
                            HistoryRow(entry: entry)
                            if entry.id != history.last?.id {
                                Divider()
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .sleekSurface(cornerRadius: 16)
                }

                // Clear history (user's self-serve button,
                // 2026-12-03): wipes THIS account's plays,
                // progress, stats and history — counter back to
                // 0 of 20 — behind a confirmation. Sign-in,
                // enabled games and Pro are not history and stay.
                Button(role: .destructive) {
                    showClearHistoryConfirm = true
                } label: {
                    Text("Clear history")
                        .font(.subheadline.bold())
                }
            }
        }
        .confirmationDialog("Clear all history? This can't be undone.",
                            isPresented: $showClearHistoryConfirm,
                            titleVisibility: .visible) {
            Button("Clear", role: .destructive) { performClearHistory() }
            Button("Cancel", role: .cancel) {}
        }
    }

    // (No Reminders section: reminders merged into the Games list
    // above on 2026-12-02 — one circle per game does both.)

    // MARK: - Logic (unchanged behaviour)

    private func refreshHistory() {
        history = GameHistory.entries()
    }

    /// The Clear history button's action: wipe the current
    /// account's history stores, then re-read everything the
    /// page (and the widget / reminders) derives from them.
    private func performClearHistory() {
        AccountHistoryClear.clear()
        refreshHistory()
        refreshPremium()
        DailyStatusStore.refresh()
        ReminderScheduler.sync()
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        guard case .success(let authorization) = result,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        else { return }
        var name: String?
        if let fullName = credential.fullName {
            let formatted = PersonNameComponentsFormatter().string(from: fullName)
            if !formatted.isEmpty { name = formatted }
        }
        auth.signInWithApple(userId: credential.user, name: name, email: credential.email)
        refreshHistory()
    }
}

// MARK: - Signed-in identity + sign out

private struct SignedInSection: View {
    @ObservedObject var auth: AuthManager
    let onSignOut: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(AppTheme.green.opacity(0.25))
                    Text(initials)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    if let name = auth.displayName, !name.isEmpty {
                        Text(name).font(.headline)
                    }
                    if let email = auth.email, !email.isEmpty {
                        Text(email)
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }
                    Text("Signed in with Apple")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
            }

            Button(role: .destructive) {
                onSignOut()
            } label: {
                Text("Sign Out")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
            }
            .dottedSurface(cornerRadius: 14)
        }
        .padding(12)
        .dottedSurface(cornerRadius: 14)
    }

    private var initials: String {
        let source = auth.displayName ?? auth.email ?? "?"
        let letters = source.split(separator: " ").prefix(2).compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }
}

// MARK: - Premium game row

/// The single Pro status + Buy row. One fee — $2.99/year —
/// covers every game and the Pro decoy features. The Buy
/// button runs the REAL StoreKit purchase through `ProStore`;
/// `onUnlocked` fires only once a verified entitlement lands.
/// The price printed is the store's localized price when the
/// product loads, the printed $2.99/year otherwise.
private struct ProRow: View {
    let owned: Bool
    let onUnlocked: () -> Void
    @ObservedObject private var store = ProStore.shared

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Daily Games Pro").font(.headline)
                Text(owned ? "Pro — active" : "\(store.priceText) — every game, unlimited play")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                if !owned, let note = store.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
            Spacer()
            if owned {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(AppTheme.green)
                    .font(.title3)
            } else {
                Button {
                    Task {
                        await store.buy()
                        if store.isPro { onUnlocked() }
                    }
                } label: {
                    Text(store.isBusy ? "Working…" : "Buy — \(store.priceText)")
                        .font(.headline)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 14)
                }
                .buttonStyle(RedButtonStyle(cornerRadius: 999))
                .disabled(store.isBusy)
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Restore purchases

/// The Restore Purchases row under the Pro card: AppStore.sync
/// through `ProStore`, then the page refreshes. Feedback (e.g.
/// "No Pro purchase was found to restore.") rides the store's
/// note, which the ProRow directly above already prints — it
/// isn't duplicated here.
private struct RestorePurchasesRow: View {
    let onRestored: () -> Void
    @ObservedObject private var store = ProStore.shared

    var body: some View {
        Button {
            Task {
                await store.restore()
                onRestored()
            }
        } label: {
            Text(store.isBusy ? "Working…" : "Restore Purchases")
                .font(.subheadline.bold())
        }
        .buttonStyle(.plain)
        .disabled(store.isBusy)
    }
}

// MARK: - History row

private struct HistoryRow: View {
    let entry: GameHistoryEntry

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.won ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(entry.won ? AppTheme.green : AppTheme.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.game).font(.headline)
                Text(entry.detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            Text(entry.dateKey)
                .font(.caption)
                .foregroundStyle(Color.secondary)
        }
        .padding(.vertical, 10)
    }
}
