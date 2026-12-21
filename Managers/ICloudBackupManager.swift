import Foundation
import Observation
import SwiftData

// MARK: - Compact Codable Snapshot Schema (Optimized for NSUbiquitousKeyValueStore 1 MB Quota)

/// Compact representation of a `FastRecord` using short JSON keys and integer/rounded epoch seconds.
struct CompactFastBackupItem: Codable, Equatable {
    /// Start timestamp (`timeIntervalSince1970`).
    let s: TimeInterval
    /// Optional end timestamp (`timeIntervalSince1970`).
    let e: TimeInterval?
    /// Whether the fast reached its goal (`1` or `0`).
    let c: Int
    /// Target zone / preset label.
    let z: String?
    /// Optional user note (backward-compatible; absent in earlier backup payloads).
    let n: String?

    init(s: TimeInterval, e: TimeInterval?, c: Int, z: String?, n: String? = nil) {
        self.s = s
        self.e = e
        self.c = c
        self.z = z
        self.n = n
    }
}

/// Compact representation of a `WeightRecord` using short JSON keys.
struct CompactWeightBackupItem: Codable, Equatable {
    /// Measurement timestamp (`timeIntervalSince1970`).
    let d: TimeInterval
    /// Body mass in kilograms rounded to 2 decimal places.
    let w: Double
}

/// Compact representation of user settings, active fast timer, and theme preferences.
struct CompactSettingsBackupPayload: Codable, Equatable {
    let selectedPaletteRaw: String
    let weightUnitRaw: String
    let goalWeightKg: Double
    let syncHealthKitAutomatically: Bool
    let zoneMilestoneAlertsEnabled: Bool
    let fatBurningAlert12hEnabled: Bool
    let ketosisAlert18hEnabled: Bool
    let activeFastStartEpoch: TimeInterval?
    let targetFastHours: Double?
    let targetFastZone: String
    let selectedPresetId: String
}

/// Top-level versioned backup snapshot stored in `NSUbiquitousKeyValueStore`.
struct FastDiICloudBackupSnapshot: Codable {
    static let currentSchemaVersion: Int = 1

    /// Schema version (`1`).
    let v: Int
    /// Backup creation timestamp (`timeIntervalSince1970`).
    let ts: TimeInterval
    /// App version string that created this snapshot.
    let appVersion: String
    /// Compact fasting history items.
    let fasts: [CompactFastBackupItem]
    /// Compact weight log items.
    let weights: [CompactWeightBackupItem]
    /// User preferences & active fast state.
    let settings: CompactSettingsBackupPayload
}

/// Result returned from a manual or automatic iCloud restore operation.
struct ICloudRestoreOutcome {
    let success: Bool
    let restoredFastsCount: Int
    let restoredWeightsCount: Int
    let message: String
}

@Observable
final class ICloudBackupManager {
    private enum Keys {
        /// Primary compressed payload key in `NSUbiquitousKeyValueStore`.
        static let compressedPayloadKey = "fastdi.icloud.backup.v1.lzfse"
        /// Uncompressed JSON fallback key if compression is unavailable.
        static let rawPayloadKey = "fastdi.icloud.backup.v1.raw"
        /// Metadata key storing the unix timestamp of the latest cloud backup.
        static let cloudTimestampKey = "fastdi.icloud.backup.v1.timestamp"
        /// Metadata key storing compressed payload size in bytes.
        static let cloudBytesKey = "fastdi.icloud.backup.v1.bytes"
        /// Metadata key storing fasts count in the cloud snapshot.
        static let cloudFastsCountKey = "fastdi.icloud.backup.v1.fastsCount"
        /// Metadata key storing weights count in the cloud snapshot.
        static let cloudWeightsCountKey = "fastdi.icloud.backup.v1.weightsCount"

        /// Local `UserDefaults` key storing the timestamp of the last local backup or restore.
        static let localLastBackupTimestamp = "fastdi.local.lastICloudBackupTimestamp"
        /// Local `UserDefaults` key storing the last measured compressed byte size.
        static let localLastPayloadBytes = "fastdi.local.lastICloudPayloadBytes"
        /// Local `UserDefaults` key for enabling/disabling automatic iCloud backup on data changes.
        static let autoBackupEnabled = "fastdi.local.iCloudAutoBackupEnabled"
    }

    /// Maximum total storage quota for `NSUbiquitousKeyValueStore` (1,024 KB = 1,048,576 bytes).
    static let maxQuotaBytes: Int = 1_048_576

    private let kvStore: NSUbiquitousKeyValueStore
    private let defaults: UserDefaults
    private var debounceTask: Task<Void, Never>?
    private var notificationObserver: NSObjectProtocol?

    /// Weak references wired at startup so external iCloud change notifications can auto-merge or refresh.
    private weak var timerManagerRef: TimerManager?
    private weak var themeManagerRef: ThemeManager?
    private var modelContextRef: ModelContext?

    /// Whether automatic iCloud Key-Value backup is enabled whenever fasts, weights, or settings change.
    var isAutoBackupEnabled: Bool {
        didSet {
            defaults.set(isAutoBackupEnabled, forKey: Keys.autoBackupEnabled)
        }
    }

    /// True if a valid backup payload exists in `NSUbiquitousKeyValueStore` (cached so views never load KVS data in `body`).
    private(set) var hasCloudBackup: Bool = false

    /// Whether a backup or restore operation is currently in progress.
    private(set) var isBusy: Bool = false

    /// Timestamp of the latest iCloud backup snapshot (either pushed from this device or seen in iCloud KVS).
    private(set) var lastBackupDate: Date?

    /// Size in bytes of the compressed payload currently stored in `NSUbiquitousKeyValueStore`.
    private(set) var compressedPayloadBytes: Int = 0

    /// Size in bytes of the uncompressed JSON before `.lzfse` compression.
    private(set) var uncompressedPayloadBytes: Int = 0

    /// Number of fasts stored in the latest iCloud backup snapshot.
    private(set) var cloudFastsCount: Int = 0

    /// Number of weight entries stored in the latest iCloud backup snapshot.
    private(set) var cloudWeightsCount: Int = 0

    /// Human-readable sync status message shown in Settings.
    private(set) var statusMessage: String = "iCloud Key-Value Backup ready."

    /// Optional error message from the most recent backup or restore operation.
    private(set) var lastErrorMessage: String? = nil

    /// Set to `true` when iCloud holds a newer snapshot with more records than local storage and prompts the user to restore.
    var showingNewerBackupPrompt: Bool = false

    /// Summary description of the newer iCloud snapshot when `showingNewerBackupPrompt` is active.
    private(set) var pendingCloudBackupSummary: String = ""

    init(
        kvStore: NSUbiquitousKeyValueStore = .default,
        defaults: UserDefaults = .standard
    ) {
        self.kvStore = kvStore
        self.defaults = defaults

        if defaults.object(forKey: Keys.autoBackupEnabled) != nil {
            self.isAutoBackupEnabled = defaults.bool(forKey: Keys.autoBackupEnabled)
        } else {
            self.isAutoBackupEnabled = true
        }

        let localTS = defaults.double(forKey: Keys.localLastBackupTimestamp)
        if localTS > 0 {
            self.lastBackupDate = Date(timeIntervalSince1970: localTS)
        }
        self.compressedPayloadBytes = defaults.integer(forKey: Keys.localLastPayloadBytes)

        refreshCloudMetadataFromStore()
        observeExternalKVStoreChanges()
    }

    deinit {
        if let notificationObserver {
            NotificationCenter.default.removeObserver(notificationObserver)
        }
        debounceTask?.cancel()
    }

    // MARK: - Computed Formatting Helpers for Settings UI

    /// Formatted string such as `"4.2 KB / 1,024 KB used"` (or `"0.4 KB / 1,024 KB used"`).
    var formattedQuotaUsage: String {
        let usedKB = Double(compressedPayloadBytes) / 1024.0
        if compressedPayloadBytes == 0 {
            return "0.0 KB / 1,024 KB used"
        } else if usedKB < 0.1 {
            return String(format: "%d B / 1,024 KB used", compressedPayloadBytes)
        } else {
            return String(format: "%.1f KB / 1,024 KB used", usedKB)
        }
    }

    /// Fraction (`0.0 ... 1.0`) of the 1,024 KB `NSUbiquitousKeyValueStore` quota used.
    var quotaUsageFraction: Double {
        guard compressedPayloadBytes > 0 else { return 0.0 }
        return min(1.0, Double(compressedPayloadBytes) / Double(Self.maxQuotaBytes))
    }

    /// Compression ratio badge string (e.g., `"LZFSE • 78% smaller"`).
    var compressionSavingsLabel: String? {
        guard uncompressedPayloadBytes > 0,
              compressedPayloadBytes > 0,
              uncompressedPayloadBytes > compressedPayloadBytes else {
            return nil
        }
        let savedPct = Int(((1.0 - Double(compressedPayloadBytes) / Double(uncompressedPayloadBytes)) * 100.0).rounded())
        return "LZFSE compressed • \(savedPct)% smaller"
    }

    // MARK: - Wiring & App Lifecycle Sync

    /// Registers references to the app's `ModelContext`, `TimerManager`, and `ThemeManager`,
    /// synchronizes `NSUbiquitousKeyValueStore`, and checks if an automatic restore is needed on a fresh install.
    /// Returns `true` if an automatic restore updated local data/active fast state.
    @MainActor
    @discardableResult
    func configureAndCheckInitialRestore(
        context: ModelContext,
        timerManager: TimerManager,
        themeManager: ThemeManager
    ) async -> Bool {
        self.modelContextRef = context
        self.timerManagerRef = timerManager
        self.themeManagerRef = themeManager

        _ = kvStore.synchronize()
        refreshCloudMetadataFromStore()

        guard let snapshot = decodeCloudSnapshot() else {
            // No cloud backup exists yet; if local data exists and auto-backup is on, create the initial cloud backup
            let existingFastsCount = (try? context.fetchCount(FetchDescriptor<FastRecord>())) ?? 0
            let existingWeightsCount = (try? context.fetchCount(FetchDescriptor<WeightRecord>())) ?? 0
            if isAutoBackupEnabled && (existingFastsCount > 0 || existingWeightsCount > 0 || timerManager.isFasting) {
                _ = performBackupNow(
                    context: context,
                    timerManager: timerManager,
                    themeManager: themeManager,
                    isAutomatic: true
                )
            }
            return false
        }

        let localFastsCount = (try? context.fetchCount(FetchDescriptor<FastRecord>())) ?? 0
        let localWeightsCount = (try? context.fetchCount(FetchDescriptor<WeightRecord>())) ?? 0
        let isFreshLocalInstall = (localFastsCount == 0 && localWeightsCount == 0 && !timerManager.isFasting)
        let missingLocalFasts = (localFastsCount == 0 && !snapshot.fasts.isEmpty)
        let missingLocalWeights = (localWeightsCount == 0 && !snapshot.weights.isEmpty)

        let cloudHasData = (!snapshot.fasts.isEmpty || !snapshot.weights.isEmpty || snapshot.settings.activeFastStartEpoch != nil)

        if (isFreshLocalInstall || missingLocalFasts || missingLocalWeights) && cloudHasData {
            // Fresh install or missing local fasts/weights -> Automatically merge from iCloud
            // Only overwrite settings/active fast on a completely fresh install
            let outcome = restoreFromICloud(
                context: context,
                timerManager: timerManager,
                themeManager: themeManager,
                overwriteSettings: isFreshLocalInstall
            )
            if outcome.success {
                statusMessage = "Automatically restored \(outcome.restoredFastsCount) fasts & \(outcome.restoredWeightsCount) weights from iCloud."
                return true
            }
        } else if cloudHasData {
            // Check if iCloud holds a newer snapshot with additional records not present locally
            let localLastTS = defaults.double(forKey: Keys.localLastBackupTimestamp)
            let cloudIsNewer = snapshot.ts > (localLastTS + 10.0)
            let cloudHasMoreRecords = (snapshot.fasts.count > localFastsCount) || (snapshot.weights.count > localWeightsCount)

            if cloudIsNewer && cloudHasMoreRecords {
                let backupDateStr = Date(timeIntervalSince1970: snapshot.ts)
                    .formatted(date: .abbreviated, time: .shortened)
                pendingCloudBackupSummary = "An iCloud backup from \(backupDateStr) contains \(snapshot.fasts.count) fasts and \(snapshot.weights.count) weight entries (local has \(localFastsCount) fasts and \(localWeightsCount) weights)."
                showingNewerBackupPrompt = true
            }
        }
        return false
    }

    /// Called whenever `scenePhase == .active` to pull the latest iCloud KVS state.
    @MainActor
    func handleAppBecameActive(
        context: ModelContext,
        timerManager: TimerManager,
        themeManager: ThemeManager
    ) {
        self.modelContextRef = context
        self.timerManagerRef = timerManager
        self.themeManagerRef = themeManager

        _ = kvStore.synchronize()
        refreshCloudMetadataFromStore()
    }

    // MARK: - Debounced Automatic Backup

    /// Schedules a debounced automatic iCloud backup (`1.5s` delay) whenever fasting logs, weight entries, or settings change.
    @MainActor
    func scheduleAutoBackup(
        context: ModelContext? = nil,
        timerManager: TimerManager? = nil,
        themeManager: ThemeManager? = nil
    ) {
        if let context { self.modelContextRef = context }
        if let timerManager { self.timerManagerRef = timerManager }
        if let themeManager { self.themeManagerRef = themeManager }

        guard isAutoBackupEnabled else { return }

        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000) // 1.5s debounce
            guard !Task.isCancelled, let self else { return }
            guard let ctx = self.modelContextRef,
                  let tm = self.timerManagerRef,
                  let thm = self.themeManagerRef else {
                return
            }
            _ = self.performBackupNow(
                context: ctx,
                timerManager: tm,
                themeManager: thm,
                isAutomatic: true
            )
        }
    }

    // MARK: - Manual & Automatic Backup Execution

    /// Serializes all `FastRecord`s, `WeightRecord`s, active fast timer state, and `ThemeManager` preferences
    /// into a compact JSON payload, compresses it with `.lzfse`, writes it to `NSUbiquitousKeyValueStore.default`,
    /// and calls `synchronize()`.
    @MainActor
    @discardableResult
    func performBackupNow(
        context: ModelContext,
        timerManager: TimerManager,
        themeManager: ThemeManager,
        isAutomatic: Bool = false
    ) -> Bool {
        self.modelContextRef = context
        self.timerManagerRef = timerManager
        self.themeManagerRef = themeManager

        isBusy = true
        defer { isBusy = false }

        do {
            let fastDescriptor = FetchDescriptor<FastRecord>(
                sortBy: [SortDescriptor(\FastRecord.startDate, order: .forward)]
            )
            let weightDescriptor = FetchDescriptor<WeightRecord>(
                sortBy: [SortDescriptor(\WeightRecord.date, order: .forward)]
            )

            let allFasts = try context.fetch(fastDescriptor)
            let allWeights = try context.fetch(weightDescriptor)

            // Guard against automatic backups wiping non-empty iCloud data if local storage is missing records
            if isAutomatic {
                let existingCloudFasts = max(cloudFastsCount, Int(kvStore.longLong(forKey: Keys.cloudFastsCountKey)))
                let existingCloudWeights = max(cloudWeightsCount, Int(kvStore.longLong(forKey: Keys.cloudWeightsCountKey)))
                if (allFasts.isEmpty && existingCloudFasts > 0) || (allWeights.isEmpty && existingCloudWeights > 0) {
                    statusMessage = "Auto-backup paused to protect existing iCloud backup (\(existingCloudFasts) fasts, \(existingCloudWeights) weights)."
                    return false
                }
            }

            let compactFasts: [CompactFastBackupItem] = allFasts.map { record in
                CompactFastBackupItem(
                    s: record.startDate.timeIntervalSince1970.rounded(),
                    e: record.endDate?.timeIntervalSince1970.rounded(),
                    c: record.isCompleted ? 1 : 0,
                    z: record.targetZone,
                    n: record.note
                )
            }

            let compactWeights: [CompactWeightBackupItem] = allWeights.map { record in
                CompactWeightBackupItem(
                    d: record.date.timeIntervalSince1970.rounded(),
                    w: (record.weightKg * 100.0).rounded() / 100.0
                )
            }

            let settingsPayload = CompactSettingsBackupPayload(
                selectedPaletteRaw: themeManager.currentTheme.rawValue,
                weightUnitRaw: themeManager.weightUnit.rawValue,
                goalWeightKg: themeManager.goalWeightKg,
                syncHealthKitAutomatically: themeManager.syncHealthKitAutomatically,
                zoneMilestoneAlertsEnabled: themeManager.zoneMilestoneAlertsEnabled,
                fatBurningAlert12hEnabled: themeManager.fatBurningAlert12hEnabled,
                ketosisAlert18hEnabled: themeManager.ketosisAlert18hEnabled,
                activeFastStartEpoch: timerManager.activeFastStartDate?.timeIntervalSince1970,
                targetFastHours: timerManager.targetFastHours,
                targetFastZone: timerManager.targetFastZone,
                selectedPresetId: timerManager.selectedPresetId
            )

            let nowEpoch = Date.now.timeIntervalSince1970
            let snapshot = FastDiICloudBackupSnapshot(
                v: FastDiICloudBackupSnapshot.currentSchemaVersion,
                ts: nowEpoch,
                appVersion: AppBuildInfo.version,
                fasts: compactFasts,
                weights: compactWeights,
                settings: settingsPayload
            )

            let encoder = JSONEncoder()
            let rawJSONData = try encoder.encode(snapshot)
            self.uncompressedPayloadBytes = rawJSONData.count

            // Compress with Apple's native LZFSE algorithm (typically 75-85% reduction on JSON arrays)
            let compressedData = (try? (rawJSONData as NSData).compressed(using: .lzfse) as Data) ?? rawJSONData
            let payloadByteCount = compressedData.count

            // Guard against exceeding the 1 MB (1,048,576 bytes) NSUbiquitousKeyValueStore limit
            let maxSafePayloadBytes = 980_000
            guard payloadByteCount <= maxSafePayloadBytes else {
                let err = "Backup payload (\(payloadByteCount / 1024) KB) exceeds iCloud Key-Value Store's 1,024 KB limit. Use CSV Export for full archive."
                lastErrorMessage = err
                statusMessage = err
                return false
            }

            if compressedData.count < rawJSONData.count {
                kvStore.set(compressedData, forKey: Keys.compressedPayloadKey)
                kvStore.removeObject(forKey: Keys.rawPayloadKey)
            } else {
                kvStore.set(rawJSONData, forKey: Keys.rawPayloadKey)
                kvStore.removeObject(forKey: Keys.compressedPayloadKey)
            }

            kvStore.set(nowEpoch, forKey: Keys.cloudTimestampKey)
            kvStore.set(Int64(payloadByteCount), forKey: Keys.cloudBytesKey)
            kvStore.set(Int64(compactFasts.count), forKey: Keys.cloudFastsCountKey)
            kvStore.set(Int64(compactWeights.count), forKey: Keys.cloudWeightsCountKey)

            let syncQueued = kvStore.synchronize()

            let backupDate = Date(timeIntervalSince1970: nowEpoch)
            self.hasCloudBackup = true
            self.lastBackupDate = backupDate
            self.compressedPayloadBytes = payloadByteCount
            self.cloudFastsCount = compactFasts.count
            self.cloudWeightsCount = compactWeights.count
            self.lastErrorMessage = nil

            defaults.set(nowEpoch, forKey: Keys.localLastBackupTimestamp)
            defaults.set(payloadByteCount, forKey: Keys.localLastPayloadBytes)

            let prefix = isAutomatic ? "Auto-backed up to iCloud" : "Backed up to iCloud"
            statusMessage = "\(prefix) • \(compactFasts.count) fasts, \(compactWeights.count) weights (\(formattedQuotaUsage))\(syncQueued ? "" : " • Pending iCloud sync")"
            return true
        } catch {
            let err = "iCloud backup failed: \(error.localizedDescription)"
            lastErrorMessage = err
            statusMessage = err
            return false
        }
    }

    // MARK: - Restore from iCloud Key-Value Store

    /// Restores fasting history, weight logs, active timer state, and user settings from `NSUbiquitousKeyValueStore`
    /// with timestamp deduplication so existing records are never duplicated.
    @MainActor
    @discardableResult
    func restoreFromICloud(
        context: ModelContext,
        timerManager: TimerManager,
        themeManager: ThemeManager,
        overwriteSettings: Bool = true
    ) -> ICloudRestoreOutcome {
        self.modelContextRef = context
        self.timerManagerRef = timerManager
        self.themeManagerRef = themeManager

        isBusy = true
        defer { isBusy = false }

        _ = kvStore.synchronize()
        refreshCloudMetadataFromStore()

        guard let snapshot = decodeCloudSnapshot() else {
            let msg = "No iCloud backup found for FastDi on this Apple ID."
            lastErrorMessage = msg
            statusMessage = msg
            return ICloudRestoreOutcome(
                success: false,
                restoredFastsCount: 0,
                restoredWeightsCount: 0,
                message: msg
            )
        }

        // 1. Restore FastRecord entries with O(1) bucketed deduplication (matching startDate & endDate within ±60 seconds)
        let existingFasts = (try? context.fetch(FetchDescriptor<FastRecord>())) ?? []
        var fastBuckets: [Int: [(start: TimeInterval, end: TimeInterval, record: FastRecord)]] = [:]
        fastBuckets.reserveCapacity(existingFasts.count)
        for fast in existingFasts {
            let s = fast.startDate.timeIntervalSince1970
            let e = (fast.endDate ?? fast.startDate).timeIntervalSince1970
            let bucket = Int((s / 60.0).rounded(.down))
            fastBuckets[bucket, default: []].append((s, e, fast))
        }

        var insertedFasts = 0
        var backfilledNotes = 0
        for item in snapshot.fasts {
            let itemStart = item.s
            let itemEnd = item.e ?? item.s
            let bucket = Int((itemStart / 60.0).rounded(.down))
            var matchedRecord: FastRecord?
            for b in (bucket - 1)...(bucket + 1) {
                if let entries = fastBuckets[b],
                   let match = entries.first(where: { abs($0.start - itemStart) <= 60.0 && abs($0.end - itemEnd) <= 60.0 }) {
                    matchedRecord = match.record
                    break
                }
            }
            if let localRecord = matchedRecord {
                let localNoteTrimmed = localRecord.note?.trimmingCharacters(in: .whitespacesAndNewlines)
                let backupNoteTrimmed = item.n?.trimmingCharacters(in: .whitespacesAndNewlines)
                if (localNoteTrimmed == nil || localNoteTrimmed?.isEmpty == true),
                   let backupNote = backupNoteTrimmed, !backupNote.isEmpty {
                    localRecord.note = backupNote
                    backfilledNotes += 1
                }
                continue
            }

            let record = FastRecord(
                startDate: Date(timeIntervalSince1970: item.s),
                endDate: item.e.map { Date(timeIntervalSince1970: $0) },
                isCompleted: item.c != 0,
                targetZone: item.z,
                note: item.n
            )
            fastBuckets[bucket, default: []].append((itemStart, itemEnd, record))
            context.insert(record)
            insertedFasts += 1
        }

        // 2. Restore WeightRecord entries with O(1) bucketed deduplication (matching timestamp within ±90 seconds)
        let existingWeights = (try? context.fetch(FetchDescriptor<WeightRecord>())) ?? []
        var weightBuckets: [Int: [TimeInterval]] = [:]
        weightBuckets.reserveCapacity(existingWeights.count)
        for weight in existingWeights {
            let ts = weight.date.timeIntervalSince1970
            let bucket = Int((ts / 90.0).rounded(.down))
            weightBuckets[bucket, default: []].append(ts)
        }

        var insertedWeights = 0
        for item in snapshot.weights {
            guard item.w > 0 else { continue }
            let bucket = Int((item.d / 90.0).rounded(.down))
            var isDuplicate = false
            for b in (bucket - 1)...(bucket + 1) {
                if let entries = weightBuckets[b],
                   entries.contains(where: { abs($0 - item.d) <= 90.0 }) {
                    isDuplicate = true
                    break
                }
            }
            if isDuplicate { continue }

            weightBuckets[bucket, default: []].append(item.d)
            let record = WeightRecord(
                date: Date(timeIntervalSince1970: item.d),
                weightKg: item.w
            )
            context.insert(record)
            insertedWeights += 1
        }

        if insertedFasts > 0 || insertedWeights > 0 || backfilledNotes > 0 {
            try? context.save()
        }
        if insertedFasts > 0 {
            timerManager.refreshLastCompletedFast(from: context)
        }

        // 3. Restore User Preferences, Goal Weight, Theme, and Active Fast Timer
        if overwriteSettings {
            let s = snapshot.settings
            if let palette = AppThemePalette(rawValue: s.selectedPaletteRaw) {
                themeManager.currentTheme = palette
            }
            if let unit = WeightUnit(rawValue: s.weightUnitRaw) {
                themeManager.weightUnit = unit
            }
            if s.goalWeightKg > 0 {
                themeManager.goalWeightKg = s.goalWeightKg
            }
            themeManager.syncHealthKitAutomatically = s.syncHealthKitAutomatically
            themeManager.zoneMilestoneAlertsEnabled = s.zoneMilestoneAlertsEnabled
            themeManager.fatBurningAlert12hEnabled = s.fatBurningAlert12hEnabled
            themeManager.ketosisAlert18hEnabled = s.ketosisAlert18hEnabled

            timerManager.targetFastHours = s.targetFastHours
            timerManager.targetFastZone = s.targetFastZone
            timerManager.selectedPresetId = s.selectedPresetId

            var startedActiveFast = false
            if !timerManager.isFasting, let activeStartEpoch = s.activeFastStartEpoch, activeStartEpoch > 0 {
                let startDate = Date(timeIntervalSince1970: activeStartEpoch)
                if startDate <= Date.now {
                    timerManager.startFast(startDate: startDate)
                    themeManager.syncMilestoneNotifications(activeFastStartDate: timerManager.activeFastStartDate)
                    startedActiveFast = true
                }
            }
            if !startedActiveFast {
                timerManager.syncWidgetSharedState(reloadTimeline: true)
            }
        }

        let backupDate = Date(timeIntervalSince1970: snapshot.ts)
        self.hasCloudBackup = true
        self.lastBackupDate = backupDate
        self.cloudFastsCount = snapshot.fasts.count
        self.cloudWeightsCount = snapshot.weights.count
        self.lastErrorMessage = nil
        self.showingNewerBackupPrompt = false

        defaults.set(snapshot.ts, forKey: Keys.localLastBackupTimestamp)

        let summaryMessage: String
        if insertedFasts == 0 && insertedWeights == 0 {
            summaryMessage = "All \(snapshot.fasts.count) fasts and \(snapshot.weights.count) weights from iCloud are already up to date on this device."
        } else {
            summaryMessage = "Restored \(insertedFasts) fast\(insertedFasts == 1 ? "" : "s") and \(insertedWeights) weight\(insertedWeights == 1 ? "" : "s") from iCloud backup (\(backupDate.formatted(date: .abbreviated, time: .shortened)))."
        }

        statusMessage = summaryMessage
        return ICloudRestoreOutcome(
            success: true,
            restoredFastsCount: insertedFasts,
            restoredWeightsCount: insertedWeights,
            message: summaryMessage
        )
    }

    // MARK: - Private Decoding & External Notification Handling

    private func decodeCloudSnapshot() -> FastDiICloudBackupSnapshot? {
        if let compressedData = kvStore.data(forKey: Keys.compressedPayloadKey) {
            self.compressedPayloadBytes = compressedData.count
            if let decompressedData = try? (compressedData as NSData).decompressed(using: .lzfse) as Data,
               let snapshot = try? JSONDecoder().decode(FastDiICloudBackupSnapshot.self, from: decompressedData) {
                self.uncompressedPayloadBytes = decompressedData.count
                return snapshot
            }
            // Fallback in case uncompressed JSON was stored under compressedPayloadKey
            if let snapshot = try? JSONDecoder().decode(FastDiICloudBackupSnapshot.self, from: compressedData) {
                self.uncompressedPayloadBytes = compressedData.count
                return snapshot
            }
        }

        if let rawData = kvStore.data(forKey: Keys.rawPayloadKey),
           let snapshot = try? JSONDecoder().decode(FastDiICloudBackupSnapshot.self, from: rawData) {
            self.compressedPayloadBytes = rawData.count
            self.uncompressedPayloadBytes = rawData.count
            return snapshot
        }

        return nil
    }

    private func refreshCloudMetadataFromStore() {
        let cloudTS = kvStore.double(forKey: Keys.cloudTimestampKey)
        if cloudTS > 0 {
            let cloudDate = Date(timeIntervalSince1970: cloudTS)
            if let current = lastBackupDate {
                if cloudDate > current {
                    lastBackupDate = cloudDate
                }
            } else {
                lastBackupDate = cloudDate
            }
        }

        let cloudBytes = Int(kvStore.longLong(forKey: Keys.cloudBytesKey))
        if cloudBytes > 0 {
            compressedPayloadBytes = cloudBytes
            hasCloudBackup = true
        } else if let data = kvStore.data(forKey: Keys.compressedPayloadKey) {
            compressedPayloadBytes = data.count
            hasCloudBackup = true
        } else if let raw = kvStore.data(forKey: Keys.rawPayloadKey) {
            compressedPayloadBytes = raw.count
            hasCloudBackup = true
        } else {
            hasCloudBackup = cloudTS > 0
        }

        let fastsCount = Int(kvStore.longLong(forKey: Keys.cloudFastsCountKey))
        let weightsCount = Int(kvStore.longLong(forKey: Keys.cloudWeightsCountKey))
        if hasCloudBackup {
            cloudFastsCount = max(0, fastsCount)
            cloudWeightsCount = max(0, weightsCount)
        }
    }

    private func observeExternalKVStoreChanges() {
        notificationObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kvStore,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            let reasonRaw = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int

            Task { @MainActor in
                self.refreshCloudMetadataFromStore()

                if reasonRaw == NSUbiquitousKeyValueStoreQuotaViolationChange {
                    let err = "iCloud Key-Value Store 1 MB quota exceeded."
                    self.lastErrorMessage = err
                    self.statusMessage = err
                    return
                }

                if reasonRaw == NSUbiquitousKeyValueStoreAccountChange {
                    self.statusMessage = "iCloud account changed • Tap Restore or Back Up Now."
                    return
                }

                // Server or initial sync change arrived
                guard let ctx = self.modelContextRef,
                      let tm = self.timerManagerRef,
                      let thm = self.themeManagerRef,
                      let snapshot = self.decodeCloudSnapshot() else {
                    return
                }

                let localFastsCount = (try? ctx.fetchCount(FetchDescriptor<FastRecord>())) ?? 0
                let localWeightsCount = (try? ctx.fetchCount(FetchDescriptor<WeightRecord>())) ?? 0
                let isLocalEmpty = (localFastsCount == 0 && localWeightsCount == 0 && !tm.isFasting)

                let cloudHasData = !snapshot.fasts.isEmpty || !snapshot.weights.isEmpty || snapshot.settings.activeFastStartEpoch != nil
                if isLocalEmpty && cloudHasData {
                    _ = self.restoreFromICloud(
                        context: ctx,
                        timerManager: tm,
                        themeManager: thm,
                        overwriteSettings: true
                    )
                } else {
                    let backupDateStr = Date(timeIntervalSince1970: snapshot.ts)
                        .formatted(date: .abbreviated, time: .shortened)
                    self.statusMessage = "iCloud snapshot updated (\(backupDateStr)) • \(snapshot.fasts.count) fasts, \(snapshot.weights.count) weights."
                }
            }
        }
    }
}
