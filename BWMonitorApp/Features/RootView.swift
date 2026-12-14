import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var updater: SoftwareUpdater
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        NavigationSplitView {
            List(selection: $state.selection) {
                Section {
                    sidebarItem(.overview)
                }

                Section("Monitoring") {
                    sidebarItem(.performance)
                    sidebarItem(.network)
                    sidebarItem(.traffic)
                }

                Section("Management") {
                    sidebarItem(.files)
                    sidebarItem(.terminal)
                    sidebarItem(.services)
                    sidebarItem(.processes)
                }

                Section {
                    sidebarItem(.servers)
                    sidebarItem(.settings)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 182, ideal: 200, max: 262)
            .navigationTitle("ServerDock")
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if let release = updater.reminder {
                        UpdateReminder(release: release)
                    }
                    serverPicker
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        } detail: {
            detail
                .toolbar { toolbar }
                .overlay(alignment: .bottom) {
                    if let error = state.lastError {
                        ErrorBanner(message: error) { state.lastError = nil }
                            .padding()
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
        }
        .sheet(item: $state.editorRequest) { request in
            ServerEditorView(server: request.server, state: state)
                .environmentObject(state)
        }
        .preferredColorScheme(colorScheme)
    }

    private func sidebarItem(_ destination: SidebarDestination) -> some View {
        Label(destination.localizedTitle, systemImage: destination.symbol)
            .padding(.vertical, 2)
            .tag(destination)
    }

    @ViewBuilder
    private var detail: some View {
        if state.servers.isEmpty, state.selection != .servers, state.selection != .settings {
            EmptySelectionView(
                title: LocalizedStringKey("Add your first VPS"),
                message: LocalizedStringKey("Server credentials stay in your Mac Keychain."),
                action: { state.addServer() }
            )
        } else if state.selectedServer == nil && state.selection == .overview {
            ContentUnavailableView {
                Label("Select a server", systemImage: "server.rack")
            } actions: {
                Button("Servers") { state.selection = .servers }
            }
        } else {
            switch state.selection {
            case .overview:
                DashboardView()
            case .performance:
                PerformanceView()
            case .network:
                NetworkView()
            case .traffic:
                TrafficView()
            case .terminal:
                TerminalView()
            case .files:
                FileBrowserView()
            case .services:
                ServicesView()
            case .processes:
                ProcessesView()
            case .servers:
                ServersView()
            case .settings:
                SettingsView()
            }
        }
    }

    private var serverPicker: some View {
        Menu {
            Picker("Server", selection: $state.selectedServerID) {
                Text("No Server").tag(UUID?.none)
                ForEach(state.servers) { server in
                    Text(verbatim: "\(server.name) · \(server.host)").tag(Optional(server.id))
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Add Server", systemImage: "plus") { state.addServer() }
                .disabled(state.isDemoMode)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.title3)
                    .foregroundStyle(state.selectedConnection.isConnected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    if let server = state.selectedServer {
                        Text(server.name).font(.headline)
                        Text(verbatim: server.host).font(.caption.monospaced()).foregroundStyle(.secondary)
                    } else {
                        Text("Select a server")
                    }
                }
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            .padding(11)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .help("Select a server")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            if state.monitoringActive {
                Button("Stop Monitoring", systemImage: "pause.fill") {
                    state.stopMonitoring()
                }
                .help("Stop Monitoring")
            } else {
                Button("Start Monitoring", systemImage: "play.fill") {
                    state.beginMonitoring()
                }
                .help("Start Monitoring")
                .disabled(state.selectedServer == nil || state.isDemoMode)
            }

            if state.selection != .files {
                if state.isRefreshing {
                    ProgressView().controlSize(.small).accessibilityLabel("Refresh")
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await state.refreshAll() }
                    }
                    .help("Refresh")
                    .disabled(state.selectedServer == nil || state.isDemoMode)
                }
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}
