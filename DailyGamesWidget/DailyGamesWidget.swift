import WidgetKit
import SwiftUI

// Daily Games home-screen widget (Item 7): today's status across
// the user's ENABLED games, and a tap-through into the app on the
// game's own tab.
//
// The widget reads the daily-status record the app publishes into
// the App Group container (see DailyGames/DailyStatus.swift — the
// JSON shape, group id and key are shared by convention; keep the
// two sides in sync). It never computes game state itself.
//
// Styling: widgets get the system's glass-leaning surfaces via the
// standard container background — an approximation of the app's
// Liquid Glass / modernist skin within what WidgetKit allows
// (widgets can't run the app's glassEffect code).

private struct WidgetGameStatus: Codable, Equatable {
    let id: String
    let title: String
    let done: Bool
}

private struct WidgetSnapshot: Codable, Equatable {
    let date: String
    let account: String
    let games: [WidgetGameStatus]
    var doneCount: Int { games.filter(\.done).count }

    static let placeholder = WidgetSnapshot(date: "", account: "guest", games: [
        WidgetGameStatus(id: "wordTrio", title: "Word Trio", done: true),
        WidgetGameStatus(id: "groupFour", title: "Group Four", done: false),
    ])
    static let empty = WidgetSnapshot(date: "", account: "guest", games: [
        WidgetGameStatus(id: "wordTrio", title: "Word Trio", done: false),
    ])
}

private enum WidgetStatusReader {
    static let appGroupID = "group.com.parthey.dailygames"
    static let recordKey = "dailyStatus.v1"

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    static func read() -> WidgetSnapshot? {
        guard let suite = UserDefaults(suiteName: appGroupID),
              let data = suite.data(forKey: recordKey),
              let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        else { return nil }
        // A record from a previous day is stale. Until the app
        // rewrites it (launch / foreground / background), show the
        // same games as not-yet-done rather than yesterday's ticks.
        guard snap.date != todayKey() else { return snap }
        return WidgetSnapshot(
            date: todayKey(), account: snap.account,
            games: snap.games.map { WidgetGameStatus(id: $0.id, title: $0.title, done: false) })
    }
}

private struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(StatusEntry(date: Date(), snapshot: WidgetStatusReader.read() ?? .empty))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let entry = StatusEntry(date: Date(), snapshot: WidgetStatusReader.read() ?? .empty)
        // Refresh at the next local midnight so a new day starts
        // with a clean board; the app also reloads timelines
        // whenever it publishes fresh status.
        let midnight = Calendar.current.nextDate(
            after: Date(), matching: DateComponents(hour: 0, minute: 0),
            matchingPolicy: .nextTime) ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(midnight)))
    }
}

private struct WidgetRootView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        switch family {
        case .systemMedium:
            MediumView(snapshot: entry.snapshot)
        default:
            SmallView(snapshot: entry.snapshot)
        }
    }
}

/// Small: the day at a glance — "2 of 4 done today". The whole
/// widget taps through to the app (Word Trio / home).
/// The Dot Matrix identity mark, widget-sized: a 3×3 grid of
/// small tiles (thin white outlines — dots don't resolve at
/// this size) with the centre tile solid red. Mirrors the app
/// icon; drawn in code so the widget needs no image asset.
private struct WidgetMark: View {
    var body: some View {
        VStack(spacing: 1.5) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 1.5) {
                    ForEach(0..<3, id: \.self) { col in
                        if row == 1 && col == 1 {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Color(red: 0.898, green: 0.196, blue: 0.176))
                                .frame(width: 4.5, height: 4.5)
                        } else {
                            RoundedRectangle(cornerRadius: 1)
                                .strokeBorder(Color.white.opacity(0.55), lineWidth: 0.8)
                                .frame(width: 4.5, height: 4.5)
                        }
                    }
                }
            }
        }
    }
}

private struct SmallView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        // Dot Matrix language (2026-12-03): mono title, white
        // text on the black ground, done marks in the one red.
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                WidgetMark()
                Text("Daily Games")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
            }
            Text("\(snapshot.doneCount) of \(snapshot.games.count) done today")
                .font(.title3.bold())
                .foregroundStyle(Color.white)
            HStack(spacing: 5) {
                ForEach(snapshot.games, id: \.id) { game in
                    Image(systemName: game.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(game.done
                                         ? Color(red: 0.898, green: 0.196, blue: 0.176)
                                         : Color.white.opacity(0.45))
                }
            }
            if snapshot.doneCount == snapshot.games.count {
                Text("All done — nice.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "wordgames://home"))
    }
}

/// Medium: one row per enabled game, each row a deep link into
/// that game's tab (a disabled game can't be linked — it isn't in
/// the record at all, mirroring the tab bar).
private struct MediumView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                WidgetMark()
                Text("Daily Games — today")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
                Spacer()
                Text("\(snapshot.doneCount)/\(snapshot.games.count)")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            ForEach(snapshot.games, id: \.id) { game in
                Link(destination: URL(string: "wordgames://game/\(game.id)")!) {
                    HStack(spacing: 8) {
                        Image(systemName: game.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(game.done
                                             ? Color(red: 0.898, green: 0.196, blue: 0.176)
                                             : Color.white.opacity(0.45))
                        Text(game.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.white)
                        Spacer()
                        Text(game.done ? "Done" : "Play")
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@main
struct DailyGamesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyGamesWidget", provider: Provider()) { entry in
            WidgetRootView(entry: entry)
                .containerBackground(Color(red: 0.043, green: 0.043, blue: 0.043), for: .widget)
        }
        .configurationDisplayName("Daily Games — Today")
        .description("Which of today's games you've finished — tap to jump straight in.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
