import SwiftUI

@main
struct SaySplitApp: App {
    @StateObject private var auth = AuthManager()
    @Environment(\.scenePhase) private var scenePhase
    /// First-run onboarding gate (see OnboardingGate): true only
    /// for a genuinely new player — upgraders with any recorded
    /// played dates get the flag set silently and never see it.
    @State private var showOnboarding = OnboardingGate.shouldShow()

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
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Re-sync reminders whenever the app becomes active, so
            // finished puzzles stop being reminded about.
            if newPhase == .active {
                ReminderScheduler.sync()
                DailyStatusStore.refresh()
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
