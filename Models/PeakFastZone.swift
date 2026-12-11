import SwiftUI

/// Structured peak metabolic phase color coding for Fasting consistency bars, monthly breakdowns, and cards:
/// - Anabolic (0–4h)
/// - Catabolic / Glycogen Shift (4–16h)
/// - Fat Burning (16–24h)
/// - Ketosis (24–72h)
/// - Deep Ketosis (72h+)
enum PeakFastZone: String, CaseIterable, Identifiable {
    case anabolic = "Anabolic (0–4h)"
    case catabolic = "Catabolic (4–16h)"
    case fatBurning = "Fat Burning (16–24h)"
    case ketosis = "Ketosis (24–72h)"
    case deepKetosis = "Deep Ketosis (72h+)"

    var id: String { rawValue }

    var badgeText: String {
        switch self {
        case .anabolic: return "Anabolic 0–4h"
        case .catabolic: return "Catabolic 4–16h"
        case .fatBurning: return "Fat Burning 16–24h"
        case .ketosis: return "Ketosis 24–72h"
        case .deepKetosis: return "Deep Ketosis 72h+"
        }
    }

    var csvLabel: String {
        switch self {
        case .anabolic: return "Anabolic (0-4h)"
        case .catabolic: return "Catabolic (4-16h)"
        case .fatBurning: return "Fat Burning (16-24h)"
        case .ketosis: return "Ketosis (24-72h)"
        case .deepKetosis: return "Deep Ketosis (72h+)"
        }
    }

    var color: Color {
        switch self {
        case .anabolic:
            return Color(red: 0.22, green: 0.74, blue: 0.97) // Sky Blue (#38BDF8)
        case .catabolic:
            return Color(red: 0.96, green: 0.62, blue: 0.04) // Solar Amber (#F59E0B)
        case .fatBurning:
            return Color(red: 1.00, green: 0.58, blue: 0.24) // Bright Orange (#FF943D)
        case .ketosis:
            return Color(red: 0.98, green: 0.35, blue: 0.43) // Vivid Coral (#FA596E)
        case .deepKetosis:
            return Color(red: 0.66, green: 0.33, blue: 0.97) // Neon Violet (#A855F7)
        }
    }

    static func from(hours: Double) -> PeakFastZone {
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
            return .deepKetosis
        }
    }
}
