import Foundation
import SwiftUI

/// Structured 5-tier metabolic phases displayed across the timer dial and Fasting Zones progression sheet:
/// - 0–4h: Anabolic
/// - 4–16h: Catabolic / Glycogen Shift
/// - 16–24h: Fat Burning
/// - 24–72h: Ketosis
/// - 72h+: Deep Ketosis
enum MetabolicZoneStage: String, CaseIterable, Identifiable, Equatable {
    case anabolicDigestion = "Anabolic"
    case catabolicGlycogen = "Catabolic / Glycogen Shift"
    case fatBurning = "Fat Burning"
    case ketosis = "Ketosis"
    case deepKetosis = "Deep Ketosis"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .anabolicDigestion: return "Anabolic"
        case .catabolicGlycogen: return "Catabolic"
        case .fatBurning: return "Fat Burning"
        case .ketosis: return "Ketosis"
        case .deepKetosis: return "Deep Ketosis"
        }
    }

    var hourRangeLabel: String {
        switch self {
        case .anabolicDigestion: return "0–4h"
        case .catabolicGlycogen: return "4–16h"
        case .fatBurning: return "16–24h"
        case .ketosis: return "24–72h"
        case .deepKetosis: return "72h+"
        }
    }

    var minimumHours: Double {
        switch self {
        case .anabolicDigestion: return 0
        case .catabolicGlycogen: return 4
        case .fatBurning: return 16
        case .ketosis: return 24
        case .deepKetosis: return 72
        }
    }

    var maximumHours: Double? {
        switch self {
        case .anabolicDigestion: return 4
        case .catabolicGlycogen: return 16
        case .fatBurning: return 24
        case .ketosis: return 72
        case .deepKetosis: return nil
        }
    }

    var systemIcon: String {
        switch self {
        case .anabolicDigestion: return "fork.knife"
        case .catabolicGlycogen: return "bolt.fill"
        case .fatBurning: return "flame.fill"
        case .ketosis: return "sparkles"
        case .deepKetosis: return "brain.head.profile"
        }
    }

    var summaryDescription: String {
        switch self {
        case .anabolicDigestion:
            return "Your body digests the last meal. Nutrients are absorbed and excess energy is stored."
        case .catabolicGlycogen:
            return "Energy from the last meal is used up and stored glycogen is tapped for fuel."
        case .fatBurning:
            return "Insulin drops further and your body shifts to burning stored fat for energy."
        case .ketosis:
            return "Fat-to-ketone conversion rises, supplying clean alternative fuel for brain and body."
        case .deepKetosis:
            return "Ketone production stabilizes while cellular cleanup, repair, and recycling deepen."
        }
    }

    var accentColor: Color {
        switch self {
        case .anabolicDigestion:
            return PeakFastZone.anabolic.color
        case .catabolicGlycogen:
            return PeakFastZone.catabolic.color
        case .fatBurning:
            return PeakFastZone.fatBurning.color
        case .ketosis:
            return PeakFastZone.ketosis.color
        case .deepKetosis:
            return PeakFastZone.deepKetosis.color
        }
    }

    var milestoneID: String {
        switch self {
        case .anabolicDigestion: return "anabolic"
        case .catabolicGlycogen: return "catabolic"
        case .fatBurning: return "fatBurning"
        case .ketosis: return "ketosis"
        case .deepKetosis: return "deepKetosis"
        }
    }

    /// The next sequential metabolic stage, or `nil` once in Deep Ketosis (`72h+`).
    var nextStage: MetabolicZoneStage? {
        switch self {
        case .anabolicDigestion: return .catabolicGlycogen
        case .catabolicGlycogen: return .fatBurning
        case .fatBurning: return .ketosis
        case .ketosis: return .deepKetosis
        case .deepKetosis: return nil
        }
    }

    /// Estimated timestamp when this stage begins relative to a fast's start time.
    func estimatedEntryDate(from startDate: Date) -> Date {
        startDate.addingTimeInterval(minimumHours * 3600.0)
    }

    /// Whether this stage has been fully completed given elapsed fasting hours.
    func isCompleted(forElapsedHours hours: Double) -> Bool {
        guard let maxH = maximumHours else { return false }
        return hours >= maxH
    }

    /// Whether this stage is currently active given elapsed fasting hours.
    func isActive(forElapsedHours hours: Double) -> Bool {
        if let maxH = maximumHours {
            return hours >= minimumHours && hours < maxH
        }
        return hours >= minimumHours
    }

    /// Normalized progress (`0.0 ... 1.0`) within this stage.
    func stageProgress(forElapsedHours hours: Double) -> Double {
        guard hours > minimumHours else { return 0 }
        if let maxH = maximumHours {
            let span = max(1.0, maxH - minimumHours)
            return min(1.0, max(0.0, (hours - minimumHours) / span))
        }
        return min(1.0, max(0.15, (hours - minimumHours) / 24.0))
    }

    static func stage(forElapsedHours hours: Double) -> MetabolicZoneStage {
        switch hours {
        case ..<4:
            return .anabolicDigestion
        case 4..<16:
            return .catabolicGlycogen
        case 16..<24:
            return .fatBurning
        case 24..<72:
            return .ketosis
        default:
            return .deepKetosis
        }
    }
}

/// Represents a phase or biological milestone icon positioned along the circular timer progress ring.
struct RingPhaseMilestone: Identifiable, Equatable {
    let id: String
    let title: String
    let hourRangeLabel: String
    let thresholdHours: Double
    /// Normalized position (`0.0 ... 1.0`) along the open-top horseshoe ring arc.
    let ringFraction: Double
    let systemIcon: String
    let isAutophagyMilestone: Bool

    static let allMilestones: [RingPhaseMilestone] = [
        RingPhaseMilestone(
            id: "anabolic",
            title: "Anabolic Phase",
            hourRangeLabel: "0–4h",
            thresholdHours: 0,
            ringFraction: 0.02,
            systemIcon: "fork.knife",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "catabolic",
            title: "Catabolic / Glycogen Shift",
            hourRangeLabel: "4–16h",
            thresholdHours: 4,
            ringFraction: 0.22,
            systemIcon: "bolt.fill",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "fatBurning",
            title: "Fat Burning",
            hourRangeLabel: "16–24h",
            thresholdHours: 16,
            ringFraction: 0.46,
            systemIcon: "flame.fill",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "autophagy",
            title: "Autophagy Milestone",
            hourRangeLabel: "~16h–24h+",
            thresholdHours: 18,
            ringFraction: 0.62,
            systemIcon: "arrow.3.trianglepath",
            isAutophagyMilestone: true
        ),
        RingPhaseMilestone(
            id: "ketosis",
            title: "Ketosis",
            hourRangeLabel: "24–72h",
            thresholdHours: 24,
            ringFraction: 0.78,
            systemIcon: "sparkles",
            isAutophagyMilestone: false
        ),
        RingPhaseMilestone(
            id: "deepKetosis",
            title: "Deep Ketosis",
            hourRangeLabel: "72h+",
            thresholdHours: 72,
            ringFraction: 0.96,
            systemIcon: "brain.head.profile",
            isAutophagyMilestone: false
        )
    ]

    /// Computes normalized ring progress (`0.0 ... 1.0`) piecewise-linearly across the milestone thresholds
    /// so the glowing progress arc physically reaches each icon on the ring at its exact hour mark.
    static func ringProgress(forElapsedHours hours: Double) -> Double {
        guard hours > 0 else { return 0.0 }
        let anchors: [(hour: Double, fraction: Double)] = [
            (0.0, 0.02),
            (4.0, 0.22),
            (16.0, 0.46),
            (18.0, 0.62),
            (24.0, 0.78),
            (72.0, 0.96),
            (96.0, 1.00)
        ]

        for idx in 0..<(anchors.count - 1) {
            let start = anchors[idx]
            let end = anchors[idx + 1]
            if hours <= end.hour {
                let spanHours = max(0.001, end.hour - start.hour)
                let localProgress = (hours - start.hour) / spanHours
                return start.fraction + localProgress * (end.fraction - start.fraction)
            }
        }
        return 1.0
    }
}
