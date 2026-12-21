import SwiftData
import SwiftUI
import UIKit

struct TimerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(HealthKitManager.self) private var healthKitManager

    /// Passed newest-first from `ContentView` to avoid redundant SQLite queries on tab switches.
    var weightRecords: [WeightRecord] = []

    @State private var startTimeSheetMode: StartTimeSheetView.Mode?
    @State private var showingEndFastSheet = false
    @State private var showingGoalSheet = false
    @State private var showingQuickWeightSheet = false
    @State private var quickWeightInput: String = ""
    @State private var showingFastingZonesSheet = false
    @State private var inspectedMilestone: RingPhaseMilestone?
    @State private var completionToast: String?

    /// Open-top horseshoe arc span (leaves a symmetrical gap at top dead center).
    private let dialArcSpan: Double = 0.90
    private let dialRotationDegrees: Double = -72.0
    private let dialLineWidth: CGFloat = 28.0
    private let dialRadius: CGFloat = 140.0

    var body: some View {
        ZStack(alignment: .top) {
            themeManager.backgroundColor
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topQuickBar
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                Spacer(minLength: 12)

                centralDialView
                    .padding(.vertical, 8)

                Spacer(minLength: 16)

                startedAndGoalSection
                    .padding(.horizontal, 28)

                Spacer(minLength: 24)

                primaryActionButton
                    .padding(.bottom, 24)
            }

            if let completionToast {
                toastBanner(message: completionToast)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .sheet(isPresented: $showingFastingZonesSheet) {
            FastingZonesSheetView(inspectedMilestone: inspectedMilestone)
        }
        .sheet(item: $startTimeSheetMode) { mode in
            let initialDate = (mode == .editActive ? timerManager.activeFastStartDate : nil) ?? Date()
            StartTimeSheetView(
                mode: mode,
                initialDate: initialDate
            ) { selectedDate in
                switch mode {
                case .editActive:
                    timerManager.updateActiveStartDate(selectedDate)
                case .startEarlier:
                    withAnimation(.spring(duration: 0.35)) {
                        timerManager.startFast(startDate: selectedDate)
                    }
                }
                themeManager.syncMilestoneNotifications(activeFastStartDate: timerManager.activeFastStartDate)
            }
        }
        .sheet(isPresented: $showingEndFastSheet) {
            EndFastSummarySheetView(
                onSave: { endDate, note in
                    if let record = timerManager.stopFast(in: modelContext, endDate: endDate, note: note) {
                        themeManager.syncMilestoneNotifications(activeFastStartDate: nil)
                        let stage = MetabolicZoneStage.stage(forElapsedHours: record.durationHours)
                        showCompletionToast("Saved \(record.formattedDurationShort) • \(stage.shortTitle)")
                    }
                },
                onDiscard: {
                    timerManager.discardActiveFast()
                    themeManager.syncMilestoneNotifications(activeFastStartDate: nil)
                    showCompletionToast("Active fast discarded")
                }
            )
        }
        .sheet(isPresented: $showingGoalSheet) {
            GoalSelectionSheetView()
        }
        .sheet(isPresented: $showingQuickWeightSheet) {
            quickLogWeightSheet
        }
    }

    // MARK: - Top Bar (Quick Weight Action & Flexi/Goal Badge)

    private var topQuickBar: some View {
        HStack(alignment: .center) {
            Button {
                prepareQuickWeightInput()
                showingQuickWeightSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "scalemass.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(themeManager.accentColor)

                    if let latest = weightRecords.first {
                        Text(latest.formattedWeight(in: themeManager.weightUnit))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(themeManager.primaryTextColor)
                    } else {
                        Text("Log Weight")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Image(systemName: "plus.circle.fill")
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(themeManager.cardBackgroundColor)
                        .overlay(
                            Capsule()
                                .strokeBorder(themeManager.borderColor, lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quick log weight")

            if healthKitManager.todayActiveEnergyKcal > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                    Text("\(Int(healthKitManager.todayActiveEnergyKcal.rounded())) kcal")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(themeManager.primaryTextColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(themeManager.cardBackgroundColor)
                        .overlay(
                            Capsule()
                                .strokeBorder(themeManager.borderColor, lineWidth: 1)
                        )
                )
            }

            Spacer()

            Button {
                showingGoalSheet = true
            } label: {
                Text(timerManager.badgeLabel)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(themeManager.accentColor)
                    .padding(.horizontal, timerManager.isFlexiMode ? 14 : 0)
                    .frame(
                        minWidth: 48,
                        minHeight: 48
                    )
                    .background(
                        Capsule()
                            .fill(themeManager.accentColor.opacity(0.15))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select Flexi mode or fasting goal")
        }
    }

    // MARK: - Central Circular Dial with Milestone Phase Icons Along the Ring

    private var centralDialView: some View {
        ZStack {
            // Unfilled horseshoe track
            Circle()
                .trim(from: 0, to: dialArcSpan)
                .stroke(
                    themeManager.secondarySurfaceColor,
                    style: StrokeStyle(lineWidth: dialLineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(dialRotationDegrees))

            // Active gradient arc synchronized with the phase milestone icons
            Circle()
                .trim(from: 0, to: dialArcSpan * timerManager.progress)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [
                            themeManager.accentColor,
                            themeManager.secondaryAccentColor
                        ]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * dialArcSpan)
                    ),
                    style: StrokeStyle(lineWidth: dialLineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(dialRotationDegrees))
                .animation(.easeInOut(duration: 0.35), value: timerManager.progress)

            // Phase & Autophagy Milestone Icons Positioned Along the Circular Ring
            ForEach(RingPhaseMilestone.allMilestones) { milestone in
                ringMilestoneNode(for: milestone)
            }

            // Center Stack: Tappable Active Phase Title, Optional Goal %, and HH:MM:SS Counter
            VStack(spacing: 6) {
                Button {
                    inspectedMilestone = nil
                    showingFastingZonesSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(
                            systemName: timerManager.isFasting
                                ? timerManager.activeMetabolicStage.systemIcon
                                : "sparkles"
                        )
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)

                        Text(
                            timerManager.isFasting
                                ? timerManager.activeMetabolicStage.shortTitle
                                : (timerManager.isFlexiMode ? "Flexi Fast" : "Ready to Fast")
                        )
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(themeManager.accentColor)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(themeManager.accentColor.opacity(0.7))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    timerManager.isFasting
                        ? "Active stage: \(timerManager.activeMetabolicStage.shortTitle). View fasting zones"
                        : "View fasting zones"
                )

                // Only display percentage label when a fixed hour target is set
                if let pct = timerManager.elapsedPercentage {
                    Text(timerManager.hasReachedGoal ? "Goal Reached • \(pct)%" : "Elapsed Time \(pct)%")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(timerManager.hasReachedGoal ? Color.green : themeManager.secondaryTextColor)
                } else if timerManager.isFasting {
                    Text(timerManager.activeMetabolicStage.hourRangeLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Text(timerManager.formattedElapsedTime)
                    .font(.system(size: 44, weight: .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.70)
                    .foregroundStyle(themeManager.primaryTextColor)
                    .contentTransition(.numericText())
                    .padding(.top, 2)

                if timerManager.hasReachedAutophagyMilestone {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.3.trianglepath")
                            .font(.system(size: 10, weight: .bold))
                        Text("Autophagy Active")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(Color(red: 0.06, green: 0.73, blue: 0.51))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color(red: 0.06, green: 0.73, blue: 0.51).opacity(0.16))
                    )
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 34)
        }
        .frame(width: 280, height: 280)
        .padding(14)
    }

    private func ringMilestoneNode(for milestone: RingPhaseMilestone) -> some View {
        let angleDegrees = dialRotationDegrees + (360.0 * dialArcSpan * milestone.ringFraction)
        let angleRadians = angleDegrees * .pi / 180.0
        let xOffset = dialRadius * CGFloat(cos(angleRadians))
        let yOffset = dialRadius * CGFloat(sin(angleRadians))

        let isReached = timerManager.isFasting && timerManager.elapsedHours >= milestone.thresholdHours
        let isCurrentlyInspected = inspectedMilestone?.id == milestone.id
        let isCurrentActiveStage: Bool = {
            guard timerManager.isFasting else { return false }
            if milestone.isAutophagyMilestone {
                return timerManager.elapsedHours >= 16.0 && timerManager.elapsedHours < 24.0
            }
            return timerManager.activeMetabolicStage.minimumHours == milestone.thresholdHours
        }()

        let highlightColor: Color = milestone.isAutophagyMilestone
            ? Color(red: 0.06, green: 0.73, blue: 0.51)
            : themeManager.accentColor

        return Button {
            inspectedMilestone = milestone
            showingFastingZonesSheet = true
        } label: {
            ZStack {
                Circle()
                    .fill(
                        isReached
                            ? (milestone.isAutophagyMilestone
                                ? Color(red: 0.05, green: 0.24, blue: 0.18)
                                : Color.black.opacity(0.82))
                            : themeManager.cardBackgroundColor
                    )
                    .frame(width: 26, height: 26)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isCurrentlyInspected || isCurrentActiveStage
                                    ? Color.white
                                    : (isReached ? highlightColor : Color.white.opacity(0.18)),
                                lineWidth: (isCurrentlyInspected || isCurrentActiveStage) ? 2.0 : 1.2
                            )
                    )
                    .shadow(
                        color: isReached ? highlightColor.opacity(0.55) : .clear,
                        radius: isCurrentActiveStage ? 6 : 3
                    )

                Image(systemName: milestone.systemIcon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(
                        isReached
                            ? (milestone.isAutophagyMilestone ? Color(red: 0.20, green: 0.92, blue: 0.68) : Color.white)
                            : themeManager.secondaryTextColor.opacity(0.55)
                    )
            }
        }
        .buttonStyle(.plain)
        .offset(x: xOffset, y: yOffset)
        .accessibilityLabel("\(milestone.title) (\(milestone.hourRangeLabel))")
    }

    // MARK: - Bottom Info Section (STARTED & GOAL)

    private var startedAndGoalSection: some View {
        HStack(alignment: .top) {
            VStack(spacing: 5) {
                Text("STARTED")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(themeManager.secondaryTextColor)

                if let start = timerManager.activeFastStartDate {
                    Text(Self.formatStartDisplay(start))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(themeManager.primaryTextColor)

                    Button {
                        startTimeSheetMode = .editActive
                    } label: {
                        Text("Edit start")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(themeManager.accentColor)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Not active")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Button {
                        startTimeSheetMode = .startEarlier
                    } label: {
                        Text("Started earlier?")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(themeManager.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)

            if let targetHours = timerManager.targetFastHours {
                VStack(spacing: 5) {
                    Text("GOAL")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(themeManager.secondaryTextColor)

                    if let projected = timerManager.projectedEndDate {
                        Text(Self.shortDateFormatter.string(from: projected))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(
                                timerManager.hasReachedGoal ? Color.green : themeManager.primaryTextColor
                            )
                    } else {
                        Text("\(Int(targetHours))h Target")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(themeManager.primaryTextColor)
                    }

                    Button {
                        showingGoalSheet = true
                    } label: {
                        Text("Edit \(Int(targetHours))h goal")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(themeManager.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(.snappy(duration: 0.25), value: timerManager.isFlexiMode)
    }

    // MARK: - Primary Start / End Fast Pill Button

    private var primaryActionButton: some View {
        Group {
            if timerManager.isFasting {
                Button {
                    showingEndFastSheet = true
                } label: {
                    Text("End Fast")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(themeManager.primaryTextColor)
                        .frame(width: 210, height: 54)
                        .background(
                            Capsule()
                                .fill(themeManager.secondarySurfaceColor)
                        )
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    withAnimation(.spring(duration: 0.35)) {
                        timerManager.startFast()
                        themeManager.syncMilestoneNotifications(activeFastStartDate: timerManager.activeFastStartDate)
                    }
                } label: {
                    Text("Start Fast")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 210, height: 54)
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
            }
        }
    }

    // MARK: - Quick Weight Sheet & Toast

    private var quickLogWeightSheet: some View {
        NavigationStack {
            Form {
                Section("Quick Weight Log (\(themeManager.weightUnit.rawValue))") {
                    TextField(
                        "Weight in \(themeManager.weightUnit.rawValue)",
                        text: $quickWeightInput
                    )
                    .keyboardType(.decimalPad)
                }

                Section {
                    Toggle(
                        "Sync with Apple Health",
                        isOn: Bindable(themeManager).syncHealthKitAutomatically
                    )
                    .tint(themeManager.accentColor)
                }
            }
            .scrollContentBackground(.hidden)
            .background(themeManager.backgroundColor)
            .navigationTitle("Log Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        showingQuickWeightSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveQuickWeight()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(260), .medium])
        .preferredColorScheme(.dark)
    }

    private func toastBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(themeManager.accentColor)
            Text(message)
                .font(.caption.weight(.bold))
                .foregroundStyle(themeManager.primaryTextColor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(themeManager.secondarySurfaceColor)
                .overlay(
                    Capsule()
                        .strokeBorder(themeManager.accentColor.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        )
    }

    // MARK: - Helpers

    private func showCompletionToast(_ message: String) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)

        withAnimation(.spring(duration: 0.3)) {
            completionToast = message
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if completionToast == message {
                withAnimation(.easeOut(duration: 0.25)) {
                    completionToast = nil
                }
            }
        }
    }

    private func prepareQuickWeightInput() {
        if let latest = weightRecords.first {
            let converted = latest.weight(in: themeManager.weightUnit)
            quickWeightInput = String(format: "%.1f", converted)
        } else {
            let defaultVal = themeManager.weightUnit.fromKilograms(themeManager.goalWeightKg)
            quickWeightInput = String(format: "%.1f", defaultVal)
        }
    }

    private func saveQuickWeight() {
        let normalized = quickWeightInput.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value > 0 else { return }

        let weightKg = themeManager.weightUnit.toKilograms(value)
        let record = WeightRecord(date: .now, weightKg: weightKg)
        modelContext.insert(record)
        try? modelContext.save()

        if themeManager.syncHealthKitAutomatically {
            Task {
                _ = await healthKitManager.writeWeight(weightKg: weightKg, date: .now)
            }
        }
        showingQuickWeightSheet = false
    }

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d, h:mm a"
        return formatter
    }()

    private static let olderDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, h:mm a"
        return formatter
    }()

    private static func formatStartDisplay(_ date: Date) -> String {
        let elapsedDays = Date.now.timeIntervalSince(date) / 86_400.0
        if elapsedDays >= 6.0 {
            return olderDateFormatter.string(from: date)
        }
        return shortDateFormatter.string(from: date)
    }
}

#if DEBUG
#Preview("TimerView - Active Flexi Fast") {
    TimerView()
        .environment(TimerManager())
        .environment(ThemeManager())
        .environment(HealthKitManager())
        .environment(ICloudBackupManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
