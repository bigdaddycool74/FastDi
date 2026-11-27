import SwiftData
import SwiftUI
import UIKit

enum AppTab: Hashable {
    case timer
    case weight
    case history
    case settings
}

/// Identifiable wrapper for a lazily exported temporary CSV file URL.
struct ExportedCSVFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Native iOS share sheet presented lazily on button tap so CSV generation never runs inside SwiftUI `body`.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(ICloudBackupManager.self) private var iCloudBackupManager

    /// Centralized sorted SwiftData queries shared across all 4 tabs (eliminates redundant SQLite fetches on first tab switch).
    @Query(sort: [SortDescriptor(\FastRecord.startDate, order: .reverse)])
    private var fastRecords: [FastRecord]

    @Query(sort: [SortDescriptor(\WeightRecord.date, order: .reverse)])
    private var weightRecords: [WeightRecord]

    @State private var selectedTab: AppTab = .timer

    var body: some View {
        @Bindable var bindableICloud = iCloudBackupManager

        TabView(selection: $selectedTab) {
            TimerView(weightRecords: weightRecords)
                .tabItem {
                    Label(
                        "Timer",
                        systemImage: timerManager.isFasting ? "flame.fill" : "timer"
                    )
                }
                .tag(AppTab.timer)

            WeightView(weightRecords: weightRecords)
                .tabItem {
                    Label("Weight", systemImage: "scalemass.fill")
                }
                .tag(AppTab.weight)

            HistoryView(fastRecords: fastRecords, weightRecords: weightRecords)
                .tabItem {
                    Label("Fasting", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)

            SettingsView(fastRecords: fastRecords, weightRecords: weightRecords)
                .tabItem {
                    Label("Settings", systemImage: "slider.horizontal.3")
                }
                .tag(AppTab.settings)
        }
        .tint(themeManager.accentColor)
        .background(themeManager.backgroundColor.ignoresSafeArea())
        .toolbarBackground(themeManager.cardBackgroundColor, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .onChange(of: fastRecords.count) { _, _ in
            iCloudBackupManager.scheduleAutoBackup(
                context: modelContext,
                timerManager: timerManager,
                themeManager: themeManager
            )
        }
        .onChange(of: weightRecords.count) { _, _ in
            iCloudBackupManager.scheduleAutoBackup(
                context: modelContext,
                timerManager: timerManager,
                themeManager: themeManager
            )
        }
        .onChange(of: timerManager.activeFastStartDate) { _, _ in
            iCloudBackupManager.scheduleAutoBackup(
                context: modelContext,
                timerManager: timerManager,
                themeManager: themeManager
            )
        }
        .onChange(of: themeManager.goalWeightKg) { _, _ in
            iCloudBackupManager.scheduleAutoBackup(
                context: modelContext,
                timerManager: timerManager,
                themeManager: themeManager
            )
        }
        .onChange(of: themeManager.currentTheme) { _, _ in
            iCloudBackupManager.scheduleAutoBackup(
                context: modelContext,
                timerManager: timerManager,
                themeManager: themeManager
            )
        }
        .onChange(of: themeManager.weightUnit) { _, _ in
            iCloudBackupManager.scheduleAutoBackup(
                context: modelContext,
                timerManager: timerManager,
                themeManager: themeManager
            )
        }
        .alert(
            "Newer iCloud Backup Available",
            isPresented: $bindableICloud.showingNewerBackupPrompt
        ) {
            Button("Restore & Merge") {
                _ = iCloudBackupManager.restoreFromICloud(
                    context: modelContext,
                    timerManager: timerManager,
                    themeManager: themeManager,
                    overwriteSettings: true
                )
            }
            Button("Keep Local Only", role: .cancel) {}
        } message: {
            Text(iCloudBackupManager.pendingCloudBackupSummary)
        }
    }
}

#if DEBUG
#Preview {
    ContentView()
        .environment(TimerManager())
        .environment(ThemeManager())
        .environment(HealthKitManager())
        .environment(ICloudBackupManager())
        .modelContainer(for: [FastRecord.self, WeightRecord.self], inMemory: true)
}
#endif
