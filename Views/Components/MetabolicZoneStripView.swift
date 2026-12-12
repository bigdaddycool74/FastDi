import SwiftUI

/// Compact inline card shown on `TimerView` summarizing the active metabolic stage,
/// progress toward the next stage, and the estimated timestamp for the next transition.
struct MetabolicZoneStripView: View {
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager

    let onTapZones: () -> Void

    var body: some View {
        Button(action: onTapZones) {
            if timerManager.isFasting {
                activeContent
            } else {
                idleContent
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilitySummary)
    }

    private var activeContent: some View {
        let stage = timerManager.activeMetabolicStage
        let stageProgress = stage.stageProgress(forElapsedHours: timerManager.elapsedHours)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: stage.systemIcon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(stage.accentColor)

                    Text(stage.shortTitle)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(themeManager.primaryTextColor)

                    Text(stage.hourRangeLabel)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Spacer(minLength: 6)

                if let nextStage = timerManager.nextMetabolicStage,
                   let nextDate = timerManager.nextStageEntryDate,
                   let remaining = timerManager.timeUntilNextStage {
                    HStack(spacing: 4) {
                        Text("Next: \(nextStage.shortTitle)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(nextStage.accentColor)
                            .lineLimit(1)

                        Text("• \(TimerManager.formatCompactDuration(remaining))")
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(themeManager.primaryTextColor)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Next stage \(nextStage.shortTitle) in \(TimerManager.formatCompactDuration(remaining)), estimated \(TimerManager.formatEstimatedTimestamp(nextDate, relativeTo: timerManager.now))")
                } else {
                    Text("Peak Zone Reached")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(stage.accentColor)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(themeManager.secondaryTextColor.opacity(0.7))
            }

            // Progress bar within current stage
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(themeManager.secondarySurfaceColor)
                        .frame(height: 5)

                    Capsule()
                        .fill(stage.accentColor)
                        .frame(width: max(10, geo.size.width * stageProgress), height: 5)
                }
            }
            .frame(height: 5)

            // Estimated transition timestamp line
            HStack(spacing: 6) {
                if let nextStage = timerManager.nextMetabolicStage,
                   let nextDate = timerManager.nextStageEntryDate {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Text("\(nextStage.shortTitle) (\(Int(nextStage.minimumHours))h) est. \(TimerManager.formatEstimatedTimestamp(nextDate, relativeTo: timerManager.now))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else if let startDate = timerManager.activeFastStartDate {
                    let enteredDeep = MetabolicZoneStage.deepKetosis.estimatedEntryDate(from: startDate)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(stage.accentColor)

                    Text("Entered 72h+ Deep Ketosis \(TimerManager.formatEstimatedTimestamp(enteredDeep, relativeTo: timerManager.now))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    private var idleContent: some View {
        let previewStart = timerManager.now
        let fatBurnDate = MetabolicZoneStage.fatBurning.estimatedEntryDate(from: previewStart)

        return HStack(spacing: 10) {
            Image(systemName: "flame.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(themeManager.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("Metabolic Zone Timeline")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Text("Start now → Fat Burning (16h) \(TimerManager.formatEstimatedTimestamp(fatBurnDate, relativeTo: previewStart))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(themeManager.secondaryTextColor.opacity(0.7))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    private var accessibilitySummary: String {
        if timerManager.isFasting {
            if let nextStage = timerManager.nextMetabolicStage,
               let remaining = timerManager.timeUntilNextStage {
                return "Active zone \(timerManager.activeMetabolicStage.shortTitle). Next zone \(nextStage.shortTitle) in \(TimerManager.formatCompactDuration(remaining)). Double tap to view all fasting zones."
            }
            return "Active zone \(timerManager.activeMetabolicStage.shortTitle). Double tap to view all fasting zones."
        }
        return "View metabolic fasting zone timeline"
    }
}

#if DEBUG
#Preview("MetabolicZoneStripView") {
    let manager = TimerManager()
    return ZStack {
        Color.black.ignoresSafeArea()
        MetabolicZoneStripView(onTapZones: {})
            .padding()
            .environment(manager)
            .environment(ThemeManager())
    }
}
#endif
