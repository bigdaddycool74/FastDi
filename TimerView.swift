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
    @State private var inspectedMilestone: RingPhaseMilestone?

    /// Open-top horseshoe arc span (leaves a symmetrical gap at top dead center).
    private let dialArcSpan: Double = 0.90
    private let dialRotationDegrees: Double = -72.0
    private let dialLineWidth: CGFloat = 28.0
    private let dialRadius: CGFloat = 140.0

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

                    activePhaseCompactCard
                        .padding(.horizontal, 24)
                        .padding(.top, 18)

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

            // Center Stack: Active Phase Title, Optional Goal %, and HH:MM:SS Counter
            VStack(spacing: 6) {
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
                }

                // Only display percentage label when a fixed hour target is set
                if let pct = timerManager.elapsedPercentage {
                    Text("Elapsed Time \(pct)%")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(themeManager.secondaryTextColor)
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
            withAnimation(.snappy(duration: 0.22)) {
                if inspectedMilestone?.id == milestone.id {
                    inspectedMilestone = nil
                } else {
                    inspectedMilestone = milestone
                }
            }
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

    // MARK: - Compact Active Phase & Ring Milestone Inspector Card (No Tall Vertical List)

    private var activePhaseCompactCard: some View {
        let activeMilestone: RingPhaseMilestone = {
            if let inspectedMilestone {
                return inspectedMilestone
            }
            let currentMinHours = timerManager.activeMetabolicStage.minimumHours
            return RingPhaseMilestone.allMilestones.first {
                !$0.isAutophagyMilestone && $0.thresholdHours == currentMinHours
            } ?? RingPhaseMilestone.allMilestones[0]
        }()

        let isReached = timerManager.isFasting && timerManager.elapsedHours >= activeMilestone.thresholdHours
        let accent = activeMilestone.isAutophagyMilestone
            ? Color(red: 0.06, green: 0.73, blue: 0.51)
            : themeManager.accentColor

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(accent.opacity(0.18))
                        .frame(width: 30, height: 30)
                    Image(systemName: activeMilestone.systemIcon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(activeMilestone.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(themeManager.primaryTextColor)

                        Text(activeMilestone.hourRangeLabel)
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(accent.opacity(0.16))
                            )
                    }

                    Text(activeMilestone.description)
                        .font(.system(size: 11))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                if inspectedMilestone != nil {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            inspectedMilestone = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                    .buttonStyle(.plain)
                } else if isReached {
                    Text("ACTIVE")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.5)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(accent.opacity(0.18))
                        )
                        .foregroundStyle(accent)
                }
            }

            // Compact Horizontal Milestone Legend Strip (Tap any icon on the ring or strip to inspect)
            HStack(spacing: 6) {
                ForEach(RingPhaseMilestone.allMilestones) { item in
                    let itemReached = timerManager.isFasting && timerManager.elapsedHours >= item.thresholdHours
                    let itemSelected = activeMilestone.id == item.id
                    let itemColor = item.isAutophagyMilestone
                        ? Color(red: 0.06, green: 0.73, blue: 0.51)
                        : themeManager.accentColor

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            inspectedMilestone = (inspectedMilestone?.id == item.id) ? nil : item
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: item.systemIcon)
                                .font(.system(size: 9, weight: .bold))
                            Text(item.shortBadge)
                                .font(.system(size: 9, weight: .bold).monospacedDigit())
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity)
                        .background(
                            Capsule()
                                .fill(
                                    itemSelected
                                        ? itemColor.opacity(0.24)
                                        : (itemReached ? itemColor.opacity(0.12) : themeManager.secondarySurfaceColor)
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            itemSelected ? itemColor : Color.clear,
                                            lineWidth: 1
                                        )
                                )
                        )
                        .foregroundStyle(
                            itemSelected || itemReached
                                ? (item.isAutophagyMilestone ? Color(red: 0.20, green: 0.92, blue: 0.68) : themeManager.primaryTextColor)
                                : themeManager.secondaryTextColor.opacity(0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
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
