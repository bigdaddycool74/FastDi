import Foundation
import HealthKit
import Observation
import SwiftData

/// Represents a recent Apple Watch / Apple Health workout session surfaced on the FastDi dashboard.
struct AppleWatchWorkoutSummary: Identifiable, Equatable {
    let id: UUID
    let activityName: String
    let systemIcon: String
    let startDate: Date
    let endDate: Date
    let durationMinutes: Int
    let activeEnergyKcal: Double
    let sourceName: String
}

/// Summary returned after a manual or automatic two-way Apple Health sync.
struct HealthKitSyncResult {
    let importedWeightCount: Int
    let todayActiveCalories: Double
    let workoutCount: Int

    var todayActiveEnergyKcal: Double { todayActiveCalories }
    var workoutsCount: Int { workoutCount }
}

@Observable
final class HealthKitManager {
    private enum StorageKeys {
        static let hasConnectedHealthKit = "fasting.hasConnectedHealthKit"
        static let lastSyncTimestamp = "fasting.lastHealthKitSyncTimestamp"
    }

    private let healthStore: HKHealthStore?
    private let defaults: UserDefaults

    /// Whether HealthKit is supported on the current device.
    let isHealthDataAvailable: Bool

    /// Backward-compatible flag indicating whether Apple Health is currently disconnected (standalone local mode).
    var isStandalone: Bool {
        !isAuthorizedOrConnected
    }

    /// Current write authorization state for `HKQuantityType(.bodyMass)`.
    private(set) var authorizationStatus: HKAuthorizationStatus = .notDetermined

    /// Whether the user has completed the Apple Health authorization flow.
    private(set) var hasCompletedAuthorizationPrompt: Bool

    /// Whether a background or manual HealthKit sync is currently running.
    private(set) var isSyncing: Bool = false

    /// Timestamp of the last completed Apple Health sync.
    private(set) var lastSyncDate: Date?

    /// Count of weight records imported from Apple Health in the most recent sync.
    private(set) var lastImportedWeightCount: Int = 0

    /// Today's cumulative Active Energy Burned (`kcal`) read from Apple Watch / Apple Health.
    private(set) var todayActiveEnergyKcal: Double = 0.0

    /// Most recent workouts read from Apple Watch / Apple Health.
    private(set) var recentWorkouts: [AppleWatchWorkoutSummary] = []

    /// Human-readable status or error message from the latest HealthKit operation.
    private(set) var statusMessage: String

    /// Optional error message if the last HealthKit authorization or write operation failed.
    private(set) var lastErrorMessage: String? = nil

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let available = HKHealthStore.isHealthDataAvailable()
        self.isHealthDataAvailable = available
        self.healthStore = available ? HKHealthStore() : nil
        self.hasCompletedAuthorizationPrompt = defaults.bool(forKey: StorageKeys.hasConnectedHealthKit)

        let savedSyncTS = defaults.double(forKey: StorageKeys.lastSyncTimestamp)
        self.lastSyncDate = savedSyncTS > 0 ? Date(timeIntervalSince1970: savedSyncTS) : nil
        self.statusMessage = "All fasting sessions and weight entries are stored on-device via SwiftData and synced two-way with Apple Health."

        refreshAuthorizationStatus()
    }

    // MARK: - HealthKit Types

    private var bodyMassType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .bodyMass)
    }

    private var activeEnergyType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)
    }

    private var workoutType: HKWorkoutType {
        HKObjectType.workoutType()
    }

    // MARK: - Authorization Status

    /// Queries the current sharing authorization status for `.bodyMass`.
    func refreshAuthorizationStatus() {
        guard let healthStore, let bodyMassType else {
            authorizationStatus = .notDetermined
            return
        }
        authorizationStatus = healthStore.authorizationStatus(for: bodyMassType)
        if authorizationStatus == .sharingAuthorized && !hasCompletedAuthorizationPrompt {
            hasCompletedAuthorizationPrompt = true
            defaults.set(true, forKey: StorageKeys.hasConnectedHealthKit)
        }
    }

    /// True when write permission for Body Mass is explicitly granted.
    var isAuthorizedToWriteBodyMass: Bool {
        authorizationStatus == .sharingAuthorized
    }

    /// True when the user has connected Apple Health (either write-authorized or read-authorized after prompt).
    var isAuthorizedOrConnected: Bool {
        isHealthDataAvailable && (authorizationStatus == .sharingAuthorized || hasCompletedAuthorizationPrompt)
    }

    var storageModeLabel: String {
        isAuthorizedOrConnected ? "Apple Health + SwiftData" : "Local-First Storage"
    }

    /// Requests read permissions for Body Mass, Active Energy Burned, and Workouts,
    /// and write permissions for Body Mass (`HKQuantityType(.bodyMass)`).
    @MainActor
    func requestAuthorization() async -> Bool {
        guard let healthStore, let bodyMassType, let activeEnergyType else {
            let msg = "Apple Health is not available on this device."
            statusMessage = msg
            lastErrorMessage = msg
            return false
        }

        let typesToShare: Set<HKSampleType> = [bodyMassType]
        let typesToRead: Set<HKObjectType> = [
            bodyMassType,
            activeEnergyType,
            workoutType
        ]

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            lastErrorMessage = nil
            hasCompletedAuthorizationPrompt = true
            defaults.set(true, forKey: StorageKeys.hasConnectedHealthKit)
            refreshAuthorizationStatus()

            if authorizationStatus == .sharingAuthorized {
                statusMessage = "Connected to Apple Health (Two-Way Sync Active)."
            } else {
                statusMessage = "Apple Health read access connected (enable Body Mass write in Settings → Health if needed)."
            }
            return true
        } catch {
            let err = "HealthKit authorization error: \(error.localizedDescription)"
            statusMessage = err
            lastErrorMessage = err
            return false
        }
    }

    // MARK: - Full Two-Way Sync (Read Weights, Active Energy Burned & Apple Watch Workouts)

    /// Performs a complete pull from Apple Health:
    /// 1) Imports external Body Mass entries into SwiftData (deduplicating FastDi's own samples and matching dates)
    /// 2) Fetches today's cumulative Active Energy Burned (`kcal`)
    /// 3) Fetches recent Apple Watch workouts
    @MainActor
    @discardableResult
    func syncAllFromAppleHealth(context: ModelContext) async -> HealthKitSyncResult {
        guard isHealthDataAvailable else {
            return HealthKitSyncResult(importedWeightCount: 0, todayActiveCalories: 0, workoutCount: 0)
        }

        refreshAuthorizationStatus()
        if !isAuthorizedOrConnected {
            let connected = await requestAuthorization()
            if !connected {
                return HealthKitSyncResult(importedWeightCount: 0, todayActiveCalories: 0, workoutCount: 0)
            }
        }

        isSyncing = true
        defer { isSyncing = false }

        async let importedWeightsTask = importWeightsFromAppleHealth(context: context)
        async let activeCaloriesTask = fetchTodayActiveEnergyBurned()
        async let workoutsTask = fetchRecentWorkouts(limit: 5)

        let importedWeights = await importedWeightsTask
        let activeCalories = await activeCaloriesTask
        let workouts = await workoutsTask

        let now = Date.now
        lastErrorMessage = nil
        lastSyncDate = now
        lastImportedWeightCount = importedWeights
        defaults.set(now.timeIntervalSince1970, forKey: StorageKeys.lastSyncTimestamp)

        if importedWeights > 0 {
            statusMessage = "Synced Apple Health • Imported \(importedWeights) new weight\(importedWeights == 1 ? "" : "s")."
        } else {
            statusMessage = "Synced with Apple Health • Weight & Apple Watch activity up to date."
        }

        return HealthKitSyncResult(
            importedWeightCount: importedWeights,
            todayActiveCalories: activeCalories,
            workoutCount: workouts.count
        )
    }

    /// Reads historical and new Body Mass samples from Apple Health and inserts them into SwiftData,
    /// deduplicating by `HKSource.default()` (so FastDi never re-imports its own entries) and by timestamp.
    @MainActor
    func importWeightsFromAppleHealth(context: ModelContext) async -> Int {
        guard let healthStore, let bodyMassType else { return 0 }

        let samples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(
                sampleType: bodyMassType,
                predicate: nil,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, results, _ in
                let quantitySamples = (results as? [HKQuantitySample]) ?? []
                continuation.resume(returning: quantitySamples)
            }
            healthStore.execute(query)
        }

        guard !samples.isEmpty else { return 0 }

        let defaultSource = HKSource.default()
        let appBundleId = Bundle.main.bundleIdentifier ?? "com.bigdaddycool74.FastDi"

        let existingRecords = (try? context.fetch(FetchDescriptor<WeightRecord>())) ?? []
        var existingTimestamps: [TimeInterval] = existingRecords.map { $0.date.timeIntervalSince1970 }
        var seenMinuteKeys = Set<Int>(existingRecords.map { Int(($0.date.timeIntervalSince1970 / 60.0).rounded()) })

        let kiloUnit = HKUnit.gramUnit(with: .kilo)
        var importedCount = 0

        for sample in samples {
            // 1. Skip samples written by FastDi itself (via HKSource.default(), bundle identifier, or metadata tag)
            let sampleSource = sample.sourceRevision.source
            if sampleSource == defaultSource || sampleSource.bundleIdentifier == appBundleId {
                continue
            }
            if let origin = sample.metadata?["FastDiOrigin"] as? String, origin == "FastDi" {
                continue
            }

            let weightKg = sample.quantity.doubleValue(for: kiloUnit)
            guard weightKg > 0 else { continue }

            let sampleTime = sample.startDate.timeIntervalSince1970
            let minuteKey = Int((sampleTime / 60.0).rounded())

            // 2. Deduplicate against existing SwiftData WeightRecord timestamps (within same minute or ±90s)
            if seenMinuteKeys.contains(minuteKey) {
                continue
            }
            let hasCloseTimestamp = existingTimestamps.contains { abs($0 - sampleTime) <= 90.0 }
            if hasCloseTimestamp {
                continue
            }

            seenMinuteKeys.insert(minuteKey)
            existingTimestamps.append(sampleTime)

            let record = WeightRecord(date: sample.startDate, weightKg: weightKg)
            context.insert(record)
            importedCount += 1
        }

        if importedCount > 0 {
            try? context.save()
        }

        return importedCount
    }

    /// Fetches today's cumulative Active Energy Burned (`kcal`) from Apple Watch / Apple Health.
    @MainActor
    @discardableResult
    func fetchTodayActiveEnergyBurned() async -> Double {
        guard let healthStore, let activeEnergyType else { return 0.0 }

        let startOfToday = Calendar.current.startOfDay(for: Date.now)
        let predicate = HKQuery.predicateForSamples(withStart: startOfToday, end: Date.now, options: .strictStartDate)

        let burnedKcal: Double = await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: activeEnergyType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                let kcal = statistics?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0.0
                continuation.resume(returning: kcal)
            }
            healthStore.execute(query)
        }

        self.todayActiveEnergyKcal = burnedKcal
        return burnedKcal
    }

    /// Fetches recent workouts recorded by Apple Watch / Apple Health over the last 14 days.
    @MainActor
    @discardableResult
    func fetchRecentWorkouts(limit: Int = 5) async -> [AppleWatchWorkoutSummary] {
        guard let healthStore else { return [] }

        let twoWeeksAgo = Calendar.current.date(byAdding: .day, value: -14, to: Date.now) ?? .distantPast
        let predicate = HKQuery.predicateForSamples(withStart: twoWeeksAgo, end: Date.now, options: .strictStartDate)
        let activeEnergyType = self.activeEnergyType

        let summaries: [AppleWatchWorkoutSummary] = await withCheckedContinuation { continuation in
            let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(
                sampleType: self.workoutType,
                predicate: predicate,
                limit: limit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                let workouts = (samples as? [HKWorkout]) ?? []
                let mapped: [AppleWatchWorkoutSummary] = workouts.map { workout in
                    let meta = Self.workoutActivityMetadata(for: workout.workoutActivityType)
                    let durationMins = max(1, Int((workout.duration / 60.0).rounded()))
                    let energyKcal: Double = {
                        if let activeEnergyType,
                           let stats = workout.statistics(for: activeEnergyType),
                           let sum = stats.sumQuantity() {
                            return sum.doubleValue(for: .kilocalorie())
                        }
                        return 0.0
                    }()
                    return AppleWatchWorkoutSummary(
                        id: workout.uuid,
                        activityName: meta.name,
                        systemIcon: meta.icon,
                        startDate: workout.startDate,
                        endDate: workout.endDate,
                        durationMinutes: durationMins,
                        activeEnergyKcal: energyKcal,
                        sourceName: workout.sourceRevision.source.name
                    )
                }
                continuation.resume(returning: mapped)
            }
            healthStore.execute(query)
        }

        self.recentWorkouts = summaries
        return summaries
    }

    // MARK: - Write Weight to Apple Health

    /// Writes a body mass measurement in kilograms (`HKQuantityType(.bodyMass)`) to Apple Health.
    @MainActor
    @discardableResult
    func writeWeight(weightKg: Double, date: Date = .now) async -> Bool {
        await saveWeight(weightKg: weightKg, date: date)
    }

    /// Writes a body mass measurement in kilograms (`HKQuantityType(.bodyMass)`) to Apple Health.
    @MainActor
    @discardableResult
    func saveWeight(weightKg: Double, date: Date = .now) async -> Bool {
        guard let healthStore, let bodyMassType else {
            statusMessage = "Apple Health is unavailable on this device."
            return false
        }

        refreshAuthorizationStatus()
        if authorizationStatus == .notDetermined {
            let granted = await requestAuthorization()
            if !granted { return false }
        }

        guard authorizationStatus == .sharingAuthorized else {
            statusMessage = "Enable Body Mass write access in iOS Settings → Health → Data Access → FastDi."
            return false
        }

        let kiloUnit = HKUnit.gramUnit(with: .kilo)
        let quantity = HKQuantity(unit: kiloUnit, doubleValue: weightKg)
        let metadata: [String: Any] = [
            "FastDiOrigin": "FastDi",
            HKMetadataKeyExternalUUID: UUID().uuidString
        ]
        let sample = HKQuantitySample(
            type: bodyMassType,
            quantity: quantity,
            start: date,
            end: date,
            metadata: metadata
        )

        do {
            try await healthStore.save(sample)
            let now = Date.now
            lastErrorMessage = nil
            lastSyncDate = now
            defaults.set(now.timeIntervalSince1970, forKey: StorageKeys.lastSyncTimestamp)
            statusMessage = String(format: "Saved %.1f kg to Apple Health.", weightKg)
            return true
        } catch {
            let err = "Failed to write weight to Apple Health: \(error.localizedDescription)"
            statusMessage = err
            lastErrorMessage = err
            return false
        }
    }

    // MARK: - Activity Type Mapping

    private static func workoutActivityMetadata(for type: HKWorkoutActivityType) -> (name: String, icon: String) {
        switch type {
        case .running:
            return ("Running", "figure.run")
        case .walking:
            return ("Walking", "figure.walk")
        case .cycling:
            return ("Cycling", "figure.outdoor.cycle")
        case .traditionalStrengthTraining, .functionalStrengthTraining:
            return ("Strength Training", "dumbbell.fill")
        case .highIntensityIntervalTraining:
            return ("HIIT", "flame.fill")
        case .swimming:
            return ("Swimming", "figure.pool.swim")
        case .yoga:
            return ("Yoga", "figure.mind.and.body")
        case .hiking:
            return ("Hiking", "figure.hiking")
        case .rowing:
            return ("Rowing", "figure.rower")
        case .elliptical:
            return ("Elliptical", "figure.elliptical")
        case .stairClimbing:
            return ("Stair Stepper", "figure.stair.stepper")
        case .coreTraining:
            return ("Core Training", "figure.core.training")
        case .pilates:
            return ("Pilates", "figure.pilates")
        case .mixedCardio, .cardioDance:
            return ("Cardio", "heart.circle.fill")
        default:
            return ("Workout", "applewatch")
        }
    }
}
