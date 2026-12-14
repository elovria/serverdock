import Foundation
import Testing
@testable import ServerDockCore

@Suite("Chart sampling")
struct HistorySamplingTests {
    @Test("Small budgets retain the latest point, then endpoints, then the peak")
    func smallBudgets() {
        let data = [1, 5, 7, 2]
        #expect([Int]().chartSamples(limit: 4, value: { $0 }).isEmpty)
        #expect(data.chartSamples(limit: -1, value: { $0 }).isEmpty)
        #expect(data.chartSamples(limit: 0, value: { $0 }).isEmpty)
        #expect(data.chartSamples(limit: 1, value: { $0 }) == [2])
        #expect(data.chartSamples(limit: 2, value: { $0 }) == [1, 2])
        #expect(data.chartSamples(limit: 3, value: { $0 }) == [1, 7, 2])
        #expect(data.chartSamples(limit: data.count, value: { $0 }) == data)
    }

    @Test("Uneven buckets keep both extrema in time order and pick the first tie")
    func orderedExtrema() {
        let data = [0, 9, 9, 3, 1, 2, -1, 4, 5, 8, 0]
        let indices = Array(data.indices)
        #expect(indices.chartSamples(limit: 6, value: { data[$0] }) == [0, 1, 4, 6, 9, 10])
        #expect(indices.chartSamples(limit: 7, value: { _ in 1 }) == [0, 1, 6, 10])
    }

    @Test("Long histories keep narrow spikes, never repeat a record and respect the budget")
    func longHistory() {
        let indices = Array(0..<43_200)
        let samples = indices.chartSamples(limit: 480) { $0 == 22_002 ? 1.0 : 0.0 }
        #expect(samples.count <= 480)
        #expect(samples.first == indices.first)
        #expect(samples.last == indices.last)
        #expect(samples.contains(22_002))
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test("Forecasts use the first and last nonzero readings of the full series")
    func trafficEndpoints() {
        let samples = [0, 100, 110, 200, 0].enumerated().map { index, reading in
            var metrics = ServerMetrics.demo
            metrics.timestamp = Date(timeIntervalSince1970: Double(index) * 43_200)
            return MetricRecord(serverID: Server.demo.id, metrics: metrics, trafficUsed: UInt64(reading))
        }
        #expect(samples.dailyTraffic == [100])
        #expect(samples.dailyTraffic == TrafficForecaster.dailyUsage(samples: samples.map { ($0.timestamp, $0.trafficUsed) }))
        #expect(Array(samples.prefix(2)).dailyTraffic.isEmpty)
        #expect([MetricRecord]().dailyTraffic.isEmpty)
    }
}
