import WidgetKit
import SwiftUI
import ActivityKit

// MARK: - Home Screen Widget (Works on iPhone 12–17)

struct TorWidgetEntry: TimelineEntry {
    let date: Date
    let status: String
    let subtitle: String
}

struct TorWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> TorWidgetEntry {
        TorWidgetEntry(date: .now, status: "DarkOnion", subtitle: "Tor готов к запуску")
    }

    func getSnapshot(in context: Context, completion: @escaping (TorWidgetEntry) -> Void) {
        completion(TorWidgetEntry(date: .now, status: "DarkOnion", subtitle: "Быстрый доступ • Tor"))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TorWidgetEntry>) -> Void) {
        let entry = TorWidgetEntry(date: .now, status: "DarkOnion", subtitle: "Нажмите для запуска Tor")
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct TorWidgetView: View {
    var entry: TorWidgetProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 0.20, green: 0.83, blue: 0.60))
                Spacer()
                Text("TOR")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            Spacer()
            Text(entry.status)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(entry.subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
        }
        .padding(14)
        .containerBackground(Color.black, for: .widget)
        .widgetURL(URL(string: "darkonion://tor-connect"))
    }
}

struct DarkOnionHomeWidget: Widget {
    let kind = "DarkOnionHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TorWidgetProvider()) { entry in
            TorWidgetView(entry: entry)
        }
        .configurationDisplayName("DarkOnion Tor")
        .description("Быстрый запуск браузера и подключения к сети Tor.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Live Activity & Interactive Dynamic Island (iPhone 14 Pro – 17 Pro Max, Lock Screen on iPhone 12+)

struct DarkOnionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TorActivityAttributes.self) { context in
            // Lock Screen / Banner presentation (works on iPhone 12 too!)
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(context.state.isConnected ? Color.green.opacity(0.22) : Color.white.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: context.state.isConnected ? "checkmark.shield.fill" : (context.state.isError ? "exclamationmark.shield.fill" : "shield.lefthalf.filled"))
                        .foregroundStyle(context.state.isConnected ? Color.green : (context.state.isError ? Color.red : Color.yellow))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.statusText)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(context.state.transportLabel) • \(context.state.isConnected ? "\(context.state.latencyMs) мс" : "\(context.state.progress)%")")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.72))
                }
                Spacer()
                Link(destination: URL(string: "darkonion://tor-new-circuit")!) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Circle().fill(Color.white.opacity(0.16)))
                }
            }
            .padding(14)
            .activityBackgroundTint(Color.black)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.isConnected ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                            .foregroundStyle(context.state.isConnected ? .green : .yellow)
                        Text("DarkOnion")
                            .font(.system(size: 13, weight: .bold))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.isConnected ? "\(context.state.latencyMs) мс" : "\(context.state.progress)%")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(context.state.isConnected ? .green : .yellow)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if !context.state.isConnected {
                            ProgressView(value: Double(max(5, context.state.progress)) / 100.0)
                                .tint(.green)
                        }
                        HStack {
                            Text(context.state.transportLabel)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Link("Новая цепочка", destination: URL(string: "darkonion://tor-new-circuit")!)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.green)
                            Link("Управление", destination: URL(string: "darkonion://tor-open")!)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.leading, 8)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.isConnected ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                    .foregroundStyle(context.state.isConnected ? .green : (context.state.isError ? .red : .yellow))
            } compactTrailing: {
                Text(context.state.isConnected ? "\(context.state.latencyMs)ms" : "\(context.state.progress)%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            } minimal: {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(context.state.isConnected ? .green : .yellow)
            }
            .widgetURL(URL(string: "darkonion://tor-open"))
        }
    }
}

@main
struct DarkOnionWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DarkOnionHomeWidget()
        DarkOnionLiveActivity()
    }
}
