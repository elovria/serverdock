import Foundation
import Testing
@testable import ServerDockCore

@Suite("Shared monitoring refreshes", .timeLimit(.minutes(1)))
struct MonitoringServiceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Overlapping refreshes share their baseline and current sample")
    func overlappingRefreshes() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let first = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        let second = Task { try await service.refresh(server: .demo) }
        // Release the sample only once both callers are registered.
        await waitForCallers(2, in: service)
        await source.succeed(1, with: sample(100))
        await source.waitForRequests(2)
        await source.succeed(2, with: sample(102))
        let a = try await first.value
        let b = try await second.value
        #expect(a.metrics == b.metrics)
        #expect(a.metrics.networkDownloadRate == 1_000)
        #expect(await source.requestCount == 2)

        let next = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(3)
        await source.succeed(3, with: sample(104))
        #expect(try await next.value.metrics.networkDownloadRate == 1_000)
        #expect(await source.requestCount == 3)
    }

    @Test("Cancelling one waiter preserves the shared request for another")
    func cancelledWaiter() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let first = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        let second = Task { try await service.refresh(server: .demo) }
        await waitForCallers(2, in: service)
        first.cancel()
        await expectCancellation(first)
        await source.succeed(1, with: sample(100))
        await source.waitForRequests(2)
        await source.succeed(2, with: sample(102))
        #expect(try await second.value.metrics.networkDownloadRate == 1_000)
        #expect(await source.requestCount == 2)
    }

    @Test("Cancelling the last waiter stops sampling without waiting for SSH")
    func cancelledLastWaiter() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let cancelled = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        cancelled.cancel()
        await expectCancellation(cancelled)

        let next = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(2)
        // Simulate an SSH implementation that returns despite cancellation.
        await source.succeed(1, with: sample(5_000))
        await source.succeed(2, with: sample(100))
        await source.waitForRequests(3)
        await source.succeed(3, with: sample(102))
        #expect(try await next.value.metrics.networkDownloadRate == 1_000)
        #expect(await source.requestCount == 3)
    }

    @Test("Reset rejects old work and requires a fresh baseline")
    func resetDuringRefresh() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let old = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        await service.reset(serverID: Server.demo.id)
        await expectCancellation(old)
        let replacement = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(2)
        await source.succeed(1, with: sample(5_000))
        await source.succeed(2, with: sample(100))
        await source.waitForRequests(3)
        await source.succeed(3, with: sample(102))
        #expect(try await replacement.value.metrics.networkDownloadRate == 1_000)
        #expect(await source.requestCount == 3)
    }

    @Test("An edited SSH endpoint cannot join or reuse the old endpoint")
    func endpointChange() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let old = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        var edited = Server.demo
        edited.host = "192.0.2.20"
        let newServer = edited
        let replacement = Task { try await service.refresh(server: newServer) }
        await source.waitForRequests(2)
        await expectCancellation(old)
        #expect(await source.server(for: 2)?.host == newServer.host)
        await source.succeed(1, with: sample(5_000))
        await source.succeed(2, with: sample(100))
        await source.waitForRequests(3)
        await source.succeed(3, with: sample(102))
        #expect(try await replacement.value.metrics.networkDownloadRate == 1_000)
    }

    @Test("A failed shared refresh can be retried")
    func sharedFailure() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let first = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        await source.fail(1)
        await #expect(throws: SampleFailure.self) { _ = try await first.value }
        let retry = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(2)
        await source.succeed(2, with: sample(100))
        await source.waitForRequests(3)
        await source.succeed(3, with: sample(102))
        #expect(try await retry.value.metrics.networkDownloadRate == 1_000)
    }

    @Test("Different servers collect independently")
    func independentServers() async throws {
        let source = ControlledSamples()
        let service = service(source)
        let first = Task { try await service.refresh(server: .demo) }
        await source.waitForRequests(1)
        let other = Server(name: "Other", host: "192.0.2.30")
        let second = Task { try await service.refresh(server: other) }
        await source.waitForRequests(2)
        #expect(await source.server(for: 1)?.id != source.server(for: 2)?.id)
        await source.succeed(2, with: sample(200))
        await source.waitForRequests(3)
        await source.succeed(3, with: sample(202))
        #expect(try await second.value.metrics.networkDownloadRate == 1_000)
        await source.succeed(1, with: sample(100))
        await source.waitForRequests(4)
        await source.succeed(4, with: sample(102))
        #expect(try await first.value.metrics.networkDownloadRate == 1_000)
    }

    private func service(_ source: ControlledSamples) -> MonitoringService {
        MonitoringService(sample: { try await source.next($0) }, waitForBaseline: {}, now: { now })
    }

    private func expectCancellation<T: Sendable>(_ task: Task<T, Error>) async {
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    private func waitForCallers(_ count: Int, in service: MonitoringService) async {
        while await service.pendingCallerCount(for: Server.demo.id) < count {
            await Task.yield()
        }
    }

    private func sample(_ uptime: Double) -> LinuxSample {
        LinuxSample(timestamp: now, cpu: CPUCounters(user: UInt64(uptime), nice: 0, system: 0,
                                                   idle: UInt64(uptime), ioWait: 0, irq: 0, softIRQ: 0, steal: 0),
                    cpuCores: 2, memoryTotal: 1_000, memoryAvailable: 500, memoryCache: 0, memoryBuffers: 0,
                    swapTotal: 0, swapFree: 0, diskTotal: 1_000, diskUsed: 200, networkInterface: "eth0",
                    networkReceived: UInt64(uptime * 1_000), networkSent: UInt64(uptime * 100),
                    load1: 0, load5: 0, load15: 0, uptime: uptime, operatingSystem: "Linux fixture")
    }
}

private struct SampleFailure: Error {}

/// Samples remain suspended until explicitly released, including after cancellation.
private actor ControlledSamples {
    private var requests: [Server] = []
    private var pending: [Int: CheckedContinuation<LinuxSample, Error>] = [:]
    private var observers: [(Int, CheckedContinuation<Void, Never>)] = []
    var requestCount: Int { requests.count }

    func next(_ server: Server) async throws -> LinuxSample {
        requests.append(server)
        let number = requests.count
        return try await withCheckedThrowingContinuation { continuation in
            pending[number] = continuation
            let ready = observers.filter { $0.0 <= number }
            observers.removeAll { $0.0 <= number }
            ready.forEach { $0.1.resume() }
        }
    }

    func waitForRequests(_ count: Int) async {
        guard requests.count < count else { return }
        await withCheckedContinuation { observers.append((count, $0)) }
    }

    func server(for number: Int) -> Server? {
        requests.indices.contains(number - 1) ? requests[number - 1] : nil
    }

    func succeed(_ number: Int, with sample: LinuxSample) {
        pending.removeValue(forKey: number)?.resume(returning: sample)
    }

    func fail(_ number: Int) {
        pending.removeValue(forKey: number)?.resume(throwing: SampleFailure())
    }
}
