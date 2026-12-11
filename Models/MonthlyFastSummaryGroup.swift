import Foundation

/// Represents a monthly group of completed fasts (sorted newest month first, e.g., "November 2026")
/// with precomputed aggregate stats and phase counts computed in a single O(M) pass.
struct MonthlyFastSummaryGroup: Identifiable {
    let id: String // "yyyy-MM"
    let title: String // "MMMM yyyy"
    let records: [FastRecord]
    let totalHours: Double
    let longestHours: Double
    let shortestHours: Double
    let reached16hCount: Int
    let zoneCounts: [PeakFastZone: Int]

    init(id: String, title: String, records: [FastRecord]) {
        self.id = id
        self.title = title
        self.records = records

        var sum = 0.0
        var maxH = 0.0
        var minH = records.isEmpty ? 0.0 : Double.greatestFiniteMagnitude
        var count16 = 0
        var counts: [PeakFastZone: Int] = [:]

        for record in records {
            let h = record.durationHours
            sum += h
            if h > maxH { maxH = h }
            if h < minH { minH = h }
            if h >= 16.0 { count16 += 1 }
            let zone = PeakFastZone.from(hours: h)
            counts[zone, default: 0] += 1
        }

        self.totalHours = sum
        self.longestHours = maxH
        self.shortestHours = records.isEmpty ? 0.0 : minH
        self.reached16hCount = count16
        self.zoneCounts = counts
    }

    var fastCount: Int {
        records.count
    }

    var averageHours: Double {
        guard !records.isEmpty else { return 0.0 }
        return totalHours / Double(records.count)
    }

    var completionRate16hPercent: Int {
        guard !records.isEmpty else { return 0 }
        return Int((Double(reached16hCount) / Double(records.count) * 100.0).rounded())
    }
}
