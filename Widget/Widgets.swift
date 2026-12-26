import WidgetKit
import SwiftUI

@main
struct PocketWidgets: WidgetBundle {
    var body: some Widget {
        ServerWidget()
        HealthWidget()
    }
}

// MARK: - timeline

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Feed.cached() }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
        // the gallery preview gets real numbers too when the server answers
        Task { completion(await Feed.load()) }
    }

    /// iOS allows roughly 40-70 refreshes a day per widget. Asking every 15 minutes burned
    /// through that and left the evening stale, so: half-hourly by day, every 2 hours at night.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void) {
        Task {
            let e = await Feed.load()
            let hour = Calendar.current.component(.hour, from: .now)
            let minutes: Double = hour < 6 ? 120 : e.isOld ? 20 : 30
            var entries = [e]
            // if iOS skips refreshes, the widget still flips to its "old data" look by itself
            if let t = e.fetchedAt, !e.isOld {
                entries.append(Entry(date: t.addingTimeInterval(Entry.oldAfter + 1), data: e.data, fetchedAt: t))
            }
            completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(minutes * 60))))
        }
    }
}

// MARK: - Server widget

struct ServerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "server", provider: Provider()) { e in
            FamilyReader { f in ServerWidgetView(entry: e, family: f).modifier(DarkOnHomeScreen(family: f)) }
                .containerBackground(for: .widget) { WBackground(accent: Theme.cpu) }
                .widgetURL(URL(string: "pocketdash://server"))
        }
        .configurationDisplayName("Server")
        .description("CPU, memory, disk and whether everything is up.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Health widget

struct HealthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "health", provider: Provider()) { e in
            FamilyReader { f in HealthWidgetView(entry: e, family: f).modifier(DarkOnHomeScreen(family: f)) }
                .containerBackground(for: .widget) { WBackground(accent: Theme.heart) }
                .widgetURL(URL(string: "pocketdash://health"))
        }
        .configurationDisplayName("Health")
        .description("Steps, cardio and last night's sleep.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}


/// Hands the current widget family to views that take it as a parameter.
struct FamilyReader<C: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder var content: (WidgetFamily) -> C
    var body: some View { content(family) }
}
