import Foundation

/// Pure formatting and counting helper for local SwiftData records displayed in Settings
/// before CSV export or local data reset actions.
struct LocalDataSummary: Equatable {
    let totalFastCount: Int
    let completedFastCount: Int
    let weightCount: Int
    let hasActiveFast: Bool

    init(
        fastRecords: [FastRecord],
        weightRecords: [WeightRecord],
        hasActiveFast: Bool
    ) {
        self.totalFastCount = fastRecords.count
        self.completedFastCount = fastRecords.reduce(0) { $0 + ($1.endDate != nil ? 1 : 0) }
        self.weightCount = weightRecords.count
        self.hasActiveFast = hasActiveFast
    }

    var hasExportableData: Bool {
        completedFastCount > 0 || weightCount > 0
    }

    var hasAnyLocalData: Bool {
        totalFastCount > 0 || weightCount > 0 || hasActiveFast
    }

    var fastsLabel: String {
        Self.pluralize(totalFastCount, singular: "fast", plural: "fasts")
    }

    var completedFastsLabel: String {
        Self.pluralize(completedFastCount, singular: "fast", plural: "fasts")
    }

    var weightsLabel: String {
        Self.pluralize(weightCount, singular: "weight", plural: "weights")
    }

    var exportButtonSubtitle: String {
        guard hasExportableData else {
            return "No completed fasts or weight entries to export"
        }
        return "Exports \(completedFastsLabel) and \(weightsLabel) to CSV"
    }

    var resetButtonSubtitle: String {
        guard hasAnyLocalData else {
            return "No local records stored on this device"
        }
        var parts: [String] = [fastsLabel, weightsLabel]
        if hasActiveFast {
            parts.append("active fast")
        }
        return "Permanently erases \(parts.joined(separator: ", "))"
    }

    var resetConfirmationMessage: String {
        var items: [String] = [fastsLabel, "\(weightsLabel) logged"]
        if hasActiveFast {
            items.append("your currently running fast")
        }
        return "This permanently removes \(items.joined(separator: ", ")) stored on this device. This action cannot be undone."
    }

    private static func pluralize(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }
}
