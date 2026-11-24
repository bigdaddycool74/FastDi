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
    @State private var showingFastingZonesSheet = false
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

                    Spacer(minLength: 24)

                    primaryActionButton
                        .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                timerManager.syncWidgetSharedState(reloadTimeline: true)
            }
            .sheet(isPresented: $showingFastingZonesSheet) {
                fastingZonesModalSheet
            }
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

    // MARK: - "Fasting Zones" Modal Sheet (Presented on Ring Icon Tap, Dismissible via ✕ or Swipe Down)

    private struct ZoneSheetSpec: Identifiable {
        let id: String
        let title: String
        let rangeText: String
        let minHours: Double
        let maxHours: Double?
        let description: String
    }

    private static let sequentialZoneSpecs: [ZoneSheetSpec] = [
        ZoneSheetSpec(
            id: "anabolic",
            title: "Anabolic",
            rangeText: "0-4h",
            minHours: 0,
            maxHours: 4,
            description: "Your body digests the last meal. The nutrients are used and excess energy is stored."
        ),
        ZoneSheetSpec(
            id: "catabolic",
            title: "Catabolic",
            rangeText: "4-16h",
            minHours: 4,
            maxHours: 16,
            description: "The energy from the last meal is burned. Stored energy like glycogen is used."
        ),
        ZoneSheetSpec(
            id: "fatBurning",
            title: "Fat Burning",
            rangeText: "16-24h",
            minHours: 16,
            maxHours: 24,
            description: "Your body switches to rely more on burning fat for energy."
        ),
        ZoneSheetSpec(
            id: "ketosis",
            title: "Ketosis",
            rangeText: "24-72h",
            minHours: 24,
            maxHours: 72,
            description: "The transformation of fat to ketones is increasing. Ketones are an alternative energy source."
        ),
        ZoneSheetSpec(
            id: "deepKetosis",
            title: "Deep Ketosis",
            rangeText: "72h+",
            minHours: 72,
            maxHours: nil,
            description: "The ketone production stabilizes and cells do cleanup, repair, and recycling processes."
        )
    ]

    private var fastingZonesModalSheet: some View {
        let elapsedH = timerManager.isFasting ? timerManager.elapsedHours : 0.0

        return VStack(spacing: 0) {
            // Top Header: Centered "Fasting Zones" + Top-Right "✕" Close Button
            HStack {
                Color.clear
                    .frame(width: 36, height: 36)

                Spacer()

                Text("Fasting Zones")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.white)

                Spacer()

                Button {
                    showingFastingZonesSheet = false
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
                    // Main 5-Phase Card (Matching Screenshot 1)
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(Self.sequentialZoneSpecs) { zone in
                            let isCompleted: Bool = {
                                guard timerManager.isFasting, let maxH = zone.maxHours else { return false }
                                return elapsedH >= maxH
                            }()
                            let isActive: Bool = {
                                guard timerManager.isFasting else { return false }
                                if let maxH = zone.maxHours {
                                    return elapsedH >= zone.minHours && elapsedH < maxH
                                }
                                return elapsedH >= zone.minHours
                            }()
                            let zoneProgress: Double = {
                                guard isActive else { return 0 }
                                if let maxH = zone.maxHours {
                                    return min(1.0, max(0.05, (elapsedH - zone.minHours) / max(1.0, maxH - zone.minHours)))
                                }
                                return min(1.0, max(0.15, (elapsedH - 72.0) / 24.0))
                            }()

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(zone.title)
                                            .font(.system(size: 17, weight: .bold))
                                            .foregroundStyle(Color.white)

                                        Text(zone.description)
                                            .font(.system(size: 14))
                                            .foregroundStyle(Color.white.opacity(0.62))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }

                                    Spacer(minLength: 8)

                                    VStack(alignment: .trailing, spacing: 8) {
                                        Text(zone.rangeText)
                                            .font(.system(size: 13, weight: .bold).monospacedDigit())
                                            .foregroundStyle(Color.white.opacity(0.85))

                                        if isCompleted {
                                            ZStack {
                                                Circle()
                                                    .fill(Color.green)
                                                    .frame(width: 24, height: 24)
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 12, weight: .bold))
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
                                                .frame(height: 4)

                                            Capsule()
                                                .fill(Color(red: 0.96, green: 0.62, blue: 0.04))
                                                .frame(width: max(12, geo.size.width * zoneProgress), height: 4)
                                        }
                                    }
                                    .frame(height: 4)
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(red: 0.13, green: 0.13, blue: 0.14))
                    )

                    // Separate Autophagy Milestone Card Below (Matching Bottom of Screenshot 1)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.3.trianglepath")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Color(red: 0.06, green: 0.73, blue: 0.51))
                                Text("Autophagy")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(Color.white)
                            }

                            Spacer()

                            Text("16h+")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.85))
                        }

                        Text("Cells initiate cleanup, repair, and recycling of damaged proteins (~16–24h+). Exact human timing varies by individual and metabolic state.")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(red: 0.13, green: 0.13, blue: 0.14))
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
        .presentationDetents([.height(260)])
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
