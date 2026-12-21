import Charts
import SwiftData
import SwiftUI
import UIKit

/// Supported time range filters for the weight trend chart (excluding 1D noise).
enum WeightChartPeriod: String, CaseIterable, Identifiable {
    case sevenDays = "7D"
    case thirtyDays = "30D"
    case ninetyDays = "90D"
    case halfYear = "180D"
    case oneYear = "1Y"
    case allTime = "All"

    var id: String { rawValue }

    var lookbackDays: Int? {
        switch self {
        case .sevenDays: return 7
        case .thirtyDays: return 30
        case .ninetyDays: return 90
        case .halfYear: return 180
        case .oneYear: return 365
        case .allTime: return nil
        }
    }
}

struct WeightView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ThemeManager.self) private var themeManager
    @Environment(HealthKitManager.self) private var healthKitManager
    @Environment(ICloudBackupManager.self) private var iCloudBackupManager

    /// Passed newest-first (`SortDescriptor(\WeightRecord.date, order: .reverse)`) from `ContentView`.
    var weightRecords: [WeightRecord] = []

    // Chart period selection
    @State private var selectedPeriod: WeightChartPeriod = .thirtyDays

    // Log / Edit Weight Dual-Wheel Sheet State
    @State private var showingLogWeightSheet = false
    @State private var editingWeightRecord: WeightRecord?
    @State private var selectedWholeWeight: Int = 72
    @State private var selectedTenthsWeight: Int = 4
    @State private var selectedEntryDate: Date = .now

    // Edit Goal Wheel Sheet State
    @State private var showingEditGoalSheet = false
    @State private var goalWholeWeight: Int = 70
    @State private var goalTenthsWeight: Int = 0

    // Full Weight History Sheet State
    @State private var showingFullHistorySheet = false

    // Toast Notification State
    @State private var toastMessage: String?

    // Cached derived weight analytics (avoids recomputing rolling averages & deltas on toast/sheet/wheel updates)
    private struct WeightCacheKey: Equatable {
        let count: Int
        let latestId: UUID?
        let latestKg: Double?
        let latestDate: Date?
        let earliestId: UUID?
        let unit: WeightUnit
        let goalWeightKg: Double
        let period: WeightChartPeriod
        let localEditRevision: Int
    }

    private struct WeightAnalyticsCache {
        let deltaSummary: WeightDeltaSummary
        let weeklyRate: Double?
        let sevenDayVal: Double?
        let fourteenDayVal: Double?
        let thirtyDayVal: Double?
        let chartPoints: [WeightRollingAveragePoint]
        let yDomain: ClosedRange<Double>
    }

    @State private var localEditRevision: Int = 0
    @State private var cachedAnalytics: WeightAnalyticsCache?

    private var weightCacheKey: WeightCacheKey {
        WeightCacheKey(
            count: weightRecords.count,
            latestId: latestRecord?.id,
            latestKg: latestRecord?.weightKg,
            latestDate: latestRecord?.date,
            earliestId: earliestRecord?.id,
            unit: themeManager.weightUnit,
            goalWeightKg: themeManager.goalWeightKg,
            period: selectedPeriod,
            localEditRevision: localEditRevision
        )
    }

    private func computeWeightAnalytics() -> WeightAnalyticsCache {
        let unit = themeManager.weightUnit
        let goalValue = unit.fromKilograms(themeManager.goalWeightKg)
        let deltaSummary = WeightTrendAnalytics.deltaSummary(
            recordsNewestFirst: weightRecords,
            unit: unit
        )
        let weeklyRate = WeightTrendAnalytics.thirtyDayWeeklyRate(
            recordsNewestFirst: weightRecords,
            in: unit
        )
        let sevenDayVal = WeightTrendAnalytics.historicalWeight(
            recordsNewestFirst: weightRecords,
            daysAgo: 7,
            in: unit
        )
        let fourteenDayVal = WeightTrendAnalytics.historicalWeight(
            recordsNewestFirst: weightRecords,
            daysAgo: 14,
            in: unit
        )
        let thirtyDayVal = WeightTrendAnalytics.historicalWeight(
            recordsNewestFirst: weightRecords,
            daysAgo: 30,
            in: unit
        )
        let chartPoints = WeightTrendAnalytics.rollingAverageSeries(
            recordsNewestFirst: weightRecords,
            windowDays: 7,
            periodLookbackDays: selectedPeriod.lookbackDays,
            unit: unit
        )
        let yDomain = WeightTrendAnalytics.goalAnchoredYDomain(
            for: chartPoints,
            goalValue: goalValue,
            unit: unit
        )
        return WeightAnalyticsCache(
            deltaSummary: deltaSummary,
            weeklyRate: weeklyRate,
            sevenDayVal: sevenDayVal,
            fourteenDayVal: fourteenDayVal,
            thirtyDayVal: thirtyDayVal,
            chartPoints: chartPoints,
            yDomain: yDomain
        )
    }

    /// Oldest weight entry on the chronological timeline.
    private var earliestRecord: WeightRecord? {
        weightRecords.last
    }

    /// Most recent weight entry on the chronological timeline.
    private var latestRecord: WeightRecord? {
        weightRecords.first
    }

    var body: some View {
        let analytics = cachedAnalytics ?? computeWeightAnalytics()

        NavigationStack {
            ZStack(alignment: .top) {
                themeManager.backgroundColor
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 20) {
                        weightEntryHeaderCard(deltaSummary: analytics.deltaSummary)
                        weightGoalSectionCard(weeklyRate: analytics.weeklyRate)
                        appleWatchActivityCard
                        recentWeightsSnapshotSection(
                            sevenDayVal: analytics.sevenDayVal,
                            fourteenDayVal: analytics.fourteenDayVal,
                            thirtyDayVal: analytics.thirtyDayVal
                        )
                        interactiveTrendChartCard(
                            chartPoints: analytics.chartPoints,
                            yDomain: analytics.yDomain
                        )
                        loggedEntriesListSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }

                if let toastMessage {
                    toastBanner(message: toastMessage)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(10)
                }
            }
            .navigationTitle("Weight & Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(themeManager.backgroundColor, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .sheet(isPresented: $showingLogWeightSheet) {
                logWeightWheelSheet
            }
            .sheet(isPresented: $showingEditGoalSheet) {
                editGoalWheelSheet
            }
            .sheet(isPresented: $showingFullHistorySheet) {
                WeightFullHistoryView()
            }
            .onAppear {
                if cachedAnalytics == nil {
                    cachedAnalytics = computeWeightAnalytics()
                }
            }
            .onChange(of: weightCacheKey) { _, _ in
                cachedAnalytics = computeWeightAnalytics()
            }
        }
    }

    // MARK: - 1. Weight Entry Header Card & "+ Log Weight" Button

    private func weightEntryHeaderCard(deltaSummary: WeightDeltaSummary) -> some View {
        let unit = themeManager.weightUnit
        let currentDisplay = latestRecord.map {
            String(format: "%.1f", $0.weight(in: unit))
        } ?? String(format: "%.1f", unit.fromKilograms(themeManager.goalWeightKg))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("CURRENT WEIGHT")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.7)
                            .foregroundStyle(themeManager.secondaryTextColor)

                        if healthKitManager.isAuthorizedOrConnected {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.pink)
                        } else {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(themeManager.accentColor)
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(currentDisplay)
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(themeManager.primaryTextColor)

                        Text(unit.rawValue)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    if let latestRecord {
                        Text("Last logged \(latestRecord.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    } else {
                        Text("No entries recorded yet")
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                }

                Spacer()

                Button {
                    prepareLogWeightWheelState()
                    showingLogWeightSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                        Text("Log Weight")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 18)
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
                .accessibilityLabel("Log Weight")
            }

            if deltaSummary.entryCount >= 1 {
                Divider()
                    .overlay(themeManager.borderColor)

                WeightDeltaStripView(
                    summary: deltaSummary,
                    currentWeightKg: latestRecord?.weightKg,
                    goalWeightKg: themeManager.goalWeightKg,
                    unit: unit
                )
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    // MARK: - 2. "Weight Goal" Section Card

    private func weightGoalSectionCard(weeklyRate: Double?) -> some View {
        let unit = themeManager.weightUnit
        let goalVal = unit.fromKilograms(themeManager.goalWeightKg)
        let currentVal = latestRecord?.weight(in: unit) ?? goalVal
        let startVal = earliestRecord?.weight(in: unit) ?? currentVal

        let remainingDelta = goalVal - currentVal
        let remainingText: String = {
            if abs(remainingDelta) < 0.05 {
                return "Goal achieved!"
            }
            let sign = remainingDelta > 0 ? "+" : ""
            return String(format: "%@%.1f %@ to goal", sign, remainingDelta, unit.rawValue)
        }()

        let progressFraction: Double = {
            let totalDistance = abs(startVal - goalVal)
            guard totalDistance > 0.05 else {
                return abs(currentVal - goalVal) < 0.1 ? 1.0 : 0.5
            }
            let covered = abs(startVal - currentVal)
            let movingTowardGoal = (startVal >= goalVal && currentVal <= startVal) ||
                                   (startVal <= goalVal && currentVal >= startVal)
            guard movingTowardGoal else { return 0.05 }
            return min(1.0, max(0.0, covered / totalDistance))
        }()

        let progressPercent = Int((progressFraction * 100.0).rounded())
        let estimatedGoalText = WeightTrendAnalytics.estimatedTimeToGoal(
            currentVal: currentVal,
            goalVal: goalVal,
            weeklyRate: weeklyRate
        )

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "flag.checkered.circle.fill")
                        .font(.title3)
                        .foregroundStyle(themeManager.accentColor)
                    Text("Weight Goal")
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)
                }

                Spacer()

                Button {
                    prepareGoalWheelState()
                    showingEditGoalSheet = true
                } label: {
                    Text("Edit Goal")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(themeManager.secondarySurfaceColor)
                        )
                        .foregroundStyle(themeManager.accentColor)
                }
                .buttonStyle(.plain)
            }

            // Target & Remaining Row
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TARGET")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(themeManager.secondaryTextColor)
                    Text(String(format: "%.1f %@", goalVal, unit.rawValue))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(themeManager.primaryTextColor)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text("REMAINING")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(themeManager.secondaryTextColor)
                    Text(remainingText)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(themeManager.accentColor)
                }
            }

            // Progress Bar & Completion Percentage
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                            .frame(height: 10)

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
                            .frame(width: max(10, geo.size.width * progressFraction), height: 10)
                            .animation(.easeInOut(duration: 0.35), value: progressFraction)
                    }
                }
                .frame(height: 10)

                HStack {
                    Text("\(progressPercent)% of goal achieved")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                    Spacer()
                    if let earliestRecord {
                        Text(String(format: "Start: %.1f %@", earliestRecord.weight(in: unit), unit.rawValue))
                            .font(.caption)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                }
            }

            Divider()
                .overlay(themeManager.borderColor)

            // 30-Day Trend Rate & Estimated Time to Goal
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("30-DAY TREND RATE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(themeManager.secondaryTextColor)

                    if let weeklyRate {
                        let sign = weeklyRate > 0 ? "+" : ""
                        Text(String(format: "%@%.2f %@ / week", sign, weeklyRate, unit.rawValue))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(themeManager.primaryTextColor)
                    } else {
                        Text("Need 2+ logs")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    Text("ESTIMATED TIME TO GOAL")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Text(estimatedGoalText)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(themeManager.accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    // MARK: - 2B. Apple Watch Active Energy & Recent Workouts Card

    private var appleWatchActivityCard: some View {
        let isConnected = healthKitManager.isAuthorizedOrConnected
        let todayKcal = Int(healthKitManager.todayActiveEnergyKcal.rounded())
        let workouts = healthKitManager.recentWorkouts

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color.pink.opacity(0.16))
                            .frame(width: 30, height: 30)
                        Image(systemName: "applewatch")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.pink)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Apple Watch & Activity")
                            .font(.headline)
                            .foregroundStyle(themeManager.primaryTextColor)
                        Text(isConnected ? "Synced with Apple Health" : "Connect Apple Health to sync workouts & weight")
                            .font(.caption2)
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }
                }

                Spacer()

                Button {
                    Task {
                        let result = await healthKitManager.syncAllFromAppleHealth(context: modelContext)
                        if let err = healthKitManager.lastErrorMessage {
                            triggerHapticAndToast(err)
                        } else if result.importedWeightCount > 0 {
                            iCloudBackupManager.scheduleAutoBackup(context: modelContext)
                            triggerHapticAndToast("Imported \(result.importedWeightCount) weight\(result.importedWeightCount == 1 ? "" : "s") from Apple Health")
                        } else {
                            triggerHapticAndToast("Synced Apple Health & Apple Watch activity")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if healthKitManager.isSyncing {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(themeManager.accentColor)
                        } else {
                            Image(systemName: isConnected ? "arrow.triangle.2.circlepath" : "heart.fill")
                                .font(.caption2.weight(.bold))
                        }
                        Text(isConnected ? "Sync" : "Connect")
                            .font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                    )
                    .foregroundStyle(isConnected ? themeManager.accentColor : .pink)
                }
                .buttonStyle(.plain)
            }

            // Today's Active Calories Summary Tile
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "flame.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("TODAY'S ACTIVE ENERGY")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(todayKcal)")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(themeManager.primaryTextColor)
                            Text("kcal")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(themeManager.secondarySurfaceColor)
                )

                HStack(spacing: 10) {
                    Image(systemName: "figure.run")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(themeManager.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("RECENT WORKOUTS")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(workouts.count)")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(themeManager.primaryTextColor)
                            Text("last 14d")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(themeManager.secondarySurfaceColor)
                )
            }

            // Recent Workouts List (Up to 3 on Dashboard)
            if !workouts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(Array(workouts.prefix(3))) { workout in
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(themeManager.accentColor.opacity(0.16))
                                    .frame(width: 34, height: 34)
                                Image(systemName: workout.systemIcon)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(themeManager.accentColor)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(workout.activityName)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(themeManager.primaryTextColor)
                                Text(workout.endDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(workout.durationMinutes) min")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(themeManager.primaryTextColor)

                                if workout.activeEnergyKcal > 0 {
                                    Text("\(Int(workout.activeEnergyKcal.rounded())) kcal")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(themeManager.secondarySurfaceColor.opacity(0.75))
                        )
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    // MARK: - 3. "Recent Weights" Snapshot

    private func recentWeightsSnapshotSection(
        sevenDayVal: Double?,
        fourteenDayVal: Double?,
        thirtyDayVal: Double?
    ) -> some View {
        let unit = themeManager.weightUnit
        let latestVal = latestRecord?.weight(in: unit)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Recent Weights Snapshot")
                .font(.headline)
                .foregroundStyle(themeManager.primaryTextColor)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    snapshotComparisonTile(
                        label: "Latest",
                        weightValue: latestVal,
                        referenceCurrent: nil,
                        unit: unit,
                        isHighlighted: true
                    )

                    snapshotComparisonTile(
                        label: "7 Days Ago",
                        weightValue: sevenDayVal,
                        referenceCurrent: latestVal,
                        unit: unit,
                        isHighlighted: false
                    )

                    snapshotComparisonTile(
                        label: "14 Days Ago",
                        weightValue: fourteenDayVal,
                        referenceCurrent: latestVal,
                        unit: unit,
                        isHighlighted: false
                    )

                    snapshotComparisonTile(
                        label: "30 Days Ago",
                        weightValue: thirtyDayVal,
                        referenceCurrent: latestVal,
                        unit: unit,
                        isHighlighted: false
                    )
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func snapshotComparisonTile(
        label: String,
        weightValue: Double?,
        referenceCurrent: Double?,
        unit: WeightUnit,
        isHighlighted: Bool
    ) -> some View {
        let delta: Double? = {
            guard let weightValue, let referenceCurrent else { return nil }
            return referenceCurrent - weightValue
        }()

        return VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(isHighlighted ? themeManager.accentColor : themeManager.secondaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if let weightValue {
                Text(String(format: "%.1f %@", weightValue, unit.rawValue))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(themeManager.primaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text("—")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(themeManager.secondaryTextColor)
            }

            if let delta {
                Text("\(WeightTrendAnalytics.formatSignedDelta(delta, unit: unit)) since")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(delta <= 0 ? themeManager.accentColor : themeManager.secondaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                Text(isHighlighted ? "Most recent" : "No log near date")
                    .font(.caption2)
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(minWidth: 132, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isHighlighted ? themeManager.accentColor.opacity(0.45) : themeManager.borderColor,
                            lineWidth: 1
                        )
                )
        )
    }

    // MARK: - 4. Interactive Trend Chart (7D, 30D, 90D, 180D, 1Y, All)

    private func interactiveTrendChartCard(
        chartPoints: [WeightRollingAveragePoint],
        yDomain: ClosedRange<Double>
    ) -> some View {
        let unit = themeManager.weightUnit
        let goalValue = unit.fromKilograms(themeManager.goalWeightKg)
        let showRollingAverage = chartPoints.count >= 2
            && chartPoints.contains(where: { $0.windowSampleCount >= 2 })
        let latestRollingAvg = showRollingAverage ? chartPoints.last?.rollingAverage : nil

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Weight Progression")
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("\(chartPoints.count) entries in \(selectedPeriod.rawValue) window")
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                }
                Spacer()
                Text(String(format: "Scale %.0f–%.0f %@", yDomain.lowerBound, yDomain.upperBound, unit.rawValue))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(themeManager.secondaryTextColor)
            }

            // Period Selector Pill Tabs (7D, 30D, 90D, 180D, 1Y, All)
            HStack(spacing: 6) {
                ForEach(WeightChartPeriod.allCases) { period in
                    let isSelected = selectedPeriod == period
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            selectedPeriod = period
                        }
                    } label: {
                        Text(period.rawValue)
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(isSelected ? themeManager.accentColor : themeManager.secondarySurfaceColor)
                            )
                            .foregroundStyle(isSelected ? Color.black : themeManager.secondaryTextColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            if showRollingAverage {
                HStack(spacing: 14) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(themeManager.accentColor)
                            .frame(width: 7, height: 7)
                        Text("Weigh-ins")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    HStack(spacing: 5) {
                        Rectangle()
                            .fill(Color.white.opacity(0.68))
                            .frame(width: 14, height: 1.75)
                        if let latestRollingAvg {
                            Text(String(format: "7D Avg (%.1f %@)", latestRollingAvg, unit.rawValue))
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.75))
                        } else {
                            Text("7D Avg")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                    }

                    Spacer(minLength: 0)
                }
            }

            if chartPoints.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.largeTitle)
                        .foregroundStyle(themeManager.secondaryTextColor)
                    Text("No weight entries in this period.")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("Tap '+ Log Weight' above or switch to a wider period filter.")
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                Chart {
                    RuleMark(y: .value("Goal Weight", goalValue))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                        .foregroundStyle(themeManager.accentColor.opacity(0.75))
                        .annotation(position: .top, alignment: .trailing) {
                            Text(String(format: "Goal %.1f", goalValue))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(themeManager.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(themeManager.secondarySurfaceColor)
                                )
                        }

                    ForEach(chartPoints) { point in
                        AreaMark(
                            x: .value("Date", point.date),
                            yStart: .value("Baseline", yDomain.lowerBound),
                            yEnd: .value("Weight", point.rawWeight)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    themeManager.accentColor.opacity(0.28),
                                    themeManager.accentColor.opacity(0.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Weight", point.rawWeight),
                            series: .value("Series", "Weight")
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.75, lineCap: .round))
                        .foregroundStyle(themeManager.accentColor)

                        if chartPoints.count <= 45 {
                            PointMark(
                                x: .value("Date", point.date),
                                y: .value("Weight", point.rawWeight)
                            )
                            .foregroundStyle(themeManager.primaryTextColor)
                            .symbolSize(32)
                        }
                    }

                    if showRollingAverage {
                        ForEach(chartPoints) { point in
                            LineMark(
                                x: .value("Date", point.date),
                                y: .value("7D Avg", point.rollingAverage),
                                series: .value("Series", "7D Avg")
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, dash: [4, 4]))
                            .foregroundStyle(Color.white.opacity(0.68))
                        }
                    }
                }
                .chartYScale(domain: yDomain)
                .frame(height: 220)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    // MARK: - 5. Compact Recent Weights Preview (5 Most Recent) + "Full History" Button

    private var loggedEntriesListSection: some View {
        let recentPreview = Array(weightRecords.prefix(5))

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent Entries")
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("Showing \(recentPreview.count) of \(weightRecords.count) total logs")
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Spacer()

                Button {
                    showingFullHistorySheet = true
                } label: {
                    HStack(spacing: 5) {
                        Text("Full History")
                            .font(.caption.weight(.bold))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill(themeManager.secondarySurfaceColor)
                    )
                    .foregroundStyle(themeManager.accentColor)
                }
                .buttonStyle(.plain)
            }

            if recentPreview.isEmpty {
                Text("Logged weight entries will appear here.")
                    .font(.caption)
                    .foregroundStyle(themeManager.secondaryTextColor)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 8) {
                    ForEach(recentPreview) { record in
                        HStack {
                            Button {
                                prepareEditWeightWheelState(for: record)
                                showingLogWeightSheet = true
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(record.formattedWeight(in: themeManager.weightUnit))
                                            .font(.subheadline.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(themeManager.primaryTextColor)

                                        Image(systemName: "pencil")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(themeManager.secondaryTextColor)
                                    }

                                    Text(record.date, format: .dateTime.month(.abbreviated).day().year().hour().minute())
                                        .font(.caption2)
                                        .foregroundStyle(themeManager.secondaryTextColor)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(role: .destructive) {
                                modelContext.delete(record)
                                try? modelContext.save()
                                localEditRevision += 1
                            } label: {
                                Image(systemName: "trash")
                                    .font(.footnote)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete weight entry")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(themeManager.cardBackgroundColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                                )
                        )
                    }

                    if weightRecords.count > 5 {
                        Button {
                            showingFullHistorySheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "list.bullet.rectangle.portrait")
                                    .font(.caption.weight(.bold))
                                Text("View All \(weightRecords.count) Weight Entries")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(themeManager.secondarySurfaceColor)
                            )
                            .foregroundStyle(themeManager.accentColor)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: - Dual Wheel Modal Sheet ("+ Log Weight")

    private var logWeightWheelSheet: some View {
        let unit = themeManager.weightUnit
        let wholeRange = unit == .kg ? 30..<251 : 66..<551

        return VStack(spacing: 0) {
            // Custom Header: Cancel (✕), "Log Weight", Save (✓)
            HStack {
                Button {
                    showingLogWeightSheet = false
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

                Text(editingWeightRecord == nil ? "Log Weight" : "Edit Weight")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Button {
                    saveWheelWeightEntry()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save weight entry")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            Divider()
                .overlay(themeManager.borderColor)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // 1. Weight Wheel (Whole + Tenths + Unit)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BODY WEIGHT (\(unit.rawValue.uppercased()))")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)

                        HStack(spacing: 0) {
                            Picker("Whole", selection: $selectedWholeWeight) {
                                ForEach(wholeRange, id: \.self) { whole in
                                    Text("\(whole)")
                                        .font(.title3.weight(.semibold))
                                        .tag(whole)
                                }
                            }
                            .pickerStyle(.wheel)
                            .frame(width: 110, height: 135)
                            .clipped()

                            Text(".")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(themeManager.primaryTextColor)
                                .padding(.horizontal, 4)

                            Picker("Tenths", selection: $selectedTenthsWeight) {
                                ForEach(0..<10, id: \.self) { tenth in
                                    Text("\(tenth)")
                                        .font(.title3.weight(.semibold))
                                        .tag(tenth)
                                }
                            }
                            .pickerStyle(.wheel)
                            .frame(width: 80, height: 135)
                            .clipped()

                            Text(unit.rawValue)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(themeManager.accentColor)
                                .padding(.leading, 10)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Divider()
                        .overlay(themeManager.borderColor)

                    // 2. Date Wheel (Unbounded in the past: in: ...Date())
                    VStack(alignment: .leading, spacing: 4) {
                        Text("DATE & TIME")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)
                            .padding(.horizontal, 20)

                        DatePicker(
                            "Entry Date",
                            selection: $selectedEntryDate,
                            in: ...Date(),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .colorScheme(.dark)
                        .frame(height: 150)
                        .clipped()
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.height(440), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    // MARK: - Edit Goal Wheel Sheet

    private var editGoalWheelSheet: some View {
        let unit = themeManager.weightUnit
        let wholeRange = unit == .kg ? 35..<221 : 77..<486

        return VStack(spacing: 0) {
            HStack {
                Button {
                    showingEditGoalSheet = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")

                Spacer()

                Text("Edit Weight Goal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Button {
                    let combined = Double(goalWholeWeight) + Double(goalTenthsWeight) / 10.0
                    themeManager.goalWeightKg = unit.toKilograms(combined)
                    triggerHapticAndToast(String(format: "Goal updated to %.1f %@", combined, unit.rawValue))
                    showingEditGoalSheet = false
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save weight goal")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            Divider()
                .overlay(themeManager.borderColor)

            HStack(spacing: 0) {
                Picker("Goal Whole", selection: $goalWholeWeight) {
                    ForEach(wholeRange, id: \.self) { whole in
                        Text("\(whole)").tag(whole)
                    }
                }
                .pickerStyle(.wheel)
                .frame(width: 110, height: 170)
                .clipped()

                Text(".")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(themeManager.primaryTextColor)
                    .padding(.horizontal, 4)

                Picker("Goal Tenths", selection: $goalTenthsWeight) {
                    ForEach(0..<10, id: \.self) { tenth in
                        Text("\(tenth)").tag(tenth)
                    }
                }
                .pickerStyle(.wheel)
                .frame(width: 80, height: 170)
                .clipped()

                Text(unit.rawValue)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(themeManager.accentColor)
                    .padding(.leading, 10)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)

            Spacer(minLength: 0)
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.height(280), .medium])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .preferredColorScheme(.dark)
    }

    // MARK: - Toast Banner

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

    // MARK: - Analytics & Action Helpers

    private func prepareLogWeightWheelState() {
        editingWeightRecord = nil
        let unit = themeManager.weightUnit
        let baseValue = latestRecord?.weight(in: unit) ?? unit.fromKilograms(themeManager.goalWeightKg)
        let rounded = (baseValue * 10.0).rounded() / 10.0
        let whole = Int(rounded.rounded(.down))
        let tenths = max(0, min(9, Int(((rounded - Double(whole)) * 10.0).rounded())))

        selectedWholeWeight = whole
        selectedTenthsWeight = tenths
        selectedEntryDate = .now
    }

    private func prepareEditWeightWheelState(for record: WeightRecord) {
        editingWeightRecord = record
        let unit = themeManager.weightUnit
        let baseValue = record.weight(in: unit)
        let rounded = (baseValue * 10.0).rounded() / 10.0
        let whole = Int(rounded.rounded(.down))
        let tenths = max(0, min(9, Int(((rounded - Double(whole)) * 10.0).rounded())))

        selectedWholeWeight = whole
        selectedTenthsWeight = tenths
        selectedEntryDate = record.date
    }

    private func prepareGoalWheelState() {
        let unit = themeManager.weightUnit
        let goalVal = unit.fromKilograms(themeManager.goalWeightKg)
        let rounded = (goalVal * 10.0).rounded() / 10.0
        let whole = Int(rounded.rounded(.down))
        let tenths = max(0, min(9, Int(((rounded - Double(whole)) * 10.0).rounded())))

        goalWholeWeight = whole
        goalTenthsWeight = tenths
    }

    private func saveWheelWeightEntry() {
        let unit = themeManager.weightUnit
        let enteredValue = Double(selectedWholeWeight) + Double(selectedTenthsWeight) / 10.0
        let weightKg = unit.toKilograms(enteredValue)
        let clampedDate = min(selectedEntryDate, Date.now)
        let wasEditing = (editingWeightRecord != nil)

        if let editingWeightRecord {
            editingWeightRecord.weightKg = weightKg
            editingWeightRecord.date = clampedDate
        } else {
            let record = WeightRecord(date: clampedDate, weightKg: weightKg)
            modelContext.insert(record)
        }
        try? modelContext.save()
        localEditRevision += 1
        iCloudBackupManager.scheduleAutoBackup(context: modelContext)
        editingWeightRecord = nil

        // If the user backdated beyond the current chart window, automatically expand the chart window
        let daysAgo = Int(Date.now.timeIntervalSince(clampedDate) / 86_400.0)
        if let maxLookback = selectedPeriod.lookbackDays, daysAgo > maxLookback {
            if daysAgo <= 30 {
                selectedPeriod = .thirtyDays
            } else if daysAgo <= 90 {
                selectedPeriod = .ninetyDays
            } else if daysAgo <= 180 {
                selectedPeriod = .halfYear
            } else if daysAgo <= 365 {
                selectedPeriod = .oneYear
            } else {
                selectedPeriod = .allTime
            }
        }

        showingLogWeightSheet = false

        let formattedEntered = String(format: "%.1f %@", enteredValue, unit.rawValue)
        let actionVerb = wasEditing ? "Updated" : "Saved"
        if themeManager.syncHealthKitAutomatically {
            triggerHapticAndToast("\(actionVerb) \(formattedEntered) • Synced to Apple Health")
            Task {
                await healthKitManager.writeWeight(weightKg: weightKg, date: clampedDate)
            }
        } else {
            triggerHapticAndToast("\(actionVerb) \(formattedEntered)")
        }
    }

    private func triggerHapticAndToast(_ text: String) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)

        withAnimation(.spring(duration: 0.3)) {
            toastMessage = text
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if toastMessage == text {
                withAnimation(.easeOut(duration: 0.25)) {
                    toastMessage = nil
                }
            }
        }
    }
}

#if DEBUG
#Preview("WeightView") {
    WeightView()
        .environment(ThemeManager())
        .environment(HealthKitManager())
        .environment(ICloudBackupManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
