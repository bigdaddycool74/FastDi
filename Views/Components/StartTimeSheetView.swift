import SwiftUI

/// Modal sheet for adjusting an active fast's start time or starting a new fast backdated in the past.
/// Includes quick-offset chips and a live preview of recalculated elapsed time, zone, and goal end time.
struct StartTimeSheetView: View {
    enum Mode: String, Identifiable {
        case editActive
        case startEarlier

        var id: String { rawValue }

        var title: String {
            switch self {
            case .editActive: return "Adjust Start Time"
            case .startEarlier: return "Start Earlier"
            }
        }

        var confirmButtonTitle: String {
            switch self {
            case .editActive: return "Update Start Time"
            case .startEarlier: return "Start Fast from This Time"
            }
        }
    }

    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    let onConfirm: (Date) -> Void

    @State private var selectedDate: Date

    init(
        mode: Mode,
        initialDate: Date,
        onConfirm: @escaping (Date) -> Void
    ) {
        self.mode = mode
        self.onConfirm = onConfirm
        _selectedDate = State(initialValue: min(initialDate, Date()))
    }

    var body: some View {
        let now = Date()
        let clampedStart = min(selectedDate, now)
        let previewSeconds = max(0, now.timeIntervalSince(clampedStart))
        let previewHours = previewSeconds / 3600.0
        let previewStage = MetabolicZoneStage.stage(forElapsedHours: previewHours)
        let projectedGoalEnd = timerManager.targetFastHours.map { clampedStart.addingTimeInterval($0 * 3600.0) }

        VStack(spacing: 0) {
            // Header: Cancel, Title, Confirm
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")

                Spacer()

                Text(mode.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Button {
                    let finalDate = min(selectedDate, Date())
                    onConfirm(finalDate)
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Confirm start time")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Live Recalculated Elapsed, Stage & Goal End Preview
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Text("Elapsed: \(TimerManager.formatCompactDuration(previewSeconds))")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(themeManager.primaryTextColor)

                    Text("•")
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Text(previewStage.shortTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(previewStage.accentColor)
                }

                if let projectedGoalEnd, let targetHours = timerManager.targetFastHours {
                    Text(
                        projectedGoalEnd <= now
                            ? "\(Int(targetHours))h goal already reached"
                            : "\(Int(targetHours))h goal est. \(TimerManager.formatEstimatedTimestamp(projectedGoalEnd, relativeTo: now))"
                    )
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(projectedGoalEnd <= now ? Color.green : themeManager.secondaryTextColor)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(themeManager.secondarySurfaceColor)

            // Quick-Adjust Chips
            HStack(spacing: 8) {
                quickOffsetChip(label: "-2h", offsetMinutes: -120)
                quickOffsetChip(label: "-1h", offsetMinutes: -60)
                quickOffsetChip(label: "-30m", offsetMinutes: -30)
                quickOffsetChip(label: "-15m", offsetMinutes: -15)

                Button {
                    selectedDate = Date()
                } label: {
                    Text("Now")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(themeManager.accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(themeManager.accentColor.opacity(0.14))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)

            // Native iOS Wheel DatePicker bounded up to Date()
            DatePicker(
                "Select start time",
                selection: $selectedDate,
                in: Date.distantPast...Date(),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .colorScheme(.dark)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)

            Button {
                let finalDate = min(selectedDate, Date())
                onConfirm(finalDate)
                dismiss()
            } label: {
                Text(mode.confirmButtonTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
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
            .padding(.horizontal, 24)
            .padding(.bottom, 16)

            Spacer(minLength: 0)
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.height(410), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    private func quickOffsetChip(label: String, offsetMinutes: Int) -> some View {
        Button {
            let shifted = selectedDate.addingTimeInterval(TimeInterval(offsetMinutes * 60))
            selectedDate = min(shifted, Date())
        } label: {
            Text(label)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(themeManager.primaryTextColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(themeManager.secondarySurfaceColor)
                        .overlay(
                            Capsule()
                                .strokeBorder(themeManager.borderColor, lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
#Preview("StartTimeSheetView") {
    StartTimeSheetView(
        mode: .editActive,
        initialDate: Date().addingTimeInterval(-3 * 3600),
        onConfirm: { _ in }
    )
    .environment(TimerManager())
    .environment(ThemeManager())
}
#endif
