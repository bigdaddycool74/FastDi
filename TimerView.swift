import SwiftData
import SwiftUI

struct TimerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(HealthKitManager.self) private var healthKitManager

    @Query(sort: \WeightRecord.date, order: .reverse)
    private var weightRecords: [WeightRecord]

    @State private var showingStartDatePicker = false
    @State private var editedStartDate: Date = .now
    @State private var showingEndDatePicker = false
    @State private var editedEndDate: Date = .now
    @State private var showingGoalSheet = false
    @State private var showingQuickWeightSheet = false
    @State private var quickWeightInput: String = ""

    /// Open-top horseshoe arc span (leaves a symmetrical gap at top dead center).
    private let dialArcSpan: Double = 0.90
    private let dialRotationDegrees: Double = -72.0
    private let dialLineWidth: CGFloat = 28.0

    var body: some View {
        NavigationStack {
            ZStack {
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

                    metabolicZonesMinimalSection
                        .padding(.horizontal, 24)
                        .padding(.top, 22)

                    Spacer(minLength: 20)

                    primaryActionButton
                        .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingStartDatePicker) {
                adjustStartTimeSheet
            }
            .sheet(isPresented: $showingEndDatePicker) {
                confirmEndFastSheet
            }
            .sheet(isPresented: $showingGoalSheet) {
                editGoalAndFlexiSheet
            }
            .sheet(isPresented: $showingQuickWeightSheet) {
                quickLogWeightSheet
            }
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
            .accessibilityLabel("Select Flexi mode or reference fasting goal")
        }
    }

    // MARK: - Central Circular Dial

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

            // Active gradient arc (tracks 0–24h metabolic milestones in Flexi mode, or targetFastHours in Goal mode)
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

            // Center Stack: Zone Title, Optional Goal %, and HH:MM:SS Counter
            VStack(spacing: 6) {
                Text(
                    timerManager.isFasting
                        ? timerManager.activeMetabolicStage.rawValue
                        : (timerManager.isFlexiMode ? "Flexi Fast" : "Ready to Fast")
                )
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(themeManager.accentColor)

                // Only display percentage label when a fixed hour target is set
                if let pct = timerManager.elapsedPercentage {
                    Text("Elapsed Time \(pct)%")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Text(timerManager.formattedElapsedTime)
                    .font(.system(size: 46, weight: .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .foregroundStyle(themeManager.primaryTextColor)
                    .contentTransition(.numericText())
                    .padding(.top, 2)
            }
            .padding(.horizontal, 28)
        }
        .frame(width: 280, height: 280)
    }

    // MARK: - Bottom Info Section (Centered STARTED in Flexi Mode, Two Columns in Goal Mode)

    private var startedAndGoalSection: some View {
        HStack(alignment: .top) {
            // STARTED Column (Centered automatically when GOAL column is hidden in Flexi mode)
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
                        editedStartDate = start
                        showingStartDatePicker = true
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

                    Text("Tap Start below")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(themeManager.secondaryTextColor.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity)

            // GOAL Column (Only rendered when a fixed target hour preset is active)
            if let targetHours = timerManager.targetFastHours {
                VStack(spacing: 5) {
                    Text("GOAL")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(themeManager.secondaryTextColor)

                    if let projected = timerManager.projectedEndDate {
                        Text(Self.shortDateFormatter.string(from: projected))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(themeManager.primaryTextColor)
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

    // MARK: - Minimal Metabolic Zones Indicator (0–12h, 12–18h, 18h+)

    private var metabolicZonesMinimalSection: some View {
        VStack(spacing: 8) {
            ForEach(MetabolicZoneStage.allCases) { stage in
                let isActive = timerManager.isFasting && timerManager.activeMetabolicStage == stage
                let isCompletedStage = timerManager.isFasting && timerManager.elapsedHours >= stage.minimumHours && !isActive

                HStack(spacing: 10) {
                    Circle()
                        .fill(
                            isActive
                                ? themeManager.accentColor
                                : (isCompletedStage ? themeManager.secondaryAccentColor : themeManager.secondaryTextColor.opacity(0.35))
                        )
                        .frame(width: 7, height: 7)

                    Text(stage.hourRangeLabel)
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(
                            isActive ? themeManager.accentColor : themeManager.secondaryTextColor
                        )
                        .frame(width: 48, alignment: .leading)

                    Text(stage.rawValue)
                        .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(
                            isActive ? themeManager.primaryTextColor : themeManager.secondaryTextColor
                        )

                    Spacer()

                    if isActive {
                        Text("ACTIVE")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(themeManager.accentColor.opacity(0.18))
                            )
                            .foregroundStyle(themeManager.accentColor)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isActive ? themeManager.cardBackgroundColor : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isActive ? themeManager.accentColor.opacity(0.45) : Color.clear,
                                    lineWidth: 1
                                )
                        )
                )
                .opacity(isActive ? 1.0 : (timerManager.isFasting ? 0.45 : 0.6))
                .animation(.easeInOut(duration: 0.25), value: isActive)
            }
        }
    }

    // MARK: - Primary Start / End Fast Pill Button

    private var primaryActionButton: some View {
        Group {
            if timerManager.isFasting {
                Button {
                    editedEndDate = .now
                    showingEndDatePicker = true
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

    // MARK: - Sheets

    private var adjustStartTimeSheet: some View {
        VStack(spacing: 0) {
            // Custom Header Row: Cancel (✕), Title ("Select start time"), Confirm (✓)
            HStack {
                Button {
                    showingStartDatePicker = false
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

                Text("Select start time")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Button {
                    let clampedDate = min(editedStartDate, Date())
                    timerManager.updateActiveStartDate(clampedDate)
                    showingStartDatePicker = false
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
            .padding(.bottom, 6)

            Divider()
                .overlay(themeManager.borderColor)

            // Native iOS Wheel DatePicker (Date, Hour, Minute, AM/PM) with no lower cutoff (...Date())
            DatePicker(
                "Select start time",
                selection: $editedStartDate,
                in: Date.distantPast...Date(),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .colorScheme(.dark)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            Spacer(minLength: 0)
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    private var confirmEndFastSheet: some View {
        let startDate = timerManager.activeFastStartDate ?? Date.distantPast
        let validEndDate = max(startDate, min(editedEndDate, Date()))
        let durationSeconds = max(0, validEndDate.timeIntervalSince(startDate))
        let durationHours = durationSeconds / 3600.0
        let totalMinutes = Int(durationSeconds) / 60
        let formattedDuration = "\(totalMinutes / 60)h \(totalMinutes % 60)m"
        let achievedStage = MetabolicZoneStage.stage(forElapsedHours: durationHours)

        return VStack(spacing: 0) {
            // Custom Header Row: Cancel (✕), Title ("Confirm end time"), Confirm (✓)
            HStack {
                Button {
                    showingEndDatePicker = false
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

                Text("Confirm end time")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Button {
                    _ = timerManager.stopFast(in: modelContext, endDate: validEndDate)
                    showingEndDatePicker = false
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save and end fast")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Live Recalculated Duration & Achieved Zone Summary Bar
            HStack(spacing: 10) {
                Text("Duration: \(formattedDuration)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(themeManager.primaryTextColor)

                Text("•")
                    .foregroundStyle(themeManager.secondaryTextColor)

                Text(achievedStage.rawValue)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(themeManager.accentColor)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(themeManager.secondarySurfaceColor)

            // Native iOS Wheel DatePicker bounded between activeFastStartDate and Date()
            DatePicker(
                "Select end time",
                selection: $editedEndDate,
                in: startDate...Date(),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .colorScheme(.dark)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            // Primary Save Button + Optional Discard Button
            VStack(spacing: 10) {
                Button {
                    _ = timerManager.stopFast(in: modelContext, endDate: validEndDate)
                    showingEndDatePicker = false
                } label: {
                    Text("Save & End Fast (\(formattedDuration))")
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

                Button(role: .destructive) {
                    timerManager.discardActiveFast()
                    showingEndDatePicker = false
                } label: {
                    Text("Discard Fast Without Saving")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red.opacity(0.85))
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)

            Spacer(minLength: 0)
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.height(410)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    private var editGoalAndFlexiSheet: some View {
        NavigationStack {
            Form {
                Section("Open-Ended Mode") {
                    Button {
                        timerManager.enableFlexiMode()
                        showingGoalSheet = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Flexi (No Goal)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text("Count upward freely along the 24h metabolic stages with no target end time.")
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
                        Button {
                            timerManager.applyPreset(preset)
                            showingGoalSheet = false
                        } label: {
                            HStack {
                                Text("\(Int(preset.fastingHours))h • \(preset.title)")
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Spacer()
                                if !timerManager.isFlexiMode && Int(timerManager.targetFastHours ?? 0) == Int(preset.fastingHours) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(themeManager.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(themeManager.backgroundColor)
            .navigationTitle("Reference Fasting Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showingGoalSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }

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
                    Label(
                        "Saved directly to on-device SwiftData storage.",
                        systemImage: "checkmark.shield.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(themeManager.secondaryTextColor)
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
        .presentationDetents([.height(250)])
        .preferredColorScheme(.dark)
    }

    // MARK: - Helpers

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
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
