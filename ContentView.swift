import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case timer
    case weight
    case history
    case settings
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TimerManager.self) private var timerManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(HealthKitManager.self) private var healthKitManager
    @Environment(ICloudBackupManager.self) private var iCloudBackupManager

    @Query private var fastRecords: [FastRecord]
    @Query private var weightRecords: [WeightRecord]

    @State private var selectedTab: AppTab = .timer

    var body: some View {
        @Bindable var bindableICloud = iCloudBackupManager

        TabView(selection: $selectedTab) {
            TimerView()
                .tabItem {
                    Label(
                        "Timer",
                        systemImage: timerManager.isFasting ? "flame.fill" : "timer"
                    )
                }
                .tag(AppTab.timer)

            WeightView()
                .tabItem {
                    Label("Weight", systemImage: "scalemass.fill")
                }
                .tag(AppTab.weight)

            HistoryView()
                .tabItem {
                    Label("Fasting", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)

            SettingsView()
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
