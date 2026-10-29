import Foundation
import SwiftData

/// Represents a biological fasting stage reached at specific hour thresholds.
enum FastingZone: String, CaseIterable, Codable, Identifiable {
    case anabolic = "Anabolic (0–4h)"
    case catabolic = "Catabolic (4–12h)"
    case fatBurning = "Fat Burning (12–18h)"
    case ketosis = "Ketosis (18–24h)"
    case deepAutophagy = "Autophagy (24h+)"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .anabolic: return "Anabolic"
        case .catabolic: return "Catabolic"
        case .fatBurning: return "Fat Burning"
        case .ketosis: return "Ketosis"
        case .deepAutophagy: return "Autophagy"
        }
    }

    var minimumHours: Double {
        switch self {
        case .anabolic: return 0
        case .catabolic: return 4
        case .fatBurning: return 12
        case .ketosis: return 18
        case .deepAutophagy: return 24
        }
    }

    var targetHours: Double {
        switch self {
        case .anabolic: return 4
        case .catabolic: return 12
        case .fatBurning: return 16
        case .ketosis: return 20
        case .deepAutophagy: return 24
        }
    }

    var subtitle: String {
        switch self {
        case .anabolic:
            return "Digestion & nutrient absorption underway; insulin remains elevated."
        case .catabolic:
            return "Blood sugar stabilizes and glycogen reserves begin depleting."
        case .fatBurning:
            return "Liver glycogen is low; body shifts primarily to lipolysis and ketone production."
        case .ketosis:
            return "Deep ketone utilization for brain and muscle energy with heightened mental clarity."
        case .deepAutophagy:
            return "Cellular recycling and damaged protein clearance peak alongside growth hormone surge."
        }
    }

    var systemIcon: String {
        switch self {
        case .anabolic: return "fork.knife.circle.fill"
        case .catabolic: return "bolt.circle.fill"
        case .fatBurning: return "flame.circle.fill"
        case .ketosis: return "sparkles"
        case .deepAutophagy: return "leaf.circle.fill"
        }
    }

    static func zone(forElapsedHours hours: Double) -> FastingZone {
        switch hours {
        case ..<4:
            return .anabolic
        case 4..<12:
            return .catabolic
        case 12..<18:
            return .fatBurning
        case 18..<24:
            return .ketosis
        default:
            return .deepAutophagy
        }
    }
}

/// Common intermittent fasting presets selectable by the user.
struct FastingPreset: Identifiable, Hashable {
    let id: String
    let title: String
    let fastingHours: Double
    let eatingHours: Double
    let targetZone: FastingZone

    static let presets: [FastingPreset] = [
        FastingPreset(id: "14:10", title: "14:10 Circadian", fastingHours: 14, eatingHours: 10, .fatBurning),
        FastingPreset(id: "16:8", title: "16:8 LeanGains", fastingHours: 16, eatingHours: 8, .fatBurning),
        FastingPreset(id: "18:6", title: "18:6 Ketogenic", fastingHours: 18, eatingHours: 6, .ketosis),
        FastingPreset(id: "20:4", title: "20:4 Warrior", fastingHours: 20, eatingHours: 4, .ketosis),
        FastingPreset(id: "24:0", title: "24h OMAD / Autophagy", fastingHours: 24, eatingHours: 0, .deepAutophagy)
    ]

    init(id: String, title: String, fastingHours: Double, eatingHours: Double, _ targetZone: FastingZone) {
        self.id = id
        self.title = title
        self.fastingHours = fastingHours
        self.eatingHours = eatingHours
        self.targetZone = targetZone
    }
}

@Model
final class FastRecord {
    @Attribute(.unique) var id: UUID
    var startDate: Date
    var endDate: Date?
    var isCompleted: Bool
    var targetZone: String?

    init(
        id: UUID = UUID(),
        startDate: Date = .now,
        endDate: Date? = nil,
        isCompleted: Bool = false,
        targetZone: String? = FastingZone.fatBurning.rawValue
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.isCompleted = isCompleted
        self.targetZone = targetZone
    }

    /// Total elapsed seconds from `startDate` to `endDate` (or `Date.now` if still active).
    var durationSeconds: TimeInterval {
        let effectiveEnd = endDate ?? Date.now
        return max(0, effectiveEnd.timeIntervalSince(startDate))
    }

    /// Elapsed duration in hours.
    var durationHours: Double {
        durationSeconds / 3600.0
    }

    /// Biological fasting zone achieved based on total duration.
    var achievedZone: FastingZone {
        FastingZone.zone(forElapsedHours: durationHours)
    }

    /// Human-readable formatted duration (`HH:MM:SS` or `Xh Ym`).
    var formattedDurationShort: String {
        let totalMinutes = Int(durationSeconds) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return "\(hours)h \(minutes)m"
    }
}
