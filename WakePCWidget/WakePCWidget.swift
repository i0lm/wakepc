import AppIntents
import Foundation
import SwiftUI
import WidgetKit

struct WakePCEntry: TimelineEntry {
    let date: Date
    let record: WakeRecord?
}

struct WakePCProvider: TimelineProvider {
    func placeholder(in context: Context) -> WakePCEntry {
        WakePCEntry(date: Date(), record: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (WakePCEntry) -> Void) {
        completion(WakePCEntry(date: Date(), record: context.isPreview ? nil : recentRecord()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WakePCEntry>) -> Void) {
        let now = Date()
        let record = recentRecord()
        var entries = [WakePCEntry(date: now, record: record)]
        if let record {
            entries.append(WakePCEntry(date: record.date.addingTimeInterval(60), record: nil))
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func recentRecord() -> WakeRecord? {
        guard let record = WakeRecord.load(),
              Date().timeIntervalSince(record.date) < 60 else { return nil }
        return record
    }
}

struct WakePCWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WakePCEntry

    private var config: WakeConfig { .default }

    var body: some View {
        Button(intent: WakePCIntent()) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wake \(config.name)")
        .accessibilityHint("Sends a wake signal to your PC without opening the app.")
        .containerBackground(for: .widget) {
            if family == .systemSmall {
                Color(uiColor: .secondarySystemBackground)
            } else {
                Color.clear
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .widgetAccentable()
            }
        case .accessoryRectangular:
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .widgetAccentable()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wake PC")
                        .font(.headline)
                        .widgetAccentable()
                    Text(statusText)
                        .font(.caption)
                        .lineLimit(2)
                    if let record = entry.record {
                        Text(record.date, style: .time)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 48, height: 48)
                        .background(.fill.tertiary, in: Circle())
                        .widgetAccentable()
                    Spacer(minLength: 0)
                    Image(systemName: "desktopcomputer")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                Text("Wake PC")
                    .font(.headline)
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if let record = entry.record {
                        Text(record.date, style: .time)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var symbol: String {
        guard let record = entry.record else { return "power" }
        return record.succeeded ? "checkmark" : "exclamationmark.triangle"
    }

    private var statusText: String {
        guard let record = entry.record else { return config.name }
        if !record.succeeded {
            return "Couldn't send. Check Wi-Fi."
        }
        return record.message
    }
}

struct WakePCWidget: Widget {
    let kind = "WakePCWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WakePCProvider()) { entry in
            WakePCWidgetView(entry: entry)
        }
        .configurationDisplayName("Wake PC")
        .description("Turn on your Windows PC over your home network.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .systemSmall])
    }
}

@main
struct WakePCWidgetBundle: WidgetBundle {
    var body: some Widget {
        WakePCWidget()
    }
}
