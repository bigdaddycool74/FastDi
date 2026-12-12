import Foundation

/// Single chronological point on the weight progression chart pairing a raw weigh-in
/// with its trailing rolling average in the active display unit (`kg` or `lbs`).
struct WeightRollingAveragePoint: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let rawWeight: Double
    let rollingAverage: Double
    let windowSampleCount: Int
}

/// Direction cue for a weight delta readout.
enum WeightDeltaDirection: Equatable {
    case down
    case up
    case flat
    case unavailable

    var systemImage: String? {
        switch self {
        case .down: return "arrow.down.right"
        case .up: return "arrow.up.right"
        case .flat: return "minus"
        case .unavailable: return nil
        }
    }
}

/// Compact summary of key weight deltas in the active display unit.
struct WeightDeltaSummary: Equatable {
    let entryCount: Int
    /// Change from the immediately preceding weigh-in (`latest - previous`).
    let sincePrevious: Double?
    /// Change over the trailing ~7-day window (`latest - baselineNear7DaysAgo`).
    let last7Days: Double?
    /// Overall change from the earliest logged entry (`latest - first`).
    let sinceFirst: Double?
}

/// Pure, unit-aware calculation helpers for weight rolling averages, deltas, and goal projections.
/// Expects `recordsNewestFirst` sorted descending by `WeightRecord.date` (`@Query` default).
enum WeightTrendAnalytics {
    /// Computes a trailing `windowDays`-day rolling average series in O(N) using a sliding window
    /// over full chronological history, then slices to `periodLookbackDays` so the left edge of
    /// shorter chart windows (e.g. `7D` or `30D`) remains accurate.
    static func rollingAverageSeries(
        recordsNewestFirst: [WeightRecord],
        windowDays: Int = 7,
        periodLookbackDays: Int?,
        unit: WeightUnit,
        referenceDate: Date = .now
    ) -> [WeightRollingAveragePoint] {
        guard !recordsNewestFirst.isEmpty else { return [] }

        let ascending = Array(recordsNewestFirst.reversed())
        let windowSeconds = Double(max(1, windowDays)) * 86_400.0
        let periodCutoff: Date? = periodLookbackDays.flatMap {
            Calendar.current.date(byAdding: .day, value: -$0, to: referenceDate)
        }

        var result: [WeightRollingAveragePoint] = []
        result.reserveCapacity(ascending.count)

        var left = 0
        var windowSum = 0.0

        for right in 0..<ascending.count {
            let record = ascending[right]
            let rawValue = record.weight(in: unit)
            windowSum += rawValue

            while left < right && record.date.timeIntervalSince(ascending[left].date) > windowSeconds {
                windowSum -= ascending[left].weight(in: unit)
                left += 1
            }

            let sampleCount = right - left + 1
            let average = windowSum / Double(sampleCount)

            if let periodCutoff, record.date < periodCutoff {
                continue
            }

            result.append(
                WeightRollingAveragePoint(
                    id: record.id,
                    date: record.date,
                    rawWeight: rawValue,
                    rollingAverage: average,
                    windowSampleCount: sampleCount
                )
            )
        }

        return result
    }

    /// Computes compact weight deltas (vs previous, 7-day change, overall change).
    /// Gracefully returns `nil` for metrics without sufficient history.
    static func deltaSummary(
        recordsNewestFirst: [WeightRecord],
        unit: WeightUnit
    ) -> WeightDeltaSummary {
        let count = recordsNewestFirst.count
        guard count >= 2,
              let latest = recordsNewestFirst.first,
              let earliest = recordsNewestFirst.last else {
            return WeightDeltaSummary(
                entryCount: count,
                sincePrevious: nil,
                last7Days: nil,
                sinceFirst: nil
            )
        }

        let latestVal = latest.weight(in: unit)
        let previousVal = recordsNewestFirst[1].weight(in: unit)
        let earliestVal = earliest.weight(in: unit)

        let sincePrevious = latestVal - previousVal
        let sinceFirst = latestVal - earliestVal

        // 7-day change: find the entry closest to 7 days prior to `latest.date` within [3, 10] days.
        // Avoids misleading 7D deltas when all entries are from the last 1–2 days.
        let minLookbackSeconds: TimeInterval = 3.0 * 86_400.0
        let targetLookbackSeconds: TimeInterval = 7.0 * 86_400.0
        let maxLookbackSeconds: TimeInterval = 10.0 * 86_400.0

        var best7DayBaseline: WeightRecord?
        var best7DayDistance = TimeInterval.greatestFiniteMagnitude

        for record in recordsNewestFirst.dropFirst() {
            let age = latest.date.timeIntervalSince(record.date)
            if age > maxLookbackSeconds {
                break
            }
            guard age >= minLookbackSeconds else { continue }
            let distance = abs(age - targetLookbackSeconds)
            if distance < best7DayDistance {
                best7DayDistance = distance
                best7DayBaseline = record
            }
        }
        let last7Days = best7DayBaseline.map { latestVal - $0.weight(in: unit) }

        return WeightDeltaSummary(
            entryCount: count,
            sincePrevious: sincePrevious,
            last7Days: last7Days,
            sinceFirst: sinceFirst
        )
    }

    /// Formats a signed delta cleanly in the active unit (e.g. `"−0.4 kg"`, `"+0.6 lbs"`, `"0.0 kg"`).
    static func formatSignedDelta(_ delta: Double?, unit: WeightUnit) -> String {
        guard let delta else { return "—" }
        if abs(delta) < 0.05 {
            return String(format: "0.0 %@", unit.rawValue)
        }
        let sign = delta > 0 ? "+" : "−"
        return String(format: "%@%.1f %@", sign, abs(delta), unit.rawValue)
    }

    /// Resolves direction cue for a delta value, treating `< 0.05` as flat.
    static func direction(for delta: Double?) -> WeightDeltaDirection {
        guard let delta else { return .unavailable }
        if abs(delta) < 0.05 { return .flat }
        return delta < 0 ? .down : .up
    }

    /// True when the delta moves toward the user's configured goal weight (or downward when already at goal).
    static func isMovingTowardGoal(delta: Double?, currentKg: Double?, goalKg: Double) -> Bool {
        guard let delta, abs(delta) >= 0.05 else { return false }
        let wantsLoss = (currentKg ?? goalKg) >= goalKg
        return wantsLoss ? (delta < 0) : (delta > 0)
    }

    /// Dynamically anchors the chart Y-axis around `goalValue` and all displayed raw/average points.
    static func goalAnchoredYDomain(
        for points: [WeightRollingAveragePoint],
        goalValue: Double,
        unit: WeightUnit
    ) -> ClosedRange<Double> {
        var minLogged = goalValue
        var maxLogged = goalValue
        if !points.isEmpty {
            minLogged = points.reduce(Double.greatestFiniteMagnitude) { min($0, min($1.rawWeight, $1.rollingAverage)) }
            maxLogged = points.reduce(-Double.greatestFiniteMagnitude) { max($0, max($1.rawWeight, $1.rollingAverage)) }
        }

        let goalPad = unit == .kg ? 2.0 : 4.4
        let dataPad = unit == .kg ? 1.0 : 2.2

        let lower = max(1.0, min(goalValue - goalPad, minLogged - dataPad).rounded(.down))
        let rawUpper = max(goalValue + dataPad, maxLogged + dataPad).rounded(.up)
        let upper = max(lower + (unit == .kg ? 3.0 : 6.0), rawUpper)
        return lower...upper
    }

    /// Finds the weight logged closest to `daysAgo` (within a ±4.5 day tolerance window) with early exit on descending array.
    static func historicalWeight(
        recordsNewestFirst: [WeightRecord],
        daysAgo: Int,
        in unit: WeightUnit,
        referenceDate: Date = .now
    ) -> Double? {
        guard !recordsNewestFirst.isEmpty else { return nil }
        let targetDate = Calendar.current.date(byAdding: .day, value: -daysAgo, to: referenceDate) ?? referenceDate
        let toleranceSeconds: TimeInterval = 4.5 * 86_400
        let targetTime = targetDate.timeIntervalSince1970
        let minAllowedTime = targetTime - toleranceSeconds

        var bestRecord: WeightRecord?
        var bestDistance = TimeInterval.greatestFiniteMagnitude

        for record in recordsNewestFirst {
            let ts = record.date.timeIntervalSince1970
            if ts < minAllowedTime {
                break
            }
            let dist = abs(ts - targetTime)
            if dist <= toleranceSeconds && dist < bestDistance {
                bestDistance = dist
                bestRecord = record
            }
        }
        return bestRecord?.weight(in: unit)
    }

    /// Computes average weekly weight change over the last 30 days (`(newest - oldestIn30d) / weeks`).
    static func thirtyDayWeeklyRate(
        recordsNewestFirst: [WeightRecord],
        in unit: WeightUnit,
        referenceDate: Date = .now
    ) -> Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: referenceDate) ?? .distantPast
        let last30Desc = recordsNewestFirst.prefix(while: { $0.date >= cutoff })
        guard last30Desc.count >= 2,
              let newest = last30Desc.first,
              let oldest = last30Desc.last else {
            return nil
        }
        let elapsedDays = max(1.0, newest.date.timeIntervalSince(oldest.date) / 86_400.0)
        let delta = newest.weight(in: unit) - oldest.weight(in: unit)
        return (delta / elapsedDays) * 7.0
    }

    /// Estimates remaining weeks and target arrival date based on the 30-day velocity.
    static func estimatedTimeToGoal(
        currentVal: Double,
        goalVal: Double,
        weeklyRate: Double?,
        referenceDate: Date = .now
    ) -> String {
        let diff = goalVal - currentVal
        if abs(diff) < 0.1 {
            return "At goal weight!"
        }
        guard let weeklyRate, abs(weeklyRate) >= 0.05 else {
            return "Log more entries"
        }
        let movingTowardGoal = (diff < 0 && weeklyRate < 0) || (diff > 0 && weeklyRate > 0)
        guard movingTowardGoal else {
            return "Trend away from goal"
        }

        let weeksRemaining = abs(diff / weeklyRate)
        if weeksRemaining < 1.0 {
            return "< 1 week remaining"
        } else if weeksRemaining > 104 {
            return "~2+ years remaining"
        }

        let roundedWeeks = Int(weeksRemaining.rounded())
        if let projectedDate = Calendar.current.date(
            byAdding: .day,
            value: Int((weeksRemaining * 7.0).rounded()),
            to: referenceDate
        ) {
            let formattedDate = projectedDate.formatted(.dateTime.month(.abbreviated).day())
            return "~\(roundedWeeks)w (Est. \(formattedDate))"
        }
        return "~\(roundedWeeks) weeks remaining"
    }
}
