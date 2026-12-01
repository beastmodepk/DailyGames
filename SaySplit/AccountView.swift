import SwiftUI
import AuthenticationServices

/// Account tab: sign in to keep your history across all four games
/// under your account. Playing is NEVER blocked by sign-in — signed-out
/// play is stored as guest, on this device.
struct AccountView: View {
    @EnvironmentObject private var auth: AuthManager
    @State private var pendingProvider: String?
    @State private var showPendingAlert = false
    @State private var history: [GameHistoryEntry] = []
    @State private var wordTrioReminderOn = false
    @State private var groupFourReminderOn = false
    @State private var premiumCounter = ""
    @State private var wordTrioPremium = false
    @State private var groupFourPremium = false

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

                    historySection

                    notificationsSection

                    aboutSection
                }
                .padding(16)
            }
            .navigationTitle("Account")
            .onAppear {
                refreshHistory()
                loadReminderToggles()
                refreshPremium()
            }
            .onChange(of: wordTrioReminderOn) { _, on in applyReminderToggle(.wordTrio, on) }
            .onChange(of: groupFourReminderOn) { _, on in applyReminderToggle(.groupFour, on) }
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
            Text("Word Games")
                .font(.largeTitle.bold())
            Text("Sign in to keep your history across all four games.")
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
            Text("Premium")
                .font(.title3.bold())
            Text(premiumCounter)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            Text("Word Games is free for 15 days of play — a day counts only when you actually play that day's puzzles, so skipped days cost nothing. After that, Word Trio and Group Four are $3 each, once, yours for life — not a subscription, and sold separately. Draft Five and Rare Seven premium is coming soon — for now they simply lock when the free days run out.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)

            VStack(spacing: 0) {
                PremiumGameRow(game: .wordTrio, owned: wordTrioPremium) {
                    PremiumAccess.buyTestPurchase(.wordTrio)
                    refreshPremium()
                }
                Divider()
                PremiumGameRow(game: .groupFour, owned: groupFourPremium) {
                    PremiumAccess.buyTestPurchase(.groupFour)
                    refreshPremium()
                }
            }
            .padding(.horizontal, 12)
            .background(Color.gray.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
        }
    }

    private func refreshPremium() {
        premiumCounter = PremiumAccess.counterText
        wordTrioPremium = PremiumAccess.isPremium(.wordTrio)
        groupFourPremium = PremiumAccess.isPremium(.groupFour)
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
                .background(Color.gray.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reminders")
                .font(.title3.bold())
            Text("Reminders are OFF by default. Turn a game on and we'll nudge you 3 times a day — 9:00 AM, 1:00 PM and 7:00 PM — only while that game is still unfinished. Word Trio's reminder names whichever of Easy, Medium and Hard you still have left.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)

            VStack(spacing: 0) {
                ReminderToggleRow(label: ReminderGame.wordTrio.toggleLabel, isOn: $wordTrioReminderOn)
                Divider()
                ReminderToggleRow(label: ReminderGame.groupFour.toggleLabel, isOn: $groupFourReminderOn)
            }
            .padding(.horizontal, 12)
            .background(Color.gray.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
        }
    }

    private func loadReminderToggles() {
        wordTrioReminderOn = ReminderSettings.isEnabled(.wordTrio)
        groupFourReminderOn = ReminderSettings.isEnabled(.groupFour)
    }

    /// Turning a toggle ON is the only moment notification permission is
    /// ever requested. Turning one OFF just re-syncs the schedule.
    private func applyReminderToggle(_ game: ReminderGame, _ on: Bool) {
        guard ReminderSettings.isEnabled(game) != on else { return }
        ReminderSettings.setEnabled(game, on)
        if on {
            ReminderScheduler.requestPermissionThenSync()
        } else {
            ReminderScheduler.sync()
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("About")
                .font(.title3.bold())
            Text("Word Games — four daily games in one app. Word Trio: guess the five-letter word, three new words a day (Easy, Medium, Hard). Group Four: sort sixteen words into four groups of four. Draft Five: draft a five-answer lineup against the House — it keeps taking the obvious answers, so rarer picks score more. Rare Seven: seven prompts a day, 25 seconds each, where rarer correct answers score more. Replay past days, sign in to keep your history.")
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
            .background(Color.gray.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
        }
        .padding(12)
        .background(Color.gray.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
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
        .background(Color.gray.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Reminder toggle row

private struct ReminderToggleRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(label).font(.body)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Premium game row

/// One game's premium status + Buy button. The Buy button performs a
/// TEST purchase in this build (no charge — labelled as such); real
/// StoreKit purchasing is enabled when the app is published to Apple.
private struct PremiumGameRow: View {
    let game: PremiumGame
    let owned: Bool
    let onBuy: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(game.title) Premium").font(.headline)
                Text(owned ? "Premium — lifetime, bought for $3" : "$3 once, yours for life — not a subscription")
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
                        Text("Buy — $3").font(.headline)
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
