import Foundation

public enum WidgetMonitoringState: String, Codable, Equatable, Sendable {
    case active
    case paused
    case needsAttention
}

public enum WidgetSnapshotStatus: Equatable, Sendable {
    case online
    case offline
    case paused
    case needsAttention
    case stale
    case waiting
}

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public static let metricsFreshnessInterval: TimeInterval = 5 * 60
    public static let trafficFreshnessInterval: TimeInterval = 15 * 60

    public var serverID: UUID?
    public var serverName: String
    public var isOnline: Bool
    public var cpuUsage: Double
    public var memoryUsage: Double
    public var diskUsage: Double
    public var trafficUsed: UInt64
    public var trafficLimit: UInt64
    public var downloadRate: Double
    public var uploadRate: Double
    public var updatedAt: Date
    public var metricsAvailable: Bool?
    public var trafficAvailable: Bool?
    public var metricsUpdatedAt: Date?
    public var trafficUpdatedAt: Date?
    public var monitoringState: WidgetMonitoringState?

    public init(
        server: Server,
        metrics: ServerMetrics?,
        traffic: BandwagonTraffic?,
        awsTraffic: AWSMonthlyTraffic? = nil,
        cloudTraffic: CloudProviderTraffic? = nil,
        isOnline: Bool? = nil,
        monitoringState: WidgetMonitoringState = .active
    ) {
        serverID = server.id
        serverName = server.name
        self.isOnline = isOnline ?? (metrics != nil || traffic?.serverOnline == true || cloudTraffic?.serverOnline == true)
        cpuUsage = metrics?.cpuUsage ?? 0
        memoryUsage = metrics?.memoryPercentage ?? 0
        diskUsage = metrics?.diskPercentage ?? 0
        trafficUsed = traffic?.used ?? awsTraffic?.used ?? cloudTraffic?.used ?? 0
        trafficLimit = traffic?.limit ?? awsTraffic?.limit ?? cloudTraffic?.limit ?? 0
        downloadRate = metrics?.networkDownloadRate ?? 0
        uploadRate = metrics?.networkUploadRate ?? 0
        metricsAvailable = metrics != nil
        trafficAvailable = traffic != nil || awsTraffic != nil || cloudTraffic != nil
        metricsUpdatedAt = metrics?.timestamp
        trafficUpdatedAt = traffic?.lastUpdated ?? awsTraffic?.lastUpdated ?? cloudTraffic?.lastUpdated
        updatedAt = max(metricsUpdatedAt ?? .distantPast, trafficUpdatedAt ?? .distantPast)
        self.monitoringState = monitoringState
    }

    public var hasMetrics: Bool {
        metricsAvailable ?? (metricsUpdatedAt != nil || cpuUsage != 0 || memoryUsage != 0 || diskUsage != 0 || downloadRate != 0 || uploadRate != 0)
    }

    public var hasTrafficData: Bool {
        trafficAvailable ?? (trafficUpdatedAt != nil || trafficUsed != 0 || trafficLimit != 0)
    }

    public func metricsAreFresh(at now: Date = .now) -> Bool {
        hasMetrics && now.timeIntervalSince(metricsUpdatedAt ?? updatedAt) <= Self.metricsFreshnessInterval
    }

    public func trafficAreFresh(at now: Date = .now) -> Bool {
        hasTrafficData && now.timeIntervalSince(trafficUpdatedAt ?? updatedAt) <= Self.trafficFreshnessInterval
    }

    public func status(at now: Date = .now) -> WidgetSnapshotStatus {
        switch monitoringState {
        case .paused: return .paused
        case .needsAttention: return .needsAttention
        case .active, nil: break
        }
        guard hasMetrics || hasTrafficData else { return .waiting }
        // Billing refreshes must not make old SSH measurements appear live.
        let sourceIsFresh = hasMetrics
            ? metricsAreFresh(at: now)
            : now.timeIntervalSince(trafficUpdatedAt ?? updatedAt) <= Self.metricsFreshnessInterval
        guard sourceIsFresh else { return .stale }
        return isOnline ? .online : .offline
    }
}

public struct WidgetSnapshotLibrary: Codable, Equatable, Sendable {
    public var snapshots: [WidgetSnapshot]
    public var selectedServerID: UUID?

    public init(snapshots: [WidgetSnapshot], selectedServerID: UUID? = nil) {
        self.snapshots = snapshots
        self.selectedServerID = selectedServerID
    }

    public func snapshot(for serverID: UUID? = nil) -> WidgetSnapshot? {
        if let serverID = serverID ?? selectedServerID {
            return snapshots.first { $0.serverID == serverID }
        }
        // The old store had one snapshot without an ID. Never replace a
        // removed, explicitly selected server with a different server.
        return snapshots.count == 1 && snapshots[0].serverID == nil ? snapshots[0] : nil
    }
}

/// Decide before encoding or writing the library. Ordinary metric changes can
/// wait for the next timeline reload; selection, availability and status cannot.
struct WidgetPublicationSchedule {
    private struct ServerState: Equatable {
        let id: UUID?
        let name: String
        let status: WidgetSnapshotStatus
        let hasMetrics: Bool
        let hasTraffic: Bool
        let freshMetrics: Bool
        let freshTraffic: Bool
    }

    private struct State: Equatable {
        let selectedServerID: UUID?
        let servers: [ServerState]

        init(_ library: WidgetSnapshotLibrary, at now: Date) {
            selectedServerID = library.selectedServerID
            servers = library.snapshots.map {
                ServerState(id: $0.serverID, name: $0.serverName, status: $0.status(at: now),
                            hasMetrics: $0.hasMetrics, hasTraffic: $0.hasTrafficData,
                            freshMetrics: $0.metricsAreFresh(at: now), freshTraffic: $0.trafficAreFresh(at: now))
            }
        }
    }

    private var lastPublishedAt: Date?
    private var lastState: State?

    func shouldPublish(_ library: WidgetSnapshotLibrary, at now: Date, force: Bool = false) -> Bool {
        guard !force, let lastPublishedAt else { return true }
        return now < lastPublishedAt || now.timeIntervalSince(lastPublishedAt) >= 60
            || State(library, at: now) != lastState
    }

    mutating func recordPublication(_ library: WidgetSnapshotLibrary, at now: Date) {
        lastPublishedAt = now
        lastState = State(library, at: now)
    }
}

public enum WidgetSnapshotStore {
    public static let appGroup = "7V636A77V4.com.mujh.BWMonitor"
    private static let key = "latestWidgetSnapshot"
    private static let libraryKey = "widgetSnapshotLibrary"

    public static func save(_ snapshot: WidgetSnapshot) throws {
        try save([snapshot], selectedServerID: snapshot.serverID)
    }

    public static func save(_ snapshots: [WidgetSnapshot], selectedServerID: UUID?) throws {
        // Only the release app feeds the widget; a renamed test copy must
        // not overwrite what the real app shows.
        guard Bundle.main.bundleIdentifier == "com.mujh.BWMonitor",
              let defaults = UserDefaults(suiteName: appGroup) else { return }
        let library = WidgetSnapshotLibrary(snapshots: snapshots, selectedServerID: selectedServerID)
        let encoder = JSONEncoder()
        let data = try encoder.encode(library)
        let selectedData = try library.snapshot().map(encoder.encode)
        defaults.set(data, forKey: libraryKey)
        if let selectedData {
            defaults.set(selectedData, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    public static func loadLibrary() -> WidgetSnapshotLibrary? {
        guard let defaults = UserDefaults(suiteName: appGroup) else { return nil }
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: libraryKey) {
            return try? decoder.decode(WidgetSnapshotLibrary.self, from: data)
        }
        guard let data = defaults.data(forKey: key),
              let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data) else { return nil }
        return WidgetSnapshotLibrary(snapshots: [snapshot], selectedServerID: snapshot.serverID)
    }

    public static func load(serverID: UUID? = nil) -> WidgetSnapshot? {
        loadLibrary()?.snapshot(for: serverID)
    }
}
