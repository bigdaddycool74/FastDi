import Charts
import SwiftData
import SwiftUI
import UIKit

/// Consistency bar window toggle (`7D` vs `14D`).
enum ConsistencySpan: Int, CaseIterable, Identifiable {
    case sevenDays = 7
    case fourteenDays = 14

    var id: Int { rawValue }

    var label: String {
        "\(rawValue) Days"
    }
}

/// Peak metabolic zone color coding for History consistency bars and badges.
enum PeakFastZone: String, CaseIterable {
    case digestion = "Digestion (0–12h)"
    case fatBurning = "Fat Burning (12–18h)"
    case ketosis = "Ketosis (18h+)"

    var badgeText: String {
        switch self {
        case .digestion: return "Digestion 0–12h"
        case .fatBurning: return "Fat Burning 12–18h"
        case .ketosis: return "Ketosis 18h+"
        }
    }

    var csvLabel: String {
        switch self {
        case .digestion: return "Digestion (0-12h)"
        case .fatBurning: return "Fat Burning (12-18h)"
        case .ketosis: return "Ketosis (18h+)"
        }
    }

    /// Zone color specification:
    /// - Digestion (0–12h): Muted Amber
    /// - Fat Burning (12–18h): Bright Orange
    /// - Ketosis (18h+): Vivid Coral
    var color: Color {
        switch self {
        case .digestion:
            return Color(red: 0.85, green: 0.65, blue: 0.32) // Muted Amber (#D9A652)
        case .fatBurning:
            return Color(red: 1.00, green: 0.58, blue: 0.24) // Bright Orange (#FF943D)
        case .ketosis:
            return Color(red: 0.98, green: 0.35, blue: 0.43) // Vivid Coral (#FA596E)
        }
    }

    static func from(hours: Double) -> PeakFastZone {
        switch hours {
        case ..<12:
            return .digestion
        case 12..<18:
            return .fatBurning
        default:
            return .ketosis
        }
    }
}

struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ThemeManager.self) private var themeManager

    @Query(sort: [SortDescriptor(\FastRecord.startDate, order: .reverse)])
    private var fastRecords: [FastRecord]

    @Query(sort: [SortDescriptor(\WeightRecord.date, order: .reverse)])
    private var weightRecords: [WeightRecord]

    @State private var consistencySpan: ConsistencySpan = .fourteenDays

    // Manual Entry & Tap-to-Edit Sheet State
    @State private var showingFastEditorSheet = false
    @State private var editingRecord: FastRecord?
    @State private var draftStartDate: Date = Date.now.addingTimeInterval(-18 * 3600)
    @State private var draftEndDate: Date = .now

    // Toast feedback
    @State private var toastMessage: String?

    /// Completed fasts sorted newest first.
    private var completedFastRecords: [FastRecord] {
        fastRecords.filter { $0.endDate != nil }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                themeManager.backgroundColor
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        topHeaderBar
                        statsOverviewRow
                        fastingConsistencyCard
                        chronologicalFastSections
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
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingFastEditorSheet) {
                fastEditorModalSheet
            }
        }
    }

    // MARK: - 1. Top Header & Action Buttons ("+ Log Fast" & "Export CSV")

    private var topHeaderBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("History")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(themeManager.primaryTextColor)

            Spacer()

            ShareLink(
                item: generateCSVExport(),
                preview: SharePreview("Fasting History Export (CSV)")
            ) {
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

    // MARK: - High-Level Metric Summary Cards

    private var statsOverviewRow: some View {
        let count = completedFastRecords.count
        let totalHours = completedFastRecords.reduce(0.0) { $0 + $1.durationHours }
        let avgHours = count > 0 ? (totalHours / Double(count)) : 0.0
        let longestHours = completedFastRecords.map(\.durationHours).max() ?? 0.0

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

    // MARK: - 2. Fasting Consistency Bar (7D / 14D Colored by Peak Zone)

    private var fastingConsistencyCard: some View {
        let days = consistencyDaySlots(count: consistencySpan.rawValue)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fasting Consistency")
                        .font(.headline)
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("Daily fast duration colored by peak metabolic zone")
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

            // Peak Zone Color Legend
            HStack(spacing: 14) {
                legendDot(color: PeakFastZone.digestion.color, text: "0–12h Digestion")
                legendDot(color: PeakFastZone.fatBurning.color, text: "12–18h Fat Burn")
                legendDot(color: PeakFastZone.ketosis.color, text: "18h+ Ketosis")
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

    // MARK: - 3. Chronological Fast Cards (Grouped by Month / Week)

    private var chronologicalFastSections: some View {
        let grouped = groupedFastSections()

        return VStack(alignment: .leading, spacing: 20) {
            if grouped.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.largeTitle)
                        .foregroundStyle(themeManager.secondaryTextColor)
                    Text("No completed fasts yet.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(themeManager.primaryTextColor)
                    Text("Complete an active timer or tap '+ Log Fast' above to add past fasts.")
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
                ForEach(grouped, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(section.title.uppercased())
                                .font(.system(size: 11, weight: .bold))
                                .tracking(0.7)
                                .foregroundStyle(themeManager.secondaryTextColor)
                            Spacer()
                            Text("\(section.records.count) fast\(section.records.count == 1 ? "" : "s")")
                                .font(.caption2)
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                        .padding(.horizontal, 4)

                        ForEach(section.records) { record in
                            fastHistoryCard(for: record)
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
            }
        }
    }

    private func fastHistoryCard(for record: FastRecord) -> some View {
        let endDate = record.endDate ?? .now
        let peakZone = PeakFastZone.from(hours: record.durationHours)
        let matchingWeight = coincidingWeight(for: record)

        return Button {
            openEditFastSheet(for: record)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                // Top Row: Date Header & Peak Zone Pill Badge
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

                // Bottom Row: Start → End Timestamps & Swipe/Delete Action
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

    // MARK: - 4. Manual Fast Entry & Edit Sheet (Dual Wheel DatePickers)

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

    // MARK: - 5. CSV Export Engine

    /// Formats all completed SwiftData `FastRecord` entries into:
    /// `Date,Start_Time,End_Time,Duration_Hours,Max_Zone,Weight_Kg`
    private func generateCSVExport() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        var lines: [String] = [
            "Date,Start_Time,End_Time,Duration_Hours,Max_Zone,Weight_Kg"
        ]

        for fast in completedFastRecords {
            let endDate = fast.endDate ?? .now
            let dateCol = dateFormatter.string(from: endDate)
            let startCol = timeFormatter.string(from: fast.startDate)
            let endCol = timeFormatter.string(from: endDate)
            let hoursCol = String(format: "%.2f", fast.durationHours)
            let maxZoneCol = PeakFastZone.from(hours: fast.durationHours).csvLabel
            let weightCol: String = {
                if let w = coincidingWeight(for: fast) {
                    return String(format: "%.1f", w.weightKg)
                }
                return ""
            }()

            lines.append("\(dateCol),\(startCol),\(endCol),\(hoursCol),\(maxZoneCol),\(weightCol)")
        }

        return lines.joined(separator: "\n")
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

    // MARK: - Data Grouping & Lookup Helpers

    private struct FastSectionGroup {
        let title: String
        let records: [FastRecord]
    }

    private func groupedFastSections() -> [FastSectionGroup] {
        let calendar = Calendar.current
        let now = Date.now
        let startOfThisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now

        let monthFormatter = DateFormatter()
        monthFormatter.dateFormat = "MMMM yyyy"

        var buckets: [String: [FastRecord]] = [:]
        var orderedKeys: [String] = []

        for record in completedFastRecords {
            let refDate = record.endDate ?? record.startDate
            let key: String
            if refDate >= startOfThisWeek {
                key = "This Week"
            } else {
                key = monthFormatter.string(from: refDate)
            }
            if buckets[key] == nil {
                orderedKeys.append(key)
                buckets[key] = []
            }
            buckets[key]?.append(record)
        }

        return orderedKeys.map { key in
            FastSectionGroup(title: key, records: buckets[key] ?? [])
        }
    }

    private struct ConsistencySlot {
        let date: Date
        let shortLabel: String
        let hours: Double
    }

    private func consistencyDaySlots(count: Int) -> [ConsistencySlot] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date.now)
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = count <= 7 ? "EEE" : "d"

        return (0..<count).reversed().map { offset in
            let dayDate = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            let nextDay = calendar.date(byAdding: .day, value: 1, to: dayDate) ?? dayDate

            let matchingFast = completedFastRecords.first { fast in
                let end = fast.endDate ?? fast.startDate
                return end >= dayDate && end < nextDay
            }
            return ConsistencySlot(
                date: dayDate,
                shortLabel: weekdayFormatter.string(from: dayDate),
                hours: matchingFast?.durationHours ?? 0.0
            )
        }
    }

    /// Finds a `WeightRecord` logged on the same calendar day as the fast's end or start date.
    private func coincidingWeight(for fast: FastRecord) -> WeightRecord? {
        let calendar = Calendar.current
        let endDate = fast.endDate ?? fast.startDate
        return weightRecords.first { w in
            calendar.isDate(w.date, inSameDayAs: endDate) ||
            calendar.isDate(w.date, inSameDayAs: fast.startDate)
        }
    }

    private func formatRelativeCardDateHeader(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"

        if calendar.isDateInToday(date) {
            return "Today, \(formatter.string(from: date))"
        } else if calendar.isDateInYesterday(date) {
            return "Yesterday, \(formatter.string(from: date))"
        } else {
            let fullFormatter = DateFormatter()
            fullFormatter.dateFormat = "EEE, MMM d"
            return fullFormatter.string(from: date)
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
            triggerHapticAndToast("Logged \(newRecord.formattedDurationShort) fast")
        }

        showingFastEditorSheet = false
    }

    private func deleteFastRecord(_ record: FastRecord) {
        modelContext.delete(record)
        try? modelContext.save()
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
        .environment(ThemeManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
