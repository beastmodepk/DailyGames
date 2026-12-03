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

    private var premiumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Revamp type: the section eyebrow is a micro-label.
            Text("Pro")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(Color.white.opacity(0.55))
            Text(premiumCounter)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            // Slim free-games progress bar under the counter
            // (approved mockup, 2026-12-02): filled to
            // freeGamesUsed / 20, no extra text. The fill is the
            // accent gradient (revamp).
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(AppTheme.accentGradient)
                        .frame(width: geo.size.width * premiumFraction)
                }
            }
            .frame(height: 6)
            Text("First 20 games free. Then Pro covers every game, unlimited — $3/year.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)

            // The Pro card (revamp): a gradient-TINTED glass card
            // — accent light at the top-left fading to plain
            // glass — with a hairline edge.
            ProRow(owned: proOwned) {
                PremiumAccess.buyProTestPurchase()
                refreshPremium()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(
                        colors: [AppTheme.accentLight.opacity(0.20),
                                 Color.white.opacity(0.05)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            }
        }
    }

    // MARK: - Games (opt-in)

    /// The Games card (collapsible, closed by default — the
    /// user's confirmed Account layout, 2026-12-03): the games
    /// are enabled here, per account, in the 1-7 numeric order
    /// (Odd One, Twin Two, Word Trio, Group Four, Draft Five,
    /// Rare Six, Seven Skies); a disabled game leaves the fan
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
                VStack(spacing: 0) {
                    ForEach(OptionalGame.allCases) { game in
                        optionalGameRow(game)
                        if game == .twinTwo {
                            Divider()
                            wordTrioRow
                        }
                        if game != OptionalGame.allCases.last {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 12)
                .glassSurface(cornerRadius: 20)
            }
        }
    }

    /// Word Trio's row: always playable, locked on — its
    /// reminders ride along like everyone's. It sits at position
    /// 3 in the numeric order, between Twin Two and Group Four.
    private var wordTrioRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Word Trio").font(.headline)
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
            .foregroundStyle(on ? AppTheme.accentLight : Color.secondary)
            .accessibilityHidden(true)
    }

    /// The one control per game: a round button, filled green with
    /// a tick when ON, hollow/grey outline when OFF. Word Trio's is
    /// locked on.
    private func gameCircle(on: Bool, locked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(on ? Color.green : Color.clear)
                    .frame(width: 28, height: 28)
                    .overlay(
                        Circle().stroke(on ? Color.green : Color.secondary, lineWidth: 2)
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
                    .glassSurface(cornerRadius: 20)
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
                    Circle().fill(Color.green.opacity(0.25))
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
            .glassSurface(cornerRadius: 20)
        }
        .padding(12)
        .glassSurface(cornerRadius: 20)
    }

    private var initials: String {
        let source = auth.displayName ?? auth.email ?? "?"
        let letters = source.split(separator: " ").prefix(2).compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }
}

// MARK: - Secondary (pending) sign-in button


// MARK: - Premium game row

/// The single Pro status + Buy row. One fee — $3/year — covers
/// every game and the Pro decoy features. The Buy button performs a
/// TEST purchase in this build (no charge — labelled as such); real
/// StoreKit purchasing is enabled when the app is published to Apple.
private struct ProRow: View {
    let owned: Bool
    let onBuy: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Daily Games Pro").font(.headline)
                Text(owned ? "Pro — active" : "$3/year — every game, unlimited play")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            if owned {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Color.green)
                    .font(.title3)
            } else {
                Button(action: onBuy) {
                    VStack(spacing: 1) {
                        Text("Buy — $3/yr").font(.headline)
                        Text("Test purchase — no charge").font(.caption2)
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 14)
                }
                .buttonStyle(GradientButtonStyle(cornerRadius: 999))
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: - History row

private struct HistoryRow: View {
    let entry: GameHistoryEntry

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.won ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(entry.won ? Color.green : Color.red)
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
