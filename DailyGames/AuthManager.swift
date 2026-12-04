import Foundation
import AuthenticationServices

// MARK: - Auth providers

/// The sign-in providers that exist. Sign in with Apple is the
/// ONLY one (the user's standing decision, 2026-12-02): the
/// Google and Email options were never configured — no OAuth
/// client, no email backend — and their stub providers were
/// removed outright in the App Store readiness round
/// (2026-12-04) so nothing unconfigured can reach the UI or a
/// reviewer's tap. If a second provider is ever genuinely
/// configured, it comes back as a real case here, with its
/// flow, not as a stub.
enum AuthProviderID: String, CaseIterable {
    case apple
}

// MARK: - Sign in with Apple failures

/// A Sign in with Apple failure the player should SEE (the
/// user's bug report, 2026-12-04: sign-in "is not working" —
/// it was in fact failing silently, because both entry points
/// swallowed every non-success result without a word). Carries
/// the error's own description plus its numeric code, so a
/// failure is visible and reportable instead of invisible.
/// User cancellation is NOT a failure and never lands here.
struct AppleSignInFailure: Equatable {
    let code: Int
    let message: String
}

// MARK: - Auth manager

/// Current signed-in account. Playing never requires signing in: when
/// signed out, everything is stored under the "guest" account key.
/// The Apple user ID is kept in UserDefaults (Keychain-simple storage was
/// the alternative; the ID is an opaque, non-secret identifier).
final class AuthManager: ObservableObject {
    @Published private(set) var accountId: String?
    @Published private(set) var displayName: String?
    @Published private(set) var email: String?
    @Published private(set) var provider: String?
    /// The last Sign in with Apple failure (nil = nothing to
    /// show). Both sign-in entry points present their alert
    /// from this one state; success and cancellation both
    /// leave it nil.
    @Published private(set) var lastAppleSignInFailure: AppleSignInFailure?

    init() {
        let d = UserDefaults.standard
        accountId = d.string(forKey: "auth.accountId")
        displayName = d.string(forKey: "auth.displayName")
        email = d.string(forKey: "auth.email")
        provider = d.string(forKey: "auth.provider")
    }

    var isSignedIn: Bool { accountId != nil }

    /// Storage namespace for stats, per-date progress and history.
    var storageKey: String { accountId ?? "guest" }

    /// Same value readable from non-View code (game stores).
    static var currentStorageKey: String {
        UserDefaults.standard.string(forKey: "auth.accountId") ?? "guest"
    }

    func signInWithApple(userId: String, name: String?, email: String?) {
        // A success buries any earlier failure: nothing is
        // left for the alert to show.
        lastAppleSignInFailure = nil
        let d = UserDefaults.standard
        accountId = userId
        provider = AuthProviderID.apple.rawValue
        d.set(userId, forKey: "auth.accountId")
        d.set(AuthProviderID.apple.rawValue, forKey: "auth.provider")
        // Apple only sends name/email on the FIRST authorization; keep any
        // previously stored values when later sign-ins send nil.
        if let name, !name.isEmpty {
            displayName = name
            d.set(name, forKey: "auth.displayName")
        }
        if let email, !email.isEmpty {
            self.email = email
            d.set(email, forKey: "auth.email")
        }
    }

    // MARK: Sign in with Apple — the shared result path

    /// THE result handler for Sign in with Apple, shared by
    /// both entry points (the Account page and onboarding) so
    /// the two can never drift apart again. Success extracts
    /// the credential and signs in (which clears any recorded
    /// failure); failure goes through recordAppleSignInError —
    /// a real failure is recorded for the alert, a user
    /// cancellation records nothing. Returns true only when
    /// the player ended up signed in.
    @discardableResult
    func handleAppleSignInResult(_ result: Result<ASAuthorization, Error>) -> Bool {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                lastAppleSignInFailure = AppleSignInFailure(
                    code: -1,
                    message: "Apple sent back an unexpected kind of credential.")
                return false
            }
            var name: String?
            if let fullName = credential.fullName {
                let formatted = PersonNameComponentsFormatter().string(from: fullName)
                if !formatted.isEmpty { name = formatted }
            }
            signInWithApple(userId: credential.user, name: name, email: credential.email)
            return true
        case .failure(let error):
            recordAppleSignInError(error)
            return false
        }
    }

    /// Records a Sign in with Apple failure for the alert —
    /// EXCEPT a user cancellation (ASAuthorizationError,
    /// code 1001 / .canceled), which is the player changing
    /// their mind, not a failure: it records nothing and
    /// clears any stale failure, staying silent as standard.
    func recordAppleSignInError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == "com.apple.AuthenticationServices.AuthorizationError",
           nsError.code == ASAuthorizationError.Code.canceled.rawValue {
            lastAppleSignInFailure = nil
            return
        }
        lastAppleSignInFailure = AppleSignInFailure(code: nsError.code,
                                                    message: error.localizedDescription)
    }

    /// Clears the recorded failure (the failure alert's
    /// dismiss path, so it presents exactly once).
    func clearAppleSignInFailure() {
        lastAppleSignInFailure = nil
    }

    /// Saves a display name for the ACTIVE account (guest included).
    /// Onboarding asks the player's name before sign-in is decided
    /// and calls this when the flow finishes; an Apple sign-in name
    /// stored earlier is only replaced by a name the user actually
    /// typed (empty input never reaches here — the guard refuses).
    func setDisplayName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        displayName = trimmed
        UserDefaults.standard.set(trimmed, forKey: "auth.displayName")
    }

    func signOut() {
        let d = UserDefaults.standard
        accountId = nil
        displayName = nil
        email = nil
        provider = nil
        for key in ["auth.accountId", "auth.displayName", "auth.email", "auth.provider"] {
            d.removeObject(forKey: key)
        }
    }
}

// MARK: - Per-account game history

struct GameHistoryEntry: Codable, Identifiable {
    var id: String { "\(dateKey)|\(game)|\(detail)" }
    let dateKey: String   // "2026-11-26"
    let game: String      // "Word Trio Easy" / "Group Four"
    let detail: String    // "Won in 4" / "Lost — word was CRANE" / "Solved"
    let won: Bool
}

/// Finished-game records, stored per account: "history.<accountKey>".
enum GameHistory {
    private static func key() -> String { "history.\(AuthManager.currentStorageKey)" }

    static func record(dateKey: String, game: String, detail: String, won: Bool) {
        var entries = load()
        let entry = GameHistoryEntry(dateKey: dateKey, game: game, detail: detail, won: won)
        entries.removeAll { $0.dateKey == dateKey && $0.game == game }
        entries.append(entry)
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key())
        }
    }

    static func entries() -> [GameHistoryEntry] {
        load().sorted { $0.dateKey > $1.dateKey }
    }

    private static func load() -> [GameHistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: key()),
              let entries = try? JSONDecoder().decode([GameHistoryEntry].self, from: data)
        else { return [] }
        return entries
    }
}

// MARK: - Clear history (the user's self-serve button, 2026-12-03)

/// The engine behind the Account page's "Clear history" button
/// (History card). Wipes the CURRENT account's recorded plays,
/// per-game progress, stats and history, and the free-games
/// counter derived from them (back to 0 of 20) — and nothing
/// else: sign-in state ("auth.*"), the account itself, the
/// enabled-games choices ("acct.<id>.games.enabled.*") and Pro
/// ownership ("acct.<id>.premium.proOwned" / "premium.owned.*")
/// are not history and survive untouched, and no other account's
/// namespace is ever read or removed. Works for the guest
/// account exactly like a signed-in one.
enum AccountHistoryClear {
    /// Subtrees inside the account namespace that are NOT
    /// history and must survive the clear.
    private static let preservedSubtrees = [
        "games.enabled.",     // enabled-games choices stay
        "premium.proOwned",   // Pro ownership is a purchase, not history
        "premium.owned.",     // legacy per-game ownership flags (fold into Pro)
    ]

    /// Removes every history/progress store in `storageKey`'s
    /// namespace and returns the removed keys (tests + logs).
    /// The defaults and namespace are injectable so the unit
    /// test can prove the scoping on an isolated suite.
    @discardableResult
    static func clear(defaults: UserDefaults = .standard,
                      storageKey: String = AuthManager.currentStorageKey) -> [String] {
        let ns = "acct.\(storageKey)."
        var removed: [String] = []
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(ns) {
            let rest = String(key.dropFirst(ns.count))
            if preservedSubtrees.contains(where: { rest.hasPrefix($0) }) { continue }
            defaults.removeObject(forKey: key)
            removed.append(key)
        }
        // GameHistory lives outside the "acct." prefix.
        let historyKey = "history.\(storageKey)"
        if defaults.object(forKey: historyKey) != nil {
            defaults.removeObject(forKey: historyKey)
            removed.append(historyKey)
        }
        return removed.sorted()
    }
}
