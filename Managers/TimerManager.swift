import Foundation
import Observation
import Security
import SwiftData
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Lightweight Codable payload shared with `FastDiWidget` via `UserDefaults(suiteName: "group.com.bigdaddycool74.FastDi")`.
struct WidgetFastStatePayload: Codable {
    let isFasting: Bool
    let startDate: Date?
    let goalHours: Double
    let fastType: String
    let currentStage: String
    let stageColorHex: String
}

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

    var fullDisplayLabel: String {
        "\(hourRangeLabel): \(rawValue)"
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

    var summaryDescription: String {
        switch self {
        case .anabolicDigestion:
            return "Digestion & nutrient absorption underway; insulin remains elevated."
        case .catabolicGlycogen:
            return "Insulin drops; liver glycogen depletes as your body shifts toward fat stores."
        case .fatBurning:
            return "Glycogen reserves are low; lipolysis and fat oxidation accelerate rapidly."
        case .ketosis:
            return "Ketone bodies become a primary fuel source for brain and muscle tissue."
        case .deepKetosis:
            return "Peak ketogenesis, heightened mental clarity, and deep metabolic efficiency."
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
    let shortBadge: String
    let hourRangeLabel: String
    let thresholdHours: Double
    /// Normalized position (`0.0 ... 1.0`) along the open-top horseshoe ring arc.
    let ringFraction: Double
    let systemIcon: String
    let description: String
    let isAutophagyMilestone: Bool

    static let allMilestones: [RingPhaseMilestone] = [
        RingPhaseMilestone(
            id: "anabolic",
            title: "Anabolic Phase",
            shortBadge: "0h",
            hourRangeLabel: "0–4h",
            thresholdHours: 0,
            ringFraction: 0.02,
            systemIcon: "fork.knife",
            description: "Digestion & nutrient absorption underway; insulin remains elevated.",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "catabolic",
            title: "Catabolic / Glycogen Shift",
            shortBadge: "4h",
            hourRangeLabel: "4–16h",
            thresholdHours: 4,
            ringFraction: 0.22,
            systemIcon: "bolt.fill",
            description: "Blood sugar stabilizes, insulin drops, and liver glycogen reserves begin depleting.",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "fatBurning",
            title: "Fat Burning",
            shortBadge: "16h",
            hourRangeLabel: "16–24h",
            thresholdHours: 16,
            ringFraction: 0.46,
            systemIcon: "flame.fill",
            description: "Liver glycogen is depleted; body shifts primarily to lipolysis and fat oxidation.",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "autophagy",
            title: "Autophagy Milestone",
            shortBadge: "16–24h+",
            hourRangeLabel: "~16h–24h+",
            thresholdHours: 18,
            ringFraction: 0.62,
            systemIcon: "arrow.3.trianglepath",
            description: "Cellular recycling & damaged protein clearance ramp up (~16–24h+). Note: Exact human timing varies by individual, activity level, and metabolic state.",
            isAutophagyMilestone: true
        ),
        RingPhaseMilestone(
            id: "ketosis",
            title: "Ketosis",
            shortBadge: "24h",
            hourRangeLabel: "24–72h",
            thresholdHours: 24,
            ringFraction: 0.78,
            systemIcon: "sparkles",
            description: "Sustained ketone body production fuels brain and muscle energy with heightened mental clarity.",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "deepKetosis",
            title: "Deep Ketosis",
            shortBadge: "72h+",
            hourRangeLabel: "72h+",
            thresholdHours: 72,
            ringFraction: 0.96,
            systemIcon: "brain.head.profile",
            description: "Peak ketogenesis, deep cellular renewal, and maximal metabolic efficiency.",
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
        static let appGroupSuiteName = "group.com.bigdaddycool74.FastDi"
        static let widgetPayloadJSON = "fasting.widgetPayloadJSON"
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
        syncWidgetSharedState(reloadTimeline: true)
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

        activeFastStartDate = nil
        now = .now
        syncWidgetSharedState()
        return record
    }

    /// Discards the currently running fast without saving a record.
    func discardActiveFast() {
        activeFastStartDate = nil
        now = .now
        syncWidgetSharedState()
    }

    /// Refreshes `now` immediately (e.g., when returning from background).
    func refreshNow() {
        now = .now
        syncWidgetSharedState()
    }

    // MARK: - Multi-Channel Shared Widget State Sync (Keychain + App Group Container File + UserDefaults)

    /// Candidate App Group identifiers (covers both default and FlareStore-rewritten bundle IDs).
    private static var candidateAppGroupIDs: [String] {
        var groups: [String] = [StorageKeys.appGroupSuiteName]
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            let dynamicGroup = "group.\(bundleId)"
            if !groups.contains(dynamicGroup) {
                groups.append(dynamicGroup)
            }
            let lowerGroup = "group.\(bundleId.lowercased())"
            if !groups.contains(lowerGroup) {
                groups.append(lowerGroup)
            }
        }
        return groups
    }

    /// Writes lightweight JSON and key-value state across all 3 inter-process channels:
    /// 1) Shared Keychain (`kSecClassGenericPassword`, shared automatically across host app & widget under same FlareStore certificate/Team ID)
    /// 2) Shared App Group Container JSON file (`fastdi_widget_state.json`)
    /// 3) Shared `UserDefaults(suiteName:)` across default and dynamic App Group IDs
    /// Then triggers `WidgetCenter.shared.reloadAllTimelines()`.
    func syncWidgetSharedState(reloadTimeline: Bool = true) {
        let stageInfo = Self.widgetStageMetadata(forElapsedHours: elapsedHours, isFasting: isFasting)
        let resolvedGoalHours = targetFastHours ?? 0.0
        let resolvedFastType: String = {
            if isFlexiMode { return "Flexi" }
            if selectedPresetId == "24:0" { return "OMAD" }
            if !selectedPresetId.isEmpty { return selectedPresetId }
            return "\(Int(resolvedGoalHours))h"
        }()

        let payload = WidgetFastStatePayload(
            isFasting: isFasting,
            startDate: activeFastStartDate,
            goalHours: resolvedGoalHours,
            fastType: resolvedFastType,
            currentStage: stageInfo.title,
            stageColorHex: stageInfo.colorHex
        )

        guard let encodedData = try? JSONEncoder().encode(payload) else { return }

        // Channel 1: Shared Keychain item (works under FlareStore signing certificates even when App Group containers are remapped)
        Self.writePayloadToSharedKeychain(encodedData)

        // Channel 2: App Group Shared Container File (`fastdi_widget_state.json`)
        for groupID in Self.candidateAppGroupIDs {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent("fastdi_widget_state.json")
                try? encodedData.write(to: fileURL, options: [.atomic])
            }
        }

        // Channel 3: Shared UserDefaults across all candidate App Group suite names + standard defaults
        var targetStores: [UserDefaults] = [defaults]
        for groupID in Self.candidateAppGroupIDs {
            if let suite = UserDefaults(suiteName: groupID) {
                targetStores.append(suite)
            }
        }

        for store in targetStores {
            store.set(payload.isFasting, forKey: "isFasting")
            if let startDate = payload.startDate {
                store.set(startDate.timeIntervalSince1970, forKey: "startDate")
            } else {
                store.removeObject(forKey: "startDate")
            }
            store.set(payload.goalHours, forKey: "goalHours")
            store.set(payload.fastType, forKey: "fastType")
            store.set(payload.currentStage, forKey: "currentStage")
            store.set(payload.stageColorHex, forKey: "stageColorHex")
            store.set(encodedData, forKey: StorageKeys.widgetPayloadJSON)
            store.synchronize()
        }

        if reloadTimeline {
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadTimelines(ofKind: "FastDiWidget")
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    private static func writePayloadToSharedKeychain(_ data: Data) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.fastdi.shared.widget.v1",
            kSecAttrAccount as String: "activeFastPayload"
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            _ = SecItemAdd(addQuery as CFDictionary, nil)
        }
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

    static func formatInterval(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(interval.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}
