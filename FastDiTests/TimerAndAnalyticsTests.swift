import Foundation
import SwiftData
import XCTest
@testable import FastDi

final class TimerAndAnalyticsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "com.fastdi.tests.timer.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([FastRecord.self, WeightRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Timer Duration & Backdating

    func testBackdatingStartClampsFutureDatesAndComputesElapsed() {
        let manager = TimerManager(defaults: defaults)
        defer { manager.discardActiveFast() }

        let twoHoursAgo = Date.now.addingTimeInterval(-7200)
        manager.startFast(startDate: twoHoursAgo)

        XCTAssertTrue(manager.isFasting)
        XCTAssertGreaterThanOrEqual(manager.elapsedHours, 1.99)
        XCTAssertLessThan(manager.elapsedHours, 2.05)

        // Future date should be clamped to <= now
        let futureDate = Date.now.addingTimeInterval(3600)
        manager.updateActiveStartDate(futureDate)
        XCTAssertLessThanOrEqual(manager.elapsedTime, 1.0)
        XCTAssertEqual(manager.elapsedTime, 0, accuracy: 1.0)
    }

    func testStopFastSavesRecordWithClampedEndDateAndNote() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let manager = TimerManager(defaults: defaults)

        let preset16 = try XCTUnwrap(FastingPreset.presets.first { $0.id == "16:8" })
        let start = Date.now.addingTimeInterval(-17 * 3600)
        manager.startFast(startDate: start, preset: preset16)

        // Passing an endDate before startDate clamps endDate >= startDate
        let invalidEnd = start.addingTimeInterval(-600)
        let clampedRecord = manager.stopFast(in: context, endDate: invalidEnd, note: "  Felt great  ")
        XCTAssertNotNil(clampedRecord)
        XCTAssertEqual(clampedRecord?.durationSeconds ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(clampedRecord?.isCompleted, false)
        XCTAssertEqual(clampedRecord?.note, "Felt great")
        XCTAssertFalse(manager.isFasting)
    }

    func testTimerInitRecoversStaleFlexiPresetIdWhenGoalIsSet() {
        defaults.set(true, forKey: "fasting.hasCustomTargetHours")
        defaults.set(18.0, forKey: "fasting.targetFastHours")
        defaults.set("Flexi", forKey: "fasting.selectedPresetId")

        let manager = TimerManager(defaults: defaults)
        XCTAssertFalse(manager.isFlexiMode)
        XCTAssertEqual(manager.targetFastHours, 18.0)
        XCTAssertEqual(manager.selectedPresetId, "18:0")
    }

    @MainActor
    func testRefreshLastCompletedFastOrdersByEndDate() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let manager = TimerManager(defaults: defaults)

        let now = Date.now
        // Started earlier (50h ago) but ended MOST recently (1h ago) -> 49h fast
        let longFast = FastRecord(
            startDate: now.addingTimeInterval(-50 * 3600),
            endDate: now.addingTimeInterval(-1 * 3600),
            isCompleted: true,
            targetZone: FastingZone.ketosis.rawValue
        )
        // Started more recently (20h ago) but ended earlier (4h ago) -> 16h fast
        let shorterFast = FastRecord(
            startDate: now.addingTimeInterval(-20 * 3600),
            endDate: now.addingTimeInterval(-4 * 3600),
            isCompleted: true,
            targetZone: FastingZone.fatBurning.rawValue
        )
        context.insert(longFast)
        context.insert(shorterFast)
        try context.save()

        manager.refreshLastCompletedFast(from: context)
        XCTAssertEqual(manager.lastCompletedFastHours ?? 0, 49.0, accuracy: 0.01)
    }

    // MARK: - Formatting Helpers

    func testDurationFormattingHelpers() {
        XCTAssertEqual(TimerManager.formatInterval(-10), "00:00:00")
        XCTAssertEqual(TimerManager.formatInterval(3661), "01:01:01")
        XCTAssertEqual(TimerManager.formatCompactDuration(30), "<1m")
        XCTAssertEqual(TimerManager.formatCompactDuration(2700), "45m")
        XCTAssertEqual(TimerManager.formatCompactDuration(7200), "2h")
        XCTAssertEqual(TimerManager.formatCompactDuration(9000), "2h 30m")
    }

    // MARK: - Metabolic Zone Thresholds

    func testMetabolicZoneThresholdsConsistency() {
        let cases: [(Double, FastingZone, MetabolicZoneStage, PeakFastZone, String)] = [
            (0.0, .anabolic, .anabolicDigestion, .anabolic, "Anabolic"),
            (3.99, .anabolic, .anabolicDigestion, .anabolic, "Anabolic"),
            (4.0, .catabolic, .catabolicGlycogen, .catabolic, "Catabolic"),
            (15.99, .catabolic, .catabolicGlycogen, .catabolic, "Catabolic"),
            (16.0, .fatBurning, .fatBurning, .fatBurning, "Fat Burning"),
            (23.99, .fatBurning, .fatBurning, .fatBurning, "Fat Burning"),
            (24.0, .ketosis, .ketosis, .ketosis, "Ketosis"),
            (71.99, .ketosis, .ketosis, .ketosis, "Ketosis"),
            (72.0, .deepAutophagy, .deepKetosis, .deepKetosis, "Deep Ketosis"),
            (120.0, .deepAutophagy, .deepKetosis, .deepKetosis, "Deep Ketosis")
        ]

        for (hours, expectedZone, expectedStage, expectedPeak, expectedTitle) in cases {
            XCTAssertEqual(FastingZone.zone(forElapsedHours: hours), expectedZone, "FastingZone mismatch at \(hours)h")
            XCTAssertEqual(MetabolicZoneStage.stage(forElapsedHours: hours), expectedStage, "MetabolicZoneStage mismatch at \(hours)h")
            XCTAssertEqual(PeakFastZone.from(hours: hours), expectedPeak, "PeakFastZone mismatch at \(hours)h")
            XCTAssertEqual(SharedFastState.stageMetadata(forElapsedHours: hours, isFasting: true).title, expectedTitle, "SharedFastState mismatch at \(hours)h")
        }

        XCTAssertEqual(SharedFastState.stageMetadata(forElapsedHours: 20, isFasting: false).title, "Ready to Fast")
    }

    func testRingProgressAtMilestoneAnchors() {
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 0), 0.0, accuracy: 0.0001)
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 4), 0.22, accuracy: 0.0001)
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 16), 0.46, accuracy: 0.0001)
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 18), 0.62, accuracy: 0.0001)
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 24), 0.78, accuracy: 0.0001)
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 72), 0.96, accuracy: 0.0001)
        XCTAssertEqual(RingPhaseMilestone.ringProgress(forElapsedHours: 120), 1.0, accuracy: 0.0001)
    }

    // MARK: - Flexi vs Timed Goal-Rate & Streak Math

    func testHistoryAnalyticsZeroAndSingleRecord() {
        let empty = FastingHistoryAnalytics.summarize(records: [])
        XCTAssertEqual(empty.totalFasts, 0)
        XCTAssertNil(empty.averageHours)
        XCTAssertNil(empty.longestHours)
        XCTAssertEqual(empty.currentStreakDays, 0)
        XCTAssertEqual(empty.longestStreakDays, 0)
        XCTAssertNil(empty.goalCompletionRatePercent)
        XCTAssertEqual(empty.goalRateSubtitle, "No fasts yet")

        let calendar = Calendar(identifier: .gregorian)
        let ref = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
        let single = FastRecord(
            startDate: ref.addingTimeInterval(-16 * 3600),
            endDate: ref,
            isCompleted: true,
            targetZone: "Flexi • Fat Burning"
        )
        let summary = FastingHistoryAnalytics.summarize(records: [single], referenceDate: ref, calendar: calendar)
        XCTAssertEqual(summary.totalFasts, 1)
        XCTAssertEqual(summary.averageHours ?? 0, 16.0, accuracy: 0.001)
        XCTAssertEqual(summary.longestHours ?? 0, 16.0, accuracy: 0.001)
        XCTAssertEqual(summary.currentStreakDays, 1)
        XCTAssertEqual(summary.longestStreakDays, 1)
        XCTAssertEqual(summary.goalCompletionRatePercent, 100)
        XCTAssertTrue(summary.allFastsAreFlexi)
        XCTAssertEqual(summary.goalRateSubtitle, "1/1 • 12h+ Flexi")
    }

    func testHistoryAnalyticsMixedGoalsMultiDayStreakAndActiveFastPreservation() {
        let calendar = Calendar(identifier: .gregorian)
        let day = { (offset: Int, hour: Int) -> Date in
            let base = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: hour))!
            return calendar.date(byAdding: .day, value: offset, to: base)!
        }

        // Multi-day fast spanning Dec 16 -> Dec 18 (48h, should credit Dec 16, 17, 18)
        let multiDay = FastRecord(
            startDate: day(-5, 10),
            endDate: day(-3, 10),
            isCompleted: true,
            targetZone: FastingZone.ketosis.rawValue
        )
        // Timed fast ending Dec 19 (missed goal)
        let missed = FastRecord(
            startDate: day(-3, 18),
            endDate: day(-2, 8),
            isCompleted: false,
            targetZone: FastingZone.fatBurning.rawValue
        )

        let ref = day(0, 12) // Dec 21
        // Without an active fast, latestDay is Dec 19 (< yesterday Dec 20), so currentStreak resets to 0
        let withoutActive = FastingHistoryAnalytics.summarize(
            records: [multiDay, missed],
            activeFastStartDate: nil,
            referenceDate: ref,
            calendar: calendar
        )
        XCTAssertEqual(withoutActive.totalFasts, 2)
        XCTAssertEqual(withoutActive.goalMetCount, 1)
        XCTAssertEqual(withoutActive.goalCompletionRatePercent, 50)
        XCTAssertFalse(withoutActive.allFastsAreFlexi)
        XCTAssertEqual(withoutActive.goalRateSubtitle, "1/2 met")
        XCTAssertEqual(withoutActive.currentStreakDays, 0)
        XCTAssertEqual(withoutActive.longestStreakDays, 3) // Dec 17, 18, 19 (multi-day spans 16->18)

        // With an active fast started on Dec 20 (gap == 1 from Dec 19), streak is preserved!
        let withActive = FastingHistoryAnalytics.summarize(
            records: [multiDay, missed],
            activeFastStartDate: day(-1, 14),
            referenceDate: ref,
            calendar: calendar
        )
        XCTAssertEqual(withActive.currentStreakDays, 3)
        XCTAssertEqual(withActive.longestStreakDays, 3)
    }
}
