import SwiftUI

@main
struct SaySplitApp: App {
    @StateObject private var auth = AuthManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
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
