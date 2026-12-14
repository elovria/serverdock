import SwiftUI
import UniformTypeIdentifiers

/// Keep the destination selected before opening the system document picker.
struct MobileFileDestination: Equatable {
    let server: Server
    let path: String

    func matches(_ selected: Server?, loadedPath: String, typedPath: String) -> Bool {
        server == selected && path.hasPrefix("/") && path == loadedPath && path == typedPath
    }

    static func filtered(_ entries: [RemoteFileEntry], showHidden: Bool, query: String) -> [RemoteFileEntry] {
        entries.filter {
            (showHidden || !$0.name.hasPrefix(".")) &&
            (query.isEmpty || $0.name.localizedStandardContains(query))
        }
    }
}

struct MobileFilesView: View {
    @EnvironmentObject private var model: IOSAppModel
    @State private var path = "."
    @State private var typedPath = ""
    @State private var entries: [RemoteFileEntry] = []
    @State private var busy = false
    @State private var importer = false
    @State private var destination: MobileFileDestination?
    @State private var issue: String?
    @State private var notice: String?
    @State private var downloaded: URL?
    @State private var showHidden = false
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Group {
                if let server = model.selected {
                    let target = MobileFileDestination(server: server, path: path)
                    let visible = MobileFileDestination.filtered(entries, showHidden: showHidden, query: query)
                    List {
                        Section { MobileServerSelector() } header: { MobileDemoNotice() }
                        Section("远程目录") {
                            locationBar(server)
                            Toggle("显示隐藏文件", isOn: $showHidden)
                        }
                        if let issue {
                            Section("连接提示") { Text(issue).foregroundStyle(.orange) }
                        }
                        if let notice {
                            Section { Label(notice, systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                        }
                        if let downloaded {
                            Section("下载完成") {
                                ShareLink(item: downloaded) { Label("保存或分享 \(downloaded.lastPathComponent)", systemImage: "square.and.arrow.up") }
                            }
                        }
                        Section {
                            if path != "." && path != "/" && !model.isDemo {
                                Button { Task { await load((path as NSString).deletingLastPathComponent, server: server) } }
                                    label: { Label("上一级", systemImage: "arrow.turn.up.left") }.disabled(busy)
                            }
                            ForEach(visible) { entry in
                                if model.isDemo || (entry.kind != .directory && entry.kind != .file) {
                                    fileRow(entry, interactive: false)
                                } else {
                                    Button {
                                        if entry.kind == .directory { Task { await load(entry.path, server: server) } }
                                        else { Task { await download(entry, server: server) } }
                                    } label: {
                                        fileRow(entry, interactive: true)
                                    }.buttonStyle(.plain).disabled(busy || typedPath != path)
                                }
                            }
                            if visible.isEmpty && !busy {
                                Text(emptyMessage).foregroundStyle(.secondary)
                            }
                        } header: {
                            HStack {
                                Text("文件与文件夹")
                                Spacer()
                                Text("\(visible.count) 项").monospacedDigit()
                            }
                        } footer: {
                            if !model.isDemo {
                                Text("通过 SFTP 上传到当前目录，保留同名文件。轻点文件即可下载。")
                            }
                        }
                    }
                    .listSectionSpacing(16)
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "按名称筛选")
                    .refreshable { await load(path, server: server) }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            if busy { ProgressView() }
                            else { Button("刷新", systemImage: "arrow.clockwise") { Task { await load(path, server: server) } }.disabled(model.isDemo) }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("上传文件", systemImage: "square.and.arrow.up") {
                                destination = target
                                importer = true
                            }.disabled(busy || model.isDemo || !target.matches(model.selected, loadedPath: path, typedPath: typedPath))
                        }
                    }
                    .fileImporter(isPresented: $importer, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
                        guard let target = destination else { return }
                        destination = nil
                        switch result {
                        case .success(let urls): Task { await upload(urls, to: target) }
                        case .failure(let error): model.report(error)
                        }
                    }
                } else {
                    ContentUnavailableView("未选择服务器", systemImage: "folder", description: Text("先添加或选择服务器，再通过 SFTP 浏览远程文件。"))
                }
            }
            .navigationTitle("文件")
            .task {
                if model.isDemo {
                    path = "/home/ubuntu"
                    typedPath = path
                    entries = [
                        RemoteFileEntry(name: "backups", path: path + "/backups", kind: .directory, size: 0),
                        RemoteFileEntry(name: "projects", path: path + "/projects", kind: .directory, size: 0),
                        RemoteFileEntry(name: ".profile", path: path + "/.profile", kind: .file, size: 817),
                        RemoteFileEntry(name: "compose.yaml", path: path + "/compose.yaml", kind: .file, size: 3241),
                        RemoteFileEntry(name: "README.md", path: path + "/README.md", kind: .file, size: 2048),
                        RemoteFileEntry(name: "site.tar.gz", path: path + "/site.tar.gz", kind: .file, size: 15_813_447)
                    ]
                }
            }
        }
    }

    private var emptyMessage: String {
        if path == "." { return "轻点刷新读取远程目录。" }
        if !query.isEmpty { return "没有匹配的文件或文件夹。" }
        return entries.isEmpty ? "此文件夹为空。" : "此目录只有隐藏文件。"
    }

    @ViewBuilder private func locationBar(_ server: Server) -> some View {
        HStack {
            Image(systemName: "folder").foregroundStyle(.tint).accessibilityHidden(true)
            if model.isDemo {
                Text(path).font(.body.monospaced()).textSelection(.enabled)
            } else {
                TextField("绝对路径或 .", text: $typedPath)
                    .font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.go).disabled(busy)
                    .onSubmit { Task { await load(typedPath, server: server) } }
                Button("前往") { Task { await load(typedPath, server: server) } }.buttonStyle(.borderless).disabled(busy)
            }
        }
        if path != "." && typedPath != path {
            Button("返回已加载目录 \(path)") { typedPath = path }
                .font(.footnote).disabled(busy)
        }
    }

    private func fileRow(_ entry: RemoteFileEntry, interactive: Bool) -> some View {
        let folder = entry.kind == .directory
        return HStack(spacing: 12) {
            Image(systemName: folder ? "folder.fill" : entry.kind == .symbolicLink ? "link" : "doc")
                .foregroundStyle(folder ? Color.teal : Color.secondary)
                .frame(width: 24).accessibilityLabel(folder ? "文件夹" : "文件")
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name).foregroundStyle(.primary).lineLimit(2).truncationMode(.middle)
                if !folder || entry.modifiedAt != nil {
                    HStack {
                        if !folder { Text(MobileFormat.bytes(entry.size)) }
                        if let date = entry.modifiedAt { Text(date, style: .date) }
                        if entry.kind == .symbolicLink { Text("符号链接") }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if interactive {
                Image(systemName: folder ? "chevron.right" : "arrow.down.circle")
                    .foregroundStyle(.tertiary).accessibilityLabel(folder ? "打开" : "下载")
            }
        }.padding(.vertical, 5).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private func load(_ directory: String, server: Server) async {
        guard !busy, !model.isDemo, model.selected == server else { return }
        busy = true; issue = nil; notice = nil
        defer { busy = false }
        do {
            let result = try await model.ssh.directory(directory.isEmpty ? "." : directory, on: server)
            guard !Task.isCancelled, model.selected == server else { return }
            if path != result.path { query = ""; downloaded = nil }
            path = result.path; typedPath = result.path; entries = result.entries
        } catch { handle(error, server: server) }
    }

    private func upload(_ urls: [URL], to target: MobileFileDestination) async {
        func isCurrent() -> Bool {
            !Task.isCancelled && !model.isDemo && target.matches(model.selected, loadedPath: path, typedPath: typedPath)
        }
        guard !busy, !urls.isEmpty, isCurrent() else { return }
        busy = true; issue = nil; notice = nil
        defer { busy = false }
        var completed = 0
        do {
            for url in urls {
                guard isCurrent() else { return }
                try await model.ssh.upload(url, directory: target.path, on: target.server)
                completed += 1
            }
            guard isCurrent() else { return }
            let result = try await model.ssh.directory(target.path, on: target.server)
            guard isCurrent() else { return }
            entries = result.entries
            notice = "已上传 \(completed) 个文件。"
        } catch {
            guard isCurrent() else { return }
            handle(error, server: target.server)
            if completed > 0 {
                notice = completed == urls.count ? "已上传 \(completed) 个文件，刷新目录失败。" : "已上传 \(completed) 个文件，后续上传未完成。"
            }
        }
    }

    private func download(_ entry: RemoteFileEntry, server: Server) async {
        guard !busy, !model.isDemo, model.selected == server, typedPath == path, entries.contains(entry) else { return }
        busy = true; issue = nil; notice = nil
        defer { busy = false }
        do {
            let url = try await model.ssh.download(entry, on: server)
            if !Task.isCancelled && model.selected == server { downloaded = url }
        } catch { handle(error, server: server) }
    }

    private func handle(_ error: Error, server: Server) {
        guard model.selected == server else { return }
        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if error is HostKeyApproval { model.report(error, server: server) }
        else { issue = error.localizedDescription }
    }
}
