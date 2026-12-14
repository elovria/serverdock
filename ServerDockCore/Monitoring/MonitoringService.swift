import Foundation

/// Leaving a view or stopping a refresh is not a connection failure.
public enum OperationCancellation {
    public static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let error = error as NSError
        return error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
    }
}

public actor MonitoringService {
    private typealias Measurement = (metrics: ServerMetrics, operatingSystem: String)
    private typealias SamplePair = (current: LinuxSample, previous: LinuxSample?)

    /// Presentation and billing edits do not change the SSH counter source.
    private struct Endpoint: Equatable {
        let host: String
        let port: Int
        let username: String
        let authentication: SSHAuthentication
        let privateKeyPath: String

        init(_ server: Server) {
            host = server.host
            port = server.port
            username = server.username
            authentication = server.authentication
            privateKeyPath = server.privateKeyPath
        }
    }

    private struct CachedSample {
        let endpoint: Endpoint
        let sample: LinuxSample
    }

    private struct Refresh {
        let id: UUID
        let endpoint: Endpoint
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<Measurement, Error>]
    }

    private let sample: @Sendable (Server) async throws -> LinuxSample
    private let waitForBaseline: @Sendable () async throws -> Void
    private let now: @Sendable () -> Date
    private var previousSamples: [UUID: CachedSample] = [:]
    private var refreshes: [UUID: Refresh] = [:]

    public init(ssh: SSHManager) {
        sample = { server in
            let output = try await ssh.execute(LinuxMetricsParser.command, on: server)
            return try LinuxMetricsParser.parse(output)
        }
        waitForBaseline = { try await Task.sleep(for: .seconds(1)) }
        now = { .now }
    }

    init(
        sample: @escaping @Sendable (Server) async throws -> LinuxSample,
        waitForBaseline: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(1)) },
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.sample = sample
        self.waitForBaseline = waitForBaseline
        self.now = now
    }

    public func refresh(server: Server) async throws -> (metrics: ServerMetrics, operatingSystem: String) {
        try Task.checkCancellation()
        let waiterID = UUID()
        let result: Measurement = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Measurement, Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                enqueue(server: server, waiterID: waiterID, continuation: continuation)
            }
        } onCancel: {
            Task { await self.cancelWaiter(serverID: server.id, waiterID: waiterID) }
        }
        try Task.checkCancellation()
        return result
    }

    /// Number of callers currently sharing a server's sampling operation.
    func pendingCallerCount(for serverID: UUID) -> Int {
        refreshes[serverID]?.waiters.count ?? 0
    }

    /// Invalidate both the counters and any work that could restore them.
    public func reset(serverID: UUID) {
        previousSamples[serverID] = nil
        guard let refresh = refreshes.removeValue(forKey: serverID) else { return }
        refresh.task.cancel()
        for waiter in refresh.waiters.values {
            waiter.resume(throwing: CancellationError())
        }
    }

    private func enqueue(
        server: Server,
        waiterID: UUID,
        continuation: CheckedContinuation<Measurement, Error>
    ) {
        let endpoint = Endpoint(server)
        if let refresh = refreshes[server.id], refresh.endpoint != endpoint {
            reset(serverID: server.id)
        }
        if refreshes[server.id] != nil {
            refreshes[server.id]?.waiters[waiterID] = continuation
            return
        }

        let cached = previousSamples[server.id]
        let previous = cached?.endpoint == endpoint ? cached?.sample : nil
        let needsBaseline = previous.map { now().timeIntervalSince($0.timestamp) > 300 } ?? true
        let requestID = UUID()
        let task = Task { [sample, waitForBaseline] in
            do {
                var baseline = previous
                if needsBaseline {
                    baseline = try await sample(server)
                    try Task.checkCancellation()
                    try await waitForBaseline()
                }
                try Task.checkCancellation()
                let current = try await sample(server)
                try Task.checkCancellation()
                complete(serverID: server.id, requestID: requestID, result: .success((current, baseline)))
            } catch {
                complete(serverID: server.id, requestID: requestID, result: .failure(error))
            }
        }
        refreshes[server.id] = Refresh(
            id: requestID, endpoint: endpoint, task: task, waiters: [waiterID: continuation]
        )
    }

    private func cancelWaiter(serverID: UUID, waiterID: UUID) {
        guard let waiter = refreshes[serverID]?.waiters.removeValue(forKey: waiterID) else { return }
        waiter.resume(throwing: CancellationError())
        if refreshes[serverID]?.waiters.isEmpty == true {
            // One cancelled view must not cancel another caller's sample.
            refreshes.removeValue(forKey: serverID)?.task.cancel()
        }
    }

    private func complete(serverID: UUID, requestID: UUID, result: Result<SamplePair, Error>) {
        // A cancelled or replaced request must never clear or populate a newer one.
        guard let refresh = refreshes[serverID], refresh.id == requestID else { return }
        refreshes[serverID] = nil
        let measurement = result.map { pair in
            previousSamples[serverID] = CachedSample(endpoint: refresh.endpoint, sample: pair.current)
            return (metrics: LinuxMetricsParser.metrics(current: pair.current, previous: pair.previous),
                    operatingSystem: pair.current.operatingSystem)
        }
        for waiter in refresh.waiters.values {
            waiter.resume(with: measurement)
        }
    }
}
