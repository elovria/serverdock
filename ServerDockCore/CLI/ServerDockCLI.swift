import Foundation

public enum ServerDockCLICommand: Equatable, Sendable {
    case servers
    case status(selector: String?)
    case traffic(selector: String?)
    case files(selector: String, path: String)
    case upload(selector: String, local: String, directory: String)
    case download(selector: String, remote: String, local: String)
    case execute(selector: String, command: [String])
    case executeStdin(selector: String)
    case shell(selector: String)
    case installCLI
    case version
    case help
    case commandHelp(String)
    case jsonHelp
}

public enum ServerDockCLIParseError: LocalizedError, Equatable {
    case unknownCommand(String)
    case unexpectedArguments(String)
    case missingServer
    case missingRemoteCommand
    case invalidPath(String)

    public var errorDescription: String? {
        switch self {
        case let .unknownCommand(command):
            "Unknown command: \(command)"
        case .unexpectedArguments:
            "Unexpected or missing arguments."
        case .missingServer:
            "A server name, host, or UUID is required."
        case .missingRemoteCommand:
            "Use -- followed by a command and its arguments, or pipe a script to --stdin."
        case let .invalidPath(message):
            message
        }
    }
}

private struct CLIUsage: Encodable, Sendable {
    let name: String
    let aliases: [String]
    let usage: String
    let description: String

    init(_ name: String, _ arguments: String, _ description: String, aliases: [String] = []) {
        self.name = name
        self.aliases = aliases
        usage = "serverdock " + name + (arguments.isEmpty ? "" : " " + arguments)
        self.description = description
    }

    static let commands = [
        CLIUsage("servers", "", "List local server IDs, hostKeyTrusted and supportsTrafficAPI without connecting.", aliases: ["list"]),
        CLIUsage("status", "[SERVER]", "Query live SSH metrics. Omit SERVER for all servers."),
        CLIUsage("traffic", "[SERVER]", "Query monthly usage. Omit SERVER for all supported providers."),
        CLIUsage("files", "SERVER [--path DIRECTORY]", "List metadata including hidden files. Defaults to the SSH home directory.", aliases: ["ls"]),
        CLIUsage("upload", "SERVER LOCAL_FILE --to REMOTE_DIRECTORY", "Use an absolute remote directory. Existing names are never replaced."),
        CLIUsage("download", "SERVER REMOTE_FILE --to LOCAL_FILE", "Use the absolute path from files and a new local filename."),
        CLIUsage("exec", "SERVER (-- COMMAND [ARG ...] | --stdin)", """
            After -- each argument is literal. For shell syntax use -- sh -c 'pwd && uname -s'
            or pipe a UTF-8 shell script to serverdock exec SERVER --stdin.
            Returns exitCode, stdout and stderr. SSH errors have no exitCode. Timeout: 60 seconds.
            """),
        CLIUsage("shell", "SERVER", "Interactive SSH session. Use exec for automation.", aliases: ["ssh"]),
        CLIUsage("install-cli", "", "Install serverdock and bwmonitor in ~/.local/bin."),
        CLIUsage("version", "", "Show the installed app version and build.", aliases: ["--version", "-v"]),
        CLIUsage("help", "[COMMAND | --json]", "Show command usage or a machine-readable command list.", aliases: ["--help", "-h"])
    ]

    static func find(_ name: String) -> CLIUsage? {
        commands.first { $0.name == name || $0.aliases.contains(name) }
    }
}

public enum ServerDockCLIParser {
    public static func parse(_ arguments: [String]) throws -> ServerDockCLICommand {
        guard let name = arguments.first else { return .help }
        guard let spec = CLIUsage.find(name) else { throw ServerDockCLIParseError.unknownCommand(name) }
        let rest = Array(arguments.dropFirst())
        if spec.name == "help" {
            guard let topic = rest.first else { return .help }
            guard rest.count == 1 else { throw unexpected(rest.dropFirst()) }
            if topic == "--json" { return .jsonHelp }
            guard let command = CLIUsage.find(topic) else { throw ServerDockCLIParseError.unknownCommand(topic) }
            return .commandHelp(command.name)
        }
        // Keep every token after the exec separator, including -h and --help.
        if rest == ["-h"] || rest == ["--help"] {
            return .commandHelp(spec.name)
        }

        func server() throws -> String {
            guard let value = rest.first, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value != "--", value != "--stdin", value != "--path", value != "--to" else {
                throw ServerDockCLIParseError.missingServer
            }
            return value
        }

        switch spec.name {
        case "servers":
            try requireEmpty(rest)
            return .servers
        case "status", "traffic":
            guard rest.count <= 1 else { throw unexpected(rest.dropFirst()) }
            let selector = rest.isEmpty ? nil : try server()
            return spec.name == "status" ? .status(selector: selector) : .traffic(selector: selector)
        case "files":
            let selector = try server()
            guard rest.count == 1 || (rest.count == 3 && rest[1] == "--path") else { throw unexpected(rest.dropFirst()) }
            return .files(selector: selector, path: rest.count == 3 ? rest[2] : "")
        case "upload", "download":
            let selector = try server()
            guard rest.count == 4, rest[2] == "--to", !rest[1].isEmpty, !rest[3].isEmpty else {
                throw unexpected(rest.dropFirst())
            }
            if spec.name == "upload" {
                guard rest[3].hasPrefix("/") else {
                    throw ServerDockCLIParseError.invalidPath("--to requires an absolute remote directory.")
                }
                return .upload(selector: selector, local: rest[1], directory: rest[3])
            }
            guard rest[1].hasPrefix("/"), !rest[1].hasSuffix("/") else {
                throw ServerDockCLIParseError.invalidPath("Use an absolute remote file path from serverdock files.")
            }
            return .download(selector: selector, remote: rest[1], local: rest[3])
        case "exec":
            let selector = try server()
            if rest.count == 2, rest[1] == "--stdin" { return .executeStdin(selector: selector) }
            guard rest.count >= 3, rest[1] == "--", !rest[2].isEmpty else {
                throw ServerDockCLIParseError.missingRemoteCommand
            }
            return .execute(selector: selector, command: Array(rest.dropFirst(2)))
        case "shell":
            let selector = try server()
            guard rest.count == 1 else { throw unexpected(rest.dropFirst()) }
            return .shell(selector: selector)
        case "install-cli":
            try requireEmpty(rest)
            return .installCLI
        case "version":
            try requireEmpty(rest)
            return .version
        default:
            throw ServerDockCLIParseError.unknownCommand(name)
        }
    }

    private static func requireEmpty(_ arguments: [String]) throws {
        guard arguments.isEmpty else { throw unexpected(arguments[...]) }
    }

    private static func unexpected<S: Sequence>(_ arguments: S) -> ServerDockCLIParseError where S.Element == String {
        .unexpectedArguments(Array(arguments).joined(separator: " "))
    }
}

public enum ServerDockCLI {
    public static let schemaVersion = 1

    private static let instructions = """
    SERVER is an exact name, host or UUID. Start with serverdock servers and use UUIDs for ambiguous names.
    Data commands return JSON. Exit 0: success. Exit 1: operation failed. Exit 2: invalid arguments or selector.
    Read errors as JSON on stderr. For status and traffic, check each item's ok on stdout even on exit 1.
    """

    public static let help = """
    ServerDock command-line interface

    Usage:
    \(CLIUsage.commands.map { "  " + $0.usage }.joined(separator: "\n"))

    \(instructions)
    Run serverdock help COMMAND for details or serverdock help --json for automation.
    The legacy bwmonitor command remains an alias with the same JSON schema.
    """

    public static func run(arguments: [String]) async -> Int32 {
        let command: ServerDockCLICommand
        do {
            command = try ServerDockCLIParser.parse(arguments)
        } catch {
            writeError(code: "invalid_arguments", message: error.localizedDescription,
                       usage: arguments.first.flatMap(CLIUsage.find)?.usage ?? "serverdock help")
            return 2
        }

        switch command {
        case .help:
            write(help + "\n")
            return 0
        case let .commandHelp(topic):
            guard let spec = CLIUsage.find(topic) else { return 2 }
            write("\(spec.usage)\n\n\(spec.description)\n\n\(instructions)\n")
            return 0
        case .jsonHelp:
            return encode(HelpResponse(schemaVersion: schemaVersion, instructions: instructions, commands: CLIUsage.commands)) ? 0 : 1
        case .version:
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
            return encode(VersionResponse(schemaVersion: schemaVersion, version: version, build: build)) ? 0 : 1
        case .installCLI:
            return installLauncher()
        default:
            break
        }

        let servers: [Server]
        do {
            servers = try await ServerRepository().load()
        } catch {
            writeError(code: "configuration_unreadable", message: error.localizedDescription)
            return 1
        }

        if command == .servers {
            let ssh = SSHManager()
            let items = servers.map { ServerOutput(server: $0, trusted: ssh.isTrusted($0)) }
            return encode(ServersResponse(schemaVersion: schemaVersion, servers: items)) ? 0 : 1
        }

        let context = makeContext()
        // Keep askpass alive until the final SSH operation completes in optimized builds.
        defer { withExtendedLifetime(context.askpassServer) {} }
        switch command {
        case let .status(selector):
            guard let selected = select(selector, from: servers) else { return 2 }
            let results = await status(for: selected, ssh: context.ssh)
            let success = results.allSatisfy(\.ok)
            return encode(StatusResponse(schemaVersion: schemaVersion, statuses: results)) ? (success ? 0 : 1) : 1
        case let .traffic(selector):
            let trafficServers = servers.filter { $0.provider.supportsTrafficAPI }
            guard let selected = select(selector, from: selector == nil ? trafficServers : servers) else {
                return 2
            }
            let results = await traffic(for: selected, keychain: context.keychain)
            let success = results.allSatisfy(\.ok)
            return encode(TrafficResponse(schemaVersion: schemaVersion, traffic: results)) ? (success ? 0 : 1) : 1
        case let .execute(selector, argv):
            guard let server = selectOne(selector, from: servers) else { return 2 }
            return await execute(script: argv.map(shellQuote).joined(separator: " ") + "\n", on: server, ssh: context.ssh)
        case let .executeStdin(selector):
            guard let server = selectOne(selector, from: servers) else { return 2 }
            guard isatty(STDIN_FILENO) == 0, let data = try? FileHandle.standardInput.readToEnd(),
                  let script = String(data: data, encoding: .utf8), !script.contains("\0"),
                  !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                writeError(code: "invalid_arguments", message: "Pipe a non-empty UTF-8 shell script to --stdin.",
                           usage: "serverdock exec SERVER --stdin < script.sh")
                return 2
            }
            return await execute(script: script, on: server, ssh: context.ssh)
        case let .files(selector, path):
            guard let server = selectOne(selector, from: servers) else { return 2 }
            do {
                let listing = try await SSHFileService(ssh: context.ssh).list(path: path, on: server)
                return encode(FilesResponse(schemaVersion: schemaVersion, server: ServerReference(server),
                                            path: listing.path, entries: listing.entries)) ? 0 : 1
            } catch {
                writeError(code: "directory_failed", message: error.localizedDescription)
                return 1
            }
        case let .upload(selector, local, directory):
            guard let server = selectOne(selector, from: servers) else { return 2 }
            do {
                let source = URL(fileURLWithPath: NSString(string: local).expandingTildeInPath)
                try await SSHFileService(ssh: context.ssh).upload(source, to: directory, on: server)
                return encode(FileTransferResponse(schemaVersion: schemaVersion, server: ServerReference(server),
                                                   ok: true, path: try RemoteFileCommands.join(directory: directory, name: source.lastPathComponent))) ? 0 : 1
            } catch {
                writeError(code: "upload_failed", message: error.localizedDescription)
                return 1
            }
        case let .download(selector, remote, local):
            guard let server = selectOne(selector, from: servers) else { return 2 }
            do {
                let target = URL(fileURLWithPath: NSString(string: local).expandingTildeInPath)
                // Automation never overwrites an existing local file without consent.
                guard !FileManager.default.fileExists(atPath: target.path) else {
                    writeError(code: "download_failed", message: "The local file already exists. Choose a new filename.")
                    return 1
                }
                let entry = RemoteFileEntry(name: (remote as NSString).lastPathComponent, path: remote, kind: .file, size: 0)
                try await SSHFileService(ssh: context.ssh).download(entry, to: target, on: server)
                return encode(FileTransferResponse(schemaVersion: schemaVersion, server: ServerReference(server),
                                                   ok: true, path: target.path)) ? 0 : 1
            } catch {
                writeError(code: "download_failed", message: error.localizedDescription)
                return 1
            }
        case let .shell(selector):
            guard let server = selectOne(selector, from: servers) else { return 2 }
            return runShell(server: server, ssh: context.ssh)
        case .servers, .help, .commandHelp, .jsonHelp, .installCLI, .version:
            return 0
        }
    }

    private static func execute(script: String, on server: Server, ssh: SSHManager) async -> Int32 {
        do {
            let output = try await ssh.executeResult(script, on: server, timeout: 60)
            let response = ExecuteResponse(server: server, output: output)
            guard output.status == 0 else {
                encode(response, to: .standardError)
                return 1
            }
            return encode(response) ? 0 : 1
        } catch {
            writeError(code: "remote_command_failed", message: error.localizedDescription)
            return 1
        }
    }

    private static func makeContext() -> CLIContext {
        let keychain = KeychainStore()
        let socketPath = AppEnvironment.controlSocketDirectory
            .appendingPathComponent("askpass-cli-\(ProcessInfo.processInfo.processIdentifier)").path
        let askpassServer = try? AskpassServer(socketPath: socketPath, keychain: keychain)
        let askpass = askpassServer.flatMap { server in
            Bundle.main.executablePath.map { SSHManager.Askpass(helperPath: $0, socketPath: server.socketPath) }
        }
        return CLIContext(
            keychain: keychain,
            askpassServer: askpassServer,
            ssh: SSHManager(keychain: keychain, askpass: askpass)
        )
    }

    private static func select(_ selector: String?, from servers: [Server]) -> [Server]? {
        if let selector {
            guard let server = selectOne(selector, from: servers) else { return nil }
            return [server]
        }
        return servers
    }

    private static func selectOne(_ selector: String, from servers: [Server]) -> Server? {
        let matches: [Server]
        if let id = UUID(uuidString: selector), let server = servers.first(where: { $0.id == id }) {
            matches = [server]
        } else {
            matches = servers.filter {
                $0.name.compare(selector, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                    || $0.host.compare(selector, options: .caseInsensitive) == .orderedSame
            }
        }
        switch matches.count {
        case 1:
            return matches[0]
        case 0:
            writeError(code: "server_not_found", message: "No server matches \(selector).", usage: "serverdock servers")
        default:
            writeError(code: "server_ambiguous", message: "More than one server matches \(selector). Use its UUID.", usage: "serverdock servers")
        }
        return nil
    }

    private static func status(for servers: [Server], ssh: SSHManager) async -> [StatusOutput] {
        await withTaskGroup(of: (Int, StatusOutput).self) { group in
            for (index, server) in servers.enumerated() {
                group.addTask {
                    do {
                        let result = try await MonitoringService(ssh: ssh).refresh(server: server)
                        return (index, StatusOutput(server: server, metrics: result.metrics))
                    } catch {
                        return (index, StatusOutput(server: server, error: error.localizedDescription))
                    }
                }
            }
            var ordered: [(Int, StatusOutput)] = []
            for await result in group { ordered.append(result) }
            return ordered.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func traffic(for servers: [Server], keychain: KeychainStore) async -> [TrafficOutput] {
        await withTaskGroup(of: (Int, TrafficOutput).self) { group in
            for (index, server) in servers.enumerated() {
                group.addTask {
                    guard server.provider.supportsTrafficAPI else {
                        return (index, TrafficOutput(server: server, error: "Traffic API is not available for this provider."))
                    }
                    do {
                        switch server.provider {
                        case .bandwagonHost:
                            guard let apiKey = try keychain.read(for: server.id, kind: .kiwiAPIKey), !apiKey.isEmpty else {
                                return (index, TrafficOutput(server: server, error: "No KiwiVM API key is saved."))
                            }
                            let value = try await KiwiVMClient().serviceInfo(veid: server.veid, apiKey: apiKey)
                            return (index, TrafficOutput(server: server, value: value))
                        case .awsLightsail:
                            guard let access = try keychain.read(for: server.id, kind: .awsAccessKeyID), !access.isEmpty,
                                  let secret = try keychain.read(for: server.id, kind: .awsSecretAccessKey), !secret.isEmpty else {
                                return (index, TrafficOutput(server: server, error: "No AWS access key ID and secret access key are saved."))
                            }
                            let token = try keychain.read(for: server.id, kind: .awsSessionToken)
                            let value = try await AWSLightsailClient().monthlyTraffic(
                                instanceName: server.awsInstanceName,
                                region: server.awsRegion,
                                credentials: AWSCredentials(accessKeyID: access, secretAccessKey: secret, sessionToken: token),
                                quotaOverrideGB: server.awsMonthlyTransferOverrideGB
                            )
                            return (index, TrafficOutput(server: server, value: value))
                        case .vultr, .hetznerCloud:
                            guard let token = try keychain.readCloudToken(for: server.id, provider: server.provider), !token.isEmpty else {
                                return (index, TrafficOutput(server: server, error: "No provider API token is saved. SSH monitoring and files are available."))
                            }
                            let value = try await CloudProviderClient().fetchTraffic(server: server, apiToken: token)
                            return (index, TrafficOutput(server: server, value: value))
                        case .genericLinux, .digitalOcean, .alibabaCloud, .tencentCloud, .oracleCloud:
                            return (index, TrafficOutput(server: server, error: "Traffic API is not available for this provider."))
                        }
                    } catch {
                        return (index, TrafficOutput(server: server, error: error.localizedDescription))
                    }
                }
            }
            var ordered: [(Int, TrafficOutput)] = []
            for await result in group { ordered.append(result) }
            return ordered.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func runShell(server: Server, ssh: SSHManager) -> Int32 {
        do {
            let invocation = try ssh.terminalInvocation(for: server)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            process.arguments = invocation.arguments
            process.environment = ProcessInfo.processInfo.environment.merging(invocation.environment) { _, value in value }
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            writeError(code: "shell_failed", message: error.localizedDescription)
            return 1
        }
    }

    private static func installLauncher() -> Int32 {
        guard let executable = Bundle.main.executablePath else {
            writeError(code: "installation_failed", message: "ServerDock executable path is unavailable.")
            return 1
        }
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin", isDirectory: true)
        let launchers = [directory.appendingPathComponent("serverdock"), directory.appendingPathComponent("bwmonitor")]
        let script = "#!/bin/sh\nexec \(shellQuote(executable)) --cli \"$@\"\n"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for launcher in launchers {
                if FileManager.default.fileExists(atPath: launcher.path) {
                    let existing = try String(contentsOf: launcher, encoding: .utf8)
                    guard isManagedLauncher(existing, currentScript: script) else {
                        writeError(code: "launcher_exists", message: "\(launcher.path) already exists and was not created by ServerDock.")
                        return 1
                    }
                }
            }
            for launcher in launchers {
                try script.write(to: launcher, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
            }
            return encode(InstallResponse(schemaVersion: schemaVersion, installed: true, path: launchers[0].path)) ? 0 : 1
        } catch {
            writeError(code: "installation_failed", message: error.localizedDescription)
            return 1
        }
    }

    /// Recognize the exact launcher format written by this app and earlier versions.
    /// A mention of the executable in a user-authored script is not permission to replace it.
    static func isManagedLauncher(_ existing: String, currentScript: String) -> Bool {
        if existing == currentScript { return true }
        let prefix = "#!/bin/sh\nexec '/"
        let suffix = "' --cli \"$@\"\n"
        guard existing.hasPrefix(prefix), existing.hasSuffix(suffix) else { return false }
        let path = existing.dropFirst(prefix.count - 1).dropLast(suffix.count)
        guard !path.contains("\n"), !path.contains("'") else { return false }
        return ["/ServerDock.app/Contents/MacOS/ServerDock",
                "/ServerDock.app/Contents/MacOS/BWMonitor",
                "/BWMonitor.app/Contents/MacOS/BWMonitor"].contains { path.hasSuffix($0) }
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @discardableResult
    private static func encode<T: Encodable>(_ value: T, to handle: FileHandle = .standardOutput) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(value) + Data("\n".utf8)
            handle.write(data)
            return true
        } catch {
            writeError(code: "encoding_failed", message: error.localizedDescription)
            return false
        }
    }

    private static func writeError(code: String, message: String, usage: String? = nil) {
        let response = ErrorResponse(schemaVersion: schemaVersion, error: CLIErrorOutput(code: code, message: message, usage: usage))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(response) + Data("\n".utf8) {
            FileHandle.standardError.write(data)
        }
    }

    private static func write(_ value: String, to handle: FileHandle = .standardOutput) {
        handle.write(Data(value.utf8))
    }
}

private struct CLIContext {
    let keychain: KeychainStore
    // Retain the server while ssh and its askpass helpers are running.
    let askpassServer: AskpassServer?
    let ssh: SSHManager
}

private struct ServerReference: Codable, Sendable {
    let id: UUID
    let name: String

    init(_ server: Server) {
        id = server.id
        name = server.name
    }
}

private struct ServerOutput: Codable, Sendable {
    let id: UUID
    let name: String
    let host: String
    let port: Int
    let username: String
    let provider: String
    let operatingSystem: String
    let authentication: String
    let hostKeyTrusted: Bool
    let supportsTrafficAPI: Bool

    init(server: Server, trusted: Bool) {
        id = server.id
        name = server.name
        host = server.host
        port = server.port
        username = server.username
        provider = server.provider.rawValue
        operatingSystem = server.operatingSystem
        authentication = server.authentication.rawValue
        hostKeyTrusted = trusted
        supportsTrafficAPI = server.provider.supportsTrafficAPI
    }
}

private struct StatusOutput: Codable, Sendable {
    let server: ServerReference
    let ok: Bool
    let metrics: ServerMetrics?
    let error: String?

    init(server: Server, metrics: ServerMetrics) {
        self.server = ServerReference(server)
        ok = true
        self.metrics = metrics
        error = nil
    }

    init(server: Server, error: String) {
        self.server = ServerReference(server)
        ok = false
        metrics = nil
        self.error = error
    }
}

private struct TrafficOutput: Codable, Sendable {
    let server: ServerReference
    let ok: Bool
    let used: UInt64?
    let limit: UInt64?
    let remaining: UInt64?
    let usagePercentage: Double?
    let nextReset: Date?
    let inbound: UInt64?
    let outbound: UInt64?
    let latestDataPoint: Date?
    let lastUpdated: Date?
    let quotaSource: String?
    let serverOnline: Bool?
    let error: String?

    init(server: Server, value: BandwagonTraffic) {
        self.server = ServerReference(server)
        ok = true
        used = value.used
        limit = value.limit
        remaining = value.remaining
        usagePercentage = value.usagePercentage
        nextReset = value.nextReset
        serverOnline = value.serverOnline
        inbound = nil
        outbound = nil
        latestDataPoint = nil
        lastUpdated = value.lastUpdated
        quotaSource = nil
        error = nil
    }

    init(server: Server, value: AWSMonthlyTraffic) {
        self.server = ServerReference(server)
        ok = true
        used = value.used
        limit = value.limit
        remaining = value.remaining
        usagePercentage = value.usagePercentage
        nextReset = value.nextReset
        serverOnline = nil
        inbound = value.inbound
        outbound = value.outbound
        latestDataPoint = value.latestDataPoint
        lastUpdated = value.lastUpdated
        quotaSource = value.quotaSource.rawValue
        error = nil
    }

    init(server: Server, value: CloudProviderTraffic) {
        self.server = ServerReference(server)
        ok = true
        used = value.used
        limit = value.limit
        remaining = value.remaining
        usagePercentage = value.usagePercentage
        nextReset = value.nextReset
        serverOnline = value.serverOnline
        inbound = value.inbound
        outbound = value.outbound
        latestDataPoint = value.latestDataPoint
        lastUpdated = value.lastUpdated
        quotaSource = value.quotaSource
        error = nil
    }

    init(server: Server, error: String) {
        self.server = ServerReference(server)
        ok = false
        used = nil
        limit = nil
        remaining = nil
        usagePercentage = nil
        nextReset = nil
        serverOnline = nil
        inbound = nil
        outbound = nil
        latestDataPoint = nil
        lastUpdated = nil
        quotaSource = nil
        self.error = error
    }
}

private struct ServersResponse: Codable { let schemaVersion: Int; let servers: [ServerOutput] }
private struct StatusResponse: Codable { let schemaVersion: Int; let statuses: [StatusOutput] }
private struct TrafficResponse: Codable { let schemaVersion: Int; let traffic: [TrafficOutput] }
private struct FilesResponse: Codable { let schemaVersion: Int; let server: ServerReference; let path: String; let entries: [RemoteFileEntry] }
private struct FileTransferResponse: Codable { let schemaVersion: Int; let server: ServerReference; let ok: Bool; let path: String }
private struct HelpResponse: Encodable { let schemaVersion: Int; let instructions: String; let commands: [CLIUsage] }

struct ExecuteResponse: Encodable {
    let schemaVersion = ServerDockCLI.schemaVersion
    private let server: ServerReference
    let ok: Bool
    let exitCode: Int32
    let stdout: String
    let stderr: String
    private let error: CLIErrorOutput?

    init(server: Server, output: ProcessOutput) {
        self.server = ServerReference(server)
        ok = output.status == 0
        exitCode = output.status
        stdout = output.stdout
        stderr = output.stderr
        error = ok ? nil : CLIErrorOutput(code: "remote_command_failed",
                                           message: "Remote command exited with status \(output.status).", usage: nil)
    }
}

private struct VersionResponse: Codable { let schemaVersion: Int; let version: String; let build: String }
private struct InstallResponse: Codable { let schemaVersion: Int; let installed: Bool; let path: String }
private struct CLIErrorOutput: Codable { let code: String; let message: String; let usage: String? }
private struct ErrorResponse: Codable { let schemaVersion: Int; let error: CLIErrorOutput }
