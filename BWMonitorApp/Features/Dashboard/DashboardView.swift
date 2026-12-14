import AppKit
import Charts
import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let server = state.selectedServer {
                    ServerHeader(server: server)
                    ConnectionStatusCard(server: server)
                    if let metrics = state.selectedMetrics {
                        ResourceRow(metrics: metrics)
                        HStack(alignment: .top, spacing: 16) {
                            HistoryOverview(records: state.history, range: $state.historyRange)
                            ActivitySummary(metrics: metrics)
                                .frame(minWidth: 215, idealWidth: 252, maxWidth: 268)
                        }
                    } else if !state.history.isEmpty {
                        HistoryOverview(records: state.history, range: $state.historyRange)
                    }

                    if let traffic = state.selectedTraffic {
                        TrafficSection(traffic: traffic, records: state.history)
                        if let issue = state.selectedTrafficIssue {
                            TrafficIssueCard(message: issue, hasCachedData: true)
                        }
                    } else if let traffic = state.selectedAWSTraffic {
                        AWSTrafficSection(traffic: traffic, issue: state.selectedTrafficIssue)
                    } else if let traffic = state.selectedCloudTraffic {
                        CloudTrafficSection(provider: server.provider, traffic: traffic, issue: state.selectedTrafficIssue)
                    } else if let issue = state.selectedTrafficIssue {
                        TrafficIssueCard(message: issue, hasCachedData: false)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1_360, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        .background(Color.primary.opacity(0.025))
    }
}

private struct ServerHeader: View {
    @EnvironmentObject private var state: AppState
    let server: Server

    var body: some View {
        let trusted = state.isDemoMode || state.ssh.isTrusted(server)
        HStack(spacing: 14) {
            Image(systemName: "server.rack")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 54, height: 54)
                .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(server.name)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .lineLimit(1).truncationMode(.middle).help(server.name)
                    ConnectionBadge(connection: state.selectedConnection, trusted: trusted)
                        .fixedSize()
                    if state.isDemoMode {
                        Text("Demo").font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    Text(verbatim: server.host).font(.callout.monospaced()).help(server.host)
                    Text("·")
                    Text(server.operatingSystem).help(server.operatingSystem)
                    if server.provider.supportsTrafficAPI {
                        Text("·")
                        let updated = state.selectedTraffic != nil || state.selectedAWSTraffic != nil || state.selectedCloudTraffic != nil
                        HStack(spacing: 4) {
                            if state.selectedTrafficIssue != nil {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            } else if updated {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            Text(verbatim: server.provider == .bandwagonHost ? "KiwiVM" : server.provider.rawValue)
                        }
                    }
                }
                .lineLimit(1).truncationMode(.middle).font(.callout)
                .foregroundStyle(.secondary).textSelection(.enabled)
            }
            .contextMenu { ServerCopyActions(server: server) }
            Spacer(minLength: 0)
            if let metrics = state.selectedMetrics {
                VStack(alignment: .trailing, spacing: 5) {
                    Label(BWFormat.duration(metrics.uptime), systemImage: "clock")
                        .font(.headline).monospacedDigit()
                        .help("Uptime")
                        .accessibilityLabel(Text("Uptime") + Text(" ") + Text(BWFormat.duration(metrics.uptime)))
                    Text("Sampled at \(metrics.timestamp, format: .dateTime.hour().minute().second())")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                .fixedSize()
                Divider().frame(height: 34)
            }
            ControlGroup {
                Button("Files", systemImage: "folder") { state.selection = .files }
                    .help("Files")
                Button("New Terminal", systemImage: "terminal") {
                    state.selection = .terminal
                    state.openTerminal(for: server)
                }
                .help("New Terminal")
                .disabled(!trusted || state.isDemoMode)
            }
            .labelStyle(.iconOnly)
            .controlSize(.large)
            .fixedSize()
        }
        .padding(.bottom, 2)
    }

}

struct ServerCopyActions: View {
    let server: Server

    var body: some View {
        Button("Copy Host", systemImage: "doc.on.doc") { copy(server.host) }
        Button("Copy Server ID", systemImage: "number") { copy(server.id.uuidString) }
        Button("Copy Status Command", systemImage: "terminal") { copy("serverdock status \(server.id.uuidString)") }
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}

struct ResourceRow: View {
    let metrics: ServerMetrics

    var body: some View {
        HStack(spacing: 0) {
            GaugeMetric(title: "CPU", value: metrics.cpuUsage, detail: "\(metrics.cpuCores) logical cores", tint: .blue)
                .help(Text("\(metrics.cpuCores) cores  ·  user \(metrics.cpuUser.formatted(BWFormat.percentage))  ·  system \(metrics.cpuSystem.formatted(BWFormat.percentage))"))
            Divider().padding(.vertical, 16)
            GaugeMetric(title: "Memory", value: metrics.memoryPercentage,
                        detail: "\(metrics.memoryUsed.byteString) / \(metrics.memoryTotal.byteString)", tint: .purple, symbol: "memorychip")
            Divider().padding(.vertical, 16)
            GaugeMetric(title: "Disk", value: metrics.diskPercentage,
                        detail: "\(metrics.diskUsed.byteString) / \(metrics.diskTotal.byteString)", tint: .orange, symbol: "internaldrive")
            Divider().padding(.vertical, 16)
            GaugeMetric(title: "Swap", value: metrics.swapPercentage,
                        detail: metrics.swapTotal == 0 ? "No swap" : "\(metrics.swapUsed.byteString) / \(metrics.swapTotal.byteString)",
                        tint: .teal, symbol: "arrow.left.arrow.right")
        }
        .fixedSize(horizontal: false, vertical: true)
        .monitorPanel()
    }
}

private struct ActivitySummary: View {
    let metrics: ServerMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Network").font(.title3.weight(.semibold))
                Spacer()
                Text(metrics.networkInterface).font(.callout.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            rate("Download", value: metrics.networkDownloadRate, symbol: "arrow.down.circle.fill", tint: .blue)
            rate("Upload", value: metrics.networkUploadRate, symbol: "arrow.up.circle.fill", tint: .teal)
            Spacer(minLength: 0)
            Divider()
            Spacer(minLength: 0)
            Text("Load Average").font(.headline)
            HStack {
                load("1 min", metrics.load1)
                Spacer()
                load("5 min", metrics.load5)
                Spacer()
                load("15 min", metrics.load15)
            }
        }
        .padding(18)
        .frame(height: 252)
        .monitorPanel()
    }

    private func rate(_ title: LocalizedStringKey, value: Double, symbol: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text(value.rateString).font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private func load(_ label: LocalizedStringKey, _ value: Double) -> some View {
        VStack(spacing: 4) {
            Text(value, format: .number.precision(.fractionLength(2)))
                .font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct TrafficIssueCard: View {
    let message: String
    let hasCachedData: Bool

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(hasCachedData ? "Traffic may be stale" : "Traffic is not available")
                    .font(.headline)
                Text(message)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct TrafficSection: View {
    let traffic: BandwagonTraffic
    let records: [MetricRecord]

    private var forecast: TrafficForecast {
        TrafficForecaster.forecast(
            current: traffic,
            recentDailyUsage: records.dailyTraffic
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Monthly Traffic")
                    .font(.title2.weight(.semibold))
                Spacer()
                Text("Resets \(traffic.nextReset, format: .dateTime.month(.abbreviated).day())")
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .lastTextBaseline, spacing: 7) {
                Text(traffic.used.byteString)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("of \(traffic.limit.byteString)")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(traffic.usagePercentage, format: BWFormat.percentage)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            UsageBar(value: traffic.usagePercentage, tint: traffic.usagePercentage >= 0.8 ? .orange : .green)
            HStack {
                Text("\(traffic.remaining.byteString) remaining")
                Spacer()
                if forecast.isAtRisk {
                    Label("Projected to exceed plan", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Label("On track for this cycle", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .font(.callout)
        }
        .padding(18)
        .monitorPanel()
    }
}

struct AWSTrafficSection: View {
    let traffic: AWSMonthlyTraffic
    let issue: String?

    private var quotaLabel: String {
        guard let limit = traffic.limit else { return NSLocalizedString("Quota unavailable", comment: "AWS traffic quota") }
        let source = traffic.quotaSource == .override
            ? NSLocalizedString("manual override", comment: "AWS quota source")
            : NSLocalizedString("bundle allowance", comment: "AWS quota source")
        return "\(limit.byteString) · \(source)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("AWS Monthly Traffic")
                    .font(.title2.weight(.semibold))
                Spacer()
                (Text("Resets ") + Text(traffic.nextReset, format: .dateTime.month(.abbreviated).day()) + Text(" UTC"))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 26) {
                trafficValue("Inbound", traffic.inbound, color: .blue)
                trafficValue("Outbound", traffic.outbound, color: .mint)
                trafficValue("Total", traffic.used, color: .primary)
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Monthly quota").font(.caption).foregroundStyle(.secondary)
                    Text(quotaLabel).font(.callout.weight(.medium))
                }
            }
            if let percentage = traffic.usagePercentage {
                UsageBar(value: percentage, tint: percentage >= 0.8 ? .orange : .green)
                HStack {
                    Text(percentage, format: BWFormat.percentage)
                    Spacer()
                    if let remaining = traffic.remaining { Text("\(remaining.byteString) remaining") }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if traffic.points.count > 1 {
                Chart(traffic.points) { point in
                    LineMark(x: .value("Time", point.timestamp), y: .value("Inbound", point.inbound))
                        .foregroundStyle(.blue)
                    LineMark(x: .value("Time", point.timestamp), y: .value("Outbound", point.outbound))
                        .foregroundStyle(.mint)
                }
                .frame(height: 150)
                .accessibilityLabel("AWS monthly inbound and outbound traffic history")
            }
            HStack {
                if let latest = traffic.latestDataPoint {
                    Text("Latest AWS data point ") + Text(latest, style: .relative) + Text(" ago")
                } else {
                    Text("AWS has not returned a data point yet")
                }
                Spacer()
                Text("Refreshed ") + Text(traffic.lastUpdated, style: .relative) + Text(" ago")
            }
            .font(.caption)
            .foregroundStyle(traffic.isStale() ? .orange : .secondary)
            if let issue {
                TrafficIssueCard(message: issue, hasCachedData: true)
            }
        }
        .padding(18)
        .monitorPanel()
    }

    private func trafficValue(_ label: LocalizedStringKey, _ value: UInt64, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value.byteString).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
    }
}

struct CloudTrafficSection: View {
    let provider: ServerProvider
    let traffic: CloudProviderTraffic
    let issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(provider.rawValue + " · " + NSLocalizedString("Monthly Traffic", comment: "Cloud traffic title"))
                    .font(.title2.weight(.semibold))
                Spacer()
                if provider == .hetznerCloud {
                    Text("Calendar-month billing").foregroundStyle(.secondary)
                } else {
                    (Text("Resets ") + Text(traffic.nextReset, format: .dateTime.month(.abbreviated).day()) + Text(" UTC"))
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 26) {
                value("Inbound", traffic.inbound, color: .blue)
                value("Outbound", traffic.outbound, color: .mint)
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Monthly quota").font(.caption).foregroundStyle(.secondary)
                    Text(traffic.limit?.byteString ?? NSLocalizedString("Quota unavailable", comment: "Cloud quota"))
                        .font(.callout.weight(.medium))
                    Text(traffic.quotaSource == "override" ? "manual override" : "provider allowance")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let percentage = traffic.usagePercentage {
                UsageBar(value: percentage, tint: percentage >= 0.8 ? .orange : .green)
                HStack {
                    Text(percentage, format: BWFormat.percentage)
                    Spacer()
                    if let remaining = traffic.remaining { Text("\(remaining.byteString) remaining") }
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            Text(provider == .vultr
                 ? "Outgoing traffic is compared with the instance plan allowance. Vultr's shared account pool and hourly allocation may differ."
                 : "Only outgoing traffic counts toward the allowance. Incoming traffic is displayed separately.")
                .font(.caption).foregroundStyle(.secondary)
            if let latest = traffic.latestDataPoint {
                (Text("Latest daily record ") + Text(latest, format: .dateTime.year().month().day()) + Text(" UTC"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            (Text("Refreshed ") + Text(traffic.lastUpdated, style: .relative) + Text(" ago"))
                .font(.caption).foregroundStyle(.secondary)
            if let issue { TrafficIssueCard(message: issue, hasCachedData: true) }
        }
        .padding(18)
        .monitorPanel()
    }

    private func value(_ label: LocalizedStringKey, _ bytes: UInt64?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(bytes?.byteString ?? "—").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
    }
}

struct HistoryOverview: View {
    let records: [MetricRecord]
    @Binding var range: HistoryRange
    var height: CGFloat = 252

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Resource History")
                    .font(.title3.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                RangePicker(range: $range)
            }
            if records.isEmpty {
                Text("No samples in this range")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ResourcePlot(records: records)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .monitorPanel()
    }
}

/// History is ordered and append-only within the retention window. Reuse the
/// plot between writes, even while the live metrics refresh every few seconds.
private struct ResourcePlot: View {
    let records: [MetricRecord]
    @State private var inspected: MetricRecord?

    var body: some View {
        let current = inspected ?? records.last
        HStack(spacing: 14) {
            legend("CPU", value: current?.cpuUsage, color: .blue)
            legend("Memory", value: current?.memoryUsage, color: .purple)
            Spacer(minLength: 0)
            if let current {
                Text(current.timestamp, format: .dateTime.month().day().hour().minute())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .monospacedDigit()
        .font(.callout)
        ResourceLines(records: records, inspected: $inspected)
            .onChange(of: records.first?.id) { inspected = nil }
    }

    private func legend(_ title: LocalizedStringKey, value: Double?, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundStyle(.secondary)
            if let value { Text(value, format: BWFormat.percentage).fontWeight(.medium) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ResourceLines: View {
    let records: [MetricRecord]
    @Binding var inspected: MetricRecord?
    @State private var cpu: [MetricRecord] = []
    @State private var memory: [MetricRecord] = []
    @State private var ceiling = 1.0

    var body: some View {
        Chart {
            series(cpu, label: "CPU", field: \.cpuUsage, color: .blue)
            series(memory, label: "Memory", field: \.memoryUsage, color: .purple)
            if let inspected {
                RuleMark(x: .value("Time", inspected.timestamp))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                marker(inspected, field: \.cpuUsage, color: .blue)
                marker(inspected, field: \.memoryUsage, color: .purple)
            } else if let last = records.last {
                marker(last, field: \.cpuUsage, color: .blue)
                marker(last, field: \.memoryUsage, color: .purple)
            }
        }
        .chartYScale(domain: 0...ceiling)
        .chartXScale(range: .plotDimension(padding: 5))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                AxisValueLabel(anchor: .top)
            }
        }
        .chartYAxis {
            AxisMarks(values: [0.0, ceiling * 0.25, ceiling * 0.5, ceiling * 0.75, ceiling]) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                AxisValueLabel(format: BWFormat.percentage, anchor: .leading)
            }
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    guard case let .active(point) = phase, let frame = proxy.plotFrame,
                          geometry[frame].contains(point),
                          let date: Date = proxy.value(atX: point.x - geometry[frame].minX) else {
                        inspected = nil
                        return
                    }
                    let next = closest(to: date)
                    if next.id != inspected?.id { inspected = next }
                }
            }
        }
        .onChange(of: [records.first?.id, records.last?.id], initial: true) {
            cpu = records.chartSamples(limit: 480, value: { $0.cpuUsage })
            memory = records.chartSamples(limit: 480, value: { $0.memoryUsage })
            let peak = max(cpu.map(\.cpuUsage).max() ?? 0, memory.map(\.memoryUsage).max() ?? 0)
            ceiling = peak <= 0.2 ? 0.2 : (peak <= 0.4 ? 0.4 : 1)
        }
    }

    @ChartContentBuilder
    private func series(_ samples: [MetricRecord], label: String, field: KeyPath<MetricRecord, Double>, color: Color) -> some ChartContent {
        ForEach(samples) { record in
            if field == \MetricRecord.cpuUsage {
                AreaMark(x: .value("Time", record.timestamp), y: .value("Usage", record.cpuUsage))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.17), .blue.opacity(0.015)],
                                                    startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
            LineMark(x: .value("Time", record.timestamp), y: .value("Usage", record[keyPath: field]),
                     series: .value("Metric", label))
                .interpolationMethod(.monotone)
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .accessibilityLabel(Text(LocalizedStringKey(label)))
                .accessibilityValue(Text(record[keyPath: field], format: BWFormat.percentage))
        }
    }

    private func marker(_ record: MetricRecord, field: KeyPath<MetricRecord, Double>, color: Color) -> some ChartContent {
        PointMark(x: .value("Time", record.timestamp), y: .value("Usage", record[keyPath: field]))
            .foregroundStyle(color)
            .symbolSize(32)
    }

    // Hover inspects the original sample even when the plot is downsampled.
    private func closest(to date: Date) -> MetricRecord {
        var low = 0, high = records.count - 1
        while low < high {
            let middle = (low + high) / 2
            if records[middle].timestamp < date { low = middle + 1 } else { high = middle }
        }
        if low > 0, date.timeIntervalSince(records[low - 1].timestamp) < records[low].timestamp.timeIntervalSince(date) {
            return records[low - 1]
        }
        return records[low]
    }
}

/// Explains why no live data is shown and offers the next step.
private struct ConnectionStatusCard: View {
    @EnvironmentObject private var state: AppState
    let server: Server

    var body: some View {
        if let content {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if content.showsProgress {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: content.symbol)
                            .foregroundStyle(content.tint)
                    }
                }
                .font(.title2)
                .frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(content.title)
                        .font(.headline)
                    Text(content.message)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    ForEach(content.actions, id: \.title) { action in
                        if action.primary {
                            Button(action.title, action: action.run)
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button(action.title, action: action.run)
                        }
                    }
                }
                .fixedSize()
            }
            .padding(18)
            .background(content.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private struct Action {
        let title: String
        var primary = false
        let run: () -> Void
    }

    private struct Content {
        var symbol: String
        var tint: Color
        var title: String
        var message: String
        var showsProgress = false
        var actions: [Action] = []
    }

    private var content: Content? {
        if state.isDemoMode { return nil }
        let edit = Action(title: NSLocalizedString("Edit Server…", comment: "Dashboard action")) { state.edit(server) }
        let retry = Action(title: NSLocalizedString("Try Again", comment: "Dashboard action"), primary: true) {
            state.stopMonitoring()
            state.beginMonitoring()
        }
        guard state.ssh.isTrusted(server) else {
            return Content(
                symbol: "lock.shield",
                tint: .accentColor,
                title: NSLocalizedString("Finish setting up the connection", comment: "Dashboard status"),
                message: NSLocalizedString(
                    "Verify the server's host key and choose how ServerDock signs in. It takes a minute and only needs to be done once.",
                    comment: "Dashboard status"
                ),
                actions: [Action(title: NSLocalizedString("Set Up Connection…", comment: "Dashboard action"), primary: true) {
                    state.edit(server)
                }]
            )
        }
        switch state.selectedConnection {
        case .connected:
            return nil
        case .connecting:
            guard state.selectedMetrics == nil else { return nil }
            return Content(
                symbol: "",
                tint: .secondary,
                title: String(format: NSLocalizedString("Connecting to %@…", comment: "Dashboard status"), server.name),
                message: NSLocalizedString("The first sample takes a few seconds.", comment: "Dashboard status"),
                showsProgress: true
            )
        case .idle:
            guard state.selectedMetrics == nil else { return nil }
            return Content(
                symbol: "pause.circle",
                tint: .secondary,
                title: NSLocalizedString("Monitoring is off", comment: "Dashboard status"),
                message: NSLocalizedString("Start monitoring to collect live CPU, memory, disk and network data.", comment: "Dashboard status"),
                actions: [Action(title: NSLocalizedString("Start Monitoring", comment: "Dashboard action"), primary: true) {
                    state.beginMonitoring()
                }]
            )
        case let .retrying(message):
            return Content(
                symbol: "arrow.clockwise.circle",
                tint: .orange,
                title: NSLocalizedString("Connection lost, retrying", comment: "Dashboard status"),
                message: message,
                actions: [retry]
            )
        case let .failed(message):
            return Content(
                symbol: "exclamationmark.triangle.fill",
                tint: .orange,
                title: NSLocalizedString("Could not read the server's data", comment: "Dashboard status"),
                message: message,
                actions: [retry]
            )
        case let .needsAttention(error):
            let message = state.explanation(for: error, server: server)
            var actions = [edit, retry]
            if case .keyPermissionsTooOpen = error {
                actions.insert(Action(title: NSLocalizedString("Fix Key Permissions", comment: "Dashboard action"), primary: true) {
                    try? SSHKeyInspector.restrictPermissions(path: server.privateKeyPath)
                    state.beginMonitoring()
                }, at: 0)
                actions.removeLast()
            }
            return Content(
                symbol: "exclamationmark.triangle.fill",
                tint: .red,
                title: NSLocalizedString("Monitoring paused", comment: "Dashboard status"),
                message: message,
                actions: actions
            )
        }
    }
}
