import Foundation
import Testing
@testable import ServerDockCore

@Suite("Widget publication scheduling")
struct WidgetPublicationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Two-second measurements publish once per minute")
    func throttlesMetrics() {
        var schedule = WidgetPublicationSchedule()
        let initial = library(at: now)
        #expect(schedule.shouldPublish(initial, at: now))
        schedule.recordPublication(initial, at: now)
        for second in stride(from: 2, to: 60, by: 2) {
            let time = now.addingTimeInterval(Double(second))
            #expect(!schedule.shouldPublish(library(at: time), at: time))
        }
        let minute = now.addingTimeInterval(60)
        #expect(schedule.shouldPublish(library(at: minute), at: minute))
    }

    @Test("Selection, removal and lifecycle changes publish immediately")
    func immediateChanges() {
        var schedule = WidgetPublicationSchedule()
        let initial = library(at: now)
        schedule.recordPublication(initial, at: now)
        var changed = initial
        changed.selectedServerID = UUID()
        #expect(schedule.shouldPublish(changed, at: now))
        #expect(schedule.shouldPublish(WidgetSnapshotLibrary(snapshots: []), at: now))
        changed = initial
        changed.snapshots[0].monitoringState = .paused
        #expect(schedule.shouldPublish(changed, at: now))
        changed.snapshots[0].monitoringState = .needsAttention
        #expect(schedule.shouldPublish(changed, at: now))
        changed = initial
        changed.snapshots[0].isOnline = false
        #expect(schedule.shouldPublish(changed, at: now))
        changed = initial
        changed.snapshots[0].serverName = "Renamed"
        #expect(schedule.shouldPublish(changed, at: now))
    }

    @Test("Traffic arriving and expiring is not hidden by the metrics throttle")
    func trafficAvailabilityAndExpiry() {
        var schedule = WidgetPublicationSchedule()
        let initial = library(at: now)
        schedule.recordPublication(initial, at: now)
        var changed = initial
        changed.snapshots[0].trafficAvailable = true
        changed.snapshots[0].trafficUpdatedAt = now.addingTimeInterval(-899)
        #expect(schedule.shouldPublish(changed, at: now))
        schedule.recordPublication(changed, at: now)
        #expect(schedule.shouldPublish(changed, at: now.addingTimeInterval(2)))
    }

    @Test("Failed writes do not advance publication state")
    func failedWriteAndForce() {
        var schedule = WidgetPublicationSchedule()
        let initial = library(at: now)
        #expect(schedule.shouldPublish(initial, at: now))
        #expect(schedule.shouldPublish(initial, at: now.addingTimeInterval(1)))
        schedule.recordPublication(initial, at: now)
        #expect(!schedule.shouldPublish(initial, at: now.addingTimeInterval(1)))
        #expect(schedule.shouldPublish(initial, at: now.addingTimeInterval(1), force: true))
        #expect(schedule.shouldPublish(initial, at: now.addingTimeInterval(-1)))
    }

    private func library(at time: Date) -> WidgetSnapshotLibrary {
        var metrics = ServerMetrics.demo
        metrics.timestamp = time
        metrics.cpuUsage = Double(time.timeIntervalSince(now)) / 100
        let snapshot = WidgetSnapshot(server: .demo, metrics: metrics, traffic: nil)
        return WidgetSnapshotLibrary(snapshots: [snapshot], selectedServerID: Server.demo.id)
    }
}
