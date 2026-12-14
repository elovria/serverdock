import Foundation
import SwiftData

extension Array {
    /// Downsample a chronological series for display only. Keep both endpoints
    /// and the first low and high in each bucket, in their original order.
    func chartSamples<Value: Comparable>(limit: Int, value: (Element) -> Value) -> [Element] {
        guard limit > 0 else { return [] }
        guard count > limit else { return self }
        let lastIndex = count - 1
        guard limit > 1 else { return [self[lastIndex]] }
        guard limit > 2 else { return [self[0], self[lastIndex]] }

        // A three-point budget fits only the peak between the endpoints.
        let buckets = Swift.max(1, (limit - 2) / 2)
        let width = (count - 2) / buckets
        let remainder = (count - 2) % buckets
        var result = [self[0]]
        result.reserveCapacity(limit)
        var start = 1
        for bucket in 0..<buckets {
            let end = start + width + (bucket < remainder ? 1 : 0)
            var low = start, high = start
            var minimum = value(self[start])
            var maximum = minimum
            for index in (start + 1)..<end {
                let sample = value(self[index])
                if sample < minimum {
                    minimum = sample
                    low = index
                } else if sample > maximum {
                    maximum = sample
                    high = index
                }
            }
            if limit == 3 || low == high {
                result.append(self[high])
            } else {
                result.append(self[Swift.min(low, high)])
                result.append(self[Swift.max(low, high)])
            }
            start = end
        }
        result.append(self[lastIndex])
        return result
    }
}

@Model
public final class MetricRecord {
    @Attribute(.unique) public var id: UUID
    public var serverID: UUID
    public var timestamp: Date
    public var cpuUsage: Double
    public var memoryUsage: Double
    public var swapUsage: Double
    public var diskUsage: Double
    public var networkRX: Double
    public var networkTX: Double
    public var trafficUsed: UInt64
    public var load1: Double
    public var load5: Double
    public var load15: Double

    public init(serverID: UUID, metrics: ServerMetrics, trafficUsed: UInt64 = 0) {
        id = UUID()
        self.serverID = serverID
        timestamp = metrics.timestamp
        cpuUsage = metrics.cpuUsage
        memoryUsage = metrics.memoryPercentage
        swapUsage = metrics.swapPercentage
        diskUsage = metrics.diskPercentage
        networkRX = metrics.networkDownloadRate
        networkTX = metrics.networkUploadRate
        self.trafficUsed = trafficUsed
        load1 = metrics.load1
        load5 = metrics.load5
        load15 = metrics.load15
    }
}

extension Array where Element == MetricRecord {
    /// HistoryStore returns chronological records. Forecasts only need the two
    /// nonzero endpoints, even when the chart displays an entire month.
    var dailyTraffic: [UInt64] {
        guard let first = first(where: { $0.trafficUsed > 0 }),
              let last = last(where: { $0.trafficUsed > 0 }) else { return [] }
        return TrafficForecaster.dailyUsage(samples: [
            (first.timestamp, first.trafficUsed), (last.timestamp, last.trafficUsed)
        ])
    }
}

@MainActor
public final class HistoryStore {
    public let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    public init(inMemory: Bool = false) throws {
        let schema = Schema([MetricRecord.self])
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("BWMonitorHistory", schema: schema, isStoredInMemoryOnly: true)
        } else {
            let url = AppEnvironment.supportDirectory.appendingPathComponent("History.store")
            try Self.moveLegacyStore(to: url)
            configuration = ModelConfiguration("BWMonitorHistory", schema: schema, url: url)
        }
        container = try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Version 1.0 kept its database directly in ~/Library/Application
    /// Support. Move it into the BWMonitor folder.
    private static func moveLegacyStore(to url: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard AppEnvironment.isReleaseIdentity, !fileManager.fileExists(atPath: url.path) else { return }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let legacy = base.appendingPathComponent("BWMonitorHistory.store").path
        guard fileManager.fileExists(atPath: legacy) else { return }
        for suffix in ["", "-wal", "-shm"] where fileManager.fileExists(atPath: legacy + suffix) {
            try fileManager.moveItem(atPath: legacy + suffix, toPath: url.path + suffix)
        }
    }

    @discardableResult
    public func append(serverID: UUID, metrics: ServerMetrics, trafficUsed: UInt64 = 0) throws -> MetricRecord {
        let record = MetricRecord(serverID: serverID, metrics: metrics, trafficUsed: trafficUsed)
        context.insert(record)
        try context.save()
        return record
    }

    public func fetch(serverID: UUID, since date: Date) throws -> [MetricRecord] {
        let predicate = #Predicate<MetricRecord> { record in
            record.serverID == serverID && record.timestamp >= date
        }
        var descriptor = FetchDescriptor(predicate: predicate)
        descriptor.sortBy = [SortDescriptor(\.timestamp)]
        return try context.fetch(descriptor)
    }

    public func prune(olderThan date: Date) throws {
        try context.delete(model: MetricRecord.self, where: #Predicate { $0.timestamp < date })
        try context.save()
    }
}
