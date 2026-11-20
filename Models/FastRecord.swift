import Foundation
import SwiftData

/// Represents a structured biological fasting phase reached at specific hour thresholds:
/// - Anabolic (0–4h)
/// - Catabolic / Glycogen Shift (4–16h)
/// - Fat Burning (16–24h)
/// - Ketosis (24–72h)
/// - Deep Ketosis (72h+)
enum FastingZone: String, CaseIterable, Codable, Identifiable {
    case anabolic = "Anabolic (0–4h)"
    case catabolic = "Catabolic / Glycogen Shift (4–16h)"
    case fatBurning = "Fat Burning (16–24h)"
    case ketosis = "Ketosis (24–72h)"
    case deepAutophagy = "Deep Ketosis (72h+)"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .anabolic: return "Anabolic"
        case .catabolic: return "Catabolic"
        case .fatBurning: return "Fat Burning"
        case .ketosis: return "Ketosis"
        case .deepAutophagy: return "Deep Ketosis"
        }
    }

    var hourRangeLabel: String {
        switch self {
        case .anabolic: return "0–4h"
        case .catabolic: return "4–16h"
        case .fatBurning: return "16–24h"
        case .ketosis: return "24–72h"
        case .deepAutophagy: return "72h+"
        }
    }

    var minimumHours: Double {
        switch self {
        case .anabolic: return 0
        case .catabolic: return 4
        case .fatBurning: return 16
        case .ketosis: return 24
        case .deepAutophagy: return 72
        }
    }

    var targetHours: Double {
        switch self {
        case .anabolic: return 4
        case .catabolic: return 16
        case .fatBurning: return 24
        case .ketosis: return 48
        case .deepAutophagy: return 72
        }
    }

    var subtitle: String {
        switch self {
        case .anabolic:
            return "Digestion & nutrient absorption underway; insulin remains elevated."
        case .catabolic:
            return "Insulin drops; liver glycogen depletes and the body shifts toward stored energy."
        case .fatBurning:
            return "Liver glycogen is low; lipolysis and fat oxidation accelerate alongside early autophagy."
        case .ketosis:
            return "Ketone bodies become the primary energy source for brain and muscle tissue."
        case .deepAutophagy:
            return "Peak ketogenesis, mental clarity, and sustained cellular renewal."
        }
    }

    var systemIcon: String {
        switch self {
        case .anabolic: return "fork.knife"
        case .catabolic: return "bolt.fill"
        case .fatBurning: return "flame.fill"
        case .ketosis: return "sparkles"
        case .deepAutophagy: return "brain.head.profile"
        }
    }

    static func zone(forElapsedHours hours: Double) -> FastingZone {
        switch hours {
        case ..<4:
            return .anabolic
        case 4..<16:
            return .catabolic
        case 16..<24:
            return .fatBurning
        case 24..<72:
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
        FastingPreset(id: "14:10", title: "14:10 Circadian", fastingHours: 14, eatingHours: 10, .catabolic),
        FastingPreset(id: "16:8", title: "16:8 LeanGains", fastingHours: 16, eatingHours: 8, .fatBurning),
        FastingPreset(id: "18:6", title: "18:6 Fat Burn", fastingHours: 18, eatingHours: 6, .fatBurning),
        FastingPreset(id: "20:4", title: "20:4 Warrior", fastingHours: 20, eatingHours: 4, .fatBurning),
        FastingPreset(id: "24:0", title: "24h OMAD / Ketosis", fastingHours: 24, eatingHours: 0, .ketosis),
        FastingPreset(id: "72:0", title: "72h Deep Ketosis", fastingHours: 72, eatingHours: 0, .deepAutophagy)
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

    /// Human-readable formatted duration (`Xh Ym`).
    var formattedDurationShort: String {
        let totalMinutes = Int(durationSeconds) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return "\(hours)h \(minutes)m"
    }
}
