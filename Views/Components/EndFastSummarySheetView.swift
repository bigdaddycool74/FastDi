import SwiftUI

/// End-of-fast summary and confirmation sheet showing duration, goal status, peak metabolic stage,
/// optional note input, collapsible end-time adjustment, and safeguards against accidental early endings or discards.
struct EndFastSummarySheetView: View {
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    let onSave: (Date, String?) -> Void
    let onDiscard: () -> Void

    @State private var editedEndDate: Date = .now
    @State private var noteText: String = ""
    @State private var showingEndTimePicker: Bool = false
    @State private var showingEarlyEndConfirmation: Bool = false
    @State private var showingDiscardConfirmation: Bool = false

    var body: some View {
        let now = Date()
        let startDate = timerManager.activeFastStartDate ?? now
        let upperBound = max(startDate, now)
        let validEndDate = max(startDate, min(editedEndDate, upperBound))
        let durationSeconds = max(0, validEndDate.timeIntervalSince(startDate))
        let durationHours = durationSeconds / 3600.0
        let formattedDuration = TimerManager.formatCompactDuration(durationSeconds)
        let peakStage = MetabolicZoneStage.stage(forElapsedHours: durationHours)
        let reachedAutophagy = durationHours >= 16.0

        let goalStatus = evaluateGoalStatus(durationSeconds: durationSeconds, durationHours: durationHours)

        VStack(spacing: 0) {
            // Header
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")

                Spacer()

                Text("End Fast Summary")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Color.clear
                    .frame(width: 38, height: 38)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            Divider()
                .overlay(themeManager.borderColor)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // Recap Card: Duration, Goal Status, Peak Stage
                    VStack(spacing: 12) {
                        Text("FAST DURATION")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(themeManager.secondaryTextColor)

                        Text(formattedDuration)
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(themeManager.primaryTextColor)

                        // Goal Status Pill
                        HStack(spacing: 6) {
                            Image(systemName: goalStatus.icon)
                                .font(.system(size: 12, weight: .bold))
                            Text(goalStatus.title)
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(goalStatus.color)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(goalStatus.color.opacity(0.15))
                        )

                        Divider()
                            .overlay(themeManager.borderColor)
                            .padding(.vertical, 2)

                        // Peak Stage & Autophagy Row
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: peakStage.systemIcon)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(peakStage.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("PEAK STAGE")
                                        .font(.system(size: 9, weight: .bold))
                                        .tracking(0.5)
                                        .foregroundStyle(themeManager.secondaryTextColor)
                                    Text("\(peakStage.shortTitle) (\(peakStage.hourRangeLabel))")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(peakStage.accentColor)
                                }
                            }

                            Spacer()

                            if reachedAutophagy {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.3.trianglepath")
                                        .font(.system(size: 10, weight: .bold))
                                    Text("Autophagy")
                                        .font(.caption2.weight(.bold))
                                }
                                .foregroundStyle(Color(red: 0.06, green: 0.73, blue: 0.51))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(Color(red: 0.06, green: 0.73, blue: 0.51).opacity(0.15))
                                )
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(themeManager.secondarySurfaceColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(themeManager.borderColor, lineWidth: 1)
                            )
                    )

                    // Collapsible End-Time Adjustment
                    VStack(spacing: 0) {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                showingEndTimePicker.toggle()
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("END TIME")
                                        .font(.system(size: 10, weight: .bold))
                                        .tracking(0.6)
                                        .foregroundStyle(themeManager.secondaryTextColor)
                                    Text(TimerManager.formatEstimatedTimestamp(validEndDate, relativeTo: now))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(themeManager.primaryTextColor)
                                }

                                Spacer()

                                HStack(spacing: 4) {
                                    Text(showingEndTimePicker ? "Hide" : "Adjust")
                                        .font(.caption.weight(.bold))
                                    Image(systemName: showingEndTimePicker ? "chevron.up" : "chevron.down")
                                        .font(.caption2.weight(.bold))
                                }
                                .foregroundStyle(themeManager.accentColor)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)

                        if showingEndTimePicker {
                            Divider()
                                .overlay(themeManager.borderColor)

                            DatePicker(
                                "Select end time",
                                selection: $editedEndDate,
                                in: startDate...upperBound,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                            .colorScheme(.dark)
                            .frame(height: 150)
                            .clipped()
                            .padding(.horizontal, 6)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(themeManager.secondarySurfaceColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(themeManager.borderColor, lineWidth: 1)
                            )
                    )

                    // Optional Fast Note
                    VStack(alignment: .leading, spacing: 6) {
                        Text("NOTE (OPTIONAL)")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)

                        TextField(
                            "How did you feel? Energy, mood, first meal...",
                            text: $noteText,
                            axis: .vertical
                        )
                        .lineLimit(3...5)
                        .font(.subheadline)
                        .foregroundStyle(themeManager.primaryTextColor)
                        .frame(minHeight: 68, alignment: .topLeading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(themeManager.secondarySurfaceColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                                )
                        )
                    }

                    // Primary Actions with Safeguards
                    VStack(spacing: 10) {
                        Button {
                            if goalStatus.requiresEarlyConfirmation {
                                showingEarlyEndConfirmation = true
                            } else {
                                commitSave(endDate: validEndDate)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if goalStatus.requiresEarlyConfirmation {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 13, weight: .bold))
                                }
                                Text(
                                    goalStatus.requiresEarlyConfirmation
                                        ? "End Early & Save (\(formattedDuration))"
                                        : "Save & End Fast (\(formattedDuration))"
                                )
                                .font(.system(size: 15, weight: .bold))
                            }
                            .foregroundStyle(Color.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                themeManager.accentColor,
                                                themeManager.secondaryAccentColor
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                            )
                        }
                        .buttonStyle(.plain)

                        Button(role: .destructive) {
                            showingDiscardConfirmation = true
                        } label: {
                            Text("Discard Fast Without Saving")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red.opacity(0.85))
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
        .confirmationDialog(
            "End Fast Early?",
            isPresented: $showingEarlyEndConfirmation,
            titleVisibility: .visible
        ) {
            Button("End & Save Fast (\(formattedDuration))") {
                commitSave(endDate: validEndDate)
            }
            Button("Keep Fasting", role: .cancel) {}
        } message: {
            Text(goalStatus.earlyWarningMessage)
        }
        .confirmationDialog(
            "Discard Active Fast?",
            isPresented: $showingDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Discard Fast", role: .destructive) {
                onDiscard()
                dismiss()
            }
            Button("Keep Fasting", role: .cancel) {}
        } message: {
            Text("This will stop your \(formattedDuration) fast without saving it to your fasting history.")
        }
    }

    private struct GoalEvaluation {
        let title: String
        let icon: String
        let color: Color
        let requiresEarlyConfirmation: Bool
        let earlyWarningMessage: String
    }

    private func evaluateGoalStatus(durationSeconds: TimeInterval, durationHours: Double) -> GoalEvaluation {
        if let targetHours = timerManager.targetFastHours, targetHours > 0 {
            let targetSeconds = targetHours * 3600.0
            if durationSeconds >= targetSeconds {
                return GoalEvaluation(
                    title: "Goal Reached (\(Int(targetHours))h)",
                    icon: "checkmark.seal.fill",
                    color: .green,
                    requiresEarlyConfirmation: false,
                    earlyWarningMessage: ""
                )
            } else {
                let remaining = max(0, targetSeconds - durationSeconds)
                let remainingStr = TimerManager.formatCompactDuration(remaining)
                return GoalEvaluation(
                    title: "Ended Early • \(remainingStr) short of \(Int(targetHours))h",
                    icon: "clock.badge.exclamationmark",
                    color: PeakFastZone.catabolic.color,
                    requiresEarlyConfirmation: true,
                    earlyWarningMessage: "You still have \(remainingStr) left to reach your \(Int(targetHours))h goal. Are you sure you want to end now?"
                )
            }
        }

        // Flexi (No Goal) mode
        if durationSeconds < 3600 {
            return GoalEvaluation(
                title: "Short Fast (Under 1h)",
                icon: "clock.badge.exclamationmark",
                color: PeakFastZone.catabolic.color,
                requiresEarlyConfirmation: true,
                earlyWarningMessage: "This fast is under 1 hour. Are you sure you want to end and save it now?"
            )
        } else if durationHours >= 12.0 {
            return GoalEvaluation(
                title: "Completed (Flexi Fast)",
                icon: "checkmark.seal.fill",
                color: .green,
                requiresEarlyConfirmation: false,
                earlyWarningMessage: ""
            )
        } else {
            return GoalEvaluation(
                title: "Flexi Fast",
                icon: "flame.fill",
                color: themeManager.accentColor,
                requiresEarlyConfirmation: false,
                earlyWarningMessage: ""
            )
        }
    }

    private func commitSave(endDate: Date) {
        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(endDate, trimmed.isEmpty ? nil : trimmed)
        dismiss()
    }
}

#if DEBUG
#Preview("EndFastSummarySheetView") {
    EndFastSummarySheetView(
        onSave: { _, _ in },
        onDiscard: {}
    )
    .environment(TimerManager())
    .environment(ThemeManager())
}
#endif
