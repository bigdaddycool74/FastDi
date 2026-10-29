import Foundation
import HealthKit
import Observation

@Observable
final class HealthKitManager {
    private let healthStore: HKHealthStore?

    /// Whether HealthKit is supported on the current device.
    let isHealthDataAvailable: Bool

    /// Current authorization state for writing `HKQuantityType(.bodyMass)`.
    private(set) var authorizationStatus: HKAuthorizationStatus = .notDetermined

    /// Most recent status or error message from HealthKit operations.
    private(set) var statusMessage: String?

    /// Timestamp of the last successful Apple Health write.
    private(set) var lastSyncDate: Date?

    init() {
        let available = HKHealthStore.isHealthDataAvailable()
        self.isHealthDataAvailable = available
        self.healthStore = available ? HKHealthStore() : nil
        refreshAuthorizationStatus()
    }

    private var bodyMassType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .bodyMass)
    }

    /// Queries the current sharing authorization status for `.bodyMass`.
    func refreshAuthorizationStatus() {
        guard let healthStore, let bodyMassType else {
            authorizationStatus = .notDetermined
            return
        }
        authorizationStatus = healthStore.authorizationStatus(for: bodyMassType)
    }

    var isAuthorizedToWriteBodyMass: Bool {
        authorizationStatus == .sharingAuthorized
    }

    /// Requests read and write permission for `HKQuantityType(.bodyMass)` from Apple Health.
    @MainActor
    func requestAuthorization() async -> Bool {
        guard let healthStore, let bodyMassType else {
            statusMessage = "Apple Health is not available on this device."
            return false
        }

        let typesToShare: Set<HKSampleType> = [bodyMassType]
        let typesToRead: Set<HKObjectType> = [bodyMassType]

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            refreshAuthorizationStatus()
            if authorizationStatus == .sharingAuthorized {
                statusMessage = "Connected to Apple Health."
                return true
            } else {
                statusMessage = "Apple Health write permission was not granted."
                return false
            }
        } catch {
            statusMessage = "HealthKit authorization error: \(error.localizedDescription)"
            return false
        }
    }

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
            statusMessage = "Apple Health is unavailable."
            return false
        }

        refreshAuthorizationStatus()
        if authorizationStatus == .notDetermined {
            let granted = await requestAuthorization()
            if !granted { return false }
        }

        guard authorizationStatus == .sharingAuthorized else {
            statusMessage = "Enable Body Mass write access in Settings → Health."
            return false
        }

        let kiloUnit = HKUnit.gramUnit(with: .kilo)
        let quantity = HKQuantity(unit: kiloUnit, doubleValue: weightKg)
        let sample = HKQuantitySample(
            type: bodyMassType,
            quantity: quantity,
            start: date,
            end: date
        )

        do {
            try await healthStore.save(sample)
            lastSyncDate = .now
            statusMessage = String(format: "Synced %.1f kg to Apple Health.", weightKg)
            return true
        } catch {
            statusMessage = "Failed to save weight to Apple Health: \(error.localizedDescription)"
            return false
        }
    }

    /// Reads the latest body mass sample from Apple Health in kilograms.
    @MainActor
    func fetchLatestBodyMassKg() async -> (weightKg: Double, date: Date)? {
        guard let healthStore, let bodyMassType else { return nil }

        return await withCheckedContinuation { continuation in
            let sortDescriptor = NSSortDescriptor(
                key: HKSampleSortIdentifierEndDate,
                ascending: false
            )
            let query = HKSampleQuery(
                sampleType: bodyMassType,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }
                let kg = sample.quantity.doubleValue(for: HKUnit.gramUnit(with: .kilo))
                continuation.resume(returning: (kg, sample.endDate))
            }
            healthStore.execute(query)
        }
    }
}
