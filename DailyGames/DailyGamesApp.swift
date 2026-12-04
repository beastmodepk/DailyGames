import SwiftUI

/// ONE-TIME fresh-start reset (user's order, 2026-12-02 for
/// Build 411; ordered AGAIN on 2026-12-03 for this build: "make
/// sure i have no history in the app"). The first launch of THIS
/// build wipes every local store — every account namespace
/// (guest and signed-in), played dates, per-game progress and
/// history, the free-games counter back to 0 of 20,
/// enabled-games back to defaults, Pro state, and the
/// onboarding-seen flag — so the build starts from a truly clean
/// slate, onboarding included. From this build on, the Account
/// page's Clear history button is the user's self-serve route;
/// no further wipe is baked in unless he orders one.
/// It is keyed to a build-specific marker written AFTER the
/// wipe: the wipe can never erase the marker, and the marker's
/// presence is what stops any later launch (this build or any
/// later one) from ever wiping again.
enum FreshStartReset {
    /// Marker key for THIS build's reset (the 2026-12-02 build
    /// fired under "freshstart.reset.20261202.v1"; this build
    /// fires once under its own new key). A future fresh start
    /// would ship under a new key; this one never fires twice.
    static let markerKey = "freshstart.reset.20261203.v1"

    /// Wipes when the marker is absent; returns whether it
    /// wiped. The defaults and domain are injectable so the unit
    /// test can prove the fire-exactly-once behaviour on an
    /// isolated suite without touching the real store.
    @discardableResult
    static func runIfNeeded(defaults: UserDefaults = .standard,
                            appDomain: String? = Bundle.main.bundleIdentifier) -> Bool {
        guard !defaults.bool(forKey: markerKey) else { return false }
        // 1. The whole app domain: every account namespace and
        //    app-level flag lives in UserDefaults.
        if let appDomain {
            defaults.removePersistentDomain(forName: appDomain)
        }
        // 2. The widget's App Group record: a stale daily status
        //    must not survive into the fresh start.
        if let suite = UserDefaults(suiteName: DailyStatusStore.appGroupID) {
            suite.removeObject(forKey: DailyStatusStore.recordKey)
        }
        // 3. The marker goes down AFTER the wipe — written any
        //    earlier, the wipe would erase it and the reset
        //    would fire again on the next launch.
        defaults.set(true, forKey: markerKey)
        defaults.synchronize()
        return true
    }
}

/// The orientation hook (platformer rebuild, 2026-12-04):
/// the app reports OrientationLock's mask — portrait for
/// every screen except Rooftop Runner, which requests
/// landscape while it is on screen and hands portrait back
/// when it leaves. No global Info.plist orientation change:
/// the plist already lists landscape as supported, and this
/// mask is what keeps the rest of the app from rotating.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

@main
struct DailyGamesApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthManager()
    @Environment(\.scenePhase) private var scenePhase
    /// First-run onboarding gate (see OnboardingGate): true only
    /// for a genuinely new player — upgraders with any recorded
    /// played dates get the flag set silently and never see it.
    /// Initialised in init() so the fresh-start reset runs first.
    @State private var showOnboarding: Bool

    init() {
        // The one-time fresh-start reset runs FIRST: on this
        // build's first launch it wipes every local store, so
        // the onboarding gate below is evaluated against the
        // wiped state and the flow runs again as part of the
        // clean slate.
        FreshStartReset.runIfNeeded()
        _showOnboarding = State(initialValue: OnboardingGate.shouldShow())
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showOnboarding {
                    OnboardingView { showOnboarding = false }
                        .environmentObject(auth)
                } else {
                    ContentView()
                        .environmentObject(auth)
                }
            }
            .onAppear {
                ReminderScheduler.sync()
                DailyStatusStore.refresh()
                // StoreKit: start the transaction listener, load
                // the Pro product, re-derive the entitlement.
                ProStore.shared.start()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Re-sync reminders whenever the app becomes active, so
            // finished puzzles stop being reminded about.
            if newPhase == .active {
                ReminderScheduler.sync()
                DailyStatusStore.refresh()
                // Foreground: the Pro entitlement is re-derived
                // (a purchase approved on another device, a
                // renewal or a revocation lands here).
                ProStore.shared.start()
            }
            // Publish the widget status on the way out too: this is
            // the write that captures a just-finished game before
            // the user looks at their home screen.
            if newPhase == .background {
                DailyStatusStore.refresh()
            }
        }
    }
}
