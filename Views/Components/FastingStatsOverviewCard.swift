import SwiftUI

/// Compact, minimalist 2x3 overview card for the Fasting History screen displaying
/// current/longest streaks, goal completion rate, completed count, average duration, and personal best.
struct FastingStatsOverviewCard: View {
    @Environment(ThemeManager.self) private var themeManager

    let summary: FastingHistorySummary

    var body: some View {
        VStack(spacing: 14) {
            // Row 1: Streaks & Goal Completion Rate
            HStack(spacing: 0) {
                statCell(
                    label: "STREAK",
                    value: "\(summary.currentStreakDays)d",
                    subtitle: summary.currentStreakDays > 0 ? "Active run" : "Start today",
                    accentIcon: summary.currentStreakDays > 0 ? "flame.fill" : nil,
                    highlightValue: summary.currentStreakDays > 0
                )

                verticalDivider

                statCell(
                    label: "BEST STREAK",
                    value: "\(summary.longestStreakDays)d",
                    subtitle: summary.longestStreakDays > 0 ? "Longest run" : "No streak yet"
                )

                verticalDivider

                statCell(
                    label: "GOAL RATE",
                    value: summary.goalCompletionRatePercent.map { "\($0)%" } ?? "—",
                    subtitle: summary.goalRateSubtitle,
                    highlightValue: (summary.goalCompletionRatePercent ?? 0) >= 80
                )
            }

            Divider()
                .overlay(themeManager.borderColor)

            // Row 2: Total Fasts, Average Duration & Personal Best
            HStack(spacing: 0) {
                statCell(
                    label: "COMPLETED",
                    value: "\(summary.totalFasts)",
                    subtitle: summary.totalFasts == 1 ? "Total fast" : "Total fasts"
                )

                verticalDivider

                statCell(
                    label: "AVERAGE",
                    value: summary.averageHours.map { String(format: "%.1fh", $0) } ?? "—",
                    subtitle: "Mean duration"
                )

                verticalDivider

                statCell(
                    label: "LONGEST",
                    value: summary.longestHours.map { String(format: "%.1fh", $0) } ?? "—",
                    subtitle: "Personal best"
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(themeManager.borderColor)
            .frame(width: 1, height: 38)
            .padding(.horizontal, 10)
    }

    private func statCell(
        label: String,
        value: String,
        subtitle: String,
        accentIcon: String? = nil,
        highlightValue: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(themeManager.secondaryTextColor)
                .lineLimit(1)

            HStack(spacing: 4) {
                if let accentIcon {
                    Image(systemName: accentIcon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                }

                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(highlightValue ? themeManager.accentColor : themeManager.primaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(themeManager.secondaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("FastingStatsOverviewCard") {
    ZStack {
        Color.black.ignoresSafeArea()
        FastingStatsOverviewCard(
            summary: FastingHistorySummary(
                totalFasts: 24,
                averageHours: 17.6,
                longestHours: 36.2,
                currentStreakDays: 5,
                longestStreakDays: 12,
                goalMetCount: 21,
                goalCompletionRatePercent: 88,
                allFastsAreFlexi: false
            )
        )
        .padding()
        .environment(ThemeManager())
    }
}
#endif
