import SwiftUI

@main struct ServerDockIOSApp: App {
    @StateObject private var model = IOSAppModel()
    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environmentObject(model)
                .tint(.teal)
                .task { await model.load() }
        }
    }
}

enum MobileTab: Hashable { case servers, monitor, files, terminal, settings }

struct MobileRootView: View {
    @EnvironmentObject private var model: IOSAppModel
    @State private var tab: MobileTab = Self.previewTab

    private static var previewTab: MobileTab {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--demo") else { return .servers }
        if arguments.contains("--demo-monitor") { return .monitor }
        if arguments.contains("--demo-files") { return .files }
        return .servers
    }
    var body: some View {
        TabView(selection: $tab) {
            Tab("服务器", systemImage: "server.rack", value: .servers) { MobileServersView(tab: $tab) }
            Tab("监控", systemImage: "waveform.path.ecg", value: .monitor) { MobileMonitorView() }
            Tab("文件", systemImage: "folder", value: .files) { MobileFilesView().id(model.selected) }
            Tab("终端", systemImage: "terminal", value: .terminal) { MobileTerminalView() }
            Tab("设置", systemImage: "gearshape", value: .settings) { MobileSettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .alert("确认 SSH 主机指纹", isPresented: Binding(get: { model.hostApproval != nil }, set: { if !$0 { model.hostApproval = nil } })) {
            Button("取消", role: .cancel) { model.hostApproval = nil }
            Button("信任并连接") {
                if let approval = model.hostApproval {
                    IOSSSHService.trust(approval)
                    model.hostApproval = nil
                    Task { await model.refresh(approval.server) }
                }
            }
        } message: {
            if let approval = model.hostApproval {
                Text("\(approval.server.host):\(approval.server.port)\n\(approval.fingerprint)\n\n请与服务器控制台提供的指纹核对。只有确认匹配后才信任。")
            }
        }
        .alert("操作未完成", isPresented: Binding(get: { model.globalIssue != nil }, set: { if !$0 { model.globalIssue = nil } })) {
            Button("关闭", role: .cancel) { model.globalIssue = nil }
        } message: { Text(model.globalIssue ?? "") }
    }
}

struct MobileDemoNotice: View {
    @EnvironmentObject private var model: IOSAppModel
    var body: some View {
        if model.isDemo {
            Label("演示模式 · 仅显示样例数据", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
                .accessibilityIdentifier("demo.notice")
        }
    }
}

struct MobileServerSelector: View {
    @EnvironmentObject private var model: IOSAppModel
    var body: some View {
        Picker("当前服务器", selection: $model.selectedID) {
            ForEach(model.servers) { server in Text(server.name).tag(Optional(server.id)) }
        }
    }
}

struct MobileServersView: View {
    @EnvironmentObject private var model: IOSAppModel
    @Binding var tab: MobileTab
    @State private var editor: Server?
    @State private var deleting: Server?
    @State private var importer = false
    var body: some View {
        NavigationStack {
            Group {
                if model.servers.isEmpty {
                    ContentUnavailableView {
                        Label("连接你的服务器", systemImage: "server.rack")
                    } description: {
                        Text("添加 Linux 服务器即可通过 SSH 查看状态、浏览文件和执行命令。也可导入 Mac 导出的服务器配置。")
                    } actions: {
                        Button("添加服务器") { editor = Server(name: "", host: "") }.buttonStyle(.borderedProminent)
                        Button("导入服务器配置") { importer = true }.buttonStyle(.bordered)
                    }
                } else {
                    List {
                        if model.isDemo {
                            MobileDemoNotice().listRowBackground(Color.clear).listRowSeparator(.hidden)
                        }
                        Section("\(model.servers.count) 台服务器") {
                            ForEach(model.servers) { server in
                                Button {
                                    model.selectedID = server.id; tab = .monitor
                                } label: {
                                    MobileServerRow(server: server)
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    if !model.isDemo {
                                        Button("删除", role: .destructive) { deleting = server }
                                        Button("编辑") { editor = server }.tint(.teal)
                                    }
                                }
                                .contextMenu {
                                    if !model.isDemo {
                                        Button("编辑服务器", systemImage: "pencil") { editor = server }
                                        Button("刷新", systemImage: "arrow.clockwise") { Task { await model.refresh(server) } }
                                        Button("删除", systemImage: "trash", role: .destructive) { deleting = server }
                                    }
                                }
                            }
                        }
                        if !model.isDemo {
                            Text("下拉刷新全部服务器，向左轻扫可编辑连接。")
                                .font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
                        }
                    }
                    .listSectionSpacing(12)
                    .refreshable { await model.refreshAll() }
                }
            }
            .navigationTitle("ServerDock")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("刷新全部", systemImage: "arrow.clockwise") { Task { await model.refreshAll() } }
                        Button("导入服务器配置", systemImage: "square.and.arrow.down") { importer = true }
                    } label: { Image(systemName: "ellipsis.circle") }.disabled(model.isDemo)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加服务器", systemImage: "plus") { editor = Server(name: "", host: "") }.disabled(model.isDemo)
                }
            }
            .sheet(item: $editor) { MobileServerEditor(server: $0) }
            .confirmationDialog("删除 \(deleting?.name ?? "服务器")？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("删除配置和本机保存的凭据", role: .destructive) { if let server = deleting { Task { await model.delete(server) } } }
            } message: { Text("不会删除远程服务器或服务器上的文件。") }
            .fileImporter(isPresented: $importer, allowedContentTypes: [.json]) { result in
                switch result { case .success(let url): Task { await model.importServers(url) }; case .failure(let error): model.report(error) }
            }
        }
    }
}

private struct MobileServerRow: View {
    @EnvironmentObject private var model: IOSAppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    let server: Server

    var body: some View {
        let sample = model.metrics[server.id]
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.title3).frame(width: 40, height: 40)
                    .foregroundStyle(.teal).background(.teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(server.name).font(.headline)
                    Text(server.provider.rawValue).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if model.refreshing.contains(server.id) { ProgressView().accessibilityLabel("正在刷新") }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            Text("\(server.username)@\(server.host)").font(.footnote.monospaced()).foregroundStyle(.secondary)
                .lineLimit(2).truncationMode(.middle)
            if let issue = model.issues[server.id] {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote).lineLimit(3)
            }
            if let sample {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    MobileMeterRow(title: "CPU", fraction: sample.cpuUsage, color: .blue)
                    MobileMeterRow(title: "内存", fraction: sample.memoryPercentage, color: .purple)
                    MobileMeterRow(title: "磁盘", fraction: sample.diskPercentage, color: .orange)
                }
                Text("上次采样 \(sample.timestamp.formatted(date: .omitted, time: .standard))")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else if !model.refreshing.contains(server.id) && model.issues[server.id] == nil {
                Text("尚未采样").font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 7)
    }
}

struct MobileMonitorView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var model: IOSAppModel
    @State private var automatic = false
    var body: some View {
        NavigationStack {
            Group {
                if let server = model.selected {
                    List {
                        Section {
                            MobileServerSelector()
                            if !model.isDemo { Toggle("每 10 秒自动刷新", isOn: $automatic) }
                        } header: {
                            MobileDemoNotice()
                        }
                        if let issue = model.issues[server.id] {
                            Section("连接提示") { Text(issue).foregroundStyle(.orange); Button("重新连接") { Task { await model.refresh(server) } } }
                        }
                        if let metrics = model.selectedMetrics {
                            Section {
                                MobileMeterRow(title: "CPU", fraction: metrics.cpuUsage, color: .blue,
                                    detail: "\(metrics.cpuCores) 核", symbol: "cpu")
                                MobileMeterRow(title: "内存", fraction: metrics.memoryPercentage, color: .purple,
                                    detail: "\(MobileFormat.bytes(metrics.memoryUsed)) / \(MobileFormat.bytes(metrics.memoryTotal))", symbol: "memorychip")
                                MobileMeterRow(title: "磁盘", fraction: metrics.diskPercentage, color: .orange,
                                    detail: "\(MobileFormat.bytes(metrics.diskUsed)) / \(MobileFormat.bytes(metrics.diskTotal))", symbol: "internaldrive")
                                if metrics.swapTotal > 0 {
                                    MobileMeterRow(title: "交换空间", fraction: metrics.swapPercentage, color: .teal,
                                        detail: "\(MobileFormat.bytes(metrics.swapUsed)) / \(MobileFormat.bytes(metrics.swapTotal))", symbol: "arrow.left.arrow.right")
                                }
                            } header: {
                                let layout = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                    : AnyLayout(HStackLayout())
                                layout {
                                    Text("系统状态")
                                    if !typeSize.isAccessibilitySize { Spacer() }
                                    Text("采样于 \(metrics.timestamp.formatted(date: .omitted, time: .standard))").monospacedDigit()
                                }
                            }
                            Section("网络 · \(metrics.networkInterface)") {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 20) {
                                        rate("下载", value: metrics.networkDownloadRate, symbol: "arrow.down.circle.fill", tint: .blue)
                                        rate("上传", value: metrics.networkUploadRate, symbol: "arrow.up.circle.fill", tint: .teal)
                                    }
                                    VStack(alignment: .leading, spacing: 10) {
                                        rate("下载", value: metrics.networkDownloadRate, symbol: "arrow.down.circle.fill", tint: .blue)
                                        rate("上传", value: metrics.networkUploadRate, symbol: "arrow.up.circle.fill", tint: .teal)
                                    }
                                }.padding(.vertical, 4)
                                LabeledContent("开机后接收", value: MobileFormat.bytes(metrics.networkReceivedTotal))
                                LabeledContent("开机后发送", value: MobileFormat.bytes(metrics.networkSentTotal))
                            }
                        } else {
                            Section {
                                ContentUnavailableView("尚未采样", systemImage: "waveform.path.ecg", description: Text("点击右上角刷新，首次连接需要核对主机指纹。"))
                            }
                        }
                        if let value = model.selectedTraffic {
                            Section("月度流量") {
                                LabeledContent("已使用", value: MobileFormat.bytes(value.used))
                                if let inbound = value.inbound { LabeledContent("入站", value: MobileFormat.bytes(inbound)) }
                                if let outbound = value.outbound { LabeledContent("出站", value: MobileFormat.bytes(outbound)) }
                                if let quota = value.limit {
                                    LabeledContent("额度", value: MobileFormat.bytes(quota))
                                    if let proportion = value.proportion { MobileMeterRow(title: "额度使用", fraction: proportion, color: .teal, symbol: "chart.pie") }
                                }
                                LabeledContent("重置日期", value: value.nextReset.formatted(date: .abbreviated, time: .omitted))
                                Text(value.source).font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Section("月度流量") {
                                Text(server.provider.supportsTrafficAPI ? "编辑服务器中的平台 API 凭据后，刷新即可读取月度流量。" : "此平台已支持 SSH 系统监控和文件操作。计费月度流量暂未接入；网络累计值来自 Linux 开机计数。")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Section("连接信息") {
                            LabeledContent("平台", value: server.provider.rawValue)
                            LabeledContent("SSH", value: "\(server.host):\(server.port)").textSelection(.enabled)
                        }
                    }
                    .listSectionSpacing(16)
                    .refreshable { await model.refresh(server) }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            if model.refreshing.contains(server.id) { ProgressView() }
                            else { Button("刷新", systemImage: "arrow.clockwise") { Task { await model.refresh(server) } }.disabled(model.isDemo) }
                        }
                    }
                } else { ContentUnavailableView("未选择服务器", systemImage: "server.rack", description: Text("先在“服务器”中添加或选择一台服务器。")) }
            }
            .navigationTitle("监控")
            .task(id: "\(model.selectedID?.uuidString ?? "")-\(automatic)") {
                guard automatic, !model.isDemo else { return }
                do {
                    while !Task.isCancelled {
                        if let server = model.selected { await model.refresh(server) }
                        try await Task.sleep(for: .seconds(10))
                    }
                } catch { /* Changing server or leaving this screen cancels polling normally. */ }
            }
        }
    }

    private func rate(_ title: String, value: Double, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label { Text(title).foregroundStyle(.secondary) } icon: { Image(systemName: symbol).foregroundStyle(tint) }
                .font(.subheadline)
            Text(MobileFormat.rate(value)).font(.headline).monospacedDigit()
        }.fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

private struct MobileMeterRow: View {
    let title: String
    let fraction: Double
    let color: Color
    var detail = ""
    var symbol: String?
    @ScaledMetric private var iconWidth: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).foregroundStyle(color).frame(width: iconWidth).accessibilityHidden(true) }
                Text(title).foregroundStyle(symbol == nil ? .secondary : .primary)
                Spacer(minLength: 1)
                Text(fraction, format: .percent.precision(.fractionLength(0))).fontWeight(.semibold).monospacedDigit()
            }.font(symbol == nil ? .caption : .body)
            ProgressView(value: min(max(fraction, 0), 1)).tint(color).accessibilityHidden(true)
            if !detail.isEmpty { Text(detail).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
        }
        .padding(.vertical, symbol == nil ? 0 : 3)
        .accessibilityElement(children: .combine)
    }
}
