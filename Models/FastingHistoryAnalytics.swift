import Foundation

/// Compact summary of fasting streaks, durations, and goal completion rate derived from saved `FastRecord`s.
struct FastingHistorySummary: Equatable {
    let totalFasts: Int
    let averageHours: Double?
    let longestHours: Double?
    let currentStreakDays: Int
    let longestStreakDays: Int
    let goalMetCount: Int
    let goalCompletionRatePercent: Int?
    let allFastsAreFlexi: Bool

    var goalRateSubtitle: String {
        guard totalFasts > 0 else { return "No fasts yet" }
        if allFastsAreFlexi {
            return "\(goalMetCount)/\(totalFasts) • 12h+ Flexi"
        }
        return "\(goalMetCount)/\(totalFasts) met"
    }
}

/// Pure calculation helpers for fasting streaks, average/longest durations, and goal completion rate.
/// Handles 0/1 fasts, Flexi vs. timed goals, multi-day fasts, overlapping/backdated entries, and imported history.
enum FastingHistoryAnalytics {
    static func summarize(
        records: [FastRecord],
        activeFastStartDate: Date? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> FastingHistorySummary {
        // Filter to valid finished fasts (endDate strictly after startDate)
        let finished: [(record: FastRecord, endDate: Date, hours: Double)] = records.compactMap { record in
            guard let endDate = record.endDate, endDate > record.startDate else { return nil }
            let hours = endDate.timeIntervalSince(record.startDate) / 3600.0
            return (record, endDate, hours)
        }

        guard !finished.isEmpty else {
            return FastingHistorySummary(
                totalFasts: 0,
                averageHours: nil,
                longestHours: nil,
                currentStreakDays: 0,
                longestStreakDays: 0,
                goalMetCount: 0,
                goalCompletionRatePercent: nil,
                allFastsAreFlexi: false
            )
        }

        var totalHours = 0.0
        var maxHours = 0.0
        var goalMetCount = 0
        var flexiCount = 0
        var streakDays = Set<Date>()
        streakDays.reserveCapacity(finished.count)

        for item in finished {
            totalHours += item.hours
            if item.hours > maxHours { maxHours = item.hours }
            if item.record.isCompleted { goalMetCount += 1 }
            if item.record.targetZone?.hasPrefix("Flexi") == true { flexiCount += 1 }

            // Always credit the calendar day the fast ended.
            let endDay = calendar.startOfDay(for: item.endDate)
            streakDays.insert(endDay)

            // For multi-day fasts (24h+), also credit any full calendar days spanned between start and end
            // so a 48h or 72h fast never creates an artificial gap in a daily streak.
            if item.hours >= 24.0 {
                let startDay = calendar.startOfDay(for: item.record.startDate)
                var cursor = calendar.date(byAdding: .day, value: 1, to: startDay)
                while let day = cursor, day < endDay {
                    streakDays.insert(day)
                    cursor = calendar.date(byAdding: .day, value: 1, to: day)
                }
            }
        }

        let sortedDays = streakDays.sorted()
        let (currentStreak, longestStreak) = computeStreaks(
            sortedUniqueDays: sortedDays,
            activeFastStartDate: activeFastStartDate,
            referenceDate: referenceDate,
            calendar: calendar
        )

        let count = finished.count
        let avgHours = totalHours / Double(count)
        let ratePercent = Int((Double(goalMetCount) / Double(count) * 100.0).rounded())

        return FastingHistorySummary(
            totalFasts: count,
            averageHours: avgHours,
            longestHours: maxHours,
            currentStreakDays: currentStreak,
            longestStreakDays: longestStreak,
            goalMetCount: goalMetCount,
            goalCompletionRatePercent: ratePercent,
            allFastsAreFlexi: flexiCount == count
        )
    }

    private static func computeStreaks(
        sortedUniqueDays: [Date],
        activeFastStartDate: Date?,
        referenceDate: Date,
        calendar: Calendar
    ) -> (current: Int, longest: Int) {
        guard !sortedUniqueDays.isEmpty else { return (0, 0) }

        var longestRun = 1
        var activeRun = 1

        for idx in 1..<sortedUniqueDays.count {
            let prev = sortedUniqueDays[idx - 1]
            let curr = sortedUniqueDays[idx]
            let dayGap = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
            if dayGap == 1 {
                activeRun += 1
                if activeRun > longestRun {
                    longestRun = activeRun
                }
            } else if dayGap > 1 {
                activeRun = 1
            }
        }

        // Determine if the latest run is still active as of `referenceDate`
        let today = calendar.startOfDay(for: referenceDate)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today

        guard let latestDay = sortedUniqueDays.last else {
            return (0, longestRun)
        }

        let isStillActive: Bool = {
            if latestDay >= yesterday {
                return true
            }
            // If the user is currently mid-fast on a multi-day fast that started on or the day after `latestDay`,
            // preserve their streak while the fast is still in progress.
            if let activeStart = activeFastStartDate {
                let activeStartDay = calendar.startOfDay(for: activeStart)
                let gapToActiveStart = calendar.dateComponents([.day], from: latestDay, to: activeStartDay).day ?? Int.max
                return gapToActiveStart <= 1
            }
            return false
        }()

        return (isStillActive ? activeRun : 0, longestRun)
    }
}
