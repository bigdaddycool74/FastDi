import Foundation
import SwiftData

/// Preferred unit for displaying and entering body mass.
enum WeightUnit: String, CaseIterable, Codable, Identifiable {
    case kg = "kg"
    case lbs = "lbs"

    var id: String { rawValue }

    private static let kgToLbsFactor: Double = 2.20462262185

    func fromKilograms(_ kg: Double) -> Double {
        switch self {
        case .kg: return kg
        case .lbs: return kg * Self.kgToLbsFactor
        }
    }

    func toKilograms(_ value: Double) -> Double {
        switch self {
        case .kg: return value
        case .lbs: return value / Self.kgToLbsFactor
        }
    }
}

@Model
final class WeightRecord {
    @Attribute(.unique) var id: UUID
    var date: Date
    var weightKg: Double

    init(
        id: UUID = UUID(),
        date: Date = .now,
        weightKg: Double
    ) {
        self.id = id
        self.date = date
        self.weightKg = weightKg
    }

    /// Returns the weight value converted to the requested unit.
    func weight(in unit: WeightUnit) -> Double {
        unit.fromKilograms(weightKg)
    }

    /// Formatted string with 1 decimal place and unit suffix.
    func formattedWeight(in unit: WeightUnit) -> String {
        let converted = weight(in: unit)
        return String(format: "%.1f %@", converted, unit.rawValue)
    }
}
