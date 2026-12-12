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
    let targetZone: FastingZone

    static let presets: [FastingPreset] = [
        FastingPreset(id: "14:10", title: "14:10 Circadian", fastingHours: 14, .catabolic),
        FastingPreset(id: "16:8", title: "16:8 LeanGains", fastingHours: 16, .fatBurning),
        FastingPreset(id: "18:6", title: "18:6 Fat Burn", fastingHours: 18, .fatBurning),
        FastingPreset(id: "20:4", title: "20:4 Warrior", fastingHours: 20, .fatBurning),
        FastingPreset(id: "24:0", title: "24h OMAD / Ketosis", fastingHours: 24, .ketosis),
        FastingPreset(id: "72:0", title: "72h Deep Ketosis", fastingHours: 72, .deepAutophagy)
    ]

    init(id: String, title: String, fastingHours: Double, _ targetZone: FastingZone) {
        self.id = id
        self.title = title
        self.fastingHours = fastingHours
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
    var note: String?

    init(
        id: UUID = UUID(),
        startDate: Date = .now,
        endDate: Date? = nil,
        isCompleted: Bool = false,
        targetZone: String? = FastingZone.fatBurning.rawValue,
        note: String? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.isCompleted = isCompleted
        self.targetZone = targetZone
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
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

    /// Human-readable formatted duration (`Xh Ym`).
    var formattedDurationShort: String {
        let totalMinutes = Int(durationSeconds) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return "\(hours)h \(minutes)m"
    }
}
