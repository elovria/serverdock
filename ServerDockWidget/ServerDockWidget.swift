import AppIntents
import SwiftUI
import WidgetKit

struct WidgetServerEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Server" }
    static var defaultQuery: WidgetServerQuery { WidgetServerQuery() }

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WidgetServerQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [WidgetServerEntity] {
        let snapshots = WidgetSnapshotStore.loadLibrary()?.snapshots ?? []
        return identifiers.map { id in
            // Preserve a deleted selection instead of silently switching this
            // widget to the server selected in the main application.
            WidgetServerEntity(
                id: id,
                name: snapshots.first(where: { $0.serverID == id })?.serverName
                    ?? String(localized: "Unavailable server")
            )
        }
    }

    func suggestedEntities() async throws -> [WidgetServerEntity] {
        (WidgetSnapshotStore.loadLibrary()?.snapshots ?? []).compactMap { snapshot in
            guard let id = snapshot.serverID else { return nil }
            return WidgetServerEntity(id: id, name: snapshot.serverName)
        }
    }
}

struct SelectWidgetServerIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Server to Monitor" }
    static var description: IntentDescription {
        IntentDescription("Choose a server for this widget, or leave it unset to follow the main app.")
    }

    @Parameter(title: "Server", description: "Leave unset to follow the server selected in ServerDock.")
    var server: WidgetServerEntity?
}

private struct ServerDockEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    var configuredServer: WidgetServerEntity?
}

private struct ServerDockProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ServerDockEntry {
        ServerDockEntry(date: .now, snapshot: context.isPreview ? previewSnapshot : nil)
    }

    func snapshot(for configuration: SelectWidgetServerIntent, in context: Context) async -> ServerDockEntry {
        entry(for: configuration.server, isPreview: context.isPreview)
    }

    func entry(for server: WidgetServerEntity? = nil, isPreview: Bool) -> ServerDockEntry {
        ServerDockEntry(
            date: .now,
            snapshot: isPreview ? previewSnapshot : WidgetSnapshotStore.load(serverID: server?.id),
            configuredServer: server
        )
    }

    func timeline(for configuration: SelectWidgetServerIntent, in context: Context) async -> Timeline<ServerDockEntry> {
        timeline(for: configuration.server, isPreview: context.isPreview)
    }

    func timeline(for server: WidgetServerEntity? = nil, isPreview: Bool) -> Timeline<ServerDockEntry> {
        let now = Date.now
        let snapshot = isPreview ? previewSnapshot : WidgetSnapshotStore.load(serverID: server?.id)
        var dates = [now]
        if let snapshot {
            // Expiry still renders when the app stops publishing snapshots.
            // Views evaluate freshness at each timeline entry's own date.
            let transitions = [
                snapshot.hasMetrics || snapshot.hasTrafficData
                    ? ((snapshot.hasMetrics ? snapshot.metricsUpdatedAt : snapshot.trafficUpdatedAt) ?? snapshot.updatedAt)
                    .addingTimeInterval(WidgetSnapshot.metricsFreshnessInterval + 1) : nil,
                snapshot.hasTrafficData ? (snapshot.trafficUpdatedAt ?? snapshot.updatedAt)
                    .addingTimeInterval(WidgetSnapshot.trafficFreshnessInterval + 1) : nil
            ].compactMap { $0 }.filter { $0 > now }
            dates.append(contentsOf: Set(transitions).sorted())
        }
        let entries = dates.map {
            ServerDockEntry(date: $0, snapshot: snapshot, configuredServer: server)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60)))
    }

    private var previewSnapshot: WidgetSnapshot {
        WidgetSnapshot(server: .demo, metrics: .demo, traffic: .demo)
    }
}

// Existing widgets were registered without an intent. Keep that kind static
// so they continue working without deleting the user's widget configuration.
private struct FollowAppProvider: TimelineProvider {
    func placeholder(in context: Context) -> ServerDockEntry {
        ServerDockProvider().placeholder(in: context)
    }

    func getSnapshot(in context: Context, completion: @escaping (ServerDockEntry) -> Void) {
        completion(ServerDockProvider().entry(isPreview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ServerDockEntry>) -> Void) {
        completion(ServerDockProvider().timeline(isPreview: context.isPreview))
    }
}

private struct ServerDockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ServerDockEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemSmall:
                    small(snapshot)
                case .systemMedium:
                    medium(snapshot)
                default:
                    large(snapshot)
                }
            } else if entry.configuredServer != nil {
                ContentUnavailableView(
                    "Server unavailable",
                    systemImage: "server.rack",
                    description: Text("This server was removed. Edit the widget to choose another server.")
                )
            } else {
                ContentUnavailableView("No snapshot", systemImage: "server.rack", description: Text("Open ServerDock to collect data."))
            }
        }
        .containerBackground(.background, for: .widget)
    }

    private func small(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            serverHeading(snapshot)
            VStack(spacing: 2) {
                metric("CPU", snapshot.cpuUsage, snapshot: snapshot)
                metric("RAM", snapshot.memoryUsage, snapshot: snapshot)
            }
            .font(.caption)
            Spacer(minLength: 0)
            if snapshot.hasTrafficData {
                Text(snapshot.trafficUsed.byteString)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if snapshot.trafficLimit > 0 {
                    Text("of \(snapshot.trafficLimit.byteString)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Quota unavailable")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Traffic is not available")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if snapshot.hasTrafficData && !snapshot.trafficAreFresh(at: entry.date) {
                trafficTimestamp(snapshot)
            } else {
                updatedTimestamp(snapshot)
            }
        }
    }

    private func medium(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            mediumContent(snapshot)
            updatedTimestamp(snapshot)
        }
    }

    private func mediumContent(_ snapshot: WidgetSnapshot) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                serverHeading(snapshot)
                metric("CPU", snapshot.cpuUsage, snapshot: snapshot)
                metric("RAM", snapshot.memoryUsage, snapshot: snapshot)
                metric("Disk", snapshot.diskUsage, snapshot: snapshot)
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Monthly Traffic")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if snapshot.hasTrafficData {
                    Text(snapshot.trafficUsed.byteString)
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if snapshot.trafficLimit > 0 {
                        WidgetProgressBar(value: trafficPercentage(snapshot))
                        Text("\(trafficPercentage(snapshot), format: .percent.precision(.fractionLength(0))) used")
                            .font(.caption)
                    } else {
                        Text("Quota unavailable")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !snapshot.trafficAreFresh(at: entry.date) {
                        trafficTimestamp(snapshot)
                    }
                } else {
                    Text("Traffic is not available")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func large(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            mediumContent(snapshot)
            Divider()
            HStack {
                Label(metricsAvailable(snapshot) ? snapshot.downloadRate.rateString : "—", systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(.blue)
                    .accessibilityLabel("Download rate")
                    .accessibilityValue(metricsAvailable(snapshot) ? snapshot.downloadRate.rateString : String(localized: "Not available"))
                Spacer()
                Label(metricsAvailable(snapshot) ? snapshot.uploadRate.rateString : "—", systemImage: "arrow.up.circle.fill")
                    .foregroundStyle(.mint)
                    .accessibilityLabel("Upload rate")
                    .accessibilityValue(metricsAvailable(snapshot) ? snapshot.uploadRate.rateString : String(localized: "Not available"))
            }
            .font(.headline)
            Spacer(minLength: 0)
            updatedTimestamp(snapshot)
        }
    }

    private func serverHeading(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.serverName)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: 4) {
                Circle().fill(statusColor(snapshot)).frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(statusTitle(snapshot))
                    .lineLimit(1)
            }
            .font(.caption2)
            .foregroundStyle(.primary)
        }
    }

    private func metric(_ label: LocalizedStringKey, _ value: Double, snapshot: WidgetSnapshot) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if metricsAvailable(snapshot) {
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            } else {
                Text("—")
                    .accessibilityLabel("Not available")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func updatedTimestamp(_ snapshot: WidgetSnapshot) -> some View {
        Group {
            if snapshot.hasMetrics || snapshot.hasTrafficData {
                Text("Updated \(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))")
            } else {
                Text("Waiting for data")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func trafficTimestamp(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: "clock.badge.exclamationmark")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text("Traffic may be stale")
            }
            Text("Traffic updated \((snapshot.trafficUpdatedAt ?? snapshot.updatedAt).formatted(date: .abbreviated, time: .shortened))")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.secondary)
        }
        .font(.caption2)
    }

    private func metricsAvailable(_ snapshot: WidgetSnapshot) -> Bool {
        snapshot.metricsAreFresh(at: entry.date) && snapshot.status(at: entry.date) == .online
    }

    private func statusTitle(_ snapshot: WidgetSnapshot) -> LocalizedStringKey {
        switch snapshot.status(at: entry.date) {
        case .online: "Online"
        case .offline: "Offline"
        case .paused: "Monitoring paused"
        case .needsAttention: "Needs attention"
        case .stale: "Data outdated"
        case .waiting: "Waiting for data"
        }
    }

    private func statusColor(_ snapshot: WidgetSnapshot) -> Color {
        switch snapshot.status(at: entry.date) {
        case .online: .green
        case .needsAttention, .stale: .orange
        case .offline, .paused, .waiting: .secondary
        }
    }

    private func trafficPercentage(_ snapshot: WidgetSnapshot) -> Double {
        guard snapshot.trafficLimit > 0 else { return 0 }
        return min(Double(snapshot.trafficUsed) / Double(snapshot.trafficLimit), 1)
    }
}

private struct WidgetProgressBar: View {
    let value: Double

    private var normalizedValue: Double {
        min(max(value, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.primary.opacity(0.18))
                Capsule()
                    .fill(.primary.opacity(0.9))
                    .frame(width: proxy.size.width * normalizedValue)
            }
        }
        .frame(height: 7)
        .accessibilityElement()
        .accessibilityLabel("Monthly traffic used")
        .accessibilityValue(Text(normalizedValue, format: .percent.precision(.fractionLength(0))))
    }
}

private struct ServerDockWidget: Widget {
    let kind = "BWMonitorWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FollowAppProvider()) { entry in
            ServerDockWidgetView(entry: entry)
        }
        .configurationDisplayName("ServerDock — Follow App")
        .description("Follows the server selected in ServerDock, with live metrics and monthly traffic at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct ServerDockServerWidget: Widget {
    let kind = "ServerDockServerWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectWidgetServerIntent.self, provider: ServerDockProvider()) { entry in
            ServerDockWidgetView(entry: entry)
        }
        .configurationDisplayName("ServerDock — Select Server")
        .description("Choose a server for each widget, with live metrics and monthly traffic at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct ServerDockWidgetBundle: WidgetBundle {
    var body: some Widget {
        ServerDockWidget()
        ServerDockServerWidget()
    }
}
