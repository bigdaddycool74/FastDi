import Foundation
import Observation
import SwiftData

/// Structured 5-tier metabolic phases displayed on the primary timer screen:
/// - 0–4h: Anabolic
/// - 4–16h: Catabolic / Glycogen Shift
/// - 16–24h: Fat Burning
/// - 24–72h: Ketosis
/// - 72h+: Deep Ketosis
enum MetabolicZoneStage: String, CaseIterable, Identifiable {
    case anabolicDigestion = "Anabolic"
    case catabolicGlycogen = "Catabolic / Glycogen Shift"
    case fatBurning = "Fat Burning"
    case ketosis = "Ketosis"
    case deepKetosis = "Deep Ketosis"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .anabolicDigestion: return "Anabolic"
        case .catabolicGlycogen: return "Catabolic"
        case .fatBurning: return "Fat Burning"
        case .ketosis: return "Ketosis"
        case .deepKetosis: return "Deep Ketosis"
        }
    }

    var hourRangeLabel: String {
        switch self {
        case .anabolicDigestion: return "0–4h"
        case .catabolicGlycogen: return "4–16h"
        case .fatBurning: return "16–24h"
        case .ketosis: return "24–72h"
        case .deepKetosis: return "72h+"
        }
    }

    var minimumHours: Double {
        switch self {
        case .anabolicDigestion: return 0
        case .catabolicGlycogen: return 4
        case .fatBurning: return 16
        case .ketosis: return 24
        case .deepKetosis: return 72
        }
    }

    var systemIcon: String {
        switch self {
        case .anabolicDigestion: return "fork.knife"
        case .catabolicGlycogen: return "bolt.fill"
        case .fatBurning: return "flame.fill"
        case .ketosis: return "sparkles"
        case .deepKetosis: return "brain.head.profile"
        }
    }

    static func stage(forElapsedHours hours: Double) -> MetabolicZoneStage {
        switch hours {
        case ..<4:
            return .anabolicDigestion
        case 4..<16:
            return .catabolicGlycogen
        case 16..<24:
            return .fatBurning
        case 24..<72:
            return .ketosis
        default:
            return .deepKetosis
        }
    }
}

/// Represents a phase or biological milestone icon positioned along the circular timer progress ring.
struct RingPhaseMilestone: Identifiable, Equatable {
    let id: String
    let title: String
    let hourRangeLabel: String
    let thresholdHours: Double
    /// Normalized position (`0.0 ... 1.0`) along the open-top horseshoe ring arc.
    let ringFraction: Double
    let systemIcon: String
    let isAutophagyMilestone: Bool

    static let allMilestones: [RingPhaseMilestone] = [
        RingPhaseMilestone(
            id: "anabolic",
            title: "Anabolic Phase",
            hourRangeLabel: "0–4h",
            thresholdHours: 0,
            ringFraction: 0.02,
            systemIcon: "fork.knife",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "catabolic",
            title: "Catabolic / Glycogen Shift",
            hourRangeLabel: "4–16h",
            thresholdHours: 4,
            ringFraction: 0.22,
            systemIcon: "bolt.fill",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "fatBurning",
            title: "Fat Burning",
            hourRangeLabel: "16–24h",
            thresholdHours: 16,
            ringFraction: 0.46,
            systemIcon: "flame.fill",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "autophagy",
            title: "Autophagy Milestone",
            hourRangeLabel: "~16h–24h+",
            thresholdHours: 18,
            ringFraction: 0.62,
            systemIcon: "arrow.3.trianglepath",
            isAutophagyMilestone: true
        ),
        RingPhaseMilestone(
            id: "ketosis",
            title: "Ketosis",
            hourRangeLabel: "24–72h",
            thresholdHours: 24,
            ringFraction: 0.78,
            systemIcon: "sparkles",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "deepKetosis",
            title: "Deep Ketosis",
            hourRangeLabel: "72h+",
            thresholdHours: 72,
            ringFraction: 0.96,
            systemIcon: "brain.head.profile",
            isAutophagyMilestone: false
        )
    ]

    /// Computes normalized ring progress (`0.0 ... 1.0`) piecewise-linearly across the milestone thresholds
    /// so the glowing progress arc physically reaches each icon on the ring at its exact hour mark.
    static func ringProgress(forElapsedHours hours: Double) -> Double {
        guard hours > 0 else { return 0.0 }
        let anchors: [(hour: Double, fraction: Double)] = [
            (0.0, 0.02),
            (4.0, 0.22),
            (16.0, 0.46),
            (18.0, 0.62),
            (24.0, 0.78),
            (72.0, 0.96),
            (96.0, 1.00)
        ]

        for idx in 0..<(anchors.count - 1) {
            let start = anchors[idx]
            let end = anchors[idx + 1]
            if hours <= end.hour {
                let spanHours = max(0.001, end.hour - start.hour)
                let localProgress = (hours - start.hour) / spanHours
                return start.fraction + localProgress * (end.fraction - start.fraction)
            }
        }
        return 1.0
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
        now = .now
        activeFastStartDate = startDate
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

    /// Adjusts the start date of an active fast (e.g., if the user started fasting earlier).
    func updateActiveStartDate(_ newDate: Date) {
        guard isFasting else { return }
        activeFastStartDate = min(newDate, Date.now)
        now = .now
        syncWidgetSharedState()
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
            // In Flexi mode, reaching the 16h Fat Burning threshold (or 12h+ fast) counts as a completed fast
            completed = elapsedHoursAtEnd >= 12.0
        }

        let achievedStage = MetabolicZoneStage.stage(forElapsedHours: elapsedHoursAtEnd)
        let record = FastRecord(
            startDate: startDate,
            endDate: finalEndDate,
            isCompleted: completed,
            targetZone: isFlexiMode ? "Flexi • \(achievedStage.shortTitle)" : targetFastZone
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
}
