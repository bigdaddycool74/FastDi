import SwiftUI

/// Modal sheet for switching between Flexi (No Goal), preset protocols, or a custom hour target (1–168h)
/// without disturbing an active fast's start timestamp or elapsed-time math.
struct GoalSelectionSheetView: View {
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    @State private var customHours: Int = 16

    private let quickCustomHours: [Int] = [12, 36, 48]

    var body: some View {
        NavigationStack {
            Form {
                Section("Open-Ended Mode") {
                    Button {
                        timerManager.enableFlexiMode()
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Flexi (No Goal)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text("Count upward freely along the metabolic stages with no target end time.")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }
                            Spacer()
                            if timerManager.isFlexiMode {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(themeManager.accentColor)
                            }
                        }
                    }
                }

                Section("Preset Fasting Goals") {
                    ForEach(FastingPreset.presets) { preset in
                        let isSelected = !timerManager.isFlexiMode
                            && Int((timerManager.targetFastHours ?? 0).rounded()) == Int(preset.fastingHours)

                        Button {
                            timerManager.applyPreset(preset)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(Int(preset.fastingHours))h • \(preset.title)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(themeManager.primaryTextColor)

                                    if let projectionText = projectedEndSummary(forHours: preset.fastingHours) {
                                        Text(projectionText.text)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(projectionText.reached ? Color.green : themeManager.secondaryTextColor)
                                    }
                                }

                                Spacer()

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(themeManager.accentColor)
                                }
                            }
                        }
                    }
                }

                Section("Custom Hour Goal") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(customHours) Hours")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(themeManager.primaryTextColor)

                                let customStage = MetabolicZoneStage.stage(forElapsedHours: Double(customHours))
                                Text("Target zone: \(customStage.shortTitle) (\(customStage.hourRangeLabel))")
                                    .font(.caption)
                                    .foregroundStyle(customStage.accentColor)
                            }

                            Spacer()

                            Stepper("", value: $customHours, in: 1...168)
                                .labelsHidden()
                        }

                        if let projection = projectedEndSummary(forHours: Double(customHours)) {
                            Label(
                                projection.text,
                                systemImage: projection.reached ? "checkmark.circle.fill" : "clock"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(projection.reached ? Color.green : themeManager.secondaryTextColor)
                        }

                        // Quick extended-fast chips
                        HStack(spacing: 8) {
                            ForEach(quickCustomHours, id: \.self) { hours in
                                Button {
                                    customHours = hours
                                } label: {
                                    Text("\(hours)h")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(
                                            customHours == hours ? Color.black : themeManager.primaryTextColor
                                        )
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .fill(
                                                    customHours == hours
                                                        ? themeManager.accentColor
                                                        : themeManager.secondarySurfaceColor
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                            }

                            Spacer()

                            Button {
                                timerManager.setCustomTargetHours(Double(customHours))
                                dismiss()
                            } label: {
                                Text("Apply \(customHours)h")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.black)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule()
                                            .fill(themeManager.accentColor)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .scrollContentBackground(.hidden)
            .background(themeManager.backgroundColor)
            .navigationTitle("Fasting Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let existing = timerManager.targetFastHours, existing >= 1 {
                    customHours = min(168, max(1, Int(existing.rounded())))
                } else {
                    customHours = 16
                }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func projectedEndSummary(forHours hours: Double) -> (text: String, reached: Bool)? {
        guard timerManager.isFasting,
              let startDate = timerManager.activeFastStartDate else {
            return nil
        }
        let projectedDate = startDate.addingTimeInterval(hours * 3600.0)
        if projectedDate <= timerManager.now {
            return ("Goal already reached", true)
        }
        let formatted = TimerManager.formatEstimatedTimestamp(projectedDate, relativeTo: timerManager.now)
        return ("Goal est. \(formatted)", false)
    }
}

#if DEBUG
#Preview("GoalSelectionSheetView") {
    GoalSelectionSheetView()
        .environment(TimerManager())
        .environment(ThemeManager())
}
#endif
