import SwiftUI

/// Full-height modal sheet showing all 5 metabolic fasting stages + the Autophagy milestone,
/// with reached/active/upcoming states and estimated timestamps derived from the fast's start time.
struct FastingZonesSheetView: View {
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    let inspectedMilestone: RingPhaseMilestone?

    var body: some View {
        let isFasting = timerManager.isFasting
        let elapsedH = isFasting ? timerManager.elapsedHours : 0.0
        let referenceStart = timerManager.activeFastStartDate ?? timerManager.now
        let now = timerManager.now

        VStack(spacing: 0) {
            // Header
            HStack {
                Color.clear
                    .frame(width: 36, height: 36)

                Spacer()

                VStack(spacing: 2) {
                    Text("Fasting Zones")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.white)

                    Text(
                        isFasting
                            ? "Timeline from \(TimerManager.formatEstimatedTimestamp(referenceStart, relativeTo: now))"
                            : "Preview if started now"
                    )
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(themeManager.secondaryTextColor)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Fasting Zones")
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // Main 5-Phase Progression Card
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(MetabolicZoneStage.allCases) { stage in
                            zoneRow(
                                stage: stage,
                                isFasting: isFasting,
                                elapsedHours: elapsedH,
                                referenceStart: referenceStart,
                                now: now
                            )

                            if stage != MetabolicZoneStage.allCases.last {
                                Divider()
                                    .overlay(Color.white.opacity(0.06))
                            }
                        }
                    }
                    .padding(18)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(red: 0.13, green: 0.13, blue: 0.14))
                    )

                    // Autophagy Milestone Card
                    autophagyCard(
                        isFasting: isFasting,
                        elapsedHours: elapsedH,
                        referenceStart: referenceStart,
                        now: now
                    )
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
        .background(Color(red: 0.08, green: 0.08, blue: 0.09).ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func zoneRow(
        stage: MetabolicZoneStage,
        isFasting: Bool,
        elapsedHours: Double,
        referenceStart: Date,
        now: Date
    ) -> some View {
        let isCompleted = isFasting && stage.isCompleted(forElapsedHours: elapsedHours)
        let isActive = isFasting && stage.isActive(forElapsedHours: elapsedHours)
        let isHighlighted = inspectedMilestone?.id == stage.milestoneID
        let entryDate = stage.estimatedEntryDate(from: referenceStart)
        let progress = isActive ? stage.stageProgress(forElapsedHours: elapsedHours) : 0

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                // Stage Icon Badge
                ZStack {
                    Circle()
                        .fill(
                            isActive || isCompleted
                                ? stage.accentColor.opacity(0.18)
                                : Color.white.opacity(0.06)
                        )
                        .frame(width: 32, height: 32)

                    Image(systemName: stage.systemIcon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(
                            isActive || isCompleted
                                ? stage.accentColor
                                : Color.white.opacity(0.45)
                        )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(stage.shortTitle)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.white)

                        if isActive {
                            Text("ACTIVE")
                                .font(.system(size: 9, weight: .heavy))
                                .tracking(0.5)
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(stage.accentColor)
                                )
                        }
                    }

                    Text(stage.summaryDescription)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)

                    // Timestamp row derived from start time
                    timestampStatusRow(
                        stage: stage,
                        isFasting: isFasting,
                        isCompleted: isCompleted,
                        isActive: isActive,
                        entryDate: entryDate,
                        referenceStart: referenceStart,
                        now: now
                    )
                    .padding(.top, 2)
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 8) {
                    Text(stage.hourRangeLabel)
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.85))

                    if isCompleted {
                        ZStack {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 22, height: 22)
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.black)
                        }
                    }
                }
            }

            if isActive {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 5)

                        Capsule()
                            .fill(stage.accentColor)
                            .frame(width: max(12, geo.size.width * progress), height: 5)
                    }
                }
                .frame(height: 5)
                .padding(.top, 2)
            }
        }
        .padding(isHighlighted ? 10 : 0)
        .background(
            Group {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(stage.accentColor.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(stage.accentColor.opacity(0.35), lineWidth: 1)
                        )
                }
            }
        )
    }

    @ViewBuilder
    private func timestampStatusRow(
        stage: MetabolicZoneStage,
        isFasting: Bool,
        isCompleted: Bool,
        isActive: Bool,
        entryDate: Date,
        referenceStart: Date,
        now: Date
    ) -> some View {
        let formattedEntry = TimerManager.formatEstimatedTimestamp(entryDate, relativeTo: now)

        if !isFasting {
            Label("Est. \(formattedEntry)", systemImage: "clock")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.5))
        } else if isCompleted {
            Label("Entered \(formattedEntry)", systemImage: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.green.opacity(0.9))
        } else if isActive {
            if let nextStage = stage.nextStage {
                let nextDate = nextStage.estimatedEntryDate(from: referenceStart)
                let remaining = max(0, nextDate.timeIntervalSince(now))
                Label(
                    "Next stage in \(TimerManager.formatCompactDuration(remaining)) (\(TimerManager.formatEstimatedTimestamp(nextDate, relativeTo: now)))",
                    systemImage: "hourglass"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(stage.accentColor)
            } else {
                Label("Entered \(formattedEntry)", systemImage: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(stage.accentColor)
            }
        } else {
            let remaining = max(0, entryDate.timeIntervalSince(now))
            Label(
                "Est. \(formattedEntry) • in \(TimerManager.formatCompactDuration(remaining))",
                systemImage: "clock"
            )
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.55))
        }
    }

    private func autophagyCard(
        isFasting: Bool,
        elapsedHours: Double,
        referenceStart: Date,
        now: Date
    ) -> some View {
        let autophagyColor = Color(red: 0.06, green: 0.73, blue: 0.51)
        let autophagyDate = referenceStart.addingTimeInterval(16.0 * 3600.0)
        let reached = isFasting && elapsedHours >= 16.0
        let isHighlighted = inspectedMilestone?.isAutophagyMilestone == true

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.3.trianglepath")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(autophagyColor)
                    Text("Autophagy")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.white)

                    if reached {
                        Text("ACTIVE")
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(0.5)
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(autophagyColor)
                            )
                    }
                }

                Spacer()

                Text("16h+")
                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.85))
            }

            Text("Cells initiate cleanup, repair, and recycling of damaged proteins (~16–24h+). Exact human timing varies by individual and metabolic state.")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)

            if !isFasting {
                Label(
                    "Est. window opens \(TimerManager.formatEstimatedTimestamp(autophagyDate, relativeTo: now))",
                    systemImage: "clock"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(autophagyColor.opacity(0.85))
            } else if reached {
                Label(
                    "Window reached \(TimerManager.formatEstimatedTimestamp(autophagyDate, relativeTo: now))",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(autophagyColor)
            } else {
                let remaining = max(0, autophagyDate.timeIntervalSince(now))
                Label(
                    "Est. \(TimerManager.formatEstimatedTimestamp(autophagyDate, relativeTo: now)) • in \(TimerManager.formatCompactDuration(remaining))",
                    systemImage: "clock"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(autophagyColor.opacity(0.9))
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.13, green: 0.13, blue: 0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(isHighlighted ? autophagyColor.opacity(0.5) : Color.clear, lineWidth: 1.5)
                )
        )
    }
}

#if DEBUG
#Preview("FastingZonesSheetView") {
    FastingZonesSheetView(inspectedMilestone: nil)
        .environment(TimerManager())
        .environment(ThemeManager())
}
#endif
