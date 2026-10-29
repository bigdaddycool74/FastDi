import Foundation
import Observation

/// Standalone local-first data coordinator.
/// HealthKit queries and writes are intentionally disabled so all weight and fasting records
/// live 100% on-device in SwiftData without requiring Apple Developer HealthKit entitlements
/// (ensuring clean SideStore / AltStore sideloading).
@Observable
final class HealthKitManager {
    /// Indicates the app is operating in 100% on-device SwiftData standalone mode.
    let isStandalone: Bool = true

    /// Status label displayed in UI if referenced.
    let storageModeLabel: String = "Local-First Storage"

    /// Descriptive subtext explaining standalone on-device persistence.
    let statusMessage: String = "All fasting sessions and weight entries are securely stored on-device via SwiftData. 100% private with zero cloud tracking."

    init() {}

    /// No-op in standalone SwiftData mode.
    func refreshAuthorizationStatus() {}

    /// No-op in standalone SwiftData mode; weight entries are persisted directly via SwiftData `ModelContext`.
    @MainActor
    @discardableResult
    func writeWeight(weightKg: Double, date: Date = .now) async -> Bool {
        true
    }

    /// No-op in standalone SwiftData mode; weight entries are persisted directly via SwiftData `ModelContext`.
    @MainActor
    @discardableResult
    func saveWeight(weightKg: Double, date: Date = .now) async -> Bool {
        true
    }
}
