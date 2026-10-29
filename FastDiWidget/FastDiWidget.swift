import SwiftUI
import WidgetKit

// MARK: - Shared Payload Model

private struct SharedWidgetFastPayload: Codable {
    let isFasting: Bool
    let startDate: Date?
    let goalHours: Double
    let fastType: String
    let currentStage: String
    let stageColorHex: String
}

// MARK: - Timeline Entry

struct FastDiWidgetEntry: TimelineEntry {
    let date: Date
    let isFasting: Bool
    let startDate: Date?
    let goalHours: Double
    let fastType: String
    let currentStage: String
    let stageColorHex: String

    var elapsedSeconds: TimeInterval {
        guard isFasting, let startDate else { return 0 }
        return max(0, date.timeIntervalSince(startDate))
    }

    var elapsedHours: Double {
        elapsedSeconds / 3600.0
    }

    /// Ring progress (`0.0 ... 1.0`) against `goalHours` (or 24h metabolic cycle when in Flexi mode).
    var progress: Double {
        guard isFasting else { return 0 }
        let target = goalHours > 0 ? goalHours : 24.0
        return min(1.0, max(0.0, elapsedHours / target))
    }

    var badgeText: String {
        if goalHours > 0 {
            return "\(Int(goalHours))h"
        }
        return fastType.isEmpty ? "Flexi" : fastType
    }

    static var placeholderActive: FastDiWidgetEntry {
        FastDiWidgetEntry(
            date: .now,
            isFasting: true,
            startDate: Date.now.addingTimeInterval(-(21 * 3600 + 18 * 60)),
            goalHours: 0,
            fastType: "Flexi",
            currentStage: "Deep Ketosis",
            stageColorHex: "#A855F7"
        )
    }

    static var idleSample: FastDiWidgetEntry {
        FastDiWidgetEntry(
            date: .now,
            isFasting: false,
            startDate: nil,
            goalHours: 0,
            fastType: "Flexi",
            currentStage: "Ready to Fast",
            stageColorHex: "#9CA3AF"
        )
    }
}

// MARK: - Timeline Provider

struct FastDiWidgetProvider: TimelineProvider {
    private static let appGroupSuiteName = "group.com.bigdaddycool74.FastDi"
    private static let payloadKey = "fasting.widgetPayloadJSON"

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
            let timeline = Timeline(entries: [currentEntry], policy: .never)
            completion(timeline)
            return
        }

        // Generate entries at upcoming 15-minute intervals and metabolic stage transitions
        // so the progress ring and stage title/color stay fresh while Text(startDate, style: .timer) ticks every second.
        var scheduledDates: Set<Date> = [now]

        // 15-minute progress ring increments for the next 6 hours
        for step in 1...24 {
            if let future = Calendar.current.date(byAdding: .minute, value: step * 15, to: now) {
                scheduledDates.insert(future)
            }
        }

        // Exact metabolic stage transition hours relative to startDate
        let milestoneHours: [Double] = [4, 12, 18, 21, 24]
        for hour in milestoneHours {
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
                fastType: currentEntry.fastType,
                currentStage: stage.title,
                stageColorHex: stage.colorHex
            )
        }

        let nextReload = Calendar.current.date(byAdding: .hour, value: 2, to: now) ?? now.addingTimeInterval(7200)
        completion(Timeline(entries: entries, policy: .after(nextReload)))
    }

    private func loadEntry(at referenceDate: Date) -> FastDiWidgetEntry {
        let sharedDefaults = UserDefaults(suiteName: Self.appGroupSuiteName) ?? .standard

        if let data = sharedDefaults.data(forKey: Self.payloadKey),
           let decoded = try? JSONDecoder().decode(SharedWidgetFastPayload.self, from: data) {
            if decoded.isFasting, let start = decoded.startDate {
                let elapsedH = max(0, referenceDate.timeIntervalSince(start)) / 3600.0
                let dynamicStage = Self.resolveStage(forElapsedHours: elapsedH)
                return FastDiWidgetEntry(
                    date: referenceDate,
                    isFasting: true,
                    startDate: start,
                    goalHours: decoded.goalHours,
                    fastType: decoded.fastType,
                    currentStage: dynamicStage.title,
                    stageColorHex: dynamicStage.colorHex
                )
            } else {
                return FastDiWidgetEntry(
                    date: referenceDate,
                    isFasting: false,
                    startDate: nil,
                    goalHours: decoded.goalHours,
                    fastType: decoded.fastType,
                    currentStage: "Ready to Fast",
                    stageColorHex: "#9CA3AF"
                )
            }
        }

        // Fallback to individual keys in shared UserDefaults
        let isFasting = sharedDefaults.bool(forKey: "isFasting")
        let startTimestamp = sharedDefaults.double(forKey: "startDate")
        let startDate = (isFasting && startTimestamp > 0) ? Date(timeIntervalSince1970: startTimestamp) : nil
        let goalHours = sharedDefaults.double(forKey: "goalHours")
        let fastType = sharedDefaults.string(forKey: "fastType") ?? "Flexi"

        if let startDate {
            let elapsedH = max(0, referenceDate.timeIntervalSince(startDate)) / 3600.0
            let stage = Self.resolveStage(forElapsedHours: elapsedH)
            return FastDiWidgetEntry(
                date: referenceDate,
                isFasting: true,
                startDate: startDate,
                goalHours: goalHours,
                fastType: fastType,
                currentStage: stage.title,
                stageColorHex: stage.colorHex
            )
        }

        return .idleSample
    }

    private static func resolveStage(forElapsedHours hours: Double) -> (title: String, colorHex: String) {
        switch hours {
        case ..<4:
            return ("Anabolic", "#38BDF8")
        case 4..<12:
            return ("Catabolic", "#F59E0B")
        case 12..<18:
            return ("Fat Burning", "#FF943D")
        case 18..<21:
            return ("Ketosis", "#F43F5E")
        case 21..<24:
            return ("Deep Ketosis", "#A855F7")
        default:
            return ("Autophagy", "#10B981")
        }
    }
}

// MARK: - Glanceable SystemSmall Widget View

struct FastDiWidgetEntryView: View {
    var entry: FastDiWidgetEntry

    private var stageColor: Color {
        Color(widgetHex: entry.stageColorHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Header: Goal Pill on Left + Progress Ring Indicator on Right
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

            // Center: Metabolic Stage Label Highlighted in Stage Accent Color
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

            // Bottom: Live Elapsed Fasting Counter using iOS Native Dynamic Timer View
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
        .containerBackground(for: .widget) {
            Color.black
        }
    }
}

// MARK: - Widget Configuration & Bundle

@main
struct FastDiWidget: Widget {
    let kind: String = "FastDiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FastDiWidgetProvider()) { entry in
            FastDiWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("FastDi Timer")
        .description("Glanceable AMOLED fasting timer and live metabolic stage tracker.")
        .supportedFamilies([.systemSmall])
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
