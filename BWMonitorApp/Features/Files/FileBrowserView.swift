import AppKit
import SwiftUI

struct FileBrowserView: View {
    // Rows and file panels stay bound to the listing that presented them.
    private struct Folder {
        let id = UUID()
        let server: Server
        let path: String
        let entries: [RemoteFileEntry]
        let nonHidden: [RemoteFileEntry]

        init(_ listing: RemoteDirectoryListing, on server: Server) {
            self.server = server
            path = listing.path
            entries = listing.entries
            nonHidden = listing.entries.filter { !$0.name.hasPrefix(".") }
        }
    }

    @EnvironmentObject private var state: AppState
    @State private var folder: Folder?
    @State private var location = ""
    @State private var selection: String?
    @State private var filter = ""
    @State private var matches: [RemoteFileEntry] = []
    @FocusState private var filterFocused: Bool
    @State private var issue: String?
    @State private var status: String?
    @State private var showHidden = false
    @State private var isLoading = false
    @State private var transferring = false
    @State private var dropTargeted = false
    @State private var operation: Task<Void, Never>?

    private static let demoFolder: RemoteDirectoryListing = {
        let path = "/home/demo"
        func sample(_ name: String, bytes: UInt64? = nil, hoursAgo: Double) -> RemoteFileEntry {
            RemoteFileEntry(name: name, path: path + "/" + name, kind: bytes == nil ? .directory : .file,
                            size: bytes ?? 0, modifiedAt: .now.addingTimeInterval(-hoursAgo * 3600))
        }
        return RemoteDirectoryListing(path: path, entries: [
            sample("backups", hoursAgo: 8), sample("logs", hoursAgo: 1), sample("www", hoursAgo: 3),
            sample(".profile", bytes: 817, hoursAgo: 124), sample("compose.yaml", bytes: 3241, hoursAgo: 17),
            sample("README.md", bytes: 862, hoursAgo: 29), sample("site.tar.gz", bytes: 15_813_447, hoursAgo: 8)
        ])
    }()

    private var browserServer: Server? {
        var server = state.selectedServer
        server?.operatingSystem = ""
        return server
    }

    private func isCurrent(_ target: Folder) -> Bool {
        folder?.id == target.id && browserServer == target.server && !state.isDemoMode
    }

    private func canUse(_ target: Folder) -> Bool {
        !isLoading && !transferring && location == target.path && isCurrent(target)
    }

    var body: some View {
        let server = browserServer
        let active = folder?.server == server ? folder : nil
        VStack(spacing: 0) {
            if let server {
                locationBar(server, folder: active)
                Divider()
                if let active {
                    if let issue {
                        ErrorBanner(message: issue) { self.issue = nil }.padding(12)
                    }
                    contents(of: active)
                } else if let issue, !isLoading {
                    ContentUnavailableView {
                        Label("Files", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(issue).textSelection(.enabled)
                    } actions: {
                        Button("Try Again") { load(location, on: server) }
                    }
                } else {
                    ProgressView("Loading folder…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView("Select a server", systemImage: "server.rack",
                                       description: Text("Choose a server to browse its folders."))
            }
        }
        .navigationTitle("Files")
        .overlay {
            if dropTargeted, let active, canUse(active) {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let active else { return false }
            return startUpload(urls, to: active)
        } isTargeted: { dropTargeted = $0 }
        .onChange(of: server, initial: true) { _, server in
            reset()
            guard let server else { return }
            if state.isDemoMode { display(Self.demoFolder, on: server) }
            else { load("", on: server) }
        }
        .onChange(of: filter) { status = nil; updateFilter() }
        .onChange(of: showHidden) { status = nil; updateFilter() }
        .onDisappear { reset() }
    }

    private func reset() {
        operation?.cancel()
        operation = nil
        folder = nil
        filter = ""
        matches = []
        selection = nil
        isLoading = false
        transferring = false
        location = ""
        issue = nil
        status = nil
        dropTargeted = false
    }

    private func display(_ listing: RemoteDirectoryListing, on server: Server) {
        if folder?.path != listing.path { filter = "" }
        folder = Folder(listing, on: server)
        location = listing.path
        updateFilter()
    }

    // Monitoring ticks also redraw this view. Only rescan names when the input changes.
    private func updateFilter() {
        guard let folder else { return }
        let source = showHidden ? folder.entries : folder.nonHidden
        matches = filter.isEmpty ? source : source.filter { $0.name.localizedStandardContains(filter) }
        selection = nil
    }

    @ViewBuilder private func contents(of folder: Folder) -> some View {
        let count = showHidden ? folder.entries.count : folder.nonHidden.count
        if folder.entries.isEmpty {
            ContentUnavailableView("Empty folder", systemImage: "folder",
                                   description: Text("Upload files or drag files here from Finder."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if count == 0 {
            ContentUnavailableView {
                Label("Hidden Files", systemImage: "eye.slash")
            } actions: {
                Button("Show hidden files") { showHidden = true }
            }
        } else if matches.isEmpty {
            ContentUnavailableView {
                Label("No matching files", systemImage: "magnifyingglass")
            } actions: {
                Button("Clear filter") { filter = ""; filterFocused = true }
            }
        } else {
            fileTable(matches, in: folder)
                .disabled(transferring || isLoading || location != folder.path)
        }
        Divider()
        footer(count: count)
    }

    private func locationBar(_ server: Server, folder: Folder?) -> some View {
        let directory = folder?.path ?? ""
        return HStack(spacing: 8) {
            Group {
                ControlGroup {
                    Button("Home", systemImage: "house") { load("", on: server) }
                        .help("Home")
                    Button("Parent Folder", systemImage: "arrow.up") {
                        load((directory as NSString).deletingLastPathComponent, on: server)
                    }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .disabled(directory.isEmpty || directory == "/")
                    .help("Parent Folder")
                }
                .labelStyle(.iconOnly)
                TextField("Folder path", text: $location)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { load(location, on: server) }
                    .onExitCommand { location = directory }
                    .help(Text(verbatim: directory.isEmpty ? server.name : directory))
                    .accessibilityLabel("Folder path")
                Button("Refresh", systemImage: "arrow.clockwise") { load(directory, on: server) }
                    .keyboardShortcut("r", modifiers: .command)
                    .labelStyle(.iconOnly)
                    .help("Refresh")
            }
            .disabled(state.isDemoMode)
            Divider().frame(height: 18)
            filterField
            Toggle("Hidden Files", systemImage: showHidden ? "eye" : "eye.slash", isOn: $showHidden)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .keyboardShortcut(".", modifiers: [.command, .shift])
                .help(showHidden ? Text("Hide hidden files") : Text("Show hidden files"))
            Button("Upload…", systemImage: "square.and.arrow.up") {
                if let folder { chooseUpload(to: folder) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(folder == nil || location != directory || state.isDemoMode)
            .help("Upload files")
        }
        .disabled(isLoading || transferring)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(.bar)
    }

    private var filterField: some View {
        HStack(spacing: 5) {
            Button("Filter by name", systemImage: "magnifyingglass") { filterFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .help("Filter by name")
            TextField("Filter by name", text: $filter)
                .textFieldStyle(.plain)
                .focused($filterFocused)
                .onExitCommand { filter = ""; filterFocused = false }
                .accessibilityLabel("Filter by name")
            if !filter.isEmpty {
                Button("Clear filter", systemImage: "xmark.circle.fill") { filter = ""; filterFocused = true }
                    .help("Clear filter")
            }
        }
        .buttonStyle(.plain)
        .labelStyle(.iconOnly)
        .padding(.horizontal, 8)
        .frame(width: 164, height: 25)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(filterFocused ? Color.accentColor : Color(nsColor: .separatorColor),
                              lineWidth: filterFocused ? 2 : 1)
                .allowsHitTesting(false)
        }
    }

    private func fileTable(_ entries: [RemoteFileEntry], in folder: Folder) -> some View {
        func open(_ entry: RemoteFileEntry) {
            guard canUse(folder) else { return }
            if entry.kind == .directory || entry.kind == .symbolicLink { load(entry.path, on: folder.server) }
            else if entry.kind == .file { chooseDownload(entry, from: folder) }
        }
        return Table(entries, selection: $selection) {
            TableColumn("Name") { entry in
                HStack(spacing: 8) {
                    Image(systemName: symbol(entry))
                        .foregroundStyle(entry.kind == .directory ? Color.accentColor : .secondary)
                        .frame(width: 19)
                    Text(entry.name).lineLimit(1).truncationMode(.middle)
                }
                .help(Text(verbatim: entry.path))
            }
            .width(min: 140, ideal: 280)
            TableColumn("Size") { entry in
                Text(entry.kind == .directory ? "—" : entry.size.byteString).monospacedDigit()
            }
            .width(94).alignment(.trailing)
            TableColumn("Modified") { entry in
                if let modified = entry.modifiedAt {
                    Text(modified, format: .dateTime.year().month().day().hour().minute())
                        .monospacedDigit().lineLimit(1)
                } else { Text("—") }
            }
            .width(min: 152, ideal: 182, max: 218)
            TableColumn("") { entry in
                Group {
                    if entry.kind == .directory || entry.kind == .symbolicLink {
                        Button("Open Folder", systemImage: "chevron.right") { open(entry) }
                            .help("Open Folder")
                    } else if entry.kind == .file {
                        Button("Download", systemImage: "arrow.down.circle") { open(entry) }
                            .help("Download")
                    }
                }
                .buttonStyle(.borderless).labelStyle(.iconOnly)
                .disabled(state.isDemoMode)
            }
            .width(32).alignment(.center)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds()
        .contextMenu(forSelectionType: String.self) { paths in
            if let entry = entries.first(where: { paths.contains($0.path) }) {
                if !state.isDemoMode {
                    if entry.kind == .directory || entry.kind == .symbolicLink {
                        Button("Open Folder", systemImage: "folder") { open(entry) }
                    } else if entry.kind == .file {
                        Button("Download…", systemImage: "arrow.down.circle") { open(entry) }
                    }
                }
                Button("Copy Path", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.path, forType: .string)
                }
            }
        } primaryAction: { paths in
            if let entry = entries.first(where: { paths.contains($0.path) }) { open(entry) }
        }
    }

    private func footer(count: Int) -> some View {
        HStack(spacing: 8) {
            if transferring || isLoading { ProgressView().controlSize(.small) }
            if isLoading {
                Text("Loading folder…")
            } else if let status {
                Text(status).lineLimit(1).truncationMode(.middle)
            } else if !filter.isEmpty || state.isDemoMode {
                Text(String(format: NSLocalizedString("%d of %d items", comment: "File filter results"), matches.count, count))
            } else {
                Text(String(format: NSLocalizedString("%d items · Drag files here to upload", comment: "Files footer"), count))
            }
            Spacer()
            if transferring { Button("Cancel") { operation?.cancel() } }
            else if state.isDemoMode { Label("Demo", systemImage: "network.slash") }
            else if let folder { Label(folder.server.name, systemImage: "server.rack").lineLimit(1) }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .frame(height: 36)
        .background(.bar)
    }

    private func load(_ path: String, on server: Server) {
        guard !state.isDemoMode, browserServer == server, !isLoading, !transferring else { return }
        isLoading = true
        issue = nil
        status = nil
        operation = Task { @MainActor in
            defer { if !Task.isCancelled { isLoading = false } }
            guard !Task.isCancelled, browserServer == server else { return }
            do {
                let listing = try await SSHFileService(ssh: state.ssh).list(path: path, on: server)
                guard !Task.isCancelled, browserServer == server else { return }
                display(listing, on: server)
            } catch {
                guard !Task.isCancelled, browserServer == server else { return }
                location = folder?.path ?? path
                if !OperationCancellation.isCancellation(error) {
                    issue = error.localizedDescription
                } else if folder == nil {
                    issue = NSLocalizedString("Refresh after SSH is connected.", comment: "Folder retry")
                }
            }
        }
    }

    private func chooseUpload(to folder: Folder) {
        guard canUse(folder) else { return }
        let panel = NSOpenPanel()
        panel.title = NSLocalizedString("Upload files", comment: "Files picker")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.begin { response in
            if response == .OK { startUpload(panel.urls, to: folder) }
        }
    }

    @discardableResult
    private func startUpload(_ urls: [URL], to folder: Folder) -> Bool {
        guard canUse(folder), !urls.isEmpty else { return false }
        transferring = true
        issue = nil
        operation = Task { @MainActor in
            var completed = 0
            var failure: String?
            do {
                for url in urls {
                    try Task.checkCancellation()
                    guard isCurrent(folder) else { return }
                    status = String(format: NSLocalizedString("Uploading %d of %d: %@", comment: "File upload status"), completed + 1, urls.count, url.lastPathComponent)
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    try await SSHFileService(ssh: state.ssh).upload(url, to: folder.path, on: folder.server)
                    completed += 1
                }
            } catch {
                if !OperationCancellation.isCancellation(error), !Task.isCancelled { failure = error.localizedDescription }
            }
            guard isCurrent(folder) else { return }
            transferring = false
            // A cancelled batch may have published earlier files. Refresh in a fresh task.
            if completed > 0 { load(folder.path, on: folder.server) }
            status = String(format: NSLocalizedString("Uploaded %d files", comment: "File upload result"), completed)
            issue = failure
        }
        return true
    }

    private func chooseDownload(_ entry: RemoteFileEntry, from folder: Folder) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = entry.name
        panel.begin { response in
            guard response == .OK, let url = panel.url, canUse(folder) else { return }
            let overwrite = FileManager.default.fileExists(atPath: url.path)
            transferring = true
            issue = nil
            status = String(format: NSLocalizedString("Downloading %@", comment: "File download status"), entry.name)
            operation = Task { @MainActor in
                defer { if isCurrent(folder) { transferring = false } }
                do {
                    try Task.checkCancellation()
                    guard isCurrent(folder) else { return }
                    try await SSHFileService(ssh: state.ssh).download(entry, to: url, on: folder.server, overwrite: overwrite)
                    guard isCurrent(folder) else { return }
                    status = NSLocalizedString("Download complete", comment: "File download result")
                } catch {
                    guard isCurrent(folder) else { return }
                    if !OperationCancellation.isCancellation(error), !Task.isCancelled { issue = error.localizedDescription }
                    status = nil
                }
            }
        }
    }

    private func symbol(_ entry: RemoteFileEntry) -> String {
        switch entry.kind {
        case .directory: "folder.fill"
        case .symbolicLink: "link"
        case .file: "doc"
        case .other: "questionmark.square"
        }
    }
}
