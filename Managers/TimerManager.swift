import Foundation
import Observation
import SwiftData

/// Minimal 3-tier metabolic zones displayed on the primary timer screen.
enum MetabolicZoneStage: String, CaseIterable, Identifiable {
    case anabolicDigestion = "Anabolic / Digestion"
    case fatBurning = "Fat Burning"
    case ketosis = "Ketosis"

    var id: String { rawValue }

    var hourRangeLabel: String {
        switch self {
        case .anabolicDigestion: return "0–12h"
        case .fatBurning: return "12–18h"
        case .ketosis: return "18h+"
        }
    }

    var fullDisplayLabel: String {
        "\(hourRangeLabel): \(rawValue)"
    }

    var minimumHours: Double {
        switch self {
        case .anabolicDigestion: return 0
        case .fatBurning: return 12
        case .ketosis: return 18
        }
    }

    var systemIcon: String {
        switch self {
        case .anabolicDigestion: return "fork.knife"
        case .fatBurning: return "flame.fill"
        case .ketosis: return "sparkles"
        }
    }

    static func stage(forElapsedHours hours: Double) -> MetabolicZoneStage {
        switch hours {
        case ..<12:
            return .anabolicDigestion
        case 12..<18:
            return .fatBurning
        default:
            return .ketosis
        }
    }
}

@Observable
final class TimerManager {
    private enum StorageKeys {
        static let activeFastStartDate = "fasting.activeFastStartDate"
        static let targetFastHours = "fasting.targetFastHours"
        static let hasCustomTargetHours = "fasting.hasCustomTargetHours"
        static let targetFastZone = "fasting.targetFastZone"
        static let selectedPresetId = "fasting.selectedPresetId"
    }

    /// Reference 24-hour metabolic milestone cycle used for ring progression in open-ended Flexi mode.
    static let flexiMetabolicCycleHours: Double = 24.0

    private let defaults: UserDefaults
    private var timer: Timer?

    /// Persisted start timestamp of the currently running fast (`nil` if not fasting).
    private(set) var activeFastStartDate: Date? {
        didSet {
            if let date = activeFastStartDate {
                defaults.set(date.timeIntervalSince1970, forKey: StorageKeys.activeFastStartDate)
            } else {
                defaults.removeObject(forKey: StorageKeys.activeFastStartDate)
            }
        }
    }

    /// Optional target fasting duration in hours (`nil` when in open-ended "Flexi (No Goal)" mode).
    var targetFastHours: Double? {
        didSet {
            if let hours = targetFastHours, hours > 0 {
                defaults.set(hours, forKey: StorageKeys.targetFastHours)
                defaults.set(true, forKey: StorageKeys.hasCustomTargetHours)
            } else {
                defaults.removeObject(forKey: StorageKeys.targetFastHours)
                defaults.set(false, forKey: StorageKeys.hasCustomTargetHours)
            }
        }
    }

    /// Target biological zone string saved with completed fast records.
    var targetFastZone: String {
        didSet {
            defaults.set(targetFastZone, forKey: StorageKeys.targetFastZone)
        }
    }

    /// Selected preset identifier (`"Flexi"` when in Flexi No-Goal mode).
    var selectedPresetId: String {
        didSet {
            defaults.set(selectedPresetId, forKey: StorageKeys.selectedPresetId)
        }
    }

    /// Live reference clock updated every second to drive SwiftUI observation of `now - startDate`.
    private(set) var now: Date = .now

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let hasGoal = defaults.bool(forKey: StorageKeys.hasCustomTargetHours)
        let savedHours = defaults.double(forKey: StorageKeys.targetFastHours)
        if hasGoal && savedHours > 0 {
            self.targetFastHours = savedHours
            self.selectedPresetId = defaults.string(forKey: StorageKeys.selectedPresetId) ?? "\(Int(savedHours)):0"
        } else {
            self.targetFastHours = nil
            self.selectedPresetId = "Flexi"
        }

        self.targetFastZone = defaults.string(forKey: StorageKeys.targetFastZone)
            ?? "Flexi"

        if let storedTimestamp = defaults.object(forKey: StorageKeys.activeFastStartDate) as? TimeInterval {
            self.activeFastStartDate = Date(timeIntervalSince1970: storedTimestamp)
        } else {
            self.activeFastStartDate = nil
        }

        startHeartbeat()
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Computed Fasting Metrics

    /// Whether a fast is currently running.
    var isFasting: Bool {
        activeFastStartDate != nil
    }

    /// True when no fixed target hour deadline is set (`targetFastHours == nil`).
    var isFlexiMode: Bool {
        targetFastHours == nil
    }

    /// Badge text displayed in the top-right corner of `TimerView` (`"Flexi"` or `"16h"`).
    var badgeLabel: String {
        if let targetFastHours {
            return "\(Int(targetFastHours))h"
        }
        return "Flexi"
    }

    /// Live elapsed seconds calculated strictly from `now - startDate`.
    var elapsedTime: TimeInterval {
        guard let startDate = activeFastStartDate else { return 0 }
        return max(0, now.timeIntervalSince(startDate))
    }

    /// Live elapsed hours.
    var elapsedHours: Double {
        elapsedTime / 3600.0
    }

    /// Normalized ring progress between `0.0` and `1.0`.
    /// - In Flexi mode (`targetFastHours == nil`): tracks progression across the 0–24h metabolic milestone cycle.
    /// - In Goal mode (`targetFastHours != nil`): tracks progression toward the selected target hour deadline.
    var progress: Double {
        guard isFasting else { return 0 }
        let denominatorHours = targetFastHours ?? Self.flexiMetabolicCycleHours
        let denominatorSeconds = max(3600.0, denominatorHours * 3600.0)
        return min(1.0, max(0.0, elapsedTime / denominatorSeconds))
    }

    /// Whole-number percentage toward a fixed target goal, or `nil` in Flexi mode.
    var elapsedPercentage: Int? {
        guard isFasting, let targetFastHours, targetFastHours > 0 else { return nil }
        let targetSeconds = targetFastHours * 3600.0
        return Int((elapsedTime / targetSeconds * 100.0).rounded())
    }

    /// Projected completion date when a fixed hour goal is active; `nil` in Flexi mode.
    var projectedEndDate: Date? {
        guard let startDate = activeFastStartDate,
              let targetFastHours,
              targetFastHours > 0 else {
            return nil
        }
        return startDate.addingTimeInterval(targetFastHours * 3600.0)
    }

    /// Active 3-tier metabolic stage (`0–12h: Anabolic / Digestion`, `12–18h: Fat Burning`, `18h+: Ketosis`).
    var activeMetabolicStage: MetabolicZoneStage {
        MetabolicZoneStage.stage(forElapsedHours: elapsedHours)
    }

    /// Detailed 5-tier zone for historical analytics compatibility.
    var currentZone: FastingZone {
        FastingZone.zone(forElapsedHours: elapsedHours)
    }

    /// Formatted `HH:MM:SS` string for elapsed time (counting upward).
    var formattedElapsedTime: String {
        Self.formatInterval(elapsedTime)
    }

    // MARK: - Actions

    /// Starts a new fast and persists `activeFastStartDate` to `UserDefaults`.
    func startFast(startDate: Date = .now, preset: FastingPreset? = nil) {
        if let preset {
            applyPreset(preset)
        }
        now = .now
        activeFastStartDate = startDate
        startHeartbeat()
    }

    /// Switches to open-ended Flexi (No Goal) mode (`targetFastHours = nil`).
    func enableFlexiMode() {
        targetFastHours = nil
        selectedPresetId = "Flexi"
        targetFastZone = "Flexi"
    }

    /// Applies a fixed-hour fasting preset.
    func applyPreset(_ preset: FastingPreset) {
        selectedPresetId = preset.id
        targetFastHours = preset.fastingHours
        targetFastZone = preset.targetZone.rawValue
    }

    /// Adjusts the start date of an active fast (e.g., if the user started fasting earlier).
    func updateActiveStartDate(_ newDate: Date) {
        guard isFasting else { return }
        activeFastStartDate = min(newDate, Date.now)
        now = .now
    }

    /// Ends the current fast, saves a `FastRecord` into SwiftData, and clears persisted active timer state.
    @discardableResult
    func stopFast(in context: ModelContext, endDate: Date = .now) -> FastRecord? {
        guard let startDate = activeFastStartDate else { return nil }
        let finalEndDate = max(startDate, endDate)
        let elapsedHoursAtEnd = finalEndDate.timeIntervalSince(startDate) / 3600.0

        let completed: Bool
        if let targetFastHours {
            completed = elapsedHoursAtEnd >= targetFastHours
        } else {
            // In Flexi mode, reaching the 12h Fat Burning threshold counts as a completed fast
            completed = elapsedHoursAtEnd >= MetabolicZoneStage.fatBurning.minimumHours
        }

        let achievedStage = MetabolicZoneStage.stage(forElapsedHours: elapsedHoursAtEnd)
        let record = FastRecord(
            startDate: startDate,
            endDate: finalEndDate,
            isCompleted: completed,
            targetZone: isFlexiMode ? "Flexi • \(achievedStage.rawValue)" : targetFastZone
        )
        context.insert(record)
        try? context.save()

        activeFastStartDate = nil
        now = .now
        return record
    }

    /// Discards the currently running fast without saving a record.
    func discardActiveFast() {
        activeFastStartDate = nil
        now = .now
    }

    /// Refreshes `now` immediately (e.g., when returning from background).
    func refreshNow() {
        now = .now
    }

    // MARK: - Private Helpers

    private func startHeartbeat() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.now = .now
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    static func formatInterval(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(interval.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}
