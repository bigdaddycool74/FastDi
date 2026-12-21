import SwiftData
import SwiftUI

struct WeightFullHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ThemeManager.self) private var themeManager

    @Query(sort: [SortDescriptor(\WeightRecord.date, order: .reverse)])
    private var allWeightsNewestFirst: [WeightRecord]

    @State private var searchText: String = ""
    @State private var selectedPeriod: WeightChartPeriod = .allTime

    private static let wideSearchDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMMM d, yyyy h:mm a"
        return df
    }()

    private static let shortSearchDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d, yyyy"
        return df
    }()

    private var filteredWeights: [WeightRecord] {
        let unit = themeManager.weightUnit
        var results = allWeightsNewestFirst

        if let days = selectedPeriod.lookbackDays {
            let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date.now) ?? .distantPast
            results = results.filter { $0.date >= cutoff }
        }

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return results }

        return results.filter { record in
            let formattedVal = record.formattedWeight(in: unit).lowercased()
            let formattedDate = Self.wideSearchDateFormatter.string(from: record.date).lowercased()
            let shortDate = Self.shortSearchDateFormatter.string(from: record.date).lowercased()
            return formattedVal.contains(trimmed)
                || formattedDate.contains(trimmed)
                || shortDate.contains(trimmed)
        }
    }

    var body: some View {
        let unit = themeManager.weightUnit
        let records = filteredWeights
        let values = records.map { $0.weight(in: unit) }
        let minVal = values.min()
        let maxVal = values.max()
        let avgVal: Double? = values.isEmpty ? nil : (values.reduce(0, +) / Double(values.count))

        NavigationStack {
            ZStack {
                themeManager.backgroundColor
                    .ignoresSafeArea()

                VStack(spacing: 14) {
                    // Search Input & Time Window Filter Bar
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(themeManager.secondaryTextColor)

                            TextField("Search weight or date (e.g. Nov 2026, 72.4)...", text: $searchText)
                                .font(.subheadline)
                                .foregroundStyle(themeManager.primaryTextColor)

                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(themeManager.secondaryTextColor)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear search")
                            }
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

                        // Filter Chips
                        HStack(spacing: 6) {
                            ForEach(WeightChartPeriod.allCases) { period in
                                let isSelected = selectedPeriod == period
                                Button {
                                    withAnimation(.snappy(duration: 0.2)) {
                                        selectedPeriod = period
                                    }
                                } label: {
                                    Text(period.rawValue)
                                        .font(.system(size: 11, weight: .bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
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
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                    // Summary Stats Row
                    HStack(spacing: 10) {
                        historyStatPill(label: "ENTRIES", value: "\(records.count)")
                        historyStatPill(
                            label: "LOWEST",
                            value: minVal.map { String(format: "%.1f %@", $0, unit.rawValue) } ?? "—"
                        )
                        historyStatPill(
                            label: "AVERAGE",
                            value: avgVal.map { String(format: "%.1f %@", $0, unit.rawValue) } ?? "—"
                        )
                        historyStatPill(
                            label: "HIGHEST",
                            value: maxVal.map { String(format: "%.1f %@", $0, unit.rawValue) } ?? "—"
                        )
                    }
                    .padding(.horizontal, 20)

                    // Scrollable List of All Matching Entries
                    if records.isEmpty {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "scalemass")
                                .font(.largeTitle)
                                .foregroundStyle(themeManager.secondaryTextColor)
                            Text("No matching weight entries")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(themeManager.primaryTextColor)
                            Text("Try clearing the search filter or selecting 'All'.")
                                .font(.caption)
                                .foregroundStyle(themeManager.secondaryTextColor)
                        }
                        Spacer()
                    } else {
                        ScrollView(showsIndicators: false) {
                            LazyVStack(spacing: 8) {
                                ForEach(records) { record in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(record.formattedWeight(in: unit))
                                                .font(.subheadline.weight(.bold))
                                                .monospacedDigit()
                                                .foregroundStyle(themeManager.primaryTextColor)

                                            Text(record.date, format: .dateTime.month(.abbreviated).day().year().hour().minute())
                                                .font(.caption)
                                                .foregroundStyle(themeManager.secondaryTextColor)
                                        }

                                        Spacer()

                                        Button(role: .destructive) {
                                            modelContext.delete(record)
                                            try? modelContext.save()
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.footnote)
                                                .foregroundStyle(themeManager.secondaryTextColor)
                                                .padding(8)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Delete weight entry")
                                    }
                                    .padding(14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(themeManager.cardBackgroundColor)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(themeManager.borderColor, lineWidth: 1)
                                            )
                                    )
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 28)
                        }
                    }
                }
            }
            .navigationTitle("Full Weight History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(themeManager.backgroundColor, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(themeManager.accentColor)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func historyStatPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(themeManager.secondaryTextColor)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(themeManager.primaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.cardBackgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(themeManager.borderColor, lineWidth: 1)
                )
        )
    }
}
