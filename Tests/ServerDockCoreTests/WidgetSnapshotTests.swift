import XCTest
@testable import ServerDockCore

final class WidgetSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testLiveSSHMetricsKeepSnapshotOnlineWhenProviderStatusIsUnavailable() {
        let traffic = BandwagonTraffic(
            used: 500,
            limit: 1_000,
            nextReset: .now,
            serverOnline: false
        )

        let snapshot = WidgetSnapshot(server: .demo, metrics: .demo, traffic: traffic)

        XCTAssertTrue(snapshot.isOnline)
    }

    func testLegacySnapshotDecodesWithoutNewFields() throws {
        let data = Data("""
        {"serverName":"Legacy","isOnline":true,"cpuUsage":0.1,
        "memoryUsage":0.2,"diskUsage":0.3,"trafficUsed":100,"trafficLimit":1000,
        "downloadRate":1,"uploadRate":2,"updatedAt":1000}
        """.utf8)
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: data)

        XCTAssertNil(snapshot.serverID)
        XCTAssertNil(snapshot.metricsAvailable)
        XCTAssertNil(snapshot.trafficAvailable)
        XCTAssertNil(snapshot.monitoringState)
        XCTAssertTrue(snapshot.hasMetrics)
        XCTAssertTrue(snapshot.hasTrafficData)
        XCTAssertEqual(snapshot.status(at: snapshot.updatedAt), .online)
        XCTAssertEqual(snapshot.status(at: snapshot.updatedAt.addingTimeInterval(301)), .stale)
    }

    func testKnownZeroTrafficIsDifferentFromMissingTraffic() {
        let empty = WidgetSnapshot(server: .demo, metrics: nil, traffic: nil)
        let zero = WidgetSnapshot(server: .demo, metrics: nil, traffic: traffic(used: 0))

        XCTAssertFalse(empty.hasTrafficData)
        XCTAssertFalse(empty.hasMetrics)
        XCTAssertEqual(empty.status(at: now), .waiting)
        XCTAssertTrue(zero.hasTrafficData)
        XCTAssertEqual(zero.trafficUsed, 0)
        XCTAssertEqual(zero.status(at: now), .online)
    }

    func testKnownZeroMetricsRemainAvailable() {
        var metrics = ServerMetrics.demo
        metrics.timestamp = now
        metrics.cpuUsage = 0
        metrics.memoryUsed = 0
        metrics.diskUsed = 0
        metrics.networkDownloadRate = 0
        metrics.networkUploadRate = 0
        let snapshot = WidgetSnapshot(server: .demo, metrics: metrics, traffic: nil)

        XCTAssertTrue(snapshot.hasMetrics)
        XCTAssertTrue(snapshot.metricsAreFresh(at: now))
        XCTAssertFalse(snapshot.hasTrafficData)
        XCTAssertEqual(snapshot.status(at: now), .online)
    }

    func testTrafficWithoutQuotaIsAvailableButHasNoPercentageDenominator() {
        let aws = AWSMonthlyTraffic(inbound: 0, outbound: 0, limit: nil, quotaSource: .unknown,
                                    periodStart: now, nextReset: now.addingTimeInterval(86_400),
                                    latestDataPoint: now, lastUpdated: now)
        let snapshot = WidgetSnapshot(server: .demo, metrics: nil, traffic: nil, awsTraffic: aws)

        XCTAssertTrue(snapshot.hasTrafficData)
        XCTAssertEqual(snapshot.trafficUsed, 0)
        XCTAssertEqual(snapshot.trafficLimit, 0)
        XCTAssertEqual(snapshot.trafficUpdatedAt, now)
    }

    func testRecentBillingRefreshCannotKeepStaleMetricsOnline() {
        var metrics = ServerMetrics.demo
        metrics.timestamp = now.addingTimeInterval(-301)
        let snapshot = WidgetSnapshot(server: .demo, metrics: metrics, traffic: traffic())

        XCTAssertEqual(snapshot.updatedAt, now)
        XCTAssertEqual(snapshot.metricsUpdatedAt, metrics.timestamp)
        XCTAssertFalse(snapshot.metricsAreFresh(at: now))
        XCTAssertTrue(snapshot.trafficAreFresh(at: now))
        XCTAssertEqual(snapshot.status(at: now), .stale)
    }

    func testRecentMetricsCannotKeepStaleBillingDataFresh() {
        var metrics = ServerMetrics.demo
        metrics.timestamp = now
        let snapshot = WidgetSnapshot(server: .demo, metrics: metrics,
                                      traffic: traffic(updatedAt: now.addingTimeInterval(-901)))

        XCTAssertTrue(snapshot.metricsAreFresh(at: now))
        XCTAssertFalse(snapshot.trafficAreFresh(at: now))
        XCTAssertEqual(snapshot.status(at: now), .online)
    }

    func testFreshnessBoundariesAndActualSourceTimestamp() {
        var metrics = ServerMetrics.demo
        metrics.timestamp = now
        let snapshot = WidgetSnapshot(server: .demo, metrics: metrics, traffic: traffic())

        XCTAssertEqual(snapshot.updatedAt, now)
        XCTAssertTrue(snapshot.metricsAreFresh(at: now.addingTimeInterval(300)))
        XCTAssertFalse(snapshot.metricsAreFresh(at: now.addingTimeInterval(301)))
        XCTAssertTrue(snapshot.trafficAreFresh(at: now.addingTimeInterval(900)))
        XCTAssertFalse(snapshot.trafficAreFresh(at: now.addingTimeInterval(901)))
        XCTAssertEqual(WidgetSnapshot(server: .demo, metrics: nil, traffic: nil).updatedAt, .distantPast)
    }

    func testBillingOnlyStatusExpiresWithoutMetrics() {
        let snapshot = WidgetSnapshot(server: .demo, metrics: nil, traffic: traffic())

        XCTAssertFalse(snapshot.metricsAreFresh(at: now))
        XCTAssertEqual(snapshot.status(at: now.addingTimeInterval(300)), .online)
        XCTAssertEqual(snapshot.status(at: now.addingTimeInterval(301)), .stale)
        XCTAssertTrue(snapshot.trafficAreFresh(at: now.addingTimeInterval(301)))
    }

    func testExplicitOfflineUsesFreshSourceData() {
        let snapshot = WidgetSnapshot(server: .demo, metrics: nil, traffic: traffic(), isOnline: false)

        XCTAssertEqual(snapshot.status(at: now), .offline)
        XCTAssertEqual(snapshot.status(at: now.addingTimeInterval(301)), .stale)
    }

    func testPausedAndAttentionTakePriorityOverNoDataOrStaleness() {
        let paused = WidgetSnapshot(server: .demo, metrics: nil, traffic: nil, monitoringState: .paused)
        let attention = WidgetSnapshot(server: .demo, metrics: nil,
                                       traffic: traffic(updatedAt: now.addingTimeInterval(-3_600)),
                                       monitoringState: .needsAttention)

        XCTAssertEqual(paused.status(at: now), .paused)
        XCTAssertEqual(attention.status(at: now), .needsAttention)
    }

    func testLibraryFollowsSelectedServerOrExplicitConfiguration() {
        let first = WidgetSnapshot(server: .demo, metrics: nil, traffic: traffic())
        let secondServer = Server(name: "Second", host: "192.0.2.2")
        let second = WidgetSnapshot(server: secondServer, metrics: nil, traffic: nil)
        let library = WidgetSnapshotLibrary(snapshots: [first, second], selectedServerID: secondServer.id)

        XCTAssertEqual(library.snapshot(), second)
        XCTAssertEqual(library.snapshot(for: first.serverID), first)
        XCTAssertNil(library.snapshot(for: UUID()))
    }

    func testRemovedConfiguredServerDoesNotFallBackToAnotherServer() {
        let snapshot = WidgetSnapshot(server: .demo, metrics: nil, traffic: traffic())
        let removedID = UUID()
        let library = WidgetSnapshotLibrary(snapshots: [snapshot], selectedServerID: removedID)

        XCTAssertNil(library.snapshot())
        XCTAssertNil(library.snapshot(for: removedID))
        XCTAssertEqual(library.snapshot(for: snapshot.serverID), snapshot)
        XCTAssertNil(WidgetSnapshotLibrary(snapshots: []).snapshot())
    }

    func testOnlyLoneLegacySnapshotCanLoadWithoutSelection() {
        var legacy = WidgetSnapshot(server: .demo, metrics: nil, traffic: traffic())
        legacy.serverID = nil

        XCTAssertEqual(WidgetSnapshotLibrary(snapshots: [legacy]).snapshot(), legacy)
        XCTAssertNil(WidgetSnapshotLibrary(snapshots: [legacy]).snapshot(for: UUID()))
        XCTAssertNil(WidgetSnapshotLibrary(snapshots: [legacy, legacy]).snapshot())
        XCTAssertNil(WidgetSnapshotLibrary(snapshots: [WidgetSnapshot(server: .demo, metrics: nil, traffic: nil)]).snapshot())
    }

    func testLibraryRoundTripContainsOnlyWidgetData() throws {
        var server = Server.demo
        server.privateKeyPath = "/sensitive/private-key"
        server.host = "private.example.invalid"
        let snapshot = WidgetSnapshot(server: server, metrics: nil, traffic: traffic(), monitoringState: .paused)
        let library = WidgetSnapshotLibrary(snapshots: [snapshot], selectedServerID: server.id)
        let data = try JSONEncoder().encode(library)
        let decoded = try JSONDecoder().decode(WidgetSnapshotLibrary.self, from: data)

        XCTAssertEqual(decoded, library)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(server.host))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(server.privateKeyPath))
    }

    private func traffic(used: UInt64 = 500, updatedAt: Date? = nil) -> BandwagonTraffic {
        BandwagonTraffic(used: used, limit: 1_000, nextReset: now.addingTimeInterval(86_400),
                         serverOnline: true, lastUpdated: updatedAt ?? now)
    }
}
