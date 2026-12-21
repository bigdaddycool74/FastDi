import Foundation
import XCTest
@testable import FastDi

final class WeightTrendAnalyticsTests: XCTestCase {
    private func makeRecords(_ entries: [(daysAgo: Double, kg: Double)], referenceDate: Date) -> [WeightRecord] {
        entries
            .map { WeightRecord(date: referenceDate.addingTimeInterval(-$0.daysAgo * 86_400.0), weightKg: $0.kg) }
            .sorted { $0.date > $1.date }
    }

    // MARK: - Unit Conversion & Formatting

    func testWeightUnitRoundTripAndFormatting() {
        let kgValue = 72.5
        let lbsValue = WeightUnit.lbs.fromKilograms(kgValue)
        XCTAssertEqual(lbsValue, 159.835, accuracy: 0.01)
        XCTAssertEqual(WeightUnit.lbs.toKilograms(lbsValue), kgValue, accuracy: 0.0001)

        let record = WeightRecord(date: .now, weightKg: kgValue)
        XCTAssertEqual(record.formattedWeight(in: .kg), "72.5 kg")
        XCTAssertEqual(record.formattedWeight(in: .lbs), "159.8 lbs")
    }

    func testSignedDeltaFormattingAndDirection() {
        XCTAssertEqual(WeightTrendAnalytics.formatSignedDelta(nil, unit: .kg), "—")
        XCTAssertEqual(WeightTrendAnalytics.formatSignedDelta(0.02, unit: .kg), "0.0 kg")
        XCTAssertEqual(WeightTrendAnalytics.formatSignedDelta(-0.04, unit: .lbs), "0.0 lbs")
        XCTAssertEqual(WeightTrendAnalytics.formatSignedDelta(-1.2, unit: .kg), "−1.2 kg")
        XCTAssertEqual(WeightTrendAnalytics.formatSignedDelta(0.6, unit: .lbs), "+0.6 lbs")

        XCTAssertEqual(WeightTrendAnalytics.direction(for: nil), .unavailable)
        XCTAssertEqual(WeightTrendAnalytics.direction(for: 0.01), .flat)
        XCTAssertEqual(WeightTrendAnalytics.direction(for: -0.2), .down)
        XCTAssertEqual(WeightTrendAnalytics.direction(for: 0.2), .up)

        XCTAssertTrue(WeightTrendAnalytics.isMovingTowardGoal(delta: -0.5, currentKg: 75, goalKg: 70))
        XCTAssertFalse(WeightTrendAnalytics.isMovingTowardGoal(delta: 0.5, currentKg: 75, goalKg: 70))
        XCTAssertTrue(WeightTrendAnalytics.isMovingTowardGoal(delta: 0.5, currentKg: 65, goalKg: 70))
        XCTAssertFalse(WeightTrendAnalytics.isMovingTowardGoal(delta: 0.02, currentKg: 75, goalKg: 70))
    }

    // MARK: - Zero & Single Record Edge Cases

    func testZeroAndSingleRecordEdgeCases() {
        let ref = Date(timeIntervalSince1970: 1_800_000_000)

        // Zero records
        XCTAssertTrue(WeightTrendAnalytics.rollingAverageSeries(recordsNewestFirst: [], periodLookbackDays: 30, unit: .kg, referenceDate: ref).isEmpty)
        let emptyDelta = WeightTrendAnalytics.deltaSummary(recordsNewestFirst: [], unit: .kg)
        XCTAssertEqual(emptyDelta.entryCount, 0)
        XCTAssertNil(emptyDelta.sincePrevious)
        XCTAssertNil(emptyDelta.last7Days)
        XCTAssertNil(emptyDelta.sinceFirst)
        XCTAssertNil(WeightTrendAnalytics.historicalWeight(recordsNewestFirst: [], daysAgo: 7, in: .kg, referenceDate: ref))
        XCTAssertNil(WeightTrendAnalytics.thirtyDayWeeklyRate(recordsNewestFirst: [], in: .kg, referenceDate: ref))

        let emptyDomain = WeightTrendAnalytics.goalAnchoredYDomain(for: [], goalValue: 70, unit: .kg)
        XCTAssertLessThan(emptyDomain.lowerBound, 70)
        XCTAssertGreaterThan(emptyDomain.upperBound, 70)

        // Single record
        let single = makeRecords([(0, 74.0)], referenceDate: ref)
        let singleSeries = WeightTrendAnalytics.rollingAverageSeries(recordsNewestFirst: single, periodLookbackDays: 7, unit: .kg, referenceDate: ref)
        XCTAssertEqual(singleSeries.count, 1)
        XCTAssertEqual(singleSeries[0].rawWeight, 74.0, accuracy: 0.001)
        XCTAssertEqual(singleSeries[0].rollingAverage, 74.0, accuracy: 0.001)
        XCTAssertEqual(singleSeries[0].windowSampleCount, 1)

        let singleDelta = WeightTrendAnalytics.deltaSummary(recordsNewestFirst: single, unit: .kg)
        XCTAssertEqual(singleDelta.entryCount, 1)
        XCTAssertNil(singleDelta.sincePrevious)
        XCTAssertNil(singleDelta.last7Days)
        XCTAssertNil(singleDelta.sinceFirst)
        XCTAssertNil(WeightTrendAnalytics.thirtyDayWeeklyRate(recordsNewestFirst: single, in: .kg, referenceDate: ref))
    }

    // MARK: - 7-Day Rolling Average & Deltas

    func testSevenDayRollingAveragePreservesLeftEdgeWhenSliced() {
        let ref = Date(timeIntervalSince1970: 1_800_000_000)
        let records = makeRecords([
            (10, 80.0),
            (6, 78.0),
            (3, 76.0),
            (0, 74.0)
        ], referenceDate: ref)

        // Slice to 7D: excludes day 10 from output points,
        // but day 6 is within 7 days of day 10 so its rolling average includes 80.0 and 78.0 -> 79.0.
        let series7d = WeightTrendAnalytics.rollingAverageSeries(
            recordsNewestFirst: records,
            windowDays: 7,
            periodLookbackDays: 7,
            unit: .kg,
            referenceDate: ref
        )
        XCTAssertEqual(series7d.count, 3)
        XCTAssertEqual(series7d[0].rawWeight, 78.0, accuracy: 0.001)
        XCTAssertEqual(series7d[0].rollingAverage, 79.0, accuracy: 0.001)
        XCTAssertEqual(series7d[0].windowSampleCount, 2)

        // Day 0 sees day 6 (78), day 3 (76), day 0 (74) -> avg 76.0 (day 10 fell outside 7-day window)
        XCTAssertEqual(series7d[2].rawWeight, 74.0, accuracy: 0.001)
        XCTAssertEqual(series7d[2].rollingAverage, 76.0, accuracy: 0.001)
        XCTAssertEqual(series7d[2].windowSampleCount, 3)
    }

    func testDeltaSummaryAndWeeklyRate() {
        let ref = Date(timeIntervalSince1970: 1_800_000_000)
        let records = makeRecords([
            (14, 80.0),
            (7, 79.0),
            (1, 78.2),
            (0, 78.0)
        ], referenceDate: ref)

        let delta = WeightTrendAnalytics.deltaSummary(recordsNewestFirst: records, unit: .kg)
        XCTAssertEqual(delta.entryCount, 4)
        XCTAssertEqual(delta.sincePrevious ?? 0, -0.2, accuracy: 0.001)
        XCTAssertEqual(delta.last7Days ?? 0, -1.0, accuracy: 0.001)
        XCTAssertEqual(delta.sinceFirst ?? 0, -2.0, accuracy: 0.001)

        let weeklyRate = WeightTrendAnalytics.thirtyDayWeeklyRate(recordsNewestFirst: records, in: .kg, referenceDate: ref)
        XCTAssertEqual(weeklyRate ?? 0, -1.0, accuracy: 0.001)

        XCTAssertEqual(WeightTrendAnalytics.estimatedTimeToGoal(currentVal: 70.0, goalVal: 70.0, weeklyRate: -0.5, referenceDate: ref), "At goal weight!")
        XCTAssertEqual(WeightTrendAnalytics.estimatedTimeToGoal(currentVal: 75.0, goalVal: 70.0, weeklyRate: nil, referenceDate: ref), "Log more entries")
        XCTAssertEqual(WeightTrendAnalytics.estimatedTimeToGoal(currentVal: 75.0, goalVal: 70.0, weeklyRate: 0.5, referenceDate: ref), "Trend away from goal")
        XCTAssertEqual(WeightTrendAnalytics.estimatedTimeToGoal(currentVal: 70.5, goalVal: 70.0, weeklyRate: -1.0, referenceDate: ref), "< 1 week remaining")
    }
}
