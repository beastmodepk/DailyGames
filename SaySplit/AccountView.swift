import SwiftUI
import AuthenticationServices

/// Account tab: sign in to keep your history across all five games
/// under your account. Playing is NEVER blocked by sign-in — signed-out
/// play is stored as guest, on this device.
struct AccountView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var gamePrefs: GamePreferences
    @State private var pendingProvider: String?
    @State private var showPendingAlert = false
    @State private var history: [GameHistoryEntry] = []
    @State private var premiumCounter = ""
    @State private var premiumFraction: Double = 0
    @State private var proOwned = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    headerSection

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

                    aboutSection
                }
                .padding(16)
            }
            .navigationTitle("Account")
            .onAppear {
                refreshHistory()
                refreshPremium()
            }
            .alert("Sign-in coming soon", isPresented: $showPendingAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("\(pendingProvider ?? "That option") sign-in will be enabled once its setup is configured (Google needs an OAuth client for this app). Apple sign-in works now, and you can keep playing as a guest meanwhile.")
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Daily Games")
                .font(.largeTitle.bold())
            Text("Sign in to keep your history across all five games.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
        }
    }

    // MARK: - Signed out

    private var signedOutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                handleApple(result)
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            SecondarySignInButton(title: "Continue with Google (Gmail)") {
                pendingProvider = "Google (Gmail)"
                showPendingAlert = true
            }

            SecondarySignInButton(title: "Continue with Email") {
                pendingProvider = "Email"
                showPendingAlert = true
            }

            Text("You're playing as a guest. The games work either way — guest games are saved on this device, signed-in games are kept under your account.")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
        }
    }

    // MARK: - Premium

    private var premiumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pro")
                .font(.title3.bold())
            Text(premiumCounter)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            // Slim free-games progress bar under the counter
            // (approved mockup, 2026-12-02): filled to
            // freeGamesUsed / 20, no extra text.
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.25))
                    Capsule().fill(Color.accentColor)
                        .frame(width: geo.size.width * premiumFraction)
                }
            }
            .frame(height: 6)
            Text("Daily Games is free for your first 20 games — any game counts, whenever you play it, and replaying the same day's game is always free. After that, one Pro fee covers everything: unlimited play in every game — $3/month.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)

            ProRow(owned: proOwned) {
                PremiumAccess.buyProTestPurchase()
                refreshPremium()
            }
            .padding(.horizontal, 12)
            .glassSurface(cornerRadius: 16)
        }
    }

    // MARK: - Games (opt-in)

    /// Word Trio is always on. The other games are enabled here,
    /// per account; a disabled game leaves the tab bar entirely and
    /// its progress waits untouched until it's switched back on.
    /// Enabling is free — Pro is a separate subscription.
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
            Text("Games")
                .font(.title3.bold())
            Text("One switch does it all — a game that's on also gets its daily reminders (9 AM · 1 PM · 7 PM). Enabling is free; Pro is separate.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)

            VStack(spacing: 0) {
                // Word Trio: always playable, locked on — its
                // reminders ride along like everyone's.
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
                Divider()
                ForEach(OptionalGame.allCases) { game in
                    let on = gamePrefs.isEnabled(game)
                    HStack(spacing: 12) {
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
                    if game != OptionalGame.allCases.last {
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 12)
            .glassSurface(cornerRadius: 16)
        }
    }

    /// Bell indicator riding the game switch's state — coloured
    /// when the game (and its reminders) is on, muted when off.
    /// Display only: it is not a control.
    private func bellIndicator(on: Bool) -> some View {
        Image(systemName: on ? "bell.fill" : "bell")
            .foregroundStyle(on ? Color.accentColor : Color.secondary)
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
            Text("Your History")
                .font(.title3.bold())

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
                .glassSurface(cornerRadius: 12)
            }
        }
    }

    // (No Reminders section: reminders merged into the Games list
    // above on 2026-12-02 — one circle per game does both.)

    // MARK: - About

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("About")
                .font(.title3.bold())
            Text("Daily Games — five daily games in one app. Word Trio: guess the five-letter word, three new words a day (Easy, Medium, Hard). Group Four: sort sixteen words into four groups of four. Draft Five: draft a five-answer lineup against the House — it keeps taking the obvious answers, so rarer picks score more. Rare Six: six prompts a day, 25 seconds each, where rarer correct answers score more. Seven Skies: a calm 60-second flight — steer the plane into clouds and storms to catch them, with seven special skies hidden in every flight. Replay past days, sign in to keep your history.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
        }
    }

    // MARK: - Logic (unchanged behaviour)

    private func refreshHistory() {
        history = GameHistory.entries()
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
            .glassSurface(cornerRadius: 16)
        }
        .padding(12)
        .glassSurface(cornerRadius: 16)
    }

    private var initials: String {
        let source = auth.displayName ?? auth.email ?? "?"
        let letters = source.split(separator: " ").prefix(2).compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }
}

// MARK: - Secondary (pending) sign-in button

private struct SecondarySignInButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
        }
        .glassSurface(cornerRadius: 12)
    }
}

// MARK: - Premium game row

/// The single Pro status + Buy row. One fee — $3/month — covers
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
                Text(owned ? "Pro — active" : "$3/month — every game, unlimited play")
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
                        Text("Buy — $3/mo").font(.headline)
                        Text("Test purchase — no charge").font(.caption2)
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.borderedProminent)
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
