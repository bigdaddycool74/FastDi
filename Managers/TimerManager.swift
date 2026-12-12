import Foundation
import Observation
import SwiftData

@Observable
final class TimerManager {
    private enum StorageKeys {
        static let activeFastStartDate = "fasting.activeFastStartDate"
        static let targetFastHours = "fasting.targetFastHours"
        static let hasCustomTargetHours = "fasting.hasCustomTargetHours"
        static let targetFastZone = "fasting.targetFastZone"
        static let selectedPresetId = "fasting.selectedPresetId"
        static let lastCompletedFastHours = "fasting.lastCompletedFastHours"
    }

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

    /// Duration in hours of the most recently completed fast (displayed on Lock Screen widget when idle).
    private(set) var lastCompletedFastHours: Double? {
        didSet {
            if let hours = lastCompletedFastHours, hours > 0 {
                defaults.set(hours, forKey: StorageKeys.lastCompletedFastHours)
            } else {
                defaults.removeObject(forKey: StorageKeys.lastCompletedFastHours)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let savedLastCompleted = defaults.double(forKey: StorageKeys.lastCompletedFastHours)
        self.lastCompletedFastHours = savedLastCompleted > 0 ? savedLastCompleted : nil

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

        if activeFastStartDate != nil {
            startHeartbeat()
        }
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

    /// Normalized ring progress between `0.0` and `1.0` aligned with the circular phase milestone icons.
    var progress: Double {
        guard isFasting else { return 0 }
        return RingPhaseMilestone.ringProgress(forElapsedHours: elapsedHours)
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

    /// Active 5-tier metabolic stage (`0–4h Anabolic`, `4–16h Catabolic / Glycogen Shift`, `16–24h Fat Burning`, `24–72h Ketosis`, `72h+ Deep Ketosis`).
    var activeMetabolicStage: MetabolicZoneStage {
        MetabolicZoneStage.stage(forElapsedHours: elapsedHours)
    }

    /// Next upcoming metabolic stage during an active fast, or `nil` when idle or already in Deep Ketosis (`72h+`).
    var nextMetabolicStage: MetabolicZoneStage? {
        guard isFasting else { return nil }
        return activeMetabolicStage.nextStage
    }

    /// Estimated timestamp when the next metabolic stage will begin, derived from `activeFastStartDate`.
    var nextStageEntryDate: Date? {
        guard let startDate = activeFastStartDate,
              let nextStage = nextMetabolicStage else {
            return nil
        }
        return nextStage.estimatedEntryDate(from: startDate)
    }

    /// Remaining seconds until the next metabolic stage begins, or `nil` when idle or in Deep Ketosis.
    var timeUntilNextStage: TimeInterval? {
        guard let entryDate = nextStageEntryDate else { return nil }
        return max(0, entryDate.timeIntervalSince(now))
    }

    /// Remaining seconds until the configured fixed goal is reached (`0` once reached, `nil` in Flexi mode or when idle).
    var goalRemainingTime: TimeInterval? {
        guard let projected = projectedEndDate else { return nil }
        return max(0, projected.timeIntervalSince(now))
    }

    /// True when a fixed hour goal is active and elapsed time has reached or exceeded it.
    var hasReachedGoal: Bool {
        guard isFasting, let targetFastHours, targetFastHours > 0 else { return false }
        return elapsedHours >= targetFastHours
    }

    /// Estimated timestamp for any hour offset from the active fast's start date.
    func estimatedDate(forHours hours: Double) -> Date? {
        guard let startDate = activeFastStartDate else { return nil }
        return startDate.addingTimeInterval(hours * 3600.0)
    }

    /// Whether the user has entered the Autophagy milestone window (~16h+).
    var hasReachedAutophagyMilestone: Bool {
        isFasting && elapsedHours >= 16.0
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
        let currentNow = Date.now
        now = currentNow
        activeFastStartDate = min(startDate, currentNow)
        startHeartbeat()
        syncWidgetSharedState()
    }

    /// Switches to open-ended Flexi (No Goal) mode (`targetFastHours = nil`).
    func enableFlexiMode() {
        targetFastHours = nil
        selectedPresetId = "Flexi"
        targetFastZone = "Flexi"
        syncWidgetSharedState()
    }

    /// Applies a fixed-hour fasting preset.
    func applyPreset(_ preset: FastingPreset) {
        selectedPresetId = preset.id
        targetFastHours = preset.fastingHours
        targetFastZone = preset.targetZone.rawValue
        syncWidgetSharedState()
    }

    /// Applies a custom fasting hour goal (clamped to `1...168` hours) without disturbing an active fast's start date.
    func setCustomTargetHours(_ hours: Double) {
        let clampedHours = min(168.0, max(1.0, hours.rounded()))
        if let matchingPreset = FastingPreset.presets.first(where: { Int($0.fastingHours) == Int(clampedHours) }) {
            applyPreset(matchingPreset)
            return
        }
        selectedPresetId = "\(Int(clampedHours))h"
        targetFastHours = clampedHours
        targetFastZone = FastingZone.zone(forElapsedHours: clampedHours).rawValue
        syncWidgetSharedState()
    }

    /// Adjusts the start date of an active fast (e.g., if the user started fasting earlier).
    func updateActiveStartDate(_ newDate: Date) {
        guard isFasting else { return }
        let currentNow = Date.now
        activeFastStartDate = min(newDate, currentNow)
        now = currentNow
        syncWidgetSharedState()
    }

    /// Ends the current fast, saves a `FastRecord` into SwiftData, and clears persisted active timer state.
    @discardableResult
    func stopFast(in context: ModelContext, endDate: Date = .now, note: String? = nil) -> FastRecord? {
        guard let startDate = activeFastStartDate else { return nil }
        let finalEndDate = max(startDate, min(endDate, Date.now))
        let elapsedHoursAtEnd = finalEndDate.timeIntervalSince(startDate) / 3600.0

        let completed: Bool
        if let targetFastHours {
            completed = elapsedHoursAtEnd >= targetFastHours
        } else {
            // In Flexi mode, reaching 12h+ counts as a completed fast
            completed = elapsedHoursAtEnd >= 12.0
        }

        let achievedStage = MetabolicZoneStage.stage(forElapsedHours: elapsedHoursAtEnd)
        let record = FastRecord(
            startDate: startDate,
            endDate: finalEndDate,
            isCompleted: completed,
            targetZone: isFlexiMode ? "Flexi • \(achievedStage.shortTitle)" : targetFastZone,
            note: note
        )
        context.insert(record)
        try? context.save()

        lastCompletedFastHours = elapsedHoursAtEnd
        activeFastStartDate = nil
        stopHeartbeat()
        now = .now
        syncWidgetSharedState()
        return record
    }

    /// Updates the most recently completed fast duration and immediately syncs the App Group widget state.
    func updateLastCompletedFastHours(_ hours: Double?) {
        lastCompletedFastHours = hours
        syncWidgetSharedState(reloadTimeline: true)
    }

    /// Discards the currently running fast without saving a record.
    func discardActiveFast() {
        activeFastStartDate = nil
        stopHeartbeat()
        now = .now
        syncWidgetSharedState()
    }

    /// Refreshes `now` immediately (e.g., when returning from background).
    func refreshNow() {
        now = .now
        syncWidgetSharedState()
    }

    // MARK: - App Group SharedFastState Sync (group.07ebc045030d1934.1 + NSUbiquitousKeyValueStore)

    /// Writes `SharedFastState` into `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.07ebc045030d1934.1")`,
    /// `UserDefaults(suiteName: "group.07ebc045030d1934.1")`, `NSUbiquitousKeyValueStore.default`, and shared Keychain,
    /// then calls `WidgetCenter.shared.reloadAllTimelines()`.
    func syncWidgetSharedState(reloadTimeline: Bool = true) {
        let stageInfo = Self.widgetStageMetadata(forElapsedHours: elapsedHours, isFasting: isFasting)
        // Preserve 0.0 when in Flexi mode so the widget dynamically scales to the next milestone (16h -> 24h -> 48h -> 72h)
        // or uses the user's explicit targetFastHours preset when configured.
        let resolvedGoalHours = targetFastHours ?? 0.0
        let resolvedProtocolName: String = {
            if isFlexiMode { return "Flexi" }
            if selectedPresetId == "24:0" { return "OMAD" }
            if !selectedPresetId.isEmpty { return selectedPresetId }
            return "\(Int(resolvedGoalHours.rounded()))h"
        }()

        let sharedState = SharedFastState(
            isFasting: isFasting,
            startDate: activeFastStartDate,
            goalHours: resolvedGoalHours,
            protocolName: resolvedProtocolName,
            currentStage: stageInfo.title,
            stageColorHex: stageInfo.colorHex,
            lastCompletedFastHours: lastCompletedFastHours
        )

        SharedFastState.save(sharedState, reloadTimelines: reloadTimeline)
    }

    private static func widgetStageMetadata(forElapsedHours hours: Double, isFasting: Bool) -> (title: String, colorHex: String) {
        guard isFasting else {
            return ("Ready to Fast", "#9CA3AF")
        }
        switch hours {
        case ..<4:
            return ("Anabolic", "#38BDF8")
        case 4..<16:
            return ("Catabolic", "#F59E0B")
        case 16..<24:
            return ("Fat Burning", "#FF943D")
        case 24..<72:
            return ("Ketosis", "#F43F5E")
        default:
            return ("Deep Ketosis", "#A855F7")
        }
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

    private func stopHeartbeat() {
        timer?.invalidate()
        timer = nil
    }

    static func formatInterval(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(interval.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    /// Compact human-readable duration (`Xh Ym`, `Ym`, or `<1m`).
    static func formatCompactDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int((interval / 60.0).rounded(.down)))
        if totalMinutes == 0 {
            return "<1m"
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return "\(minutes)m"
        }
        if minutes == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(minutes)m"
    }

    private static let timeOnlyFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "h:mm a"
        return df
    }()

    private static let weekdayTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE, h:mm a"
        return df
    }()

    private static let monthDayTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d, h:mm a"
        return df
    }()

    /// Formats a past or estimated future timestamp concisely relative to `reference` (e.g. `"Today, 8:30 PM"`, `"Tomorrow, 6:00 AM"`, `"Thu, 2:00 PM"`).
    static func formatEstimatedTimestamp(_ date: Date, relativeTo reference: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: reference) {
            return "Today, \(timeOnlyFormatter.string(from: date))"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: reference),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow, \(timeOnlyFormatter.string(from: date))"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: reference),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday, \(timeOnlyFormatter.string(from: date))"
        }
        let dayDiff = abs(date.timeIntervalSince(reference)) / 86_400.0
        if dayDiff < 6.0 {
            return weekdayTimeFormatter.string(from: date)
        }
        return monthDayTimeFormatter.string(from: date)
    }
}
