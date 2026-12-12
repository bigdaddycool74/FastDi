import SwiftUI

/// Compact, minimalist 3-column delta readout (`VS PREV`, `7D CHANGE`, `OVERALL`)
/// formatted in the active display unit (`kg` or `lbs`) with clear direction cues.
struct WeightDeltaStripView: View {
    @Environment(ThemeManager.self) private var themeManager

    let summary: WeightDeltaSummary
    let currentWeightKg: Double?
    let goalWeightKg: Double
    let unit: WeightUnit

    var body: some View {
        if summary.entryCount == 1 {
            HStack(spacing: 6) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(themeManager.secondaryTextColor)
                Text("Log one more entry to unlock deltas & 7-day trend")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(themeManager.secondaryTextColor)
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        } else if summary.entryCount >= 2 {
            HStack(spacing: 0) {
                deltaColumn(
                    label: "VS PREV",
                    delta: summary.sincePrevious,
                    unavailableText: "—"
                )

                columnDivider

                deltaColumn(
                    label: "7D CHANGE",
                    delta: summary.last7Days,
                    unavailableText: "—"
                )

                columnDivider

                deltaColumn(
                    label: "OVERALL",
                    delta: summary.sinceFirst,
                    unavailableText: "—"
                )
            }
            .padding(.top, 2)
        }
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(themeManager.borderColor)
            .frame(width: 1, height: 26)
            .padding(.horizontal, 8)
    }

    private func deltaColumn(
        label: String,
        delta: Double?,
        unavailableText: String
    ) -> some View {
        let direction = WeightTrendAnalytics.direction(for: delta)
        let towardGoal = WeightTrendAnalytics.isMovingTowardGoal(
            delta: delta,
            currentKg: currentWeightKg,
            goalKg: goalWeightKg
        )
        let valueColor: Color = {
            if delta == nil {
                return themeManager.secondaryTextColor.opacity(0.65)
            }
            if towardGoal {
                return themeManager.accentColor
            }
            return themeManager.primaryTextColor
        }()

        return VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(themeManager.secondaryTextColor)

            HStack(spacing: 3) {
                if let icon = direction.systemImage {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(valueColor)
                }

                Text(delta == nil ? unavailableText : WeightTrendAnalytics.formatSignedDelta(delta, unit: unit))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("WeightDeltaStripView") {
    ZStack {
        Color.black.ignoresSafeArea()
        WeightDeltaStripView(
            summary: WeightDeltaSummary(
                entryCount: 12,
                sincePrevious: -0.3,
                last7Days: -0.8,
                sinceFirst: -4.2
            ),
            currentWeightKg: 71.8,
            goalWeightKg: 70.0,
            unit: .kg
        )
        .padding()
        .environment(ThemeManager())
    }
}
#endif
