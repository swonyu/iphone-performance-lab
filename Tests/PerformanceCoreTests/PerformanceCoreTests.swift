import XCTest
@testable import PerformanceCore

final class PerformanceCoreTests: XCTestCase {
    private func reading(
        _ uptime: Double, _ level: Double, unplugged: Bool = true, thermal: ThermalLevel = .nominal
    ) -> BatteryReading {
        BatteryReading(uptime: uptime, level: level, unplugged: unplugged, thermal: thermal)
    }

    func testSampleClockIsRelativeAndMonotonic() {
        let start = SampleClock.seconds
        XCTAssertTrue(start.isFinite)
        XCTAssertGreaterThanOrEqual(start, 0)
        XCTAssertGreaterThanOrEqual(SampleClock.seconds, start)
    }

    func testNoRateForShortOrFlatIntervals() throws {
        var sample = try BatteryObservation(start: reading(30, 0.80))
        sample.record(reading(600, 0.79))
        XCTAssertNil(sample.estimatedPointsPerHour)
        sample.record(reading(630, 0.78))
        XCTAssertEqual(try XCTUnwrap(sample.estimatedPointsPerHour), 12, accuracy: 0.001)
        XCTAssertEqual(sample.percentagePointsLost, 2, accuracy: 0.001)
        var flat = try BatteryObservation(start: reading(0, 0.6))
        flat.record(reading(1200, 0.6))
        XCTAssertNil(flat.estimatedPointsPerHour)
    }

    func testUnusableSampleEndsObservationWithoutChangingMeasuredInterval() throws {
        let cases: [(BatteryReading, ObservationStop)] = [
            (reading(610, -1), .unavailable), (reading(610, .nan), .unavailable),
            (reading(610, 1.1), .unavailable), (reading(610, 0.5, unplugged: false), .connected),
            (reading(610, 0.20), .lowBattery), (reading(610, 0.6, thermal: .serious), .heat),
            (reading(610, 0.6, thermal: .critical), .heat), (reading(610, 0.6, thermal: .unknown), .heat),
            (reading(0, 0.6), .clockChanged), (reading(.infinity, 0.6), .clockChanged),
            (reading(610, 0.95), .levelIncreased), (reading(4000, 0.6), .expired)
        ]
        for (bad, reason) in cases {
            var observation = try BatteryObservation(start: reading(0, 0.8))
            observation.record(bad)
            observation.record(reading(800, 0.7))
            observation.finish()
            XCTAssertEqual(observation.stopReason, reason)
            XCTAssertEqual(observation.count, 1)
            XCTAssertEqual(observation.elapsed, 0)
        }
    }

    func testDeviceFloatAtTwentyPercentCannotStartOrExtendAnObservation() throws {
        let limit: Float = 0.20
        let low = reading(15, Double(limit))
        XCTAssertThrowsError(try BatteryObservation(start: low)) {
            XCTAssertEqual($0 as? ObservationStop, .lowBattery)
        }
        var sample = try BatteryObservation(start: reading(0, Double(limit.nextUp)))
        sample.record(low)
        XCTAssertEqual(sample.stopReason, .lowBattery)
        XCTAssertEqual(sample.count, 1)
    }

    func testRejectsUnknownBatteryAndEndsAtLimit() throws {
        XCTAssertThrowsError(try BatteryObservation(start: reading(0, -1)))
        var observation = try BatteryObservation(start: reading(10, 0.9))
        observation.record(reading(3610, 0.85))
        XCTAssertEqual(observation.stopReason, .expired)
        XCTAssertEqual(observation.elapsed, 3600)
    }

    func testMissingGPUTimestampsNeverUseWallTimeAsGPUSpeed() {
        for pair in [(0.0, 0.0), (0, 1), (4, 3), (1, .infinity), (Double.nan, 2)] {
            let timing = DispatchTiming(submitted: 1, completed: 1.25, gpuStart: pair.0, gpuEnd: pair.1)
            XCTAssertEqual(timing.wallSeconds, 0.25)
            XCTAssertNil(timing.gpuSeconds)
            XCTAssertNil(timing.logicalCopyGBPerSecond(elements: 128))
        }
    }

    func testCopyCountsReadAndWriteOnce() throws {
        let timing = DispatchTiming(submitted: 10, completed: 10.2, gpuStart: 10, gpuEnd: 10.125)
        XCTAssertEqual(try XCTUnwrap(timing.logicalCopyGBPerSecond(elements: 1_000_000)), 0.064, accuracy: 0.000001)
        XCTAssertNil(timing.logicalCopyGBPerSecond(elements: -1))
        XCTAssertNil(timing.logicalCopyGBPerSecond(elements: Int.max))
    }

    func testPartialGroupsAndBadGeometry() throws {
        XCTAssertEqual(try ProbeWorkload.roundedThreadgroups(items: 65_539, lanes: 64), 1025)
        XCTAssertEqual(try ProbeWorkload.roundedThreadgroups(items: 64, lanes: 64), 1)
        XCTAssertThrowsError(try ProbeWorkload.roundedThreadgroups(items: 1, lanes: 0))
        XCTAssertThrowsError(try ProbeWorkload.roundedThreadgroups(items: Int.max, lanes: 32))
        XCTAssertThrowsError(try ProbeWorkload.validateCounts([64, 0, 64, 64], groups: 4, lanes: 64))
        XCTAssertThrowsError(try ProbeWorkload.validateCounts([64], groups: 4, lanes: 64))
        XCTAssertNoThrow(try ProbeWorkload.validateCounts([64, 64, 64, 64], groups: 4, lanes: 64))
    }

    func testRejectsNaNAndUnwrittenResults() {
        for values: [Float] in [[.nan], [2], []] {
            XCTAssertThrowsError(try values.withUnsafeBufferPointer {
                try ProbeWorkload.validateFloats($0, expected: [1], tolerance: 0.001)
            })
        }
    }
}
