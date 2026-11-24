import SwiftUI
import WidgetKit

// MARK: - Timeline Entry

struct FastDiWidgetEntry: TimelineEntry {
    let date: Date
    let isFasting: Bool
    let startDate: Date?
    let goalHours: Double
    let protocolName: String
    let currentStage: String
    let stageColorHex: String
    let lastCompletedFastHours: Double?

    var elapsedSeconds: TimeInterval {
        guard isFasting, let startDate else { return 0 }
        return max(0, date.timeIntervalSince(startDate))
    }

    var elapsedHours: Double {
        elapsedSeconds / 3600.0
    }

    /// Target hours used for progress gauge:
    /// - If a fixed goal (`goalHours > 0`) is configured, uses `goalHours`.
    /// - In open-ended Flexi mode (`goalHours <= 0`), dynamically targets the next biological milestone (`16h`, `24h`, `48h`, `72h`, `96h`).
    var effectiveGoalHours: Double {
        if goalHours > 0 {
            return goalHours
        }
        let elapsed = elapsedHours
        for threshold in [16.0, 24.0, 48.0, 72.0, 96.0] {
            if elapsed < threshold {
                return threshold
            }
        }
        return max(72.0, (elapsed / 24.0).rounded(.up) * 24.0)
    }

    /// Clamped progress (`0.0 ... 1.0`) toward the fasting goal.
    var progress: Double {
        guard isFasting else { return 0.0 }
        return min(1.0, max(0.0, elapsedHours / effectiveGoalHours))
    }

    /// Short centered label for the Circular Lock Screen Widget:
    /// - When fasting: displays live elapsed hours (e.g., `"46h"` or `"45m"` if under 1 hour), or `"16h"` goal if elapsed is 0.
    /// - When not fasting: displays the configured goal (e.g., `"16h"`).
    var circularCenterLabel: String {
        if isFasting {
            let totalMins = Int(elapsedSeconds / 60.0)
            let hrs = totalMins / 60
            if hrs >= 1 {
                return "\(hrs)h"
            } else {
                return "\(max(1, totalMins))m"
            }
        }
        return goalLabel
    }

    /// Short target goal label (e.g., `"16h"`, `"24h"`, `"72h"`).
    var goalLabel: String {
        "\(Int(effectiveGoalHours.rounded()))h"
    }

    /// Top status line for the Rectangular Lock Screen Widget (e.g., `"Fasting. Goal: 16h"` or `"Fasting (Flexi • 46h)"`).
    var rectangularHeaderText: String {
        if goalHours > 0 {
            return "Fasting. Goal: \(Int(goalHours.rounded()))h"
        }
        return "Fasting. Goal: \(goalLabel)"
    }

    /// Badge text for Home Screen widget (`"16h"` or `"Flexi"`).
    var badgeText: String {
        if goalHours > 0 {
            return "\(Int(goalHours.rounded()))h"
        }
        return protocolName.isEmpty ? "16h" : protocolName
    }

    /// Formatted string for last completed fast duration or configured goal when idle.
    var idleSubtitleText: String {
        if let lastHours = lastCompletedFastHours, lastHours > 0 {
            let totalMinutes = Int((lastHours * 60.0).rounded())
            let h = totalMinutes / 60
            let m = totalMinutes % 60
            return m > 0 ? "Last fast: \(h)h \(m)m" : "Last fast: \(h)h"
        }
        if goalHours > 0 {
            return "Goal: \(Int(goalHours.rounded()))h (\(protocolName))"
        }
        return "Goal: 16h (\(protocolName.isEmpty ? "Flexi" : protocolName))"
    }

    static var placeholderActive: FastDiWidgetEntry {
        FastDiWidgetEntry(
            date: .now,
            isFasting: true,
            startDate: Date.now.addingTimeInterval(-(12 * 3600 + 24 * 60)),
            goalHours: 16,
            protocolName: "16:8",
            currentStage: "Catabolic",
            stageColorHex: "#F59E0B",
            lastCompletedFastHours: 18.5
        )
    }

    static var idleSample: FastDiWidgetEntry {
        FastDiWidgetEntry(
            date: .now,
            isFasting: false,
            startDate: nil,
            goalHours: 16,
            protocolName: "16:8",
            currentStage: "Ready to Fast",
            stageColorHex: "#9CA3AF",
            lastCompletedFastHours: nil
        )
    }
}

// MARK: - Timeline Provider

struct FastDiWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> FastDiWidgetEntry {
        .placeholderActive
    }

    func getSnapshot(in context: Context, completion: @escaping (FastDiWidgetEntry) -> Void) {
        if context.isPreview {
            completion(.placeholderActive)
        } else {
            completion(loadEntry(at: .now))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FastDiWidgetEntry>) -> Void) {
        let now = Date.now
        let currentEntry = loadEntry(at: now)

        guard currentEntry.isFasting, let startDate = currentEntry.startDate else {
            let idleReload = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
            completion(Timeline(entries: [currentEntry], policy: .after(idleReload)))
            return
        }

        // Schedule entries every 10 minutes over the next 4 hours + exact metabolic phase transition timestamps
        // so Lock Screen Gauge / ProgressView stays accurate while Text(startDate, style: .timer) ticks live every second.
        var scheduledDates: Set<Date> = [now]

        for step in 1...24 {
            if let future = Calendar.current.date(byAdding: .minute, value: step * 10, to: now) {
                scheduledDates.insert(future)
            }
        }

        let milestoneHours: [Double] = [4, 12, 16, 18, 24, 48, 72, currentEntry.effectiveGoalHours]
        for hour in milestoneHours where hour > 0 {
            let milestoneDate = startDate.addingTimeInterval(hour * 3600.0)
            if milestoneDate > now {
                scheduledDates.insert(milestoneDate)
            }
        }

        let sortedDates = scheduledDates.sorted()
        let entries: [FastDiWidgetEntry] = sortedDates.map { entryDate in
            let elapsedH = max(0, entryDate.timeIntervalSince(startDate)) / 3600.0
            let stage = Self.resolveStage(forElapsedHours: elapsedH)
            return FastDiWidgetEntry(
                date: entryDate,
                isFasting: true,
                startDate: startDate,
                goalHours: currentEntry.goalHours,
                protocolName: currentEntry.protocolName,
                currentStage: stage.title,
                stageColorHex: stage.colorHex,
                lastCompletedFastHours: currentEntry.lastCompletedFastHours
            )
        }

        let nextReload = Calendar.current.date(byAdding: .hour, value: 2, to: now) ?? now.addingTimeInterval(7200)
        completion(Timeline(entries: entries, policy: .after(nextReload)))
    }

    private func loadEntry(at referenceDate: Date) -> FastDiWidgetEntry {
        let state = SharedFastState.load()
        if state.isFasting, let startDate = state.startDate {
            let elapsedH = max(0, referenceDate.timeIntervalSince(startDate)) / 3600.0
            let stage = Self.resolveStage(forElapsedHours: elapsedH)
            return FastDiWidgetEntry(
                date: referenceDate,
                isFasting: true,
                startDate: startDate,
                goalHours: state.goalHours,
                protocolName: state.protocolName,
                currentStage: stage.title,
                stageColorHex: stage.colorHex,
                lastCompletedFastHours: state.lastCompletedFastHours
            )
        } else {
            return FastDiWidgetEntry(
                date: referenceDate,
                isFasting: false,
                startDate: nil,
                goalHours: state.goalHours,
                protocolName: state.protocolName,
                currentStage: "Ready to Fast",
                stageColorHex: "#9CA3AF",
                lastCompletedFastHours: state.lastCompletedFastHours
            )
        }
    }

    private static func resolveStage(forElapsedHours hours: Double) -> (title: String, colorHex: String) {
        switch hours {
        case ..<4:
            return ("Anabolic", "#38BDF8")
        case 4..<16:
            return ("Catabolic", "#F59E0B")
        case 16..<24:
            return ("Fat Burning", "#FF943D")
        case 24..<72:
            return ("Ketosis", "#F43F5E")
        default:
            return ("Deep Ketosis", "#A855F7")
        }
    }
}

// MARK: - Root Adaptive Widget Entry View (Lock Screen + Home Screen)

struct FastDiWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: FastDiWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            lockScreenCircularView
                .containerBackground(.fill.tertiary, for: .widget)

        case .accessoryRectangular:
            lockScreenRectangularView
                .containerBackground(.fill.tertiary, for: .widget)

        default:
            homeScreenSystemSmallView
                .containerBackground(for: .widget) {
                    Color.black
                }
        }
    }

    // MARK: - 1. Fasty-Style Lock Screen Circular Widget (.accessoryCircular)

    private var lockScreenCircularView: some View {
        Group {
            if entry.isFasting {
                Gauge(value: entry.progress, in: 0.0...1.0) {
                    Image(systemName: "flame.fill")
                } currentValueLabel: {
                    Text(entry.circularCenterLabel)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.7)
                }
                .gaugeStyle(.accessoryCircularCapacity)
            } else {
                Gauge(value: 0.0, in: 0.0...1.0) {
                    Text(entry.goalLabel)
                } currentValueLabel: {
                    VStack(spacing: 1) {
                        Image(systemName: "flame")
                            .font(.system(size: 12, weight: .semibold))
                        Text(entry.goalLabel)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                    }
                }
                .gaugeStyle(.accessoryCircularCapacity)
            }
        }
    }

    // MARK: - 2. Fasty-Style Lock Screen Rectangular Widget (.accessoryRectangular)

    private var lockScreenRectangularView: some View {
        VStack(alignment: .leading, spacing: 4) {
            if entry.isFasting, let startDate = entry.startDate {
                // Top Row: Status and Target (e.g. "Fasting. Goal: 16h")
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(entry.rectangularHeaderText)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                }
                .widgetAccentable()

                // Middle Row: Horizontal Linear Progress Bar
                ProgressView(value: entry.progress, total: 1.0)
                    .progressViewStyle(.linear)

                // Bottom Row: Live Ticking Elapsed Timer (Text(startDate, style: .timer))
                HStack(spacing: 4) {
                    Text(startDate, style: .timer)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Text("\(Int((entry.elapsedHours / entry.effectiveGoalHours * 100.0).rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } else {
                // Resting / Idle State
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                        .font(.system(size: 11, weight: .bold))
                    Text("Ready to fast")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
                .widgetAccentable()

                ProgressView(value: 0.0, total: 1.0)
                    .progressViewStyle(.linear)

                Text(entry.idleSubtitleText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 3. Home Screen SystemSmall Widget (.systemSmall)

    private var stageColor: Color {
        Color(widgetHex: entry.stageColorHex)
    }

    private var homeScreenSystemSmallView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(entry.badgeText)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(entry.isFasting ? stageColor : Color.white.opacity(0.6))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(
                                entry.isFasting
                                    ? stageColor.opacity(0.18)
                                    : Color.white.opacity(0.08)
                            )
                    )

                Spacer()

                ZStack {
                    Circle()
                        .trim(from: 0, to: 0.90)
                        .stroke(
                            Color.white.opacity(0.12),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-72))

                    if entry.isFasting {
                        Circle()
                            .trim(from: 0, to: 0.90 * entry.progress)
                            .stroke(
                                stageColor,
                                style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-72))

                        Image(systemName: "flame.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(stageColor)
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(width: 30, height: 30)
            }

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.isFasting ? "METABOLIC ZONE" : "STATUS")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(Color.white.opacity(0.45))

                Text(entry.currentStage)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(entry.isFasting ? stageColor : Color.white.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Spacer(minLength: 6)

            if entry.isFasting, let startDate = entry.startDate {
                Text(startDate, style: .timer)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .contentTransition(.numericText())
            } else {
                Text("00:00:00")
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.32))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Widget Configuration

@main
struct FastDiWidget: Widget {
    let kind: String = "FastDiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FastDiWidgetProvider()) { entry in
            FastDiWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("FastDi Fasting Timer")
        .description("Fasty-style Lock Screen circular & rectangular widgets and AMOLED Home Screen fasting timer.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .systemSmall
        ])
    }
}

// MARK: - Hex Color Initializer

private extension Color {
    init(widgetHex: String) {
        let cleaned = widgetHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)

        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (244, 63, 94)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
