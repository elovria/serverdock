import Charts
import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let metrics = state.selectedMetrics {
                    ResourceRow(metrics: metrics)
                    HistoryOverview(records: state.history, range: $state.historyRange, height: 306)
                    memoryDetails(metrics)
                } else {
                    ContentUnavailableView("No performance sample", systemImage: "waveform.path.ecg", description: Text("Start monitoring to collect live Linux metrics."))
                }
            }
            .padding(24)
        }
        .background(Color.primary.opacity(0.025))
        .navigationTitle("Performance")
    }

    private func memoryDetails(_ metrics: ServerMetrics) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Memory Details").font(.title3.weight(.semibold))
            HStack(spacing: 16) {
                detail("Total", metrics.memoryTotal.byteString)
                detail("Available", metrics.memoryAvailable.byteString)
                detail("Cache", metrics.memoryCache.byteString)
                detail("Buffers", metrics.memoryBuffers.byteString)
                detail("I/O wait", metrics.cpuIOWait.formatted(BWFormat.percentage))
            }
        }
        .padding(18)
        .monitorPanel()
    }

    private func detail(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct NetworkView: View {
    @EnvironmentObject private var state: AppState

    private var downloadLabel: String { NSLocalizedString("Download", comment: "Chart direction") }
    private var uploadLabel: String { NSLocalizedString("Upload", comment: "Chart direction") }
    private var directionLabel: String { NSLocalizedString("Direction", comment: "Chart dimension") }
    private var timeLabel: String { NSLocalizedString("Time", comment: "Chart axis") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let metrics = state.selectedMetrics {
                    HStack(spacing: 40) {
                        rate("Download", symbol: "arrow.down", value: metrics.networkDownloadRate, color: .blue)
                        rate("Upload", symbol: "arrow.up", value: metrics.networkUploadRate, color: .mint)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(metrics.networkInterface)
                                .font(.title3.monospaced().weight(.semibold))
                            Text("Active interface")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(22)
                    .monitorPanel()

                    HStack {
                        Text("Transfer Rate")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        RangePicker(range: $state.historyRange)
                    }
                    TransferSummary(records: state.history, range: state.historyRange)
                    Chart {
                        ForEach(state.history.chartSamples(limit: 640, value: { $0.networkRX })) { record in
                            LineMark(x: .value(timeLabel, record.timestamp), y: .value(downloadLabel, record.networkRX), series: .value(directionLabel, downloadLabel))
                                .foregroundStyle(by: .value(directionLabel, downloadLabel))
                        }
                        ForEach(state.history.chartSamples(limit: 640, value: { $0.networkTX })) { record in
                            LineMark(x: .value(timeLabel, record.timestamp), y: .value(uploadLabel, record.networkTX), series: .value(directionLabel, uploadLabel))
                                .foregroundStyle(by: .value(directionLabel, uploadLabel))
                        }
                    }
                    .chartForegroundStyleScale([downloadLabel: Color.blue, uploadLabel: Color.mint])
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 6)) {
                            AxisGridLine()
                            AxisValueLabel(anchor: .top)
                        }
                    }
                    .chartYAxis {
                        AxisMarks { mark in
                            AxisGridLine()
                            AxisValueLabel(anchor: .leading) {
                                if let rate = mark.as(Double.self) { Text(rate.rateString) }
                            }
                        }
                    }
                    .frame(height: 280)
                    .padding(18)
                    .monitorPanel()
                } else {
                    ContentUnavailableView("No network sample", systemImage: "arrow.up.arrow.down", description: Text("Start monitoring to calculate transfer rates."))
                }
            }
            .padding(24)
        }
        .background(Color.primary.opacity(0.025))
        .navigationTitle("Network")
    }

    private func rate(_ title: LocalizedStringKey, symbol: String, value: Double, color: Color) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(value.rateString)
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                Text(title)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "\(symbol).circle.fill")
                .font(.largeTitle)
                .foregroundStyle(color)
        }
    }
}

struct RangePicker: View {
    @Binding var range: HistoryRange

    var body: some View {
        Picker("History Range", selection: $range) {
            ForEach(HistoryRange.allCases) { interval in
                Text(verbatim: interval.rawValue).tag(interval)
                    .help(Text(interval.localizedTitle))
                    .accessibilityLabel(Text(interval.localizedTitle))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }
}

private struct TransferSummary: View {
    let records: [MetricRecord]
    let range: HistoryRange

    var body: some View {
        HStack(spacing: 18) {
            if range.interval > 3_600 { summary("Last hour", records: filtered(since: 3_600)) }
            if range.interval > 86_400 { summary("24 hours", records: filtered(since: 86_400)) }
            summary(range.localizedTitle, records: records)
        }
    }

    private func filtered(since interval: TimeInterval) -> [MetricRecord] {
        records.filter { $0.timestamp >= Date.now.addingTimeInterval(-interval) }
    }

    private func summary(_ title: LocalizedStringKey, records: [MetricRecord]) -> some View {
        let totals = integrated(records)
        return VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Label(UInt64(totals.download).byteString, systemImage: "arrow.down")
                .foregroundStyle(.blue)
            Label(UInt64(totals.upload).byteString, systemImage: "arrow.up")
                .foregroundStyle(.mint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .monitorPanel()
    }

    private func integrated(_ records: [MetricRecord]) -> (download: Double, upload: Double) {
        guard records.count > 1 else { return (0, 0) }
        var download = 0.0
        var upload = 0.0
        for index in 1..<records.count {
            let interval = min(max(records[index].timestamp.timeIntervalSince(records[index - 1].timestamp), 0), 300)
            download += ((records[index - 1].networkRX + records[index].networkRX) / 2) * interval
            upload += ((records[index - 1].networkTX + records[index].networkTX) / 2) * interval
        }
        return (download, upload)
    }
}

struct TrafficView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let traffic = state.selectedTraffic {
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(traffic.used.byteString)
                                .font(.system(size: 46, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("used of \(traffic.limit.byteString)")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(traffic.usagePercentage, format: BWFormat.percentage)
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    UsageBar(value: traffic.usagePercentage, tint: traffic.usagePercentage >= 0.8 ? .orange : .green)
                    HStack {
                        Label("\(traffic.remaining.byteString) remaining", systemImage: "gauge.with.dots.needle.33percent")
                        Spacer()
                        Label(traffic.nextReset.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    }
                    .font(.headline)

                    Divider().padding(.vertical, 8)
                    forecastPanel(traffic)
                    if let issue = state.selectedTrafficIssue {
                        TrafficIssueCard(message: issue, hasCachedData: true)
                    }
                } else if let traffic = state.selectedAWSTraffic {
                    AWSTrafficSection(traffic: traffic, issue: state.selectedTrafficIssue)
                } else if let traffic = state.selectedCloudTraffic, let server = state.selectedServer {
                    CloudTrafficSection(provider: server.provider, traffic: traffic, issue: state.selectedTrafficIssue)
                } else if state.selectedServer?.provider == .awsLightsail {
                    if let issue = state.selectedTrafficIssue {
                        TrafficIssueCard(message: issue, hasCachedData: false)
                    } else {
                        ContentUnavailableView("AWS traffic not loaded", systemImage: "chart.xyaxis.line", description: Text("Add read-only AWS credentials, then refresh."))
                    }
                } else if state.selectedServer?.provider == .bandwagonHost {
                    ContentUnavailableView("KiwiVM data unavailable", systemImage: "chart.xyaxis.line", description: Text("Add a BandwagonHost VEID and API key, then refresh."))
                } else if state.selectedServer?.provider.supportsCloudTraffic == true {
                    if let issue = state.selectedTrafficIssue {
                        TrafficIssueCard(message: issue, hasCachedData: false)
                    } else {
                        ContentUnavailableView("Provider traffic not loaded", systemImage: "chart.xyaxis.line", description: Text("Add the provider instance ID and read-only API token, then refresh. SSH monitoring and files are available without them."))
                    }
                } else {
                    ContentUnavailableView("Monthly traffic API unavailable", systemImage: "chart.xyaxis.line", description: Text("Use Network for live SSH transfer rates and observed history. These are not the provider's monthly billing totals."))
                }
            }
            .padding(32)
            .frame(maxWidth: 1_000, alignment: .leading)
        }
        .navigationTitle("Traffic")
    }

    private func forecastPanel(_ traffic: BandwagonTraffic) -> some View {
        let daily = state.history.dailyTraffic
        let forecast = TrafficForecaster.forecast(current: traffic, recentDailyUsage: daily)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Forecast")
                .font(.title2.weight(.semibold))
            LabeledContent("Recent daily average", value: UInt64(max(forecast.dailyAverage, 0)).byteString)
            LabeledContent("Projected at reset", value: UInt64(max(forecast.projectedUsage, 0)).byteString)
            if forecast.isAtRisk, let date = forecast.exhaustionDate {
                Label("At the current rate, traffic may run out on \(date.formatted(date: .abbreviated, time: .omitted)).", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else {
                Label("Current usage is projected to remain within the plan.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
    }
}

struct ServicesView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Table(state.services) {
            TableColumn("Service") { service in
                Label(service.name, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.primary, .green)
            }
            TableColumn("State", value: \.state)
                .width(100)
            TableColumn("Description", value: \.description)
        }
        .navigationTitle("Services")
        .task(id: state.selectedServerID) { await state.loadServices() }
        .overlay {
            if state.services.isEmpty {
                ContentUnavailableView("No running services loaded", systemImage: "gearshape.2", description: Text("Refresh after SSH is connected."))
            }
        }
    }
}

struct ProcessesView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Table(state.processes) {
            TableColumn("PID") { process in Text(String(process.id)).monospacedDigit() }
                .width(70)
            TableColumn("Process", value: \.name)
            TableColumn("CPU") { process in Text(process.cpu / 100, format: BWFormat.percentage).monospacedDigit() }
                .width(90)
            TableColumn("RAM") { process in Text(process.memory / 100, format: BWFormat.percentage).monospacedDigit() }
                .width(90)
        }
        .navigationTitle("Processes")
        .task(id: state.selectedServerID) { await state.loadProcesses() }
        .overlay {
            if state.processes.isEmpty {
                ContentUnavailableView("No processes loaded", systemImage: "list.bullet.rectangle", description: Text("Refresh after SSH is connected."))
            }
        }
    }
}
