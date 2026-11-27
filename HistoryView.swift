import SwiftData
import SwiftUI
import UIKit

/// Consistency bar window toggle (`7D` vs `14D`).
enum ConsistencySpan: Int, CaseIterable, Identifiable {
    case sevenDays = 7
    case fourteenDays = 14

    var id: Int { rawValue }
}

/// Structured peak metabolic phase color coding for Fasting consistency bars, monthly breakdowns, and cards:
/// - Anabolic (0–4h)
/// - Catabolic / Glycogen Shift (4–16h)
/// - Fat Burning (16–24h)
/// - Ketosis (24–72h)
/// - Deep Ketosis (72h+)
enum PeakFastZone: String, CaseIterable, Identifiable {
    case anabolic = "Anabolic (0–4h)"
    case catabolic = "Catabolic (4–16h)"
    case fatBurning = "Fat Burning (16–24h)"
    case ketosis = "Ketosis (24–72h)"
    case deepKetosis = "Deep Ketosis (72h+)"

    var id: String { rawValue }

    var badgeText: String {
        switch self {
        case .anabolic: return "Anabolic 0–4h"
        case .catabolic: return "Catabolic 4–16h"
        case .fatBurning: return "Fat Burning 16–24h"
        case .ketosis: return "Ketosis 24–72h"
        case .deepKetosis: return "Deep Ketosis 72h+"
        }
    }

    var csvLabel: String {
        switch self {
        case .anabolic: return "Anabolic (0-4h)"
        case .catabolic: return "Catabolic (4-16h)"
        case .fatBurning: return "Fat Burning (16-24h)"
        case .ketosis: return "Ketosis (24-72h)"
        case .deepKetosis: return "Deep Ketosis (72h+)"
        }
    }

    var color: Color {
        switch self {
        case .anabolic:
            return Color(red: 0.22, green: 0.74, blue: 0.97) // Sky Blue (#38BDF8)
        case .catabolic:
            return Color(red: 0.96, green: 0.62, blue: 0.04) // Solar Amber (#F59E0B)
        case .fatBurning:
            return Color(red: 1.00, green: 0.58, blue: 0.24) // Bright Orange (#FF943D)
        case .ketosis:
            return Color(red: 0.98, green: 0.35, blue: 0.43) // Vivid Coral (#FA596E)
        case .deepKetosis:
            return Color(red: 0.66, green: 0.33, blue: 0.97) // Neon Violet (#A855F7)
        }
    }

    static func from(hours: Double) -> PeakFastZone {
        switch hours {
        case ..<4:
            return .anabolic
        case 4..<16:
            return .catabolic
        case 16..<24:
            return .fatBurning
        case 24..<72:
            return .ketosis
        default:
            return .deepKetosis
        }
    }
}

/// Represents a monthly group of completed fasts (sorted newest month first, e.g., "November 2026")
/// with precomputed aggregate stats and phase counts computed in a single O(M) pass.
struct MonthlyFastSummaryGroup: Identifiable {
    let id: String // "yyyy-MM"
    let title: String // "MMMM yyyy"
    let records: [FastRecord]
    let totalHours: Double
    let longestHours: Double
    let shortestHours: Double
    let reached16hCount: Int
    let zoneCounts: [PeakFastZone: Int]

    init(id: String, title: String, records: [FastRecord]) {
        self.id = id
        self.title = title
        self.records = records

        var sum = 0.0
        var maxH = 0.0
        var minH = records.isEmpty ? 0.0 : Double.greatestFiniteMagnitude
        var count16 = 0
        var counts: [PeakFastZone: Int] = [:]

        for record in records {
            let h = record.durationHours
            sum += h
            if h > maxH { maxH = h }
            if h < minH { minH = h }
            if h >= 16.0 { count16 += 1 }
            let zone = PeakFastZone.from(hours: h)
            counts[zone, default: 0] += 1
        }

        self.totalHours = sum
        self.longestHours = maxH
        self.shortestHours = records.isEmpty ? 0.0 : minH
        self.reached16hCount = count16
        self.zoneCounts = counts
    }

    var fastCount: Int {
        records.count
    }

    var averageHours: Double {
        guard !records.isEmpty else { return 0.0 }
        return totalHours / Double(records.count)
    }

    var completionRate16hPercent: Int {
        guard !records.isEmpty else { return 0 }
        return Int((Double(reached16hCount) / Double(records.count) * 100.0).rounded())
    }
}

struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(ICloudBackupManager.self) private var iCloudBackupManager

    /// Passed newest-first from `ContentView` to avoid redundant SQLite queries on tab switches.
    var fastRecords: [FastRecord] = []
    var weightRecords: [WeightRecord] = []

    @State private var consistencySpan: ConsistencySpan = .fourteenDays

    // Limits the main Fasting tab to the recent 12 months by default, with a button to expand older months
    @State private var showAllOlderMonths = false

    // Selected Month ID for the "More" Detailed Monthly Sheet
    @State private var selectedMonthIdForDetail: String?

    // Manual Entry & Tap-to-Edit Sheet State
    @State private var showingFastEditorSheet = false
    @State private var editingRecord: FastRecord?
    @State private var draftStartDate: Date = Date.now.addingTimeInterval(-18 * 3600)
    @State private var draftEndDate: Date = .now

    // Lazy on-demand CSV Share Sheet state
    @State private var exportedCSVFile: ExportedCSVFile?

    // Toast feedback
    @State private var toastMessage: String?

    /// Completed fasts sorted newest first.
    private var completedFastRecords: [FastRecord] {
        fastRecords.filter { $0.endDate != nil }
    }

    var body: some View {
        let completed = completedFastRecords
        let groups = buildMonthlyGroups(from: completed)

        ZStack(alignment: .top) {
            themeManager.backgroundColor
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 20) {
                    topHeaderBar
                    statsOverviewRow(completed: completed)
                    fastingConsistencyCard(completed: completed)
                    monthlySummaryCardsSection(groups: groups)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 36)
            }

            if let toastMessage {
                toastBanner(message: toastMessage)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .sheet(
            isPresented: Binding(
                get: { selectedMonthIdForDetail != nil },
                set: { if !$0 { selectedMonthIdForDetail = nil } }
            )
        ) {
            if let monthId = selectedMonthIdForDetail,
               let activeGroup = groups.first(where: { $0.id == monthId }) {
                monthlyDetailModalView(for: activeGroup)
            }
        }
        .sheet(isPresented: $showingFastEditorSheet) {
            fastEditorModalSheet
        }
        .sheet(item: $exportedCSVFile) { file in
            ActivityShareSheet(activityItems: [file.url])
        }
    }

    // MARK: - 1. Top Header ("Fasting") & Action Buttons ("+ Log Fast" & "Export CSV")

    private var topHeaderBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("Fasting")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(themeManager.primaryTextColor)

            Spacer()

            Button {
                if let url = CSVExporter.writeFastingCSVFile(
                    fastRecords: fastRecords,
                    weightRecords: weightRecords,
                    fileName: "FastDi_Fasting_History.csv"
                ) {
                    exportedCSVFile = ExportedCSVFile(url: url)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .bold))
                    Text("Export CSV")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(themeManager.primaryTextColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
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
            .accessibilityLabel("Export CSV")

            Button {
                openCreateFastSheet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                    Text("Log Fast")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(Color.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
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
            .accessibilityLabel("Log past fast")
        }
    }

    // MARK: - High-Level All-Time Metric Summary Cards

    private func statsOverviewRow(completed: [FastRecord]) -> some View {
        let count = completed.count
        var totalHours = 0.0
        var longestHours = 0.0
        for record in completed {
            let h = record.durationHours
            totalHours += h
            if h > longestHours { longestHours = h }
        }
        let avgHours = count > 0 ? (totalHours / Double(count)) : 0.0

        return HStack(spacing: 10) {
            metricSummaryTile(
                label: "COMPLETED",
                value: "\(count)",
                subtitle: "Total fasts"
            )

            metricSummaryTile(
                label: "AVERAGE",
                value: String(format: "%.1fh", avgHours),
                subtitle: "Mean duration"
            )

            metricSummaryTile(
                label: "LONGEST",
                value: String(format: "%.1fh", longestHours),
                subtitle: "Personal best"
            )
        }
    }

    private func metricSummaryTile(label: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(themeManager.secondaryTextColor)

            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(themeManager.primaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(themeManager.secondaryTextColor)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }

    // MARK: - 2. Fasting Consistency Bar (7D / 14D Colored by Peak Phase)

    private func fastingConsistencyCard(completed: [FastRecord]) -> some View {
        let days = consistencyDaySlots(count: consistencySpan.rawValue, completed: completed)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fasting Consistency")
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("Daily fast duration colored by peak fasting phase")
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                }

                Spacer()

                HStack(spacing: 4) {
                    ForEach(ConsistencySpan.allCases) { span in
                        let isSelected = consistencySpan == span
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                consistencySpan = span
                            }
                        } label: {
                            Text("\(span.rawValue)D")
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? themeManager.accentColor : themeManager.secondarySurfaceColor)
                                )
                                .foregroundStyle(isSelected ? Color.black : themeManager.secondaryTextColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Consistency Bar Chart
            HStack(alignment: .bottom, spacing: consistencySpan == .sevenDays ? 12 : 6) {
                ForEach(days, id: \.date) { slot in
                    let normalizedHeight = min(1.0, slot.hours / 24.0)
                    let zone = PeakFastZone.from(hours: slot.hours)

                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(themeManager.secondarySurfaceColor)
                                .frame(height: 110)

                            if slot.hours > 0 {
                                Capsule()
                                    .fill(zone.color)
                                    .frame(height: max(12, 110 * normalizedHeight))
                            }
                        }

                        Text(slot.shortLabel)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(themeManager.secondaryTextColor)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 4)

            // Peak Phase Color Legend
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    legendDot(color: PeakFastZone.anabolic.color, text: "0–4h Anabolic")
                    legendDot(color: PeakFastZone.catabolic.color, text: "4–16h Catabolic")
                    legendDot(color: PeakFastZone.fatBurning.color, text: "16–24h Fat Burn")
                    legendDot(color: PeakFastZone.ketosis.color, text: "24–72h Ketosis")
                    legendDot(color: PeakFastZone.deepKetosis.color, text: "72h+ Deep")
                }
            }
            .padding(.top, 2)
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

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(themeManager.secondaryTextColor)
        }
    }

    // MARK: - 3. Monthly Summary Cards (Recent 12 Months by Default + "Show Older Fasts" Toggle)

    private func monthlySummaryCardsSection(groups: [MonthlyFastSummaryGroup]) -> some View {
        let defaultMonthLimit = 12
        let visibleGroups = showAllOlderMonths ? groups : Array(groups.prefix(defaultMonthLimit))
        let hiddenOlderCount = max(0, groups.count - defaultMonthLimit)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monthly Summaries")
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text(
                        hiddenOlderCount > 0 && !showAllOlderMonths
                            ? "Showing recent \(visibleGroups.count) of \(groups.count) months • Tap 'More' for details"
                            : "\(groups.count) month\(groups.count == 1 ? "" : "s") logged • Tap 'More' for full details"
                    )
                    .font(.caption)
                    .foregroundStyle(themeManager.secondaryTextColor)
                }
                Spacer()
            }

            if groups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.largeTitle)
                        .foregroundStyle(themeManager.secondaryTextColor)
                    Text("No completed fasts yet.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("Complete an active timer, import a Fasts.csv file in Settings, or tap '+ Log Fast' above.")
                        .font(.caption)
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(themeManager.cardBackgroundColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(themeManager.borderColor, lineWidth: 1)
                        )
                )
            } else {
                ForEach(visibleGroups) { group in
                    monthlySummaryCard(for: group)
                }

                if hiddenOlderCount > 0 {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            showAllOlderMonths.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: showAllOlderMonths ? "chevron.up.circle.fill" : "clock.arrow.circlepath")
                                .font(.subheadline.weight(.bold))
                            Text(
                                showAllOlderMonths
                                    ? "Show Recent 12 Months Only"
                                    : "Show Older Fasts (\(hiddenOlderCount) earlier month\(hiddenOlderCount == 1 ? "" : "s"))"
                            )
                            .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(themeManager.cardBackgroundColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(themeManager.accentColor.opacity(0.45), lineWidth: 1)
                                )
                        )
                        .foregroundStyle(themeManager.accentColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
            }
        }
    }

    private func monthlySummaryCard(for group: MonthlyFastSummaryGroup) -> some View {
        Button {
            selectedMonthIdForDetail = group.id
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                // Header Row: Month Title (e.g., "November 2026") & "More" Button
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(themeManager.primaryTextColor)

                        Text(String(format: "%.1fh total fasting time • %d%% reached 16h+", group.totalHours, group.completionRate16hPercent))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(themeManager.secondaryTextColor)
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Text("More")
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

                // 3-Column Key Monthly Metrics: Fasts, Average Duration, Longest Fast
                HStack(spacing: 10) {
                    monthlyMetricBox(
                        label: "FASTS",
                        value: "\(group.fastCount)"
                    )
                    monthlyMetricBox(
                        label: "AVERAGE",
                        value: String(format: "%.1fh", group.averageHours)
                    )
                    monthlyMetricBox(
                        label: "LONGEST",
                        value: String(format: "%.1fh", group.longestHours)
                    )
                }

                // Stacked Peak Phase Distribution Bar for the Month
                GeometryReader { geo in
                    let total = max(1, group.fastCount)
                    HStack(spacing: 3) {
                        ForEach(PeakFastZone.allCases) { zone in
                            let zoneCount = group.zoneCounts[zone] ?? 0
                            if zoneCount > 0 {
                                Capsule()
                                    .fill(zone.color)
                                    .frame(
                                        width: max(6, (geo.size.width - 12) * CGFloat(zoneCount) / CGFloat(total)),
                                        height: 6
                                    )
                            }
                        }
                    }
                }
                .frame(height: 6)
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
        .buttonStyle(.plain)
    }

    private func monthlyMetricBox(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(themeManager.secondaryTextColor)

            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(themeManager.primaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(themeManager.secondarySurfaceColor)
        )
    }

    // MARK: - 4. Detailed Monthly View ("More" Sheet with Full Stats & Month's Fasts)

    private func monthlyDetailModalView(for group: MonthlyFastSummaryGroup) -> some View {
        let calendar = Calendar.current
        var weightsByDay: [Date: WeightRecord] = [:]
        weightsByDay.reserveCapacity(weightRecords.count)
        for w in weightRecords {
            let day = calendar.startOfDay(for: w.date)
            if weightsByDay[day] == nil {
                weightsByDay[day] = w
            }
        }

        return NavigationStack {
            ZStack {
                themeManager.backgroundColor
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        // Full Monthly Statistics Grid
                        VStack(alignment: .leading, spacing: 12) {
                            Text("MONTHLY STATISTICS")
                                .font(.system(size: 11, weight: .bold))
                                .tracking(0.7)
                                .foregroundStyle(themeManager.secondaryTextColor)

                            HStack(spacing: 10) {
                                monthlyMetricBox(label: "TOTAL FASTS", value: "\(group.fastCount)")
                                monthlyMetricBox(label: "TOTAL HOURS", value: String(format: "%.1fh", group.totalHours))
                                monthlyMetricBox(label: "16H+ RATE", value: "\(group.completionRate16hPercent)%")
                            }

                            HStack(spacing: 10) {
                                monthlyMetricBox(label: "AVERAGE", value: String(format: "%.1fh", group.averageHours))
                                monthlyMetricBox(label: "LONGEST", value: String(format: "%.1fh", group.longestHours))
                                monthlyMetricBox(label: "SHORTEST", value: String(format: "%.1fh", group.shortestHours))
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(themeManager.cardBackgroundColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                                )
                        )

                        // Peak Phase Breakdown Card
                        VStack(alignment: .leading, spacing: 10) {
                            Text("PEAK PHASE BREAKDOWN")
                                .font(.system(size: 11, weight: .bold))
                                .tracking(0.7)
                                .foregroundStyle(themeManager.secondaryTextColor)

                            ForEach(PeakFastZone.allCases) { zone in
                                let count = group.zoneCounts[zone] ?? 0
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(zone.color)
                                        .frame(width: 8, height: 8)
                                    Text(zone.rawValue)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(themeManager.primaryTextColor)
                                    Spacer()
                                    Text("\(count) fast\(count == 1 ? "" : "s")")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(count > 0 ? zone.color : themeManager.secondaryTextColor)
                                }
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(themeManager.cardBackgroundColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                                )
                        )

                        // Complete Chronological List of Fasts for this Month
                        LazyVStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("ALL FASTS IN \(group.title.uppercased())")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.7)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                                Spacer()
                                Text("Tap any card to edit")
                                    .font(.caption2)
                                    .foregroundStyle(themeManager.secondaryTextColor)
                            }
                            .padding(.horizontal, 4)

                            ForEach(group.records) { record in
                                fastHistoryCard(for: record, weightsByDay: weightsByDay)
                                    .contextMenu {
                                        Button {
                                            openEditFastSheet(for: record)
                                        } label: {
                                            Label("Edit Fast Times", systemImage: "pencil")
                                        }
                                        Button(role: .destructive) {
                                            deleteFastRecord(record)
                                        } label: {
                                            Label("Delete Fast", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(group.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(themeManager.backgroundColor, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        openCreateFastSheet()
                    } label: {
                        Label("Log Fast", systemImage: "plus")
                            .font(.caption.weight(.bold))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selectedMonthIdForDetail = nil
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(themeManager.accentColor)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingFastEditorSheet) {
            fastEditorModalSheet
        }
    }

    private func fastHistoryCard(for record: FastRecord, weightsByDay: [Date: WeightRecord]) -> some View {
        let calendar = Calendar.current
        let endDate = record.endDate ?? .now
        let peakZone = PeakFastZone.from(hours: record.durationHours)
        let matchingWeight = weightsByDay[calendar.startOfDay(for: endDate)]
            ?? weightsByDay[calendar.startOfDay(for: record.startDate)]

        return Button {
            openEditFastSheet(for: record)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                // Top Row: Date Header & Peak Phase Pill Badge
                HStack(alignment: .center) {
                    Text(formatRelativeCardDateHeader(endDate))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Spacer()

                    Text(peakZone.badgeText)
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(peakZone.color.opacity(0.16))
                        )
                        .foregroundStyle(peakZone.color)
                }

                // Middle Row: Large Duration Readout & Coinciding Weight Badge
                HStack(alignment: .firstTextBaseline) {
                    Text(record.formattedDurationShort)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(themeManager.primaryTextColor)

                    Spacer()

                    if let matchingWeight {
                        HStack(spacing: 4) {
                            Image(systemName: "scalemass.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(themeManager.accentColor)
                            Text(matchingWeight.formattedWeight(in: themeManager.weightUnit))
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(themeManager.primaryTextColor)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(themeManager.secondarySurfaceColor)
                        )
                    }
                }

                // Bottom Row: Start → End Timestamps & Edit/Delete Action
                HStack {
                    Text(
                        "\(record.startDate.formatted(date: .omitted, time: .shortened)) → \(endDate.formatted(date: .omitted, time: .shortened))"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(themeManager.secondaryTextColor)

                    Spacer()

                    HStack(spacing: 12) {
                        Label("Edit", systemImage: "pencil")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(themeManager.secondaryTextColor)

                        Button(role: .destructive) {
                            deleteFastRecord(record)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(themeManager.secondaryTextColor.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.cardBackgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(themeManager.borderColor, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 5. Manual Fast Entry & Edit Sheet (Dual Wheel DatePickers)

    private var fastEditorModalSheet: some View {
        let isValidWindow = draftEndDate > draftStartDate
        let durationSeconds = max(0, draftEndDate.timeIntervalSince(draftStartDate))
        let durationHours = durationSeconds / 3600.0
        let totalMinutes = Int(durationSeconds) / 60
        let previewDurationText = "\(totalMinutes / 60)h \(totalMinutes % 60)m"
        let previewZone = PeakFastZone.from(hours: durationHours)

        return VStack(spacing: 0) {
            // Custom Sheet Header: Cancel (✕), Title, Confirm (✓)
            HStack {
                Button {
                    showingFastEditorSheet = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(themeManager.secondaryTextColor)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")

                Spacer()

                Text(editingRecord == nil ? "Log Past Fast" : "Edit Fast")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.primaryTextColor)

                Spacer()

                Button {
                    saveFastFromEditor()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(isValidWindow ? themeManager.accentColor : themeManager.secondaryTextColor.opacity(0.35))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .disabled(!isValidWindow)
                .accessibilityLabel("Save fast")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Live Calculated Duration & Peak Zone Banner
            HStack(spacing: 10) {
                if isValidWindow {
                    Text("Duration: \(previewDurationText)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(themeManager.primaryTextColor)

                    Text("•")
                        .foregroundStyle(themeManager.secondaryTextColor)

                    Text(previewZone.badgeText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(previewZone.color)
                } else {
                    Text("End time must be after Start time")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(themeManager.secondarySurfaceColor)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // Start Date & Time Wheel
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FAST STARTED")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)

                        DatePicker(
                            "Start Date",
                            selection: $draftStartDate,
                            in: ...Date(),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .colorScheme(.dark)
                        .frame(height: 140)
                        .clipped()
                        .frame(maxWidth: .infinity)
                        .onChange(of: draftStartDate) { _, newStart in
                            if draftEndDate <= newStart {
                                draftEndDate = min(Date.now, newStart.addingTimeInterval(3600))
                            }
                        }
                    }

                    Divider()
                        .overlay(themeManager.borderColor)

                    // End Date & Time Wheel
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FAST ENDED")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(themeManager.secondaryTextColor)
                            .padding(.horizontal, 20)

                        DatePicker(
                            "End Date",
                            selection: $draftEndDate,
                            in: draftStartDate...Date(),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .colorScheme(.dark)
                        .frame(height: 140)
                        .clipped()
                        .frame(maxWidth: .infinity)
                    }

                    if let editingRecord {
                        Button(role: .destructive) {
                            deleteFastRecord(editingRecord)
                            showingFastEditorSheet = false
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash.fill")
                                Text("Delete Fast Record")
                                    .fontWeight(.semibold)
                            }
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .padding(.top, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .background(themeManager.cardBackgroundColor.ignoresSafeArea())
        .presentationDetents([.height(480), .large])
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

    // MARK: - Cached DateFormatters & Monthly Grouping Helpers

    private static let monthTitleFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMMM yyyy"
        return df
    }()

    private static let weekdayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE"
        return df
    }()

    private static let dayNumberFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "d"
        return df
    }()

    private static let shortCardDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d, yyyy"
        return df
    }()

    private static let fullCardDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE, MMM d, yyyy"
        return df
    }()

    private func buildMonthlyGroups(from completed: [FastRecord]) -> [MonthlyFastSummaryGroup] {
        let calendar = Calendar.current
        var buckets: [Int: (id: String, title: String, records: [FastRecord])] = [:]

        for record in completed {
            let refDate = record.endDate ?? record.startDate
            let comps = calendar.dateComponents([.year, .month], from: refDate)
            let year = comps.year ?? 0
            let month = comps.month ?? 0
            let sortKey = year * 100 + month

            if buckets[sortKey] == nil {
                let id = String(format: "%04d-%02d", year, month)
                let title = Self.monthTitleFormatter.string(from: refDate)
                buckets[sortKey] = (id: id, title: title, records: [])
            }
            buckets[sortKey]?.records.append(record)
        }

        // Sort integer keys descending so newest month is always first (202611, 202610, ...)
        let sortedKeys = buckets.keys.sorted(by: >)
        return sortedKeys.compactMap { key in
            guard let entry = buckets[key] else { return nil }
            let sortedRecords = entry.records.sorted {
                ($0.endDate ?? $0.startDate) > ($1.endDate ?? $1.startDate)
            }
            return MonthlyFastSummaryGroup(
                id: entry.id,
                title: entry.title,
                records: sortedRecords
            )
        }
    }

    private struct ConsistencySlot {
        let date: Date
        let shortLabel: String
        let hours: Double
    }

    private func consistencyDaySlots(count: Int, completed: [FastRecord]) -> [ConsistencySlot] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date.now)
        let windowStart = calendar.date(byAdding: .day, value: -(count - 1), to: todayStart) ?? todayStart
        let labelFormatter = count <= 7 ? Self.weekdayFormatter : Self.dayNumberFormatter

        // Index only fasts ending inside the 7D / 14D window (early-exit since `completed` is sorted newest-first)
        var hoursByDay: [Date: Double] = [:]
        for fast in completed {
            let end = fast.endDate ?? fast.startDate
            if end < windowStart {
                // Allow slight out-of-order endDate vs startDate for multi-day fasts
                if fast.startDate < windowStart.addingTimeInterval(-7 * 86_400) {
                    break
                }
                continue
            }
            let day = calendar.startOfDay(for: end)
            if hoursByDay[day] == nil {
                hoursByDay[day] = fast.durationHours
            }
        }

        return (0..<count).reversed().map { offset in
            let dayDate = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return ConsistencySlot(
                date: dayDate,
                shortLabel: labelFormatter.string(from: dayDate),
                hours: hoursByDay[dayDate] ?? 0.0
            )
        }
    }

    private func formatRelativeCardDateHeader(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today, \(Self.shortCardDateFormatter.string(from: date))"
        } else if calendar.isDateInYesterday(date) {
            return "Yesterday, \(Self.shortCardDateFormatter.string(from: date))"
        } else {
            return Self.fullCardDateFormatter.string(from: date)
        }
    }

    // MARK: - Actions

    private func openCreateFastSheet() {
        editingRecord = nil
        draftEndDate = .now
        draftStartDate = Date.now.addingTimeInterval(-18 * 3600)
        showingFastEditorSheet = true
    }

    private func openEditFastSheet(for record: FastRecord) {
        editingRecord = record
        draftStartDate = record.startDate
        draftEndDate = record.endDate ?? .now
        showingFastEditorSheet = true
    }

    private func saveFastFromEditor() {
        guard draftEndDate > draftStartDate else { return }
        let hours = draftEndDate.timeIntervalSince(draftStartDate) / 3600.0
        let peakZone = PeakFastZone.from(hours: hours)
        let isCompleted = hours >= 12.0

        if let editingRecord {
            editingRecord.startDate = draftStartDate
            editingRecord.endDate = draftEndDate
            editingRecord.isCompleted = isCompleted
            editingRecord.targetZone = peakZone.rawValue
            try? modelContext.save()
            timerManager.updateLastCompletedFastHours(completedFastRecords.first?.durationHours ?? hours)
            iCloudBackupManager.scheduleAutoBackup(context: modelContext)
            triggerHapticAndToast("Updated fast (\(editingRecord.formattedDurationShort))")
        } else {
            let newRecord = FastRecord(
                startDate: draftStartDate,
                endDate: draftEndDate,
                isCompleted: isCompleted,
                targetZone: peakZone.rawValue
            )
            modelContext.insert(newRecord)
            try? modelContext.save()
            timerManager.updateLastCompletedFastHours(newRecord.durationHours)
            iCloudBackupManager.scheduleAutoBackup(context: modelContext)
            triggerHapticAndToast("Logged \(newRecord.formattedDurationShort) fast")
        }

        showingFastEditorSheet = false
    }

    private func deleteFastRecord(_ record: FastRecord) {
        modelContext.delete(record)
        try? modelContext.save()
        let remainingLatest = completedFastRecords.first { $0.id != record.id }?.durationHours
        timerManager.updateLastCompletedFastHours(remainingLatest)
        iCloudBackupManager.scheduleAutoBackup(context: modelContext)
        triggerHapticAndToast("Deleted fast record")
    }

    private func triggerHapticAndToast(_ text: String) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)

        withAnimation(.spring(duration: 0.3)) {
            toastMessage = text
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            if toastMessage == text {
                withAnimation(.easeOut(duration: 0.25)) {
                    toastMessage = nil
                }
            }
        }
    }
}

#if DEBUG
#Preview("HistoryView") {
    HistoryView()
        .environment(TimerManager())
        .environment(ThemeManager())
        .environment(ICloudBackupManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
